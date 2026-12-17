# Mangrove Fishing Trip — cast between the prop roots. The gaps between
# mangrove stands narrow with depth: a shallow, wide cast is safe and
# catches mullet, but threading the lure deep into a tight root gap finds
# snapper, barramundi and the golden jack. Land on the roots and you snag.
# The tide pushes every cast sideways, so aim off to compensate.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_FLY := 1
const PH_WAIT := 2
const PH_BITE := 3
const PH_REEL := 4
const PH_SNAG := 5
const PH_RESOLVE := 6

const TRUNKS := [400.0, 620.0, 840.0, 1060.0]
const GAP_CENTERS := [290.0, 510.0, 730.0, 950.0, 1170.0]
const SPECIES := ["Mullet", "Mangrove Snapper", "Barramundi", "Golden Jack"]
const SPECIES_PTS := [60, 110, 190, 320]
const WATER_Y := 360.0

var phase: int = PH_AIM
var phase_t: float = 0.0
var quota: int = 5
var caught: int = 0
var casts_left: int = 11
var lures: int = 3
var tide_time: float = 100.0
var drift: float = 40.0
var aim_pos := Vector2(730, 520)
var aiming: bool = false
var lure_pos := Vector2(-100, -100)
var lure_from := Vector2.ZERO
var land_pos := Vector2.ZERO
var tier: int = 0
var bite_in: float = -1.0
var holding: bool = false
var reel_prog: float = 0.0
var tension: float = 0.0
var running: bool = false
var run_t: float = 0.0
var run_next: float = 1.2
var snag_taps: int = 0
var snag_cool: float = 0.0
var shadows: Array = []
var msg: String = ""
var msg_t: float = 0.0
var pending_end: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Mangrove Fishing Trip",
		"subtitle": "Thread the roots. Find the rare ones.",
		"howto": "Mangrove roots crowd the water, leaving narrow gaps between the trees. The deeper you cast into a gap, the tighter it gets — and the rarer the fish hiding there.\n\nDRAG to aim, RELEASE to cast. The tide pushes your lure sideways as it flies (watch the TIDE arrows) and casts scatter a little, so aim off to compensate. Land on the root shadows and you SNAG: tap fast to shake free or lose the lure.\n\nWhen a fish bites, TAP to hook it. Then HOLD to reel — but when it runs for the roots, LET GO or the line wraps and snaps.\n\nFill the quota before your casts, lures or the tide run out.",
		"hint": "Drag to aim, release to cast",
		"motif": "mangrovefish",
		"has_levels": true,
		"bg_top": Color(0.04, 0.18, 0.16), "bg_bot": Color(0.05, 0.35, 0.33),
		"accent": Color(1.0, 0.72, 0.25), "accent2": Color(0.45, 0.90, 0.55),
		"panel": Color(0.03, 0.16, 0.14, 0.94),
	}

func hud_text() -> String:
	return "Fish %d/%d  %ds" % [caught, quota, maxi(0, int(ceil(tide_time)))]

func _root_r(y: float) -> float:
	return 52.0 + clampf(y - 380.0, 0.0, 260.0) * 0.17 \
		+ minf(float(level - 1) * 2.0, 10.0)

func _new_drift() -> void:
	var mags := [20.0, 40.0, 60.0]
	var m: float = mags[rng.randi_range(0, 2)]
	if level >= 3 and rng.randf() < 0.4:
		m = 80.0
	drift = m if rng.randf() < 0.5 else -m

func reset_game() -> void:
	phase = PH_AIM
	phase_t = 0.0
	quota = 4 + mini(level, 3)
	caught = 0
	casts_left = quota + 6
	lures = 3
	tide_time = 100.0
	aim_pos = Vector2(730, 520)
	aiming = false
	lure_pos = Vector2(-100, -100)
	bite_in = -1.0
	holding = false
	tension = 0.0
	running = false
	msg = ""
	msg_t = 0.0
	pending_end = 0
	_new_drift()
	shadows.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 12900 + level * 97
	for i in GAP_CENTERS.size():
		var gx: float = GAP_CENTERS[i]
		shadows.append({"x": gx, "y": r.randf_range(480.0, 600.0),
			"seed": r.randf() * TAU, "gap": gx})

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.4

