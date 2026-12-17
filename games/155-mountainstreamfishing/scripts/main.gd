# Mountain Stream Fishing — trout hold in shadowed pools. Your lure
# casts a moving shadow as it flies: sweep that shadow across a pool and
# the trout scatter, hiding for several seconds. Arc casts so the shadow
# misses every pool, land in calm water, and tap on the real bite.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_FLY := 1
const PH_WAIT := 2
const PH_BITE := 3
const PH_RESOLVE := 6
const POOL_SLOTS := [Vector2(445, 305), Vector2(665, 485),
	Vector2(835, 295), Vector2(1015, 490), Vector2(1145, 300)]
const SPECIES := ["Brook Trout", "Rainbow Trout", "Brown Trout",
	"Golden Trout"]
const SPECIES_PTS := [70, 100, 140, 220]

var phase: int = PH_AIM
var phase_t: float = 0.0
var clock: float = 0.0
var quota: int = 5
var caught: int = 0
var casts_left: int = 11
var time_left: float = 115.0
var clean_streak: int = 0
var aim_pos := Vector2(760, 520)
var aiming: bool = false
var lure_pos := Vector2(-100, -100)
var lure_from := Vector2.ZERO
var land_pos := Vector2.ZERO
var land_pool: int = -1
var cast_spooked: bool = false
var nibble_t: float = 0.0
var bite_at: float = 2.0
var nibbles_done: int = 0
var pools: Array = []
var msg: String = ""
var msg_t: float = 0.0
var pending_end: int = 0
var ended: bool = false
var bot_next: float = 2.5

func game_config() -> Dictionary:
	return {
		"title": "Mountain Stream Fishing",
		"subtitle": "Mind your shadow, catch trout.",
		"howto": "Trout hold in the dark, shadowed pools. Your lure casts a moving shadow as it flies — sweep that shadow across a pool and the trout scatter and hide for several seconds.\n\nDRAG to aim, RELEASE to cast. The white dots are the lure's flight; the dark dots are its shadow on the water. A pool ringed in red will be spooked by that shadow, so aim for the near edge of a pool and keep the shadow off every pool. Spooked pools show a countdown until the trout return.\n\nLand in a calm pool and wait: two small nibbles, then the bobber plunges — TAP on that real bite. Tap early and you yank the lure away and scare the pool.\n\nFill the quota before your casts or the light run out. Clean casts with no spooked pool build a bonus streak.",
		"hint": "Drag aim, release: mind shadow",
		"motif": "mountainstream",
		"has_levels": true,
		"bg_top": Color(0.05, 0.21, 0.26), "bg_bot": Color(0.11, 0.42, 0.43),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.50, 0.88, 0.76),
		"panel": Color(0.04, 0.17, 0.20, 0.94),
	}

func hud_text() -> String:
	return "Trout %d/%d  %ds" % [caught, quota,
		maxi(0, int(ceil(time_left)))]

func _rod_tip() -> Vector2:
	var tip := Vector2(262, 300)
	if phase == PH_BITE:
		tip.y += 22.0
	return tip

func _spook_time() -> float:
	return 5.0 + minf(float(level - 1) * 0.7, 2.8)

func reset_game() -> void:
	phase = PH_AIM
	phase_t = 0.0
	clock = 0.0
	quota = 4 + mini(level, 3)
	caught = 0
	casts_left = quota + 6
	time_left = 115.0
	clean_streak = 0
	aiming = false
	lure_pos = Vector2(-100, -100)
	land_pool = -1
	cast_spooked = false
	msg = ""
	msg_t = 0.0
	pending_end = 0
	ended = false
	bot_next = 2.5
	pools.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 15500 + level * 131
	for i in POOL_SLOTS.size():
		var base: Vector2 = POOL_SLOTS[i]
		var centre := base + Vector2(r.randf_range(-26.0, 26.0),
			r.randf_range(-18.0, 18.0))
		pools.append({
			"centre": centre,
			"rx": r.randf_range(96.0, 122.0),
			"ry": r.randf_range(50.0, 62.0),
			"tier": mini(i, 2) if i < 4 else 3,
			"scared": 0.0,
			"seed": r.randf() * TAU,
			"fish": 2 + (i % 2),
		})
	aim_pos = _safe_edge(1)

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.6

# The near (south-west) edge of a pool: the lure's shadow falls further
# south-west of its flight, so landing here keeps the shadow off the pool.
func _safe_edge(i: int) -> Vector2:
	var p: Dictionary = pools[i]
	var centre: Vector2 = p["centre"]
	return centre + Vector2(-float(p["rx"]) * 0.70, float(p["ry"]) * 0.52)

