# River Rapids Fishing — cast upstream and let the current do the work.
# The lure drifts downstream through lanes of different speeds; fish hold
# in the calm eddies behind rocks and strike as the lure swings through.
# Mend the line (drag) to steer around rocks — drift into one and you snag.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_FLY := 1
const PH_DRIFT := 2
const PH_HOOKED := 3
const PH_SNAG := 4
const PH_RESOLVE := 5

const RIVER_TOP := 150.0
const RIVER_BOT := 645.0
const LANE_EDGES := [150.0, 285.0, 395.0, 505.0, 645.0]
const LANE_SPEEDS := [62.0, 128.0, 172.0, 78.0]
const LANE_NAMES := ["SLOW", "FAST", "RAPIDS", "SLOW"]

var phase: int = PH_AIM
var phase_t: float = 0.0
var casts_left: int = 9
var quota: int = 3
var caught: int = 0
var total_kg: float = 0.0
var rocks: Array = []      # {p, r, eddy, tier, has_fish, respawn, seed, alert, strike_in}
var aiming: bool = false
var aim_target := Vector2(425, 358)
var lure_pos := Vector2(-100, -100)
var lure_from := Vector2.ZERO
var lure_to := Vector2.ZERO
var drift_t: float = 0.0
var steering: bool = false
var steer_y: float = 358.0
var snag_rock: Dictionary = {}
var snag_taps: int = 0
var snag_t: float = 0.0
var immune_t: float = 0.0
var hooked_rock: Dictionary = {}
var fish_tier: int = 1
var fish_kg: float = 1.0
var reel_prog: float = 0.15
var tension: float = 0.3
var holding: bool = false
var surge_t: float = 0.0      # >0 while the fish surges
var surge_next: float = 1.8
var msg: String = ""
var msg_t: float = 0.0
var pending_end: int = 0       # 1 = win, -1 = lose, after resolve pause
var splash_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "River Rapids Fishing",
		"subtitle": "Cast upstream. Drift the eddies.",
		"howto": "Tap or drag in the river to cast UPSTREAM of a calm eddy — the swirling pocket behind a rock where fish hold.\n\nThe current carries your lure downstream. Fast lanes rush it past; in an eddy it slows and swings, and that is when fish strike. Drag up or down while it drifts to mend the line and steer around rocks. Drift into a rock and you snag: tap fast to shake free.\n\nWhen a fish strikes, HOLD to reel it upstream. When it surges and splashes, let go or the line snaps.\n\nCatch the quota before your casts run out. Bigger eddies hide bigger fish.",
		"hint": "Cast upstream of a calm eddy",
		"motif": "rapidsfish",
		"has_levels": true,
		"bg_top": Color(0.04, 0.24, 0.36), "bg_bot": Color(0.05, 0.43, 0.55),
		"accent": Color(1.0, 0.81, 0.30), "accent2": Color(0.50, 0.91, 0.77),
		"panel": Color(0.04, 0.22, 0.34, 0.94),
	}

func hud_text() -> String:
	return "Fish %d/%d Cast %d" % [caught, quota, casts_left]

func _rod_tip() -> Vector2:
	var bend := 0.0
	if phase == PH_HOOKED:
		bend = tension * 40.0
	elif aiming:
		bend = 18.0
	return Vector2(228.0 - bend, 292.0 + bend * 0.5)

func _speed_scale() -> float:
	return 1.0 + minf(float(level - 1) * 0.06, 0.42)

func _lane_speed(y: float) -> float:
	for i in 4:
		if y < LANE_EDGES[i + 1]:
			return LANE_SPEEDS[i] * _speed_scale()
	return LANE_SPEEDS[3] * _speed_scale()

func _eddy_factor(p: Vector2) -> float:
	# 0.22 deep inside an eddy, easing back to 1.0 at its rim
	var f := 1.0
	for r in rocks:
		var e: Vector2 = r["eddy"]
		var d := p.distance_to(e)
		var rad := 92.0
		if d < rad:
			f = minf(f, lerpf(0.22, 1.0, d / rad))
	return f