func _clamp_aim(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 240.0, 1230.0), clampf(pos.y, 400.0, 625.0))

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	match phase:
		PH_AIM:
			aiming = true
			aim_pos = _clamp_aim(pos)
		PH_BITE:
			_hook()
		PH_REEL:
			holding = true
		PH_SNAG:
			if snag_cool <= 0.0:
				snag_cool = 0.13
				snag_taps += 1
				sfx("tap", 0.9 + float(snag_taps) * 0.08)
				burst(land_pos, Color(0.85, 0.97, 1.0), 6, 150.0)
				if snag_taps >= 6:
					_resolve("Shaken free of the roots!")

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase == PH_AIM and aiming:
		aim_pos = _clamp_aim(pos)

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase == PH_AIM and aiming:
		aiming = false
		aim_pos = _clamp_aim(pos)
		_cast()
	elif phase == PH_REEL:
		holding = false

func _cast() -> void:
	if casts_left <= 0:
		return
	casts_left -= 1
	phase = PH_FLY
	phase_t = 0.0
	lure_from = _rod_tip()
	var scatter := Vector2(rng.randf_range(-13.0, 13.0),
		rng.randf_range(-9.0, 9.0))
	land_pos = Vector2(clampf(aim_pos.x + drift + scatter.x, 235.0, 1245.0),
		clampf(aim_pos.y + scatter.y, 395.0, 632.0))
	lure_pos = lure_from
	sfx("shoot", 1.15)

func _classify(pos: Vector2) -> int:
	var d := 9999.0
	for i in TRUNKS.size():
		var tx: float = TRUNKS[i]
		d = minf(d, absf(pos.x - tx))
	var margin := d - _root_r(pos.y)
	if margin < 0.0:
		return -1
	if margin <= 20.0 and pos.y >= 565.0:
		return 3
	if margin <= 34.0 and pos.y >= 505.0:
		return 2
	if margin <= 55.0 or pos.y >= 470.0:
		return 1
	return 0

func _land() -> void:
	lure_pos = land_pos
	burst(land_pos, Color(0.85, 0.97, 1.0), 16, 190.0)
	tier = _classify(land_pos)
	if tier < 0:
		phase = PH_SNAG
		phase_t = 0.0
		snag_taps = 0
		snag_cool = 0.0
		sfx("hit", 0.8)
		buzz(70)
		do_shake(7.0)
		_set_msg("Snagged on the roots! Tap fast!")
	else:
		phase = PH_WAIT
		phase_t = 0.0
		bite_in = 1.55 - float(tier) * 0.22
		sfx("bounce", 0.65)

func _hook() -> void:
	phase = PH_REEL
	phase_t = 0.0
	reel_prog = 0.06
	tension = 0.15
	running = false
	run_next = rng.randf_range(0.9, 1.4)
	holding = false
	sfx("pop", 1.1)
	buzz(45)
	burst(land_pos, Color(1, 1, 1), 20, 260.0)
	_set_msg("Hooked! Hold to reel — let go on runs")

func _resolve(text: String) -> void:
	_set_msg(text)
	phase = PH_RESOLVE
	phase_t = 0.0
	holding = false
	running = false
	if caught >= quota:
		pending_end = 1
	elif lures <= 0 or casts_left <= 0:
		pending_end = -1