func _in_pool(pos: Vector2, i: int, shrink: float) -> bool:
	var p: Dictionary = pools[i]
	var centre: Vector2 = p["centre"]
	var dx := (pos.x - centre.x) / (float(p["rx"]) * shrink)
	var dy := (pos.y - centre.y) / (float(p["ry"]) * shrink)
	return dx * dx + dy * dy <= 1.0

func _pool_at(pos: Vector2) -> int:
	for i in pools.size():
		if _in_pool(pos, i, 1.0):
			return i
	return -1

# Ground point under the lure plus the sun's shadow offset, which grows
# with the lure's height. Sun sits high to the north-east.
func _shadow_at(from_p: Vector2, to_p: Vector2, t: float) -> Vector2:
	var ground := from_p.lerp(to_p, t)
	var height := sin(t * PI) * 165.0
	return ground + Vector2(-height * 0.62, height * 0.36)

func _lure_at(from_p: Vector2, to_p: Vector2, t: float) -> Vector2:
	var p := from_p.lerp(to_p, t)
	p.y -= sin(t * PI) * 165.0
	return p

# Which pools would this cast's shadow sweep across?
func _shadow_hits(target: Vector2) -> Array:
	var hits: Array = []
	for step in range(2, 30):
		var t := float(step) / 30.0
		var sh := _shadow_at(_rod_tip(), target, t)
		for i in pools.size():
			if not hits.has(i) and _in_pool(sh, i, 0.86):
				hits.append(i)
	return hits

func _clamp_aim(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 320.0, 1240.0),
		clampf(pos.y, 215.0, 650.0))

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if ended:
		return
	match phase:
		PH_AIM:
			aiming = true
			aim_pos = _clamp_aim(pos)
			sfx("tap", 0.9)
		PH_WAIT:
			# Yanked too early: the pool scares and the cast is wasted.
			if land_pool >= 0:
				_spook(land_pool)
			sfx("fail", 1.1)
			buzz(50)
			_resolve("Too soon — that was only a nibble!")
		PH_BITE:
			_catch()

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase == PH_AIM and aiming:
		aim_pos = _clamp_aim(pos)

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase == PH_AIM and aiming and not ended:
		aiming = false
		aim_pos = _clamp_aim(pos)
		_cast()

func _cast() -> void:
	if casts_left <= 0:
		return
	casts_left -= 1
	phase = PH_FLY
	phase_t = 0.0
	lure_from = _rod_tip()
	land_pos = aim_pos
	lure_pos = lure_from
	cast_spooked = false
	sfx("shoot", 1.2)

func _spook(i: int) -> void:
	var p: Dictionary = pools[i]
	if float(p["scared"]) > 0.0:
		return
	p["scared"] = _spook_time()
	cast_spooked = true
	clean_streak = 0
	var centre: Vector2 = p["centre"]
	sfx("bounce", 1.45)
	burst(centre, Color(0.85, 0.97, 1.0), 16, 230.0)
	# Alert anchor sits left of the pool, clear of score popups.
	popup(Vector2(clampf(centre.x - 190.0, 170.0, 1050.0),
		clampf(centre.y - 96.0, 205.0, 560.0)), "SPOOKED!",
		Color(1.0, 0.55, 0.45))

func _land() -> void:
	lure_pos = land_pos
	burst(land_pos, Color(0.85, 0.97, 1.0), 18, 200.0)
	land_pool = _pool_at(land_pos)
	phase = PH_WAIT
	phase_t = 0.0
	nibbles_done = 0
	nibble_t = 0.0
	if land_pool < 0:
		bite_at = -1.0
		sfx("bounce", 0.6)
		_set_msg("Fast riffle — no trout hold there")
	elif float(pools[land_pool]["scared"]) > 0.0:
		bite_at = -1.0
		sfx("bounce", 0.6)
		_set_msg("That pool is spooked — trout are hiding")
	else:
		bite_at = rng.randf_range(1.9, 2.5) \
			- minf(float(level - 1) * 0.12, 0.5)
		sfx("bounce", 0.75)
		_set_msg("Calm pool... wait for the plunge")