func reset_game() -> void:
	phase = PH_AIM
	phase_t = 0.0
	quota = 2 + mini(level, 4)
	casts_left = quota + 6
	caught = 0
	total_kg = 0.0
	aiming = false
	steering = false
	holding = false
	msg = ""
	msg_t = 0.0
	pending_end = 0
	aim_target = Vector2(425, 358)
	lure_pos = Vector2(-100, -100)
	rocks.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 7700 + level * 131
	# guaranteed opening eddy mid-river so the first cast teaches the game
	_add_rock(Vector2(520, 300), 1, 1.0, r)
	var slots := [Vector2(430, 520), Vector2(700, 235), Vector2(850, 450),
		Vector2(1010, 300), Vector2(620, 575), Vector2(1080, 540), Vector2(790, 590)]
	# shuffle slots with the seeded rng
	for i in range(slots.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var tmp: Vector2 = slots[i]
		slots[i] = slots[j]
		slots[j] = tmp
	var extra := mini(4 + level, 6)
	for i in extra:
		var tier := 0
		var roll := r.randf()
		if roll > 0.78:
			tier = 2
		elif roll > 0.42:
			tier = 1
		_add_rock(slots[i], tier, 0.8, r)

func _add_rock(p: Vector2, tier: int, fish_chance: float, r: RandomNumberGenerator) -> void:
	var sign_y := 1.0 if rocks.size() % 2 == 0 else -1.0
	var eddy := p + Vector2(115.0, 58.0 * sign_y)
	eddy.y = clampf(eddy.y, RIVER_TOP + 55.0, RIVER_BOT - 55.0)
	rocks.append({
		"p": p, "r": 38.0 + float(tier) * 7.0, "eddy": eddy, "tier": tier,
		"has_fish": r.randf() < fish_chance, "respawn": 0.0,
		"seed": r.randf() * TAU, "alert": 0.0, "strike_in": -1.0,
	})

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.2

func _resolve(text: String) -> void:
	_set_msg(text)
	phase = PH_RESOLVE
	phase_t = 0.0
	holding = false
	steering = false
	if caught >= quota:
		pending_end = 1
	elif casts_left <= 0:
		pending_end = -1

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	match phase:
		PH_AIM:
			if casts_left > 0:
				aiming = true
				aim_target = _clamp_cast(pos)
		PH_DRIFT:
			steering = true
			steer_y = clampf(pos.y, RIVER_TOP + 24.0, RIVER_BOT - 24.0)
		PH_HOOKED:
			holding = true
		PH_SNAG:
			snag_taps += 1
			sfx("hit", 0.8 + float(snag_taps) * 0.15)
			buzz(20)
			if not snag_rock.is_empty():
				burst(snag_rock["p"], Color(0.85, 0.9, 0.95), 8, 170.0)
			if snag_taps >= 3:
				phase = PH_DRIFT
				immune_t = 1.2
				lure_pos.x += 78.0
				_set_msg("Shaken free!")
				sfx("bounce")
				popup(lure_pos + Vector2(0, -46), "FREE!", accent2())

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase == PH_AIM and aiming:
		aim_target = _clamp_cast(pos)
	elif phase == PH_DRIFT and steering:
		steer_y = clampf(pos.y, RIVER_TOP + 24.0, RIVER_BOT - 24.0)

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase == PH_AIM and aiming:
		aiming = false
		aim_target = _clamp_cast(pos)
		_cast()
	elif phase == PH_DRIFT:
		steering = false
	elif phase == PH_HOOKED:
		holding = false

func _clamp_cast(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 280.0, 1060.0),
		clampf(pos.y, RIVER_TOP + 30.0, RIVER_BOT - 30.0))

func _cast() -> void:
	if casts_left <= 0:
		return
	casts_left -= 1
	phase = PH_FLY
	phase_t = 0.0
	lure_from = _rod_tip()
	lure_to = aim_target
	lure_pos = lure_from
	sfx("shoot", 1.15)