func _catch() -> void:
	caught += 1
	var pts: int = SPECIES_PTS[tier]
	var pop := Vector2(clampf(land_pos.x, 200.0, 1080.0),
		clampf(land_pos.y - 130.0, 252.0, 500.0))
	add_score(pts, pop, accent())
	popup(pop + Vector2(0, 68), SPECIES[tier] + "!", Color.WHITE)
	sfx("collect", 0.9 + float(tier) * 0.14)
	buzz(50)
	burst(Vector2(235, 480), accent2(), 26, 300.0)
	_resolve("Landed! %d of %d" % [caught, quota])

func tick_game(delta: float) -> void:
	phase_t += delta
	if msg_t > 0.0:
		msg_t -= delta
	if snag_cool > 0.0:
		snag_cool -= delta
	if phase != PH_RESOLVE:
		tide_time -= delta
	for s in shadows:
		var seed := float(s["seed"])
		s["x"] = float(s["gap"]) + sin(time_alive * 0.55 + seed) * 26.0
	match phase:
		PH_FLY:
			var t := clampf(phase_t / 0.55, 0.0, 1.0)
			lure_pos = lure_from.lerp(land_pos, t)
			lure_pos.y -= sin(t * PI) * 130.0
			if t >= 1.0:
				_land()
		PH_WAIT:
			bite_in -= delta
			if bite_in <= 0.0:
				phase = PH_BITE
				phase_t = 0.0
				sfx("pop", 1.3)
				buzz(50)
				burst(land_pos, Color(1, 1, 1), 18, 240.0)
				popup(Vector2(clampf(land_pos.x - 150.0, 180.0, 1060.0),
					clampf(land_pos.y - 150.0, 250.0, 480.0)),
					"BITE! TAP!", accent())
		PH_BITE:
			if phase_t > 0.95:
				sfx("fail", 1.05)
				_resolve("It stole the bait!")
		PH_REEL:
			if running:
				run_t -= delta
				if run_t <= 0.0:
					running = false
					run_next = rng.randf_range(0.85, 1.35) \
						- minf(float(level - 1) * 0.06, 0.25)
			else:
				run_next -= delta
				if run_next <= 0.0:
					running = true
					run_t = 0.55
					sfx("bounce", 1.3)
					burst(_fish_pos(), Color(0.85, 0.97, 1.0), 14, 220.0)
			if holding:
				reel_prog += delta * 0.46
				tension += delta * (0.52 if running else 0.17)
			else:
				reel_prog -= delta * 0.025
				tension -= delta * 0.48
			# Patch 12: a hooked fish eventually slips free — without
			# this, never holding stalls the phase (and the tide
			# game-over, which exempts PH_REEL) forever.
			if phase_t > 14.0:
				sfx("fail", 0.9)
				_resolve("It slipped the hook — reel sooner!")
				return
			reel_prog = clampf(reel_prog, 0.0, 1.0)
			tension = clampf(tension, 0.0, 1.05)
			if tension >= 1.0:
				sfx("fail", 0.8)
				do_shake(9.0)
				buzz(80)
				_resolve("Line wrapped a root — gone!")
			elif reel_prog >= 1.0:
				_catch()
		PH_SNAG:
			if phase_t > 3.2:
				lures -= 1
				sfx("fail", 0.75)
				buzz(80)
				_resolve("Lure lost in the roots!")
		PH_RESOLVE:
			if phase_t > 0.95:
				if pending_end == 1:
					add_score(maxi(0, int(tide_time)) + casts_left * 10)
					game_over(true, "Quota landed among the mangroves!")
				elif pending_end == -1:
					game_over(false, "Out of casts — %d of %d fish"
						% [caught, quota])
				else:
					phase = PH_AIM
					phase_t = 0.0
					lure_pos = Vector2(-100, -100)
					_new_drift()
	if tide_time <= 0.0 and phase != PH_RESOLVE and phase != PH_REEL \
			and phase != PH_BITE:
		game_over(false, "The tide turned — %d of %d fish" % [caught, quota])

func _fish_pos() -> Vector2:
	var p := land_pos.lerp(Vector2(245, 485), reel_prog)
	p.y += sin(time_alive * 9.0) * 7.0
	if running:
		p.x += 26.0
	return p