func _catch() -> void:
	var tier := 0
	if land_pool >= 0:
		tier = int(pools[land_pool]["tier"])
	caught += 1
	if not cast_spooked:
		clean_streak += 1
	var pts: int = SPECIES_PTS[tier] + mini(clean_streak, 5) * 15
	var pop := Vector2(clampf(land_pos.x, 220.0, 1060.0),
		clampf(land_pos.y - 128.0, 240.0, 500.0))
	add_score(pts, pop, accent())
	popup(pop + Vector2(0, 68), SPECIES[tier] + "!", Color.WHITE)
	sfx("collect", 0.95 + float(tier) * 0.13)
	buzz(50)
	burst(land_pos, accent2(), 26, 300.0)
	if land_pool >= 0:
		# The pool rests briefly after a catch.
		pools[land_pool]["scared"] = maxf(
			float(pools[land_pool]["scared"]), 3.0)
	_resolve("Landed! %d of %d trout" % [caught, quota])

func _resolve(text: String) -> void:
	_set_msg(text)
	phase = PH_RESOLVE
	phase_t = 0.0
	if caught >= quota:
		pending_end = 1
	elif casts_left <= 0:
		pending_end = -1

func tick_game(delta: float) -> void:
	if ended:
		return
	clock += delta
	phase_t += delta
	if msg_t > 0.0:
		msg_t -= delta
	if phase != PH_RESOLVE:
		time_left -= delta
	for i in pools.size():
		var p: Dictionary = pools[i]
		if float(p["scared"]) > 0.0:
			p["scared"] = maxf(0.0, float(p["scared"]) - delta)
			if float(p["scared"]) == 0.0:
				sfx("pop", 0.8)
				var centre: Vector2 = p["centre"]
				burst(centre, accent2(), 10, 150.0)
	match phase:
		PH_FLY:
			var t := clampf(phase_t / 0.85, 0.0, 1.0)
			lure_pos = _lure_at(lure_from, land_pos, t)
			# The moving shadow is the danger, checked every frame.
			var sh := _shadow_at(lure_from, land_pos, t)
			if t > 0.05 and t < 0.97:
				for i in pools.size():
					if _in_pool(sh, i, 0.86):
						_spook(i)
			if t >= 1.0:
				_land()
		PH_WAIT:
			if bite_at < 0.0:
				if phase_t > 1.5:
					_resolve("No bite — cast again, shadow first")
			else:
				nibble_t += delta
				var marks := [bite_at * 0.34, bite_at * 0.68]
				if nibbles_done < 2 \
						and nibble_t >= float(marks[nibbles_done]):
					nibbles_done += 1
					sfx("tap", 1.25)
					burst(land_pos, Color(1, 1, 1, 0.9), 7, 130.0)
				if nibble_t >= bite_at:
					phase = PH_BITE
					phase_t = 0.0
					sfx("pop", 1.35)
					buzz(55)
					burst(land_pos, Color(1, 1, 1), 20, 260.0)
					popup(Vector2(
						clampf(land_pos.x - 170.0, 180.0, 1040.0),
						clampf(land_pos.y - 150.0, 235.0, 480.0)),
						"BITE! TAP!", accent())
		PH_BITE:
			if phase_t > 0.95:
				sfx("fail", 1.0)
				if land_pool >= 0:
					_spook(land_pool)
				_resolve("It spat the fly and bolted!")
		PH_RESOLVE:
			if phase_t > 1.0:
				if pending_end == 1:
					ended = true
					add_score(maxi(0, int(time_left)) + casts_left * 12)  # Patch 13: bite grace can push time_left negative
					game_over(true, "Quota landed, pools undisturbed!")
				elif pending_end == -1:
					ended = true
					game_over(false, "Out of casts — %d of %d trout"
						% [caught, quota])
				else:
					phase = PH_AIM
					phase_t = 0.0
					lure_pos = Vector2(-100, -100)
					land_pool = -1
	if time_left <= 0.0 and not ended and phase != PH_RESOLVE \
			and phase != PH_BITE:
		ended = true
		game_over(false, "Light fading — %d of %d trout"
			% [caught, quota])

# ------------------------------------------------------------------ drawing
func _ellipse(c: Control, centre: Vector2, rx: float, ry: float,
		col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 40:
		var a := float(i) / 40.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([col]))