func tick_game(delta: float) -> void:
	phase_t += delta
	if msg_t > 0.0:
		msg_t -= delta
	if immune_t > 0.0:
		immune_t -= delta
	for r in rocks:
		if not bool(r["has_fish"]) and float(r["respawn"]) > 0.0:
			r["respawn"] = float(r["respawn"]) - delta
			if float(r["respawn"]) <= 0.0:
				r["has_fish"] = true
	match phase:
		PH_FLY:
			var t := clampf(phase_t / 0.55, 0.0, 1.0)
			lure_pos = lure_from.lerp(lure_to, t)
			lure_pos.y -= sin(t * PI) * 90.0
			if t >= 1.0:
				phase = PH_DRIFT
				drift_t = 0.0
				steer_y = lure_pos.y
				sfx("bounce", 0.7)
				burst(lure_pos, Color(0.85, 0.97, 1.0), 14, 190.0)
		PH_DRIFT:
			drift_t += delta
			var sp := _lane_speed(lure_pos.y) * _eddy_factor(lure_pos)
			lure_pos.x += sp * delta
			if steering:
				lure_pos.y = move_toward(lure_pos.y, steer_y, 210.0 * delta)
			lure_pos.y += sin(time_alive * 5.0) * 6.0 * delta
			lure_pos.y = clampf(lure_pos.y, RIVER_TOP + 18.0, RIVER_BOT - 18.0)
			if int(drift_t * 8.0) != int((drift_t - delta) * 8.0):
				burst(lure_pos + Vector2(-8, 4), Color(1, 1, 1, 0.8), 2, 60.0)
			_check_snag()
			if phase == PH_DRIFT:
				_check_strike(delta)
			if phase == PH_DRIFT and (lure_pos.x > 1252.0 or drift_t > 15.0):
				_resolve("Drifted past — cast again")
				sfx("fail", 0.9)
		PH_SNAG:
			snag_t -= delta
			if snag_t <= 0.0:
				sfx("fail")
				do_shake(7.0)
				_resolve("Snagged! Lure lost")
		PH_HOOKED:
			_tick_hooked(delta)
		PH_RESOLVE:
			if phase_t > 1.0:
				if pending_end == 1:
					game_over(true, "Quota caught: %d fish, %.1f kg!" % [caught, total_kg])
				elif pending_end == -1:
					game_over(false, "Out of casts — %d of %d fish" % [caught, quota])
				else:
					phase = PH_AIM
					lure_pos = Vector2(-100, -100)

func _check_snag() -> void:
	if immune_t > 0.0:
		return
	for r in rocks:
		var p: Vector2 = r["p"]
		if lure_pos.distance_to(p) < float(r["r"]) * 0.84:
			snag_rock = r
			snag_taps = 0
			snag_t = 4.0
			phase = PH_SNAG
			steering = false
			sfx("hit")
			buzz(45)
			do_shake(6.0)
			burst(lure_pos, Color(0.9, 0.95, 1.0), 16, 220.0)
			_set_msg("Snagged! Tap fast to shake free")
			return

func _check_strike(delta: float) -> void:
	for r in rocks:
		if not bool(r["has_fish"]):
			r["alert"] = 0.0
			continue
		var e: Vector2 = r["eddy"]
		var d := lure_pos.distance_to(e)
		r["alert"] = clampf(1.0 - d / 190.0, 0.0, 1.0)
		if d < 92.0:
			if float(r["strike_in"]) < 0.0:
				r["strike_in"] = 0.42 + float(r["tier"]) * 0.15
			r["strike_in"] = float(r["strike_in"]) - delta
			if float(r["strike_in"]) <= 0.0:
				_strike(r)
				return
		else:
			r["strike_in"] = -1.0

func _strike(r: Dictionary) -> void:
	hooked_rock = r
	fish_tier = int(r["tier"])
	fish_kg = [0.6, 1.4, 2.8][fish_tier] * rng.randf_range(0.85, 1.3)
	r["has_fish"] = false
	r["respawn"] = 7.0
	r["strike_in"] = -1.0
	r["alert"] = 0.0
	phase = PH_HOOKED
	reel_prog = 0.15
	tension = 0.35
	holding = false
	steering = false
	surge_t = 0.0
	surge_next = rng.randf_range(1.5, 2.2)
	sfx("pop", 0.8)
	buzz(55)
	do_shake(5.0)
	burst(lure_pos, Color(0.9, 0.98, 1.0), 26, 300.0)
	popup(lure_pos + Vector2(0, -58), "STRIKE!", accent())
	_set_msg("Hold to reel — release on the surge!")