func _rod_tip() -> Vector2:
	var tip := Vector2(248, 318)
	if phase == PH_REEL:
		tip.y += 26.0 + tension * 30.0
	elif phase == PH_BITE or phase == PH_SNAG:
		tip.y += 18.0
	return tip

# ------------------------------------------------------------------ drawing
func _ellipse(c: Control, centre: Vector2, rx: float, ry: float,
		col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([col]))

func _fish_shape(c: Control, p: Vector2, size: float, col: Color,
		flip: float, wiggle: float) -> void:
	var pts := PackedVector2Array()
	for i in 17:
		var a := float(i) / 16.0 * TAU
		pts.append(p + Vector2(cos(a) * size * flip,
			sin(a) * size * 0.40))
	c.draw_polygon(pts, PackedColorArray([col]))
	var tail := p + Vector2(-size * flip, sin(wiggle) * size * 0.16)
	c.draw_polygon(PackedVector2Array([tail,
		tail + Vector2(-size * 0.55 * flip, -size * 0.44),
		tail + Vector2(-size * 0.55 * flip, size * 0.44)]),
		PackedColorArray([col]))
	c.draw_circle(p + Vector2(size * 0.55 * flip, -size * 0.10),
		size * 0.10, Color(0.03, 0.10, 0.09))