func _trout(c: Control, p: Vector2, size: float, col: Color,
		flip: float, wiggle: float) -> void:
	var pts := PackedVector2Array()
	for i in 17:
		var a := float(i) / 16.0 * TAU
		pts.append(p + Vector2(cos(a) * size * flip,
			sin(a) * size * 0.38))
	c.draw_polygon(pts, PackedColorArray([col]))
	var tail := p + Vector2(-size * flip, sin(wiggle) * size * 0.18)
	c.draw_polygon(PackedVector2Array([tail,
		tail + Vector2(-size * 0.55 * flip, -size * 0.46),
		tail + Vector2(-size * 0.55 * flip, size * 0.46)]),
		PackedColorArray([col]))
	# speckles and a pale belly line
	for k in 5:
		c.draw_circle(p + Vector2((float(k) - 2.0) * size * 0.28 * flip,
			sin(float(k) * 2.1) * size * 0.14), size * 0.07,
			Color(0.10, 0.16, 0.14, 0.75))
	c.draw_circle(p + Vector2(size * 0.58 * flip, -size * 0.10),
		size * 0.10, Color(0.04, 0.10, 0.10))

func _pine(c: Control, base: Vector2, hgt: float, col: Color) -> void:
	c.draw_line(base, base + Vector2(0, -hgt * 0.22),
		Color(0.30, 0.20, 0.12), 7.0, true)
	for layer in 3:
		var lw := hgt * (0.52 - float(layer) * 0.13)
		var ly := base.y - hgt * (0.18 + float(layer) * 0.26)
		c.draw_polygon(PackedVector2Array([
			Vector2(base.x - lw * 0.5, ly),
			Vector2(base.x, ly - hgt * 0.34),
			Vector2(base.x + lw * 0.5, ly)]),
			PackedColorArray([col]))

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
		# stretch the forest floor to the screen edges
		c.draw_rect(Rect2(0, 232 + oy(), W(), H() - 232 - oy()),
			Color(0.13, 0.38, 0.30))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 1280.0  # fixed scene width, Patch Pass 3
	var h := 720.0  # fixed scene height, Patch Pass 3
	# sun high north-east — the reason shadows fall south-west
	c.draw_circle(Vector2(1195, 96), 52.0, Color(1.0, 0.85, 0.50, 0.30))
	c.draw_circle(Vector2(1195, 96), 34.0, Color(1.0, 0.88, 0.55))
	# far peaks with snow, then a pine ridge
	for i in 5:
		var px := 90.0 + float(i) * 290.0
		var ph := 170.0 + fmod(float(i) * 67.0, 80.0)
		c.draw_polygon(PackedVector2Array([Vector2(px - 190, 250),
			Vector2(px, 250 - ph), Vector2(px + 190, 250)]),
			PackedColorArray([Color(0.16, 0.32, 0.38)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(px - 42, 250 - ph + 52), Vector2(px, 250 - ph),
			Vector2(px + 42, 250 - ph + 52),
			Vector2(px + 14, 250 - ph + 40),
			Vector2(px, 250 - ph + 56),
			Vector2(px - 16, 250 - ph + 38)]),
			PackedColorArray([Color(0.94, 0.97, 1.0)]))
	c.draw_rect(Rect2(0, 232, w, h - 232), Color(0.13, 0.38, 0.30))
	for i in 16:
		var tx := 24.0 + float(i) * 82.0
		_pine(c, Vector2(tx, 268.0 + fmod(float(i) * 37.0, 26.0)),
			86.0 + fmod(float(i) * 29.0, 40.0),
			Color(0.08, 0.34, 0.24) if i % 2 == 0
			else Color(0.11, 0.42, 0.28))
	# the stream: a bright winding band through the pools
	var band := [Vector2(300, 660), Vector2(445, 500), Vector2(560, 380),
		Vector2(700, 540), Vector2(835, 400), Vector2(950, 560),
		Vector2(1080, 420), Vector2(1200, 560), Vector2(1300, 470)]
	for pass_i in 2:
		var bw := 300.0 if pass_i == 0 else 262.0
		var bcol := Color(0.35, 0.62, 0.60) if pass_i == 0 \
			else Color(0.42, 0.72, 0.70)
		for k in range(1, band.size()):
			c.draw_line(band[k - 1], band[k], bcol, bw, true)
		for p in band:
			c.draw_circle(p, bw * 0.5, bcol)
	# riffle sparkles racing downstream
	for i in 46:
		var seg := i % (band.size() - 1)
		var tt := fmod(float(i) * 0.37 + clock * 0.22, 1.0)
		var sp: Vector2 = (band[seg] as Vector2).lerp(band[seg + 1], tt)
		sp += Vector2(sin(float(i) * 12.9) * 74.0,
			cos(float(i) * 7.7) * 40.0)
		c.draw_line(sp, sp + Vector2(26, 5), Color(1, 1, 1, 0.35), 3.5, true)
	# banks: rocks and grass tufts
	for i in 22:
		var rx := 300.0 + fmod(float(i) * 173.0, 950.0)
		var ry := 250.0 + fmod(float(i) * 211.0, 430.0)
		c.draw_circle(Vector2(rx, ry), 13.0 + fmod(float(i) * 7.0, 12.0),
			Color(0.48, 0.50, 0.48))
		c.draw_circle(Vector2(rx - 5, ry - 5), 7.0,
			Color(0.62, 0.64, 0.60))
	# pools: dark shaded water, overhanging shade, trout, scared state
	var warn: Array = []
	if phase == PH_AIM:
		warn = _shadow_hits(aim_pos)
	for i in pools.size():
		var p: Dictionary = pools[i]
		var centre: Vector2 = p["centre"]
		var rx := float(p["rx"])
		var ry := float(p["ry"])
		var scared := float(p["scared"])
		_ellipse(c, centre + Vector2(6, 8), rx + 10.0, ry + 8.0,
			Color(0.05, 0.24, 0.26, 0.55))
		_ellipse(c, centre, rx, ry, Color(0.07, 0.33, 0.38))
		_ellipse(c, centre + Vector2(-rx * 0.18, -ry * 0.22),
			rx * 0.72, ry * 0.66, Color(0.05, 0.26, 0.32))
		# tree shade dappling the north-east half of the pool
		for k in 6:
			var dp := centre + Vector2(rx * (0.05 + float(k % 3) * 0.30),
				-ry * (0.45 - float(k / 3) * 0.55))
			_ellipse(c, dp, rx * 0.30, ry * 0.34,
				Color(0.04, 0.20, 0.20, 0.45))
		if scared <= 0.0:
			var tier := int(p["tier"])
			var tcols := [Color(0.55, 0.72, 0.62),
				Color(0.72, 0.62, 0.66), Color(0.72, 0.58, 0.34),
				Color(0.98, 0.80, 0.30)]
			for f in int(p["fish"]):
				var seed := float(p["seed"]) + float(f) * 2.2
				var fp := centre + Vector2(
					sin(clock * 0.45 + seed) * rx * 0.48,
					cos(clock * 0.62 + seed) * ry * 0.42)
				var flip := 1.0 if cos(clock * 0.45 + seed) >= 0.0 \
					else -1.0
				_trout(c, fp, 27.0 + float(tier) * 3.0, tcols[tier],
					flip, clock * 6.0 + seed)
		else:
			# hiding: only fading rings and a countdown pill
			var rr := 20.0 + fmod(clock * 26.0 + float(p["seed"]) * 9.0,
				52.0)
			c.draw_arc(centre, rr, 0, TAU, 28,
				Color(1, 1, 1, 0.35), 3.0, true)
			rrect(c, Rect2(centre.x - 102, centre.y - 24, 204, 48), 22,
				Color(0, 0, 0, 0.55))
			dtext(c, "SPOOKED %ds" % int(ceil(scared)), centre, 26,
				Color(1.0, 0.62, 0.50))
		if warn.has(i):
			var pulse := 0.65 + sin(clock * 9.0) * 0.35
			_ellipse(c, centre, rx + 7.0, ry + 6.0,
				Color(0.95, 0.30, 0.24, 0.20 * pulse))
			c.draw_arc(centre, rx + 7.0, 0, TAU, 40,
				Color(0.95, 0.34, 0.28, pulse), 5.0, true)
	# foreground pines framing the banks
	_pine(c, Vector2(46, 720), 250.0, Color(0.06, 0.28, 0.20))
	_pine(c, Vector2(1246, 720), 220.0, Color(0.06, 0.28, 0.20))
	_pine(c, Vector2(1180, 716), 160.0, Color(0.09, 0.36, 0.25))
	# angler on the near bank
	c.draw_polygon(PackedVector2Array([Vector2(0, 640), Vector2(300, 610),
		Vector2(330, 720), Vector2(0, 720)]),
		PackedColorArray([Color(0.42, 0.38, 0.30)]))
	var base := Vector2(150, 470)
	c.draw_line(base + Vector2(-16, 92), base + Vector2(-22, 158),
		Color(0.20, 0.24, 0.30), 20.0, true)
	c.draw_line(base + Vector2(18, 92), base + Vector2(30, 158),
		Color(0.20, 0.24, 0.30), 20.0, true)
	rrect(c, Rect2(base.x - 30, base.y - 6, 60, 104), 22,
		Color(0.82, 0.42, 0.20))
	rrect(c, Rect2(base.x - 30, base.y + 34, 60, 16), 7,
		Color(0.55, 0.34, 0.18))
	c.draw_circle(base + Vector2(0, -40), 29.0, Color(0.96, 0.78, 0.60))
	c.draw_arc(base + Vector2(0, -46), 32.0, PI, TAU, 20, accent2(), 15.0, true)
	c.draw_rect(Rect2(base.x + 6, base.y - 58, 48, 11), accent2())
	var tip := _rod_tip()
	c.draw_line(base + Vector2(24, 30), tip, Color(0.30, 0.20, 0.12), 7.0, true)
	c.draw_circle(base + Vector2(42, 38), 12.0, Color(0.96, 0.78, 0.60))
	c.draw_circle(base + Vector2(36, 58), 13.0, Color(0.20, 0.20, 0.24))
	c.draw_arc(base + Vector2(36, 58), 9.0, 0, TAU, 18, accent(), 4.0, true)
	# creel with the catch so far
	rrect(c, Rect2(52, 612, 96, 62), 14, Color(0.62, 0.46, 0.26),
		Color(0.40, 0.28, 0.14), 3)
	for i in mini(caught, 4):
		_trout(c, Vector2(72.0 + float(i) * 20.0, 610.0), 15.0,
			accent2(), 1.0, clock * 5.0 + float(i))
	# aim preview: white flight dots, dark shadow dots, target ring
	if phase == PH_AIM:
		for step in range(1, 20):
			var t := float(step) / 20.0
			var fp := _lure_at(tip, aim_pos, t)
			var sh := _shadow_at(tip, aim_pos, t)
			_ellipse(c, sh, 15.0, 7.0, Color(0.02, 0.08, 0.08, 0.55))
			c.draw_circle(fp, 4.5, Color(1, 1, 1, 0.75))
		var safe := warn.is_empty()
		c.draw_arc(aim_pos, 36.0, 0, TAU, 36,
			accent2() if safe else Color(0.95, 0.34, 0.28), 6.0, true)
		c.draw_arc(aim_pos, 16.0, 0, TAU, 24, Color(1, 1, 1, 0.85), 3.0, true)
		c.draw_circle(aim_pos, 5.0, accent())
		var label_y := aim_pos.y - 96.0 if aim_pos.y > 380.0 \
			else aim_pos.y + 54.0
		var label_x := clampf(aim_pos.x, 170.0, W() - 170.0)
		rrect(c, Rect2(label_x - 160, label_y, 320, 48), 22,
			Color(0, 0, 0, 0.62))
		dtext(c, "SHADOW CLEAR" if safe else "SHADOW CROSSES!",
			Vector2(label_x, label_y + 24.0), 26,
			accent2() if safe else Color(1.0, 0.68, 0.58))
	# flying lure with its live shadow; then bobber in the pool
	if phase == PH_FLY:
		var t := clampf(phase_t / 0.85, 0.0, 1.0)
		var sh := _shadow_at(lure_from, land_pos, t)
		_ellipse(c, sh, 24.0, 11.0, Color(0.02, 0.08, 0.08, 0.62))
		c.draw_line(tip, lure_pos, Color(1, 1, 1, 0.65), 2.5, true)
		c.draw_circle(lure_pos, 9.0, Color(0.95, 0.45, 0.20))
		c.draw_circle(lure_pos + Vector2(0, -5), 5.0, Color.WHITE)
	elif phase == PH_WAIT or phase == PH_BITE:
		var dip := 0.0
		if phase == PH_BITE:
			dip = 12.0
		elif nibbles_done > 0:
			dip = maxf(0.0, 6.0 - fmod(nibble_t, 0.68) * 14.0)
		var bob := land_pos + Vector2(0, sin(clock * 5.0) * 3.0 + dip)
		var mid := (tip + bob) / 2.0 + Vector2(0, 30)
		c.draw_line(tip, mid, Color(1, 1, 1, 0.7), 2.5, true)
		c.draw_line(mid, bob, Color(1, 1, 1, 0.7), 2.5, true)
		var rr := 18.0 + sin(clock * 6.0) * 3.0
		if phase == PH_BITE:
			rr = 30.0 + sin(clock * 16.0) * 6.0
		c.draw_arc(land_pos, rr, 0, TAU, 30,
			accent() if phase == PH_BITE else Color(1, 1, 1, 0.55), 4.0, true)
		c.draw_circle(bob, 10.0, Color(0.95, 0.30, 0.28))
		c.draw_circle(bob + Vector2(0, -6), 6.0, Color.WHITE)
	# status pills under the HUD
	rrect(c, Rect2(24, 92, 330, 48), 22, Color(0, 0, 0, 0.45))
	for i in quota:
		_trout(c, Vector2(60.0 + float(i) * 44.0, 116.0), 16.0,
			accent() if i < caught else Color(1, 1, 1, 0.35), 1.0,
			clock * 4.0)
	rrect(c, Rect2(370, 92, 270, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "Casts %d" % casts_left, Vector2(505, 116), 26, Color.WHITE)
	rrect(c, Rect2(656, 92, 330, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "Clean streak x%d" % clean_streak, Vector2(821, 116), 26,
		accent2())
	if msg_t > 0.0 and msg != "":
		var mw := minf(720.0, 80.0 + float(msg.length()) * 14.0)
		rrect(c, Rect2(w / 2.0 - mw / 2.0, 150, mw, 48), 22,
			Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(w / 2.0, 174), 26, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	if ended:
		return
	match phase:
		PH_BITE:
			press(_scene_off() + (land_pos))
		PH_AIM:
			if clock < bot_next:
				return
			# Best calm pool whose shadow path crosses nothing,
			# preferring the richer tiers; wait if all are spooked.
			var best := -1
			var best_tier := -1
			for i in pools.size():
				if float(pools[i]["scared"]) > 0.0:
					continue
				if not _shadow_hits(_safe_edge(i)).is_empty():
					continue
				if int(pools[i]["tier"]) > best_tier:
					best_tier = int(pools[i]["tier"])
					best = i
			if best < 0:
				bot_next = clock + 1.0
				return
			var target := _safe_edge(best)
			bot_next = clock + 3.2
			press(_scene_off() + (target))
			release(_scene_off() + (target))

# Menu motif (extracted verbatim from core draw_menu_art, "mountainstream" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# shadowed pool, trout below, lure arc and its dark shadow
	var msf_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, msf_panel, 30, Color(0.13, 0.42, 0.44))
	# sun high north-east: shadows fall south-west
	c.draw_circle(center + Vector2(150, -112), 40.0,
		Color(1.0, 0.85, 0.50, 0.35))
	c.draw_circle(center + Vector2(150, -112), 26.0,
		Color(1.0, 0.88, 0.55))
	# snow peaks behind the stream
	for msf_k in 3:
		var msf_px: float = -105.0 + float(msf_k) * 105.0
		var msf_ph: float = 86.0 + float(msf_k % 2) * 26.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(msf_px - 72, -34),
			center + Vector2(msf_px, -34 - msf_ph),
			center + Vector2(msf_px + 72, -34)]),
			PackedColorArray([Color(0.16, 0.32, 0.38)]))
		c.draw_polygon(PackedVector2Array([
			center + Vector2(msf_px - 26, -34 - msf_ph + 34),
			center + Vector2(msf_px, -34 - msf_ph),
			center + Vector2(msf_px + 26, -34 - msf_ph + 34),
			center + Vector2(msf_px, -34 - msf_ph + 24)]),
			PackedColorArray([Color(0.94, 0.97, 1.0)]))
	# bright riffle band winding through
	var msf_band: Array = [Vector2(-150, 108), Vector2(-70, 44),
		Vector2(30, 96), Vector2(120, 30), Vector2(152, 78)]
	for msf_pass in 2:
		var msf_bw: float = 82.0 if msf_pass == 0 else 64.0
		var msf_bcol := Color(0.35, 0.62, 0.60) if msf_pass == 0 \
			else Color(0.42, 0.72, 0.70)
		for msf_k2 in range(1, msf_band.size()):
			c.draw_line(center + (msf_band[msf_k2 - 1] as Vector2),
				center + (msf_band[msf_k2] as Vector2),
				msf_bcol, msf_bw, true)
		for msf_bp in msf_band:
			c.draw_circle(center + (msf_bp as Vector2),
				msf_bw * 0.5, msf_bcol)
	# the shadowed pool, dark under tree shade
	var msf_pool: Vector2 = center + Vector2(62, 62)
	var msf_pts := PackedVector2Array()
	for msf_k3 in 40:
		var msf_a: float = float(msf_k3) / 40.0 * TAU
		msf_pts.append(msf_pool + Vector2(cos(msf_a) * 112.0,
			sin(msf_a) * 56.0))
	c.draw_polygon(msf_pts,
		PackedColorArray([Color(0.07, 0.33, 0.38)]))
	for msf_k4 in 5:
		var msf_dp: Vector2 = msf_pool + Vector2(
			-20.0 + float(msf_k4 % 3) * 42.0,
			-30.0 + float(msf_k4 / 3) * 34.0)
		c.draw_circle(msf_dp, 26.0, Color(0.04, 0.20, 0.20, 0.45))
	# trout holding in the shade
	for msf_f in 3:
		var msf_seed: float = float(msf_f) * 2.2
		var msf_fp: Vector2 = msf_pool + Vector2(
			sin(time_alive * 0.5 + msf_seed) * 52.0,
			cos(time_alive * 0.65 + msf_seed) * 24.0)
		var msf_flip: float = 1.0 if cos(time_alive * 0.5
			+ msf_seed) >= 0.0 else -1.0
		var msf_tpts := PackedVector2Array()
		for msf_k5 in 17:
			var msf_ta: float = float(msf_k5) / 16.0 * TAU
			msf_tpts.append(msf_fp + Vector2(
				cos(msf_ta) * 30.0 * msf_flip,
				sin(msf_ta) * 11.5))
		var msf_tcol := Color(0.72, 0.62, 0.66) if msf_f < 2 \
			else Color(0.98, 0.80, 0.30)
		c.draw_polygon(msf_tpts, PackedColorArray([msf_tcol]))
		var msf_tail: Vector2 = msf_fp + Vector2(-30.0 * msf_flip,
			sin(time_alive * 6.0 + msf_seed) * 5.0)
		c.draw_polygon(PackedVector2Array([msf_tail,
			msf_tail + Vector2(-17.0 * msf_flip, -14),
			msf_tail + Vector2(-17.0 * msf_flip, 14)]),
			PackedColorArray([msf_tcol]))
		c.draw_circle(msf_fp + Vector2(17.0 * msf_flip, -3), 3.2,
			Color(0.04, 0.10, 0.10))
	# pines shading the far bank
	for msf_k6 in 6:
		var msf_tx: float = -162.0 + float(msf_k6) * 65.0
		var msf_ty: float = -6.0 + float(msf_k6 % 2) * 16.0
		c.draw_line(center + Vector2(msf_tx, msf_ty),
			center + Vector2(msf_tx, msf_ty - 16),
			Color(0.30, 0.20, 0.12), 6.0, true)
		for msf_layer in 3:
			var msf_lw: float = 44.0 - float(msf_layer) * 11.0
			var msf_ly: float = msf_ty - 12.0 \
				- float(msf_layer) * 24.0
			c.draw_polygon(PackedVector2Array([
				center + Vector2(msf_tx - msf_lw * 0.5, msf_ly),
				center + Vector2(msf_tx, msf_ly - 34),
				center + Vector2(msf_tx + msf_lw * 0.5, msf_ly)]),
				PackedColorArray([Color(0.08, 0.34, 0.24)]))
	# rod from the near bank, lure arcing to the pool edge
	var msf_tip: Vector2 = center + Vector2(-148, -64)
	var msf_land: Vector2 = msf_pool + Vector2(-78, 30)
	c.draw_line(center + Vector2(-196, 66), msf_tip,
		Color(0.30, 0.20, 0.12), 7.0, true)
	for msf_step in range(1, 18):
		var msf_t: float = float(msf_step) / 18.0
		var msf_gp: Vector2 = msf_tip.lerp(msf_land, msf_t)
		var msf_h: float = sin(msf_t * PI) * 108.0
		var msf_sh: Vector2 = msf_gp + Vector2(-msf_h * 0.62,
			msf_h * 0.36)
		var msf_spts := PackedVector2Array()
		for msf_k7 in 20:
			var msf_sa: float = float(msf_k7) / 20.0 * TAU
			msf_spts.append(msf_sh + Vector2(cos(msf_sa) * 10.0,
				sin(msf_sa) * 4.5))
		c.draw_polygon(msf_spts,
			PackedColorArray([Color(0.02, 0.08, 0.08, 0.42)]))
		c.draw_circle(msf_gp + Vector2(0, -msf_h), 4.5,
			Color(1, 1, 1, 0.8))
	c.draw_arc(msf_land, 30.0, 0, TAU, 32, accent2(), 6.0, true)
	c.draw_circle(msf_land, 9.0, Color(0.95, 0.45, 0.20))
	c.draw_circle(msf_land + Vector2(0, -6), 5.5, Color.WHITE)
	rrect(c, msf_panel, 30, Color(0, 0, 0, 0),
		Color(0.05, 0.24, 0.26), 8)