func _tick_hooked(delta: float) -> void:
	if surge_t > 0.0:
		surge_t -= delta
	else:
		surge_next -= delta
		if surge_next <= 0.0:
			surge_t = 0.75
			surge_next = rng.randf_range(1.5, 2.3)
			sfx("bounce", 0.6)
			burst(lure_pos, Color(0.9, 0.98, 1.0), 18, 260.0)
			_set_msg("SURGE! Let go!")
	var surging := surge_t > 0.0
	if holding:
		reel_prog += delta * (0.41 - float(fish_tier) * 0.05)
		if surging:
			tension += delta * 0.95
		else:
			tension = move_toward(tension, 0.38, delta * 0.55)
	else:
		reel_prog -= delta * (0.16 if surging else 0.07)
		tension = move_toward(tension, 0.12, delta * 1.1)
	# fish is dragged upstream toward the bank as you reel
	var e: Vector2 = hooked_rock["eddy"]
	var bank := Vector2(196.0, lure_pos.y)
	lure_pos = e.lerp(bank, clampf(reel_prog, 0.0, 1.0))
	lure_pos.y += sin(time_alive * (13.0 if surging else 7.0)) * (7.0 if surging else 3.0)
	if tension >= 1.0:
		sfx("fail")
		buzz(80)
		do_shake(9.0)
		popup(lure_pos + Vector2(0, -54), "SNAPPED!", Color(1, 0.45, 0.4))
		_resolve("Line snapped on the surge")
	elif reel_prog >= 1.0:
		caught += 1
		total_kg += fish_kg
		var pts := int([70, 130, 230][fish_tier] + fish_kg * 22.0)
		add_score(pts, Vector2(300, lure_pos.y - 70.0), accent())
		sfx("collect")
		buzz(40)
		burst(Vector2(210, lure_pos.y), accent2(), 30, 320.0)
		popup(Vector2(300, lure_pos.y + 6.0),
			"%.1f kg %s" % [fish_kg, ["Trout", "Salmon", "King Salmon"][fish_tier]],
			Color.WHITE)
		_resolve("Caught! %d of %d" % [caught, quota])
	elif reel_prog <= 0.0:
		sfx("fail", 1.1)
		_resolve("It ran downstream and escaped")

# ------------------------------------------------------------------ drawing
func _fish_shape(c: Control, p: Vector2, size: float, col: Color, flip: float, wiggle: float) -> void:
	var pts := PackedVector2Array()
	for i in 17:
		var a := float(i) / 16.0 * TAU
		pts.append(p + Vector2(cos(a) * size, sin(a) * size * 0.42) * Vector2(flip, 1.0))
	c.draw_polygon(pts, PackedColorArray([col]))
	var tail := p + Vector2(-size * flip, sin(wiggle) * size * 0.16)
	c.draw_polygon(PackedVector2Array([tail,
		tail + Vector2(-size * 0.55 * flip, -size * 0.42),
		tail + Vector2(-size * 0.55 * flip, size * 0.42)]), PackedColorArray([col]))
	c.draw_circle(p + Vector2(size * 0.55 * flip, -size * 0.10), size * 0.10, Color(0.05, 0.1, 0.14))