func _root_arch(c: Control, from_p: Vector2, ctrl: Vector2,
		to_p: Vector2, col: Color, width: float) -> void:
	var prev := from_p
	for i in range(1, 13):
		var t := float(i) / 12.0
		var p := from_p.lerp(ctrl, t).lerp(ctrl.lerp(to_p, t), t)
		c.draw_line(prev, p, col, width, true)
		prev = p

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
		# stretch water bands + mud strip to the screen edges
		c.draw_rect(Rect2(0, WATER_Y + oy(), W(), H() - WATER_Y - oy()),
			Color(0.06, 0.38, 0.36))
		c.draw_rect(Rect2(0, WATER_Y + 120 + oy(), W(),
			H() - WATER_Y - 120 - oy()), Color(0.05, 0.31, 0.32))
		c.draw_rect(Rect2(0, WATER_Y + 240 + oy(), W(),
			H() - WATER_Y - 240 - oy()), Color(0.04, 0.25, 0.28))
		c.draw_rect(Rect2(0, H() - 34, W(), 34), Color(0.24, 0.17, 0.11))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 1280.0  # fixed scene width, Patch Pass 3
	var h := 720.0  # fixed scene height, Patch Pass 3
	# dawn sky, sun, distant treeline
	c.draw_circle(Vector2(1170, 120), 46.0, Color(1.0, 0.82, 0.45, 0.35))
	c.draw_circle(Vector2(1170, 120), 32.0, Color(1.0, 0.86, 0.52))
	for i in 14:
		var bx := float(i) * 96.0 + 20.0
		var bh := 60.0 + fmod(float(i) * 53.0, 70.0)
		c.draw_circle(Vector2(bx, WATER_Y - bh * 0.45), bh * 0.62,
			Color(0.05, 0.24, 0.20, 0.75))
	for i in 5:
		var bp := Vector2(fmod(float(i) * 263.0 + time_alive * 22.0,
			w + 120.0) - 60.0, 96.0 + float(i % 3) * 34.0)
		var flap := sin(time_alive * 7.0 + float(i) * 1.9) * 7.0
		c.draw_line(bp + Vector2(-16, flap), bp, Color(0.05, 0.16, 0.14), 4.0, true)
		c.draw_line(bp, bp + Vector2(16, flap), Color(0.05, 0.16, 0.14), 4.0, true)
	# water
	c.draw_rect(Rect2(0, WATER_Y, w, h - WATER_Y), Color(0.06, 0.38, 0.36))
	c.draw_rect(Rect2(0, WATER_Y + 120, w, h - WATER_Y - 120),
		Color(0.05, 0.31, 0.32))
	c.draw_rect(Rect2(0, WATER_Y + 240, w, h - WATER_Y - 240),
		Color(0.04, 0.25, 0.28))
	for i in 42:
		var wy := WATER_Y + 16.0 + fmod(float(i) * 61.7, h - WATER_Y - 30.0)
		var wx := fmod(float(i) * 197.3 + time_alive * 16.0, w + 60.0) - 30.0
		c.draw_line(Vector2(wx, wy), Vector2(wx + 30.0, wy),
			Color(1, 1, 1, 0.13), 3.0, true)
	# snag shadows under each stand, then fish shadows in the gaps
	for i in TRUNKS.size():
		var tx: float = TRUNKS[i]
		_ellipse(c, Vector2(tx, 520), _root_r(520.0) + 12.0, 128.0,
			Color(0.02, 0.14, 0.13, 0.55))
	for s in shadows:
		var sp := Vector2(float(s["x"]), float(s["y"]))
		var flip := 1.0 if cos(time_alive * 0.55 + float(s["seed"])) >= 0.0 \
			else -1.0
		_fish_shape(c, sp, 30.0, Color(0.03, 0.20, 0.19, 0.62), flip,
			time_alive * 6.0 + float(s["seed"]))
	# mangrove stands: canopy, trunk, arched prop roots
	for i in TRUNKS.size():
		var tx: float = TRUNKS[i]
		var sway := sin(time_alive * 0.8 + float(i) * 1.7) * 4.0
		for k in 7:
			var off := Vector2((float(k) - 3.0) * 34.0 + sway,
				-absf(float(k) - 3.0) * -14.0 - 8.0)
			c.draw_circle(Vector2(tx, 205) + off, 58.0 - absf(float(k) - 3.0) * 7.0,
				Color(0.10, 0.42, 0.24) if k % 2 == 0
				else Color(0.14, 0.52, 0.28))
		c.draw_line(Vector2(tx + sway * 0.4, 215), Vector2(tx, 345),
			Color(0.32, 0.22, 0.14), 26.0, true)
		for k in range(-3, 4):
			var fk := float(k)
			_root_arch(c, Vector2(tx + fk * 7.0, 330),
				Vector2(tx + fk * 40.0, 470),
				Vector2(tx + fk * 44.0, 655),
				Color(0.36, 0.25, 0.16) if k % 2 == 0
				else Color(0.28, 0.19, 0.12), 11.0)
		# pneumatophore spikes poking from the mud
		for k in 5:
			var px := tx - 96.0 + float(k) * 48.0
			c.draw_line(Vector2(px, 668), Vector2(px + 3.0, 622),
				Color(0.30, 0.21, 0.13), 6.0, true)
	# muddy foreground strip
	c.draw_rect(Rect2(0, h - 34, w, 34), Color(0.24, 0.17, 0.11))
	# boat + angler on the left
	c.draw_polygon(PackedVector2Array([Vector2(8, 548), Vector2(238, 548),
		Vector2(202, 612), Vector2(42, 612)]),
		PackedColorArray([Color(0.55, 0.32, 0.16)]))
	c.draw_rect(Rect2(8, 536, 230, 16), Color(0.68, 0.42, 0.22))
	var base := Vector2(112, 448)
	rrect(c, Rect2(base.x - 26, base.y - 2, 52, 92), 20,
		Color(0.16, 0.55, 0.48))
	c.draw_circle(base + Vector2(0, -34), 27.0, Color(0.96, 0.78, 0.60))
	c.draw_arc(base + Vector2(0, -40), 30.0, PI, TAU, 20, accent(), 14.0, true)
	c.draw_rect(Rect2(base.x + 4, base.y - 52, 44, 10), accent())
	var tip := _rod_tip()
	c.draw_line(base + Vector2(18, 26), tip, Color(0.30, 0.20, 0.12), 7.0, true)
	c.draw_circle(base + Vector2(34, 34), 11.0, Color(0.96, 0.78, 0.60))
	c.draw_circle(base + Vector2(30, 52), 13.0, Color(0.20, 0.20, 0.24))
	c.draw_arc(base + Vector2(30, 52), 9.0, 0, TAU, 18, accent2(), 4.0, true)
	# catch bucket
	c.draw_polygon(PackedVector2Array([Vector2(178, 492), Vector2(232, 492),
		Vector2(224, 536), Vector2(186, 536)]),
		PackedColorArray([Color(0.42, 0.48, 0.55)]))
	for i in mini(caught, 5):
		_fish_shape(c, Vector2(190.0 + float(i) * 8.0, 488.0), 13.0,
			accent2(), 1.0, time_alive * 5.0 + float(i))
	# aim reticle, scatter ring, dotted arc, tide arrows
	if phase == PH_AIM:
		for i in 14:
			var t := float(i) / 13.0
			var p := tip.lerp(aim_pos, t)
			p.y -= sin(t * PI) * 130.0
			c.draw_circle(p, 4.5, Color(1, 1, 1, 0.65))
		c.draw_arc(aim_pos, 34.0, 0, TAU, 32, accent(), 5.0, true)
		c.draw_arc(aim_pos, 15.0, 0, TAU, 24, Color(1, 1, 1, 0.8), 3.0, true)
		c.draw_circle(aim_pos, 5.0, accent())
		var chev := int(absf(drift) / 20.0)
		var dir := 1.0 if drift > 0.0 else -1.0
		for i in chev:
			var ax := aim_pos.x + dir * (52.0 + float(i) * 26.0)
			c.draw_line(Vector2(ax, aim_pos.y - 52.0),
				Vector2(ax + dir * 16.0, aim_pos.y - 38.0), accent2(), 7.0, true)
			c.draw_line(Vector2(ax + dir * 16.0, aim_pos.y - 38.0),
				Vector2(ax, aim_pos.y - 24.0), accent2(), 7.0, true)
	# line + lure / hooked fish
	if phase == PH_FLY or phase == PH_WAIT or phase == PH_BITE \
			or phase == PH_SNAG:
		var mid := (tip + lure_pos) / 2.0 + Vector2(0, 26)
		c.draw_line(tip, mid, Color(1, 1, 1, 0.7), 2.5, true)
		c.draw_line(mid, lure_pos, Color(1, 1, 1, 0.7), 2.5, true)
		if phase != PH_FLY:
			var rr := 16.0 + sin(time_alive * 6.0) * 3.0
			if phase == PH_BITE:
				rr = 27.0 + sin(time_alive * 16.0) * 6.0
			c.draw_arc(lure_pos, rr, 0, TAU, 28,
				accent() if phase == PH_BITE else Color(1, 1, 1, 0.55), 4.0, true)
		c.draw_circle(lure_pos, 9.0, Color(0.95, 0.30, 0.28))
		c.draw_circle(lure_pos + Vector2(0, -5), 5.5, Color.WHITE)
		if phase == PH_SNAG:
			rrect(c, Rect2(land_pos.x - 110, land_pos.y - 118, 220, 46),
				22, Color(0, 0, 0, 0.55))
			dtext(c, "TAP! %d/6" % snag_taps,
				Vector2(land_pos.x, land_pos.y - 95), 28, accent())
	if phase == PH_REEL:
		var fp := _fish_pos()
		var fcol: Color = [Color(0.62, 0.78, 0.80), Color(0.95, 0.55, 0.40),
			Color(0.55, 0.72, 0.92), Color(1.0, 0.80, 0.25)][tier]
		c.draw_line(tip, fp, Color(1, 1, 1, 0.8), 2.5, true)
		_fish_shape(c, fp, 30.0 + float(tier) * 6.0, fcol, -1.0,
			time_alive * 11.0)
		if running:
			var run_x: float = clampf(fp.x, 175.0, 1105.0)
			rrect(c, Rect2(run_x - 165, fp.y - 112, 330, 46), 22,
				Color(0, 0, 0, 0.55))
			dtext(c, "RUNNING — LET GO!", Vector2(run_x, fp.y - 89), 26,
				Color(1.0, 0.55, 0.45))
		# tension meter
		rrect(c, Rect2(w / 2.0 - 190, 596, 380, 44), 22,
			Color(0, 0, 0, 0.5))
		dtext(c, "LINE", Vector2(w / 2.0 - 138, 618), 26, Color.WHITE)
		rrect(c, Rect2(w / 2.0 - 92, 608, 256, 20), 10,
			Color(1, 1, 1, 0.22))
		var tcol := accent2()
		if tension > 0.62:
			tcol = Color(0.95, 0.38, 0.32)
		elif tension > 0.38:
			tcol = accent()
		rrect(c, Rect2(w / 2.0 - 92, 608, 256.0 * clampf(tension, 0.0, 1.0),
			20), 10, tcol)
	# status pills under the HUD
	rrect(c, Rect2(24, 92, 316, 48), 22, Color(0, 0, 0, 0.45))
	for i in quota:
		_fish_shape(c, Vector2(58.0 + float(i) * 44.0, 116.0), 16.0,
			accent() if i < caught else Color(1, 1, 1, 0.35), 1.0,
			time_alive * 4.0)
	rrect(c, Rect2(356, 92, 330, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "Casts %d   Lures %d" % [casts_left, lures],
		Vector2(521, 116), 26, Color.WHITE)
	rrect(c, Rect2(702, 92, 300, 48), 22, Color(0, 0, 0, 0.45))
	var tide_txt := "TIDE "
	var chev2 := int(absf(drift) / 20.0)
	for i in chev2:
		tide_txt += ">" if drift > 0.0 else "<"
	dtext(c, tide_txt, Vector2(852, 116), 26, accent2())
	if msg_t > 0.0 and msg != "":
		var mw := minf(680.0, 70.0 + float(msg.length()) * 14.5)
		rrect(c, Rect2(w / 2.0 - mw / 2.0, 150, mw, 48), 22,
			Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(w / 2.0, 174), 26, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	match phase:
		PH_AIM:
			# deep into the middle gap, compensating for the tide push
			var target := Vector2(730.0 - drift, 575.0)
			press(_scene_off() + (target))
			release(_scene_off() + (target))
		PH_BITE:
			press(_scene_off() + (land_pos))
		PH_REEL:
			if running or tension > 0.60:
				release(_scene_off() + (_fish_pos()))
			else:
				press(_scene_off() + (_fish_pos()))
		PH_SNAG:
			press(_scene_off() + (land_pos))

# Menu motif (extracted verbatim from core draw_menu_art, "mangrovefish" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# two mangrove stands, arched roots, a lure dropping
	# into the gap and a fish rising to meet it
	var mgf_sky := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, mgf_sky, 30, Color(0.62, 0.85, 0.78))
	c.draw_circle(center + Vector2(128, -104), 34.0,
		Color(1.0, 0.86, 0.52))
	c.draw_rect(Rect2(center + Vector2(-196, 6),
		Vector2(392, 146)), Color(0.06, 0.42, 0.40))
	c.draw_rect(Rect2(center + Vector2(-196, 84),
		Vector2(392, 68)), Color(0.04, 0.30, 0.32))
	for mgf_k in 9:
		var mgf_wx: float = -168.0 + float(mgf_k) * 42.0 \
			+ sin(time_alive * 2.0 + float(mgf_k)) * 6.0
		var mgf_wy: float = 34.0 + fmod(float(mgf_k) * 37.0, 96.0)
		c.draw_line(center + Vector2(mgf_wx, mgf_wy),
			center + Vector2(mgf_wx + 24, mgf_wy),
			Color(1, 1, 1, 0.35), 3.0, true)
	for mgf_side in 2:
		var mgf_tx: float = -108.0 if mgf_side == 0 else 108.0
		var mgf_sway: float = sin(time_alive * 0.9 \
			+ float(mgf_side) * 2.1) * 4.0
		for mgf_k in 5:
			var mgf_off := Vector2(
				(float(mgf_k) - 2.0) * 24.0 + mgf_sway,
				-absf(float(mgf_k) - 2.0) * -12.0 - 6.0)
			c.draw_circle(center + Vector2(mgf_tx, -96) + mgf_off,
				40.0 - absf(float(mgf_k) - 2.0) * 5.0,
				Color(0.10, 0.42, 0.24) if mgf_k % 2 == 0
				else Color(0.15, 0.54, 0.29))
		c.draw_line(center + Vector2(mgf_tx + mgf_sway * 0.4, -84),
			center + Vector2(mgf_tx, 6),
			Color(0.32, 0.22, 0.14), 22.0, true)
		for mgf_k in range(-3, 4):
			var mgf_fk := float(mgf_k)
			var mgf_prev := center + Vector2(
				mgf_tx + mgf_fk * 6.0, -4)
			for mgf_s in range(1, 11):
				var mgf_t := float(mgf_s) / 10.0
				var mgf_p0 := center + Vector2(
					mgf_tx + mgf_fk * 6.0, -4)
				var mgf_p1 := center + Vector2(
					mgf_tx + mgf_fk * 26.0, 74)
				var mgf_p2 := center + Vector2(
					mgf_tx + mgf_fk * 29.0, 140)
				var mgf_p: Vector2 = mgf_p0.lerp(mgf_p1, mgf_t) \
					.lerp(mgf_p1.lerp(mgf_p2, mgf_t), mgf_t)
				c.draw_line(mgf_prev, mgf_p,
					Color(0.36, 0.25, 0.16) if mgf_k % 2 == 0
					else Color(0.28, 0.19, 0.12), 10.0, true)
				mgf_prev = mgf_p
	# rod from the top corner, line down to the lure in the gap
	var mgf_bob: float = sin(time_alive * 2.4) * 6.0
	var mgf_lure: Vector2 = center + Vector2(6, 62 + mgf_bob)
	c.draw_line(center + Vector2(-188, -138),
		center + Vector2(-52, -96), Color(0.30, 0.20, 0.12), 8.0, true)
	c.draw_line(center + Vector2(-52, -96), mgf_lure,
		Color(1, 1, 1, 0.8), 2.5, true)
	c.draw_arc(mgf_lure, 24.0 + sin(time_alive * 5.0) * 4.0,
		0, TAU, 28, accent(), 4.0, true)
	c.draw_circle(mgf_lure, 10.0, Color(0.95, 0.30, 0.28))
	c.draw_circle(mgf_lure + Vector2(0, -6), 6.0, Color.WHITE)
	# golden fish rising in the gap
	var mgf_fish: Vector2 = center + Vector2(
		sin(time_alive * 1.1) * 22.0, 116.0 + mgf_bob * 0.6)
	var mgf_pts := PackedVector2Array()
	for mgf_s in 17:
		var mgf_a := float(mgf_s) / 16.0 * TAU
		mgf_pts.append(mgf_fish + Vector2(cos(mgf_a) * 42.0,
			sin(mgf_a) * 17.0))
	c.draw_polygon(mgf_pts, PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([
		mgf_fish + Vector2(-40, 0),
		mgf_fish + Vector2(-66, -18),
		mgf_fish + Vector2(-66, 18)]),
		PackedColorArray([accent().darkened(0.12)]))
	c.draw_circle(mgf_fish + Vector2(24, -5), 5.0,
		Color(0.05, 0.14, 0.12))
	rrect(c, mgf_sky, 30, Color(0, 0, 0, 0),
		Color(0.05, 0.24, 0.20), 8)