# Patch Pass 3 viewport: fixed 1280x720 scene centred on tall/wide/
# tablet screens. draw_game draws at +_scene_off(), press/drag/release
# subtract it, and burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	if ox() > 0.0 or oy() > 0.0:
		# stretch banks + river lanes to the screen edges
		c.draw_rect(Rect2(0, 0, W(), RIVER_TOP + oy()),
			Color(0.16, 0.42, 0.24))
		var ext_cols := [Color(0.10, 0.47, 0.62), Color(0.07, 0.55, 0.72),
			Color(0.06, 0.62, 0.80), Color(0.10, 0.47, 0.62)]
		for i in 4:
			c.draw_rect(Rect2(0, LANE_EDGES[i] + oy(), W(),
				LANE_EDGES[i + 1] - LANE_EDGES[i]), ext_cols[i])
		c.draw_rect(Rect2(0, RIVER_BOT + oy(), W(), H() - RIVER_BOT - oy()),
			Color(0.13, 0.38, 0.21))
		c.draw_rect(Rect2(0, RIVER_TOP - 14 + oy(), W(), 14),
			Color(0.45, 0.36, 0.24))
		c.draw_rect(Rect2(0, RIVER_BOT + oy(), W(), 14),
			Color(0.45, 0.36, 0.24))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 1280.0  # fixed scene width, Patch Pass 3
	var h := 720.0  # fixed scene height, Patch Pass 3
	# banks
	c.draw_rect(Rect2(0, 0, w, RIVER_TOP), Color(0.16, 0.42, 0.24))
	c.draw_rect(Rect2(0, RIVER_BOT, w, h - RIVER_BOT), Color(0.13, 0.38, 0.21))
	c.draw_rect(Rect2(0, RIVER_TOP - 14, w, 14), Color(0.45, 0.36, 0.24))
	c.draw_rect(Rect2(0, RIVER_BOT, w, 14), Color(0.45, 0.36, 0.24))
	for i in 9:
		var tx := 90.0 + float(i) * 140.0
		c.draw_circle(Vector2(tx, 62.0 + float(i % 3) * 22.0), 34.0, Color(0.10, 0.34, 0.18))
		c.draw_circle(Vector2(tx + 26.0, 48.0 + float(i % 2) * 18.0), 24.0, Color(0.16, 0.46, 0.24))
		c.draw_circle(Vector2(tx + 60.0, RIVER_BOT + 52.0), 26.0, Color(0.11, 0.36, 0.19))
	# river lanes
	var lane_cols := [Color(0.10, 0.47, 0.62), Color(0.07, 0.55, 0.72),
		Color(0.06, 0.62, 0.80), Color(0.10, 0.47, 0.62)]
	for i in 4:
		c.draw_rect(Rect2(0, LANE_EDGES[i], w, LANE_EDGES[i + 1] - LANE_EDGES[i]), lane_cols[i])
	# foam streaks racing downstream, speed tells the lane
	for i in 64:
		var fy := RIVER_TOP + 16.0 + fmod(float(i) * 83.7, RIVER_BOT - RIVER_TOP - 32.0)
		var sp := _lane_speed(fy)
		var fx := fmod(float(i) * 197.3 + time_alive * sp, w + 90.0) - 45.0
		var len := 16.0 + sp * 0.16
		c.draw_line(Vector2(fx, fy), Vector2(fx + len, fy),
			Color(1, 1, 1, 0.16 + sp / 900.0), 4.0, true)
	# lane labels with backing pills at the right edge
	for i in 4:
		var ly: float = (float(LANE_EDGES[i]) + float(LANE_EDGES[i + 1])) / 2.0
		rrect(c, Rect2(w - 148, ly - 19, 132, 38), 18, Color(0, 0, 0, 0.52))
		dtext(c, LANE_NAMES[i] + " »", Vector2(w - 82, ly), 24,
			accent() if i == 2 else Color(1, 1, 1, 0.95))
	# eddies + fish shadows
	for r in rocks:
		var e: Vector2 = r["eddy"]
		var seed := float(r["seed"])
		c.draw_circle(e, 92.0, Color(0.55, 0.92, 0.95, 0.13))
		for k in 3:
			var rad := 30.0 + float(k) * 26.0
			var a0 := time_alive * (0.9 - float(k) * 0.22) + seed + float(k) * 2.1
			c.draw_arc(e, rad, a0, a0 + 3.6, 28, Color(1, 1, 1, 0.4 - float(k) * 0.09), 4.0, true)
		if bool(r["has_fish"]):
			var tier := int(r["tier"])
			var fsize: float = [26.0, 36.0, 48.0][tier]
			var fp := e + Vector2(sin(time_alive * 0.8 + seed) * 22.0,
				cos(time_alive * 0.63 + seed) * 14.0)
			var alert := float(r["alert"])
			_fish_shape(c, fp, fsize, Color(0.05, 0.22, 0.30, 0.55 + alert * 0.3),
				-1.0, time_alive * 6.0 + seed)
			if alert > 0.55:
				dtext(c, "!", fp + Vector2(0, -fsize - 16.0), 40, accent())
	# rocks with white water collars
	for r in rocks:
		var p: Vector2 = r["p"]
		var rad := float(r["r"])
		var seed := float(r["seed"])
		for k in 3:
			var a0 := time_alive * 1.6 + seed + float(k) * 2.2
			c.draw_arc(p, rad + 9.0 + float(k) * 7.0, a0, a0 + 2.4, 20,
				Color(1, 1, 1, 0.5 - float(k) * 0.13), 5.0, true)
		var pts := PackedVector2Array()
		for i in 9:
			var a := float(i) / 9.0 * TAU
			var rr := rad * (0.82 + 0.24 * absf(sin(seed + float(i) * 2.7)))
			pts.append(p + Vector2(cos(a), sin(a) * 0.8) * rr)
		c.draw_polygon(pts, PackedColorArray([Color(0.42, 0.46, 0.52)]))
		c.draw_circle(p + Vector2(-rad * 0.3, -rad * 0.34), rad * 0.34, Color(0.58, 0.62, 0.68))
		c.draw_circle(p + Vector2(rad * 0.34, rad * 0.2), rad * 0.22, Color(0.34, 0.38, 0.44))
	# aim marker + dotted drift preview
	if phase == PH_AIM:
		var pulse := 1.0 + sin(time_alive * 5.0) * 0.12
		c.draw_arc(aim_target, 30.0 * pulse, 0, TAU, 36, accent(), 5.0, true)
		c.draw_circle(aim_target, 6.0, accent())
		var pp := aim_target
		for i in 26:
			var sp := _lane_speed(pp.y) * _eddy_factor(pp)
			pp.x += sp * 0.16
			if pp.x > w - 20.0:
				break
			if i % 2 == 0:
				c.draw_circle(pp, 5.0, Color(1, 1, 1, 0.55))
		rrect(c, Rect2(aim_target.x - 104, aim_target.y - 86, 208, 40), 18, Color(0, 0, 0, 0.45))
		dtext(c, "CAST HERE", aim_target + Vector2(0, -66), 26, Color.WHITE)
	# line + lure
	var tip := _rod_tip()
	if phase == PH_FLY or phase == PH_DRIFT or phase == PH_HOOKED or phase == PH_SNAG:
		var sag := 26.0 if phase != PH_HOOKED else 4.0
		var mid := (tip + lure_pos) / 2.0 + Vector2(0, sag)
		var line_col := Color(1, 1, 1, 0.75)
		if phase == PH_HOOKED and tension > 0.7:
			line_col = Color(1, 0.4, 0.35, 0.95)
		c.draw_line(tip, mid, line_col, 2.5, true)
		c.draw_line(mid, lure_pos, line_col, 2.5, true)
		c.draw_arc(lure_pos, 17.0 + sin(time_alive * 6.0) * 3.0, 0, TAU, 24,
			Color(1, 1, 1, 0.5), 3.0, true)
		c.draw_circle(lure_pos, 11.0, Color(0.95, 0.30, 0.28))
		c.draw_circle(lure_pos + Vector2(0, -5), 7.0, Color.WHITE)
		c.draw_circle(lure_pos + Vector2(0, -13), 4.0, accent())
		if phase == PH_HOOKED:
			_fish_shape(c, lure_pos + Vector2(16, 10), [30.0, 42.0, 56.0][fish_tier],
				Color(0.85, 0.45, 0.30) if fish_tier == 2 else Color(0.45, 0.70, 0.78),
				-1.0, time_alive * 14.0)
		if phase == PH_SNAG:
			dtext(c, "TAP! TAP! TAP!", lure_pos + Vector2(0, -52), 34, Color(1, 0.5, 0.42))
	# angler on the left bank
	var base := Vector2(104, 430)
	c.draw_circle(base + Vector2(0, 66), 58.0, Color(0.20, 0.48, 0.27))
	rrect(c, Rect2(base.x - 26, base.y - 6, 52, 86), 20, Color(0.85, 0.45, 0.18))
	c.draw_circle(base + Vector2(0, -34), 27.0, Color(0.96, 0.78, 0.60))
	c.draw_arc(base + Vector2(0, -40), 30.0, PI, TAU, 20, Color(0.16, 0.40, 0.55), 13.0, true)
	c.draw_line(base + Vector2(14, 22), tip, Color(0.35, 0.24, 0.14), 7.0, true)
	c.draw_circle(base + Vector2(30, 30), 11.0, Color(0.96, 0.78, 0.60))
	# quota + casts pills under the HUD
	rrect(c, Rect2(24, 96, 330, 48), 22, Color(0, 0, 0, 0.42))
	for i in quota:
		var fp := Vector2(62.0 + float(i) * 44.0, 120.0)
		_fish_shape(c, fp, 17.0,
			accent() if i < caught else Color(1, 1, 1, 0.35), 1.0, time_alive * 4.0)
	dtext(c, "%.1f kg" % total_kg, Vector2(292, 120), 25, Color.WHITE)
	rrect(c, Rect2(374, 96, 250, 48), 22, Color(0, 0, 0, 0.42))
	dtext(c, "Casts", Vector2(428, 120), 26, Color.WHITE)
	for i in mini(casts_left, 9):
		var lp := Vector2(492.0 + float(i) * 15.0, 120.0)
		c.draw_circle(lp, 6.0, Color(0.95, 0.30, 0.28))
		c.draw_circle(lp + Vector2(0, -3), 3.5, Color.WHITE)
	# tension bar while hooked / snagged
	if phase == PH_HOOKED or phase == PH_SNAG:
		var bw := 460.0
		var bx := w / 2.0 - bw / 2.0
		rrect(c, Rect2(bx - 14, h - 66, bw + 28, 52), 24, Color(0, 0, 0, 0.5))
		rrect(c, Rect2(bx, h - 52, bw, 24), 12, Color(1, 1, 1, 0.22))
		var frac := tension if phase == PH_HOOKED else 1.0 - snag_t / 4.0
		var tcol := Color(0.35, 0.9, 0.45)
		if frac > 0.72:
			tcol = Color(0.95, 0.35, 0.3)
		elif frac > 0.5:
			tcol = accent()
		rrect(c, Rect2(bx, h - 52, bw * clampf(frac, 0.0, 1.0), 24), 12, tcol)
		rrect(c, Rect2(w / 2.0 - 107, h - 55, 214, 30), 15,
			Color(0, 0, 0, 0.68))
		dtext(c, "LINE TENSION" if phase == PH_HOOKED else "SHAKE FREE!",
			Vector2(w / 2.0, h - 40), 24, Color.WHITE)
	# message pill
	if msg_t > 0.0 and msg != "":
		var mw := minf(640.0, 60.0 + float(msg.length()) * 15.0)
		rrect(c, Rect2(w / 2.0 - mw / 2.0, 158, mw, 48), 22, Color(0, 0, 0, 0.5))
		dtext(c, msg, Vector2(w / 2.0, 182), 26, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	match phase:
		PH_AIM:
			# cast upstream of the nearest eddy that holds a fish
			var best: Dictionary = {}
			var best_score := -1e9
			for r in rocks:
				if bool(r["has_fish"]):
					var e: Vector2 = r["eddy"]
					# prefer a fast lane (quick drift) and a modest fish
					var sc := _lane_speed(e.y) - float(r["tier"]) * 34.0 - maxf(0.0, e.x - 900.0) * 0.06
					if e.x > 480.0 and sc > best_score:
						best_score = sc
						best = r
			if not best.is_empty():
				var e: Vector2 = best["eddy"]
				var target := Vector2(e.x - 210.0, e.y)
				press(_scene_off() + (target))
				release(_scene_off() + (target))
		PH_DRIFT:
			# mend the line toward the nearest fish eddy ahead
			var target_y := lure_pos.y
			var best_dx := 1e9
			for r in rocks:
				if bool(r["has_fish"]):
					var e: Vector2 = r["eddy"]
					var dx := e.x - lure_pos.x
					if dx > -60.0 and dx < best_dx:
						best_dx = dx
						target_y = e.y
			press(_scene_off() + (Vector2(lure_pos.x, target_y)))
		PH_HOOKED:
			if surge_t > 0.0 and holding:
				release(_scene_off() + (lure_pos))
			elif surge_t <= 0.0 and not holding:
				press(_scene_off() + (lure_pos))
		PH_SNAG:
			press(_scene_off() + (lure_pos))

# Menu motif (extracted verbatim from core draw_menu_art, "rapidsfish" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# rapids: wavy current bands, rock with eddy swirl, leaping
	# fish, red lure on a line from the top corner
	for rrf_i in 3:
		var rrf_pts := PackedVector2Array()
		for rrf_k in 25:
			var rrf_t := float(rrf_k) / 24.0
			rrf_pts.append(center + Vector2(-190.0 + rrf_t * 380.0,
				52.0 - float(rrf_i) * 44.0 + sin(rrf_t * PI * 3.0 + time_alive * 2.4 + float(rrf_i)) * 12.0))
		rrf_pts.append(center + Vector2(190, 118))
		rrf_pts.append(center + Vector2(-190, 118))
		c.draw_polygon(rrf_pts, PackedColorArray([
			Color(0.06, 0.42, 0.60).lerp(Color(0.25, 0.72, 0.86), float(rrf_i) / 2.0)]))
	for rrf_i in 7:
		var rrf_fx := -170.0 + fmod(float(rrf_i) * 61.0 + time_alive * 90.0, 340.0)
		var rrf_fy := 86.0 - float(rrf_i % 3) * 42.0
		c.draw_line(center + Vector2(rrf_fx, rrf_fy),
			center + Vector2(rrf_fx + 34.0, rrf_fy), Color(1, 1, 1, 0.55), 5.0, true)
	# rock + eddy swirl
	var rrf_rock := center + Vector2(-96, 34)
	for rrf_k in 3:
		var rrf_a0 := time_alive * 1.4 + float(rrf_k) * 2.2
		c.draw_arc(rrf_rock + Vector2(96, 18), 30.0 + float(rrf_k) * 22.0,
			rrf_a0, rrf_a0 + 3.8, 26, Color(1, 1, 1, 0.5 - float(rrf_k) * 0.12), 5.0, true)
	var rrf_rpts := PackedVector2Array()
	for rrf_i in 9:
		var rrf_a := float(rrf_i) / 9.0 * TAU
		var rrf_rr := 52.0 * (0.82 + 0.24 * absf(sin(1.3 + float(rrf_i) * 2.7)))
		rrf_rpts.append(rrf_rock + Vector2(cos(rrf_a), sin(rrf_a) * 0.8) * rrf_rr)
	c.draw_polygon(rrf_rpts, PackedColorArray([Color(0.42, 0.46, 0.52)]))
	c.draw_circle(rrf_rock + Vector2(-16, -18), 18.0, Color(0.58, 0.62, 0.68))
	# leaping fish over the eddy
	var rrf_leap := sin(time_alive * 2.2) * 10.0
	var rrf_fish := center + Vector2(28, -58 + rrf_leap)
	var rrf_fpts := PackedVector2Array()
	for rrf_i in 17:
		var rrf_a := float(rrf_i) / 16.0 * TAU
		rrf_fpts.append(rrf_fish + Vector2(cos(rrf_a) * 72.0, sin(rrf_a) * 30.0))
	c.draw_polygon(rrf_fpts, PackedColorArray([accent2()]))
	c.draw_polygon(PackedVector2Array([rrf_fish + Vector2(-68, 0),
		rrf_fish + Vector2(-112, -34), rrf_fish + Vector2(-112, 34)]),
		PackedColorArray([accent2().darkened(0.18)]))
	c.draw_polygon(PackedVector2Array([rrf_fish + Vector2(-6, -26),
		rrf_fish + Vector2(26, -26), rrf_fish + Vector2(8, -52)]),
		PackedColorArray([accent()]))
	c.draw_circle(rrf_fish + Vector2(42, -8), 7.0, Color(0.05, 0.1, 0.14))
	c.draw_arc(rrf_fish + Vector2(18, 0), 34.0, -1.1, 1.1, 18,
		accent2().darkened(0.3), 5.0, true)
	for rrf_i in 5:
		c.draw_circle(rrf_fish + Vector2(-70.0 + float(rrf_i) * 30.0,
			44.0 + sin(time_alive * 5.0 + float(rrf_i)) * 5.0),
			5.0, Color(1, 1, 1, 0.8))
	# line + lure swinging into the eddy
	var rrf_lure := center + Vector2(96, 52 + sin(time_alive * 3.0) * 6.0)
	c.draw_line(center + Vector2(178, -128), rrf_lure, Color(1, 1, 1, 0.8), 3.0, true)
	c.draw_circle(rrf_lure, 13.0, Color(0.95, 0.30, 0.28))
	c.draw_circle(rrf_lure + Vector2(0, -6), 8.0, Color.WHITE)
	c.draw_circle(rrf_lure + Vector2(0, -16), 5.0, accent())
	c.draw_polygon(star_points(center + Vector2(-158, -96), 20, 10),
		PackedColorArray([accent()]))
