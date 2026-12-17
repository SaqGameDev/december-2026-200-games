# Pond Duckling Fishing — portrait fishing on a village pond.
# The twist is the ducklings: whenever your bobber is in the water
# they paddle straight for it, peck at it, scare the fish and can
# tangle the line. Your bread is limited — toss a slice and the
# ducklings rush to eat it instead, and fish bite fast and well
# while the ducklings are busy. Spend bread too early and the
# last casts are a duckling siege; save it all and the fish
# barely bite at all.
extends "res://scripts/core.gd"

const PH_AIM := 0
const PH_FLY := 1
const PH_WAIT := 2
const PH_BITE := 3
const PH_RESOLVE := 4
const SPECIES := ["Pond Perch", "Golden Rudd", "Mirror Carp", "Koi Carp"]
const SPECIES_PTS := [60, 90, 140, 240]
const POND := Rect2(36, 318, 648, 762)

var phase: int = PH_AIM
var phase_t: float = 0.0
var clock: float = 0.0
var quota: int = 5
var caught: int = 0
var casts_left: int = 11
var bread_left: int = 6
var time_left: float = 130.0
var aim_pos := Vector2(500, 720)
var aiming: bool = false
var bobber_pos := Vector2(-100, -100)
var bobber_from := Vector2.ZERO
var land_pos := Vector2.ZERO
var bite_progress: float = 0.0
var nibbles_done: int = 0
var tangle_t: float = 0.0
var peck_t: float = 0.0
var calm_catch: bool = false
var bread_mode: bool = false
var bread_active: bool = false
var bread_pos := Vector2.ZERO
var bread_t: float = 0.0
var bread_fly_t: float = -1.0
var bread_from := Vector2.ZERO
var ducklings: Array = []  # {p, seed}
var mother_p := Vector2(330, 600)
var mother_target := Vector2(330, 600)
var mother_wait: float = 0.0
var fish_shadows: Array = []  # {p, target, seed, tier}
var msg: String = ""
var msg_t: float = 0.0
var pending_end: int = 0
var ended: bool = false
var bot_next: float = 0.3
var bot_stage: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Pond Duckling Fishing",
		"subtitle": "Feed the ducklings first.",
		"howto": "The village pond ducklings love your bobber. While it is in the water they paddle straight for it, peck it, scare the fish and can tangle your line.\n\nTap BREAD, then tap the pond to toss a slice: the ducklings rush off to eat it, and fish bite fast — and bigger — while they are busy. Bread is limited, so spend it when it counts. You can toss bread before casting, or while the bobber is already out.\n\nDRAG to aim, RELEASE to cast. Wait for the bobber to plunge, then TAP to catch. Tapping the water while you wait reels in safely — handy when ducklings are closing in. Fill the quota before your casts or the light run out.",
		"hint": "Bread first, then cast away",
		"motif": "pondduckling",
		"has_levels": true,
		"bg_top": Color(0.35, 0.62, 0.70), "bg_bot": Color(0.10, 0.38, 0.46),
		"accent": Color(1.0, 0.62, 0.30), "accent2": Color(1.0, 0.85, 0.35),
		"panel": Color(0.06, 0.26, 0.32, 0.94),
	}

func hud_text() -> String:
	return "Fish %d/%d · %ds" % [caught, quota,
		maxi(0, int(ceil(time_left)))]

func bread_rect() -> Rect2:
	return Rect2(36, 992, 308, 88)

func rod_tip() -> Vector2:
	var tip := Vector2(316, 1006)
	if phase == PH_BITE:
		tip.y += 20.0
	return tip

func hand_pos() -> Vector2:
	return Vector2(238, 1096)

func reset_game() -> void:
	phase = PH_AIM
	phase_t = 0.0
	clock = 0.0
	quota = 4 + mini(level, 2)
	caught = 0
	casts_left = quota + 6
	bread_left = 5 + mini(level, 2)
	time_left = 130.0
	aiming = false
	bobber_pos = Vector2(-100, -100)
	bite_progress = 0.0
	nibbles_done = 0
	tangle_t = 0.0
	peck_t = 0.0
	calm_catch = false
	bread_mode = false
	bread_active = false
	bread_t = 0.0
	bread_fly_t = -1.0
	msg = ""
	msg_t = 0.0
	pending_end = 0
	ended = false
	bot_next = 0.3
	bot_stage = 0
	mother_p = Vector2(330, 600)
	mother_target = mother_p
	mother_wait = 1.0
	ducklings.clear()
	var offsets: Array = [Vector2(-58, 34), Vector2(-24, 58),
		Vector2(30, 52), Vector2(64, 26)]
	for i in offsets.size():
		ducklings.append({"p": mother_p + offsets[i],
			"seed": rng.randf() * TAU})
	fish_shadows.clear()
	for i in 5:
		var p := Vector2(rng.randf_range(110.0, 610.0),
			rng.randf_range(400.0, 980.0))
		fish_shadows.append({"p": p, "target": p,
			"seed": rng.randf() * TAU, "tier": i % 3})
	aim_pos = Vector2(520, 760)

func set_msg(text: String) -> void:
	msg = text
	msg_t = 2.6

func clamp_pond(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 70.0, 650.0),
		clampf(pos.y, 368.0, 1024.0))

# Are all ducklings busy at the bread (or close enough to count)?
func ducklings_distracted() -> bool:
	if not bread_active:
		return false
	for d_v in ducklings:
		if (d_v["p"] as Vector2).distance_to(bread_pos) > 165.0:
			return false
	return true

func nearest_duckling(pos: Vector2) -> float:
	var best: float = 9999.0
	for d_v in ducklings:
		best = minf(best, (d_v["p"] as Vector2).distance_to(pos))
	return best

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if ended:
		return
	if bread_rect().has_point(pos):
		if bread_left <= 0:
			set_msg("No bread left!")
			sfx("fail", 0.9)
		elif bread_active or bread_fly_t >= 0.0:
			set_msg("They are still eating that slice")
			sfx("tap", 0.8)
		else:
			bread_mode = not bread_mode
			sfx("tap", 1.15)
		return
	if bread_mode:
		if POND.has_point(pos):
			toss_bread(clamp_pond(pos))
		else:
			bread_mode = false
			sfx("tap", 0.8)
		return
	match phase:
		PH_AIM:
			if POND.has_point(pos):
				aiming = true
				aim_pos = clamp_pond(pos)
				sfx("tap", 0.9)
		PH_WAIT:
			# Reel in safely before the ducklings tangle the line.
			sfx("bounce", 0.9)
			resolve("Reeled in — cast again")
		PH_BITE:
			catch_fish()

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase == PH_AIM and aiming:
		aim_pos = clamp_pond(pos)

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if phase == PH_AIM and aiming and not ended:
		aiming = false
		aim_pos = clamp_pond(pos)
		cast()

func cast() -> void:
	if casts_left <= 0:
		return
	casts_left -= 1
	phase = PH_FLY
	phase_t = 0.0
	bobber_from = rod_tip()
	land_pos = aim_pos
	bobber_pos = bobber_from
	sfx("shoot", 1.15)

func toss_bread(pos: Vector2) -> void:
	if bread_left <= 0 or bread_active or bread_fly_t >= 0.0:
		return
	bread_left -= 1
	bread_mode = false
	bread_pos = pos
	bread_from = hand_pos()
	bread_fly_t = 0.0
	sfx("shoot", 0.85)
	set_msg("Bread away — ducklings incoming!")

func land_bobber() -> void:
	bobber_pos = land_pos
	phase = PH_WAIT
	phase_t = 0.0
	bite_progress = 0.0
	nibbles_done = 0
	tangle_t = 0.0
	peck_t = 0.0
	burst(land_pos, Color(0.90, 0.97, 1.0), 16, 190.0)
	sfx("bounce", 0.75)
	if ducklings_distracted():
		set_msg("Quiet water... fish are biting")
	elif nearest_duckling(land_pos) < 150.0:
		set_msg("Ducklings are right there!")
	else:
		set_msg("Bobber out — here they come")

func catch_fish() -> void:
	caught += 1
	var roll: float = rng.randf()
	var tier: int = 0
	if calm_catch:
		tier = 3 if roll > 0.90 else (2 if roll > 0.65
			else (1 if roll > 0.25 else 0))
	else:
		tier = 3 if roll > 0.97 else (2 if roll > 0.85
			else (1 if roll > 0.55 else 0))
	var pts: int = SPECIES_PTS[tier] + (30 if calm_catch else 0)
	var pop := Vector2(clampf(land_pos.x, 190.0, 530.0),
		clampf(land_pos.y - 128.0, 300.0, 880.0))
	add_score(pts, pop, Color(0.35, 0.20, 0.08))
	popup(pop + Vector2(0, 68), SPECIES[tier] + "!",
		Color(0.10, 0.30, 0.36))
	sfx("collect", 0.95 + float(tier) * 0.13)
	buzz(50)
	burst(land_pos, accent2(), 26, 300.0)
	burst(land_pos, Color(0.90, 0.97, 1.0), 18, 240.0)
	resolve("Landed! %d of %d fish" % [caught, quota])

func resolve(text: String) -> void:
	set_msg(text)
	phase = PH_RESOLVE
	phase_t = 0.0
	if caught >= quota:
		pending_end = 1
	elif casts_left <= 0:
		pending_end = -1

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if ended:
		return
	clock += delta
	phase_t += delta
	if msg_t > 0.0:
		msg_t -= delta
	if phase != PH_RESOLVE:
		time_left -= delta
	step_bread(delta)
	step_ducks(delta)
	step_fish(delta)
	match phase:
		PH_FLY:
			var t: float = clampf(phase_t / 0.7, 0.0, 1.0)
			bobber_pos = bobber_from.lerp(land_pos, t) \
				+ Vector2(0, -sin(t * PI) * 150.0)
			if t >= 1.0:
				land_bobber()
		PH_WAIT:
			step_wait(delta)
		PH_BITE:
			if phase_t > (1.15 if calm_catch else 0.95):
				sfx("fail", 1.0)
				resolve("It slipped the hook!")
		PH_RESOLVE:
			if phase_t > 1.0:
				if pending_end == 1:
					ended = true
					add_score(maxi(0, int(time_left)) + casts_left * 12
						+ bread_left * 25)
					game_over(true,
						"Quota landed, ducklings fed!")
				elif pending_end == -1:
					ended = true
					game_over(false, "Out of casts — %d of %d fish"
						% [caught, quota])
				else:
					phase = PH_AIM
					phase_t = 0.0
					bobber_pos = Vector2(-100, -100)
					bot_next = clock + 1.1
					bot_stage = 0
	if time_left <= 0.0 and not ended and phase != PH_RESOLVE \
			and phase != PH_BITE:
		ended = true
		game_over(false, "Light fading — %d of %d fish"
			% [caught, quota])

func step_bread(delta: float) -> void:
	if bread_fly_t >= 0.0:
		bread_fly_t += delta / 0.65
		if bread_fly_t >= 1.0:
			bread_fly_t = -1.0
			bread_active = true
			bread_t = 6.5
			burst(bread_pos, Color(0.90, 0.97, 1.0), 14, 180.0)
			sfx("bounce", 0.65)
	elif bread_active:
		bread_t -= delta
		if bread_t <= 0.0:
			bread_active = false
			sfx("pop", 0.8)
			set_msg("Bread gone — ducklings are free!")

func step_ducks(delta: float) -> void:
	# mother paddles between quiet corners, minding her own business
	if mother_wait > 0.0:
		mother_wait -= delta
	elif mother_p.distance_to(mother_target) < 14.0:
		mother_wait = rng.randf_range(1.5, 3.5)
		mother_target = Vector2(rng.randf_range(130.0, 590.0),
			rng.randf_range(430.0, 950.0))
	else:
		mother_p += (mother_target - mother_p).normalized() \
			* 30.0 * delta
	var bobber_out: bool = phase == PH_WAIT or phase == PH_BITE
	for idx in ducklings.size():
		var d: Dictionary = ducklings[idx]
		var p: Vector2 = d["p"]
		var target: Vector2
		var speed: float = 58.0
		var arrive: float = 26.0
		if bread_active or bread_fly_t >= 0.0:
			# bread beats everything
			var ang: float = float(d["seed"]) + float(idx) * 1.7
			target = bread_pos + Vector2(cos(ang), sin(ang)) * 48.0
			speed = 96.0
			arrive = 10.0
		elif bobber_out:
			# the bobber is the most interesting thing on the pond
			var ang2: float = float(d["seed"]) + clock * 0.35
			target = land_pos + Vector2(cos(ang2), sin(ang2)) * 30.0
			speed = 64.0
			arrive = 8.0
		else:
			var ang3: float = float(d["seed"]) + float(idx) * 1.7
			target = mother_p + Vector2(cos(ang3), sin(ang3)) * 62.0
			speed = 74.0
			arrive = 12.0
		var dist: float = p.distance_to(target)
		if dist > arrive:
			p += (target - p).normalized() \
				* minf(speed * delta, dist - arrive * 0.4)
		d["p"] = Vector2(clampf(p.x, 70.0, 650.0),
			clampf(p.y, 368.0, 1030.0))

func step_fish(delta: float) -> void:
	for f_v in fish_shadows:
		var f: Dictionary = f_v
		var p: Vector2 = f["p"]
		var target: Vector2 = f["target"]
		if p.distance_to(target) < 18.0:
			f["target"] = Vector2(rng.randf_range(110.0, 610.0),
				rng.randf_range(410.0, 990.0))
		else:
			p += (target - p).normalized() * 34.0 * delta
			f["p"] = p

func step_wait(delta: float) -> void:
	var near: float = nearest_duckling(land_pos)
	var distracted: bool = ducklings_distracted()
	# duckling pecks: fake dips that mean the fish are scared off
	peck_t -= delta
	if near < 78.0 and not distracted and peck_t <= 0.0:
		peck_t = rng.randf_range(0.7, 1.2)
		sfx("tap", 1.5)
		burst(land_pos, Color(1, 1, 1, 0.9), 6, 120.0)
	# tangle: a duckling camped on the bobber fouls the line
	if near < 48.0 and not distracted:
		tangle_t += delta
		if tangle_t > 1.6:
			sfx("fail", 1.1)
			buzz(60)
			do_shake(5.0)
			burst(land_pos, accent2(), 20, 260.0)
			popup(Vector2(clampf(land_pos.x, 190.0, 530.0),
				clampf(land_pos.y - 128.0, 300.0, 880.0)),
				"TANGLED!", Color(0.72, 0.20, 0.16))
			resolve("Tangled by a duckling!")
			return
	else:
		tangle_t = maxf(0.0, tangle_t - delta * 1.5)
	# bite progress: fast while ducklings eat, stalled while they
	# crowd the bobber, slow in between
	var rate: float = 0.0
	if distracted:
		rate = 0.50
	elif near >= 115.0:
		rate = 0.20
	bite_progress += rate * delta
	var marks: Array = [0.42, 0.76]
	if nibbles_done < 2 and bite_progress >= float(marks[nibbles_done]):
		nibbles_done += 1
		sfx("tap", 1.25)
		burst(land_pos, Color(1, 1, 1, 0.9), 7, 130.0)
	if bite_progress >= 1.0:
		calm_catch = distracted
		phase = PH_BITE
		phase_t = 0.0
		sfx("pop", 1.35)
		buzz(55)
		burst(land_pos, Color(1, 1, 1), 20, 260.0)
		popup(Vector2(clampf(land_pos.x - 150.0, 180.0, 540.0),
			clampf(land_pos.y - 196.0, 300.0, 820.0)),
			"BITE! TAP!", Color(0.62, 0.28, 0.05))

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 36:
		var a: float = float(i) / 36.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

# Patch Pass 3 viewport: fixed 720x1280 scene centred on tall/wide/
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
		# stretch grass bank + dock bands to the screen edges
		c.draw_rect(Rect2(0, 292 + oy(), W(), 42), Color(0.34, 0.66, 0.34))
		c.draw_rect(Rect2(0, 1084 + oy(), W(), H() - 1084 - oy()),
			Color(0.48, 0.34, 0.20))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	draw_village(c)
	draw_pond(c)
	# bread slice in the water, ducklings crowding it
	if bread_fly_t >= 0.0:
		var t: float = clampf(bread_fly_t, 0.0, 1.0)
		var bp: Vector2 = bread_from.lerp(bread_pos, t) \
			+ Vector2(0, -sin(t * PI) * 170.0)
		draw_bread(c, bp, 1.0)
	elif bread_active:
		var frac: float = clampf(bread_t / 6.5, 0.25, 1.0)
		c.draw_arc(bread_pos, 44.0 + sin(clock * 5.0) * 5.0, 0, TAU,
			32, Color(1, 1, 1, 0.55), 4.0, true)
		draw_bread(c, bread_pos + Vector2(0, sin(clock * 4.0) * 3.0),
			frac)
	# fish shadows, one homing in as the bite builds
	for f_v in fish_shadows:
		var f: Dictionary = f_v
		draw_fish_shadow(c, f["p"], 30.0 + float(int(f["tier"])) * 6.0,
			float(f["seed"]))
	if phase == PH_WAIT or phase == PH_BITE:
		var approach: float = clampf(bite_progress, 0.0, 1.0)
		var fp: Vector2 = land_pos + Vector2(
			lerpf(150.0, 26.0, approach), lerpf(70.0, 12.0, approach))
		if phase == PH_BITE:
			fp = land_pos + Vector2(18, 8)
		draw_fish_shadow(c, fp, 42.0, 1.3)
	# mother and ducklings
	draw_duck(c, mother_p, 1.55, false, 0.0)
	for idx in ducklings.size():
		var d: Dictionary = ducklings[idx]
		var eating: bool = bread_active \
			and (d["p"] as Vector2).distance_to(bread_pos) < 80.0
		draw_duck(c, d["p"], 0.92, true,
			sin(clock * 9.0 + float(d["seed"]) * 7.0)
			* (0.5 if eating else 0.14))
	draw_dock(c)
	# aim preview + bobber
	if phase == PH_AIM:
		var tip: Vector2 = rod_tip()
		for step in range(1, 18):
			var t2: float = float(step) / 18.0
			var fp2: Vector2 = tip.lerp(aim_pos, t2) \
				+ Vector2(0, -sin(t2 * PI) * 150.0)
			c.draw_circle(fp2, 4.5, Color(1, 1, 1, 0.8))
		var near_aim: float = nearest_duckling(aim_pos)
		var safe: bool = ducklings_distracted() or near_aim >= 170.0
		c.draw_arc(aim_pos, 38.0, 0, TAU, 36,
			Color(0.35, 0.95, 0.55) if safe
			else Color(0.98, 0.45, 0.35), 6.0, true)
		c.draw_circle(aim_pos, 6.0, accent())
		var label_y: float = aim_pos.y - 84.0 if aim_pos.y > 520.0 \
			else aim_pos.y + 58.0
		var label_x: float = clampf(aim_pos.x, 182.0, 538.0)
		rrect(c, Rect2(label_x - 174, label_y - 2, 348, 50), 24,
			Color(0, 0, 0, 0.62))
		dtext(c, "DUCKLINGS BUSY" if ducklings_distracted()
			else ("CLEAR OF DUCKLINGS" if safe else "DUCKLINGS THERE!"),
			Vector2(label_x, label_y + 23.0), 26,
			Color(0.55, 1.0, 0.65) if safe
			else Color(1.0, 0.65, 0.55))
	if bread_mode:
		rrect(c, Rect2(140, 238, 440, 52), 24, Color(0, 0, 0, 0.62))
		dtext(c, "Tap the pond to toss bread",
			Vector2(360, 264), 26, accent2())
	if phase == PH_FLY:
		c.draw_line(rod_tip(), bobber_pos, Color(1, 1, 1, 0.7), 2.5, true)
		draw_bobber(c, bobber_pos)
	elif phase == PH_WAIT or phase == PH_BITE:
		var dip: float = 0.0
		if phase == PH_BITE:
			dip = 13.0
		elif nibbles_done > 0:
			dip = maxf(0.0, 6.0 - fmod(clock, 0.8) * 12.0)
		var bob: Vector2 = land_pos \
			+ Vector2(0, sin(clock * 5.0) * 3.0 + dip)
		var mid: Vector2 = (rod_tip() + bob) / 2.0 + Vector2(0, 36)
		c.draw_line(rod_tip(), mid, Color(1, 1, 1, 0.75), 2.5, true)
		c.draw_line(mid, bob, Color(1, 1, 1, 0.75), 2.5, true)
		var rr: float = 20.0 + sin(clock * 6.0) * 4.0
		if phase == PH_BITE:
			rr = 34.0 + sin(clock * 16.0) * 7.0
		c.draw_arc(land_pos, rr, 0, TAU, 32,
			accent() if phase == PH_BITE else Color(1, 1, 1, 0.6), 4.0, true)
		# tangle warning ring closing in
		if tangle_t > 0.15:
			c.draw_arc(land_pos, 54.0, -PI / 2.0,
				-PI / 2.0 + clampf(tangle_t / 1.6, 0.0, 1.0) * TAU,
				36, Color(0.98, 0.40, 0.32), 7.0, true)
		draw_bobber(c, bob)
	draw_hud_pills(c)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func draw_village(c: Control) -> void:
	# morning sky, sun, village rooftops behind the pond
	c.draw_circle(Vector2(618, 108), 58.0, Color(1.0, 0.88, 0.55, 0.35))
	c.draw_circle(Vector2(618, 108), 40.0, Color(1.0, 0.90, 0.60))
	for i in 4:
		var cx: float = 70.0 + float(i) * 190.0 \
			+ sin(clock * 0.11 + float(i) * 2.0) * 12.0
		var cy: float = 58.0 + fmod(float(i) * 37.0, 44.0)
		c.draw_circle(Vector2(cx, cy), 30.0, Color(1, 1, 1, 0.55))
		c.draw_circle(Vector2(cx + 34, cy + 6), 23.0,
			Color(1, 1, 1, 0.55))
		c.draw_circle(Vector2(cx - 34, cy + 8), 21.0,
			Color(1, 1, 1, 0.55))
	# cottages with pitched roofs
	var houses: Array = [[52.0, 196.0, Color(0.96, 0.90, 0.78),
			Color(0.78, 0.36, 0.28)],
		[238.0, 176.0, Color(0.98, 0.94, 0.84),
			Color(0.62, 0.32, 0.30)],
		[424.0, 200.0, Color(0.94, 0.88, 0.76),
			Color(0.72, 0.40, 0.26)],
		[580.0, 182.0, Color(0.97, 0.92, 0.82),
			Color(0.66, 0.34, 0.32)]]
	for h_v in houses:
		var hx: float = float(h_v[0])
		var hy: float = float(h_v[1])
		var wall: Color = h_v[2]
		var roof: Color = h_v[3]
		c.draw_rect(Rect2(hx, hy, 118, 104), wall)
		c.draw_polygon(PackedVector2Array([
			Vector2(hx - 14, hy + 4), Vector2(hx + 59, hy - 52),
			Vector2(hx + 132, hy + 4)]), PackedColorArray([roof]))
		c.draw_rect(Rect2(hx + 44, hy + 48, 30, 56),
			Color(0.45, 0.30, 0.18))
		c.draw_rect(Rect2(hx + 12, hy + 26, 26, 26),
			Color(0.65, 0.85, 0.92))
		c.draw_rect(Rect2(hx + 80, hy + 26, 26, 26),
			Color(0.65, 0.85, 0.92))
		c.draw_rect(Rect2(hx + 84, hy - 44, 16, 34),
			Color(0.62, 0.48, 0.42))
	# trees between the cottages
	for i in 5:
		var tx: float = 196.0 + float(i) * 138.0
		c.draw_line(Vector2(tx, 306), Vector2(tx, 238),
			Color(0.42, 0.30, 0.18), 11.0, true)
		c.draw_circle(Vector2(tx, 214), 40.0, Color(0.24, 0.56, 0.30))
		c.draw_circle(Vector2(tx - 30, 238), 28.0,
			Color(0.30, 0.64, 0.34))
		c.draw_circle(Vector2(tx + 30, 238), 28.0,
			Color(0.27, 0.60, 0.32))
	# grassy bank
	c.draw_rect(Rect2(0, 292, 720, 42), Color(0.34, 0.66, 0.34))
	for i in 26:
		var gx: float = 14.0 + float(i) * 28.0
		c.draw_line(Vector2(gx, 330), Vector2(gx + 4, 308),
			Color(0.26, 0.56, 0.28), 4.0, true)

func draw_pond(c: Control) -> void:
	# the pond: sandy rim, teal water, sparkles, lily pads, reeds
	rrect(c, Rect2(20, 304, 680, 790), 90, Color(0.82, 0.74, 0.55))
	rrect(c, POND, 80, Color(0.16, 0.55, 0.62))
	rrect(c, Rect2(76, 362, 568, 674), 70, Color(0.20, 0.62, 0.68))
	for i in 30:
		var sx: float = 80.0 + fmod(float(i) * 173.0
			+ clock * (14.0 + fmod(float(i) * 7.0, 18.0)), 560.0)
		var sy: float = 380.0 + fmod(float(i) * 211.0, 640.0)
		c.draw_line(Vector2(sx, sy), Vector2(sx + 26, sy),
			Color(1, 1, 1, 0.28), 3.5, true)
	# lily pads with one pink flower
	var pads: Array = [Vector2(128, 452), Vector2(596, 512),
		Vector2(168, 884), Vector2(560, 928), Vector2(360, 420)]
	for idx in pads.size():
		var pp: Vector2 = pads[idx]
		var bob: float = sin(clock * 2.2 + float(idx) * 1.9) * 3.0
		c.draw_polygon(ellipse_pts(pp + Vector2(0, bob), 40.0, 17.0),
			PackedColorArray([Color(0.22, 0.62, 0.34)]))
		c.draw_line(pp + Vector2(0, bob), pp + Vector2(38, bob - 4),
			Color(0.16, 0.55, 0.62), 7.0, true)
		if idx == 1:
			for petal in 5:
				var a: float = float(petal) / 5.0 * TAU
				c.draw_circle(pp + Vector2(cos(a) * 11.0,
					sin(a) * 7.0 + bob - 8.0), 9.0,
					Color(0.98, 0.62, 0.78))
			c.draw_circle(pp + Vector2(0, bob - 8), 6.0, accent2())
	# reeds around the edges
	for i in 18:
		var rx: float = 44.0 + float(i) * 38.0
		var sway: float = sin(clock * 2.6 + float(i)) * 4.0
		c.draw_line(Vector2(rx, 352), Vector2(rx + sway, 300),
			Color(0.24, 0.58, 0.30), 5.0, true)
		if i % 3 == 0:
			c.draw_line(Vector2(rx + sway, 322),
				Vector2(rx + sway, 296), Color(0.45, 0.30, 0.16), 9.0, true)
	for i in 8:
		var ry: float = 420.0 + float(i) * 82.0
		c.draw_line(Vector2(46, ry + 40), Vector2(40, ry),
			Color(0.24, 0.58, 0.30), 5.0, true)
		c.draw_line(Vector2(674, ry + 40), Vector2(680, ry),
			Color(0.24, 0.58, 0.30), 5.0, true)

func draw_duck(c: Control, p: Vector2, sc: float, duckling: bool,
		head_dip: float) -> void:
	var body_col: Color = Color(1.0, 0.85, 0.35) if duckling \
		else Color(0.72, 0.58, 0.44)
	var wing_col: Color = Color(0.96, 0.76, 0.28) if duckling \
		else Color(0.58, 0.44, 0.32)
	var bob: float = sin(clock * 4.5 + p.x * 0.05) * 2.5
	var base: Vector2 = p + Vector2(0, bob)
	# wake ripples
	c.draw_arc(p + Vector2(0, 12.0 * sc), 30.0 * sc, 0.15 * PI,
		0.85 * PI, 20, Color(1, 1, 1, 0.45), 3.0, true)
	# tail, body, wing
	c.draw_polygon(PackedVector2Array([
		base + Vector2(-26, -2) * sc, base + Vector2(-42, -16) * sc,
		base + Vector2(-34, 6) * sc]), PackedColorArray([wing_col]))
	c.draw_polygon(ellipse_pts(base, 30.0 * sc, 19.0 * sc),
		PackedColorArray([body_col]))
	c.draw_polygon(ellipse_pts(base + Vector2(-4, 2) * sc,
		19.0 * sc, 11.0 * sc), PackedColorArray([wing_col]))
	if not duckling:
		# mother's speckled back and blue wing patch
		for i in 6:
			c.draw_circle(base + Vector2(
				(-18.0 + float(i) * 7.0) * sc,
				sin(float(i) * 2.4) * 6.0 * sc), 3.0 * sc,
				Color(0.50, 0.38, 0.27))
		c.draw_polygon(ellipse_pts(base + Vector2(-12, 4) * sc,
			10.0 * sc, 6.0 * sc),
			PackedColorArray([Color(0.30, 0.42, 0.78)]))
	# head with dip when eating, orange bill, eye
	var head: Vector2 = base + Vector2(28, -20 + head_dip * 22.0) * sc
	c.draw_line(base + Vector2(18, -8) * sc, head, body_col,
		13.0 * sc, true)
	c.draw_circle(head, 15.0 * sc, body_col)
	c.draw_polygon(PackedVector2Array([
		head + Vector2(10, -4) * sc, head + Vector2(30, 1) * sc,
		head + Vector2(10, 7) * sc]),
		PackedColorArray([Color(0.98, 0.58, 0.18)]))
	c.draw_circle(head + Vector2(5, -5) * sc, 3.2 * sc,
		Color(0.10, 0.08, 0.06))
	if duckling:
		c.draw_circle(head + Vector2(-3, -13) * sc, 5.0 * sc,
			body_col.lightened(0.15))

func draw_fish_shadow(c: Control, p: Vector2, size: float,
		seed: float) -> void:
	var wig: float = sin(clock * 6.0 + seed * 8.0) * size * 0.16
	var col := Color(0.07, 0.34, 0.40, 0.65)
	c.draw_polygon(ellipse_pts(p, size, size * 0.36),
		PackedColorArray([col]))
	c.draw_polygon(PackedVector2Array([
		p + Vector2(-size, 0),
		p + Vector2(-size * 1.5, -size * 0.42 + wig),
		p + Vector2(-size * 1.5, size * 0.42 + wig)]),
		PackedColorArray([col]))

func draw_bread(c: Control, p: Vector2, frac: float) -> void:
	var w: float = 56.0 * frac + 14.0
	var h: float = 44.0 * frac + 10.0
	rrect(c, Rect2(p.x - w / 2.0, p.y - h / 2.0, w, h), 16,
		Color(0.78, 0.54, 0.28))
	rrect(c, Rect2(p.x - w / 2.0 + 8, p.y - h / 2.0 + 8,
		w - 16.0, h - 16.0), 12, Color(0.98, 0.90, 0.72))
	c.draw_circle(p + Vector2(-10, -4), 3.5, Color(0.88, 0.78, 0.58))
	c.draw_circle(p + Vector2(9, 6), 3.0, Color(0.88, 0.78, 0.58))

func draw_bobber(c: Control, p: Vector2) -> void:
	c.draw_circle(p, 12.0, Color(0.95, 0.32, 0.28))
	c.draw_circle(p + Vector2(0, -7), 7.0, Color.WHITE)
	c.draw_line(p + Vector2(0, -12), p + Vector2(0, -24),
		Color(0.25, 0.20, 0.16), 4.0, true)

func draw_dock(c: Control) -> void:
	# wooden dock along the bottom, angler seated with rod + bread bag
	c.draw_rect(Rect2(0, 1084, 720, 196), Color(0.48, 0.34, 0.20))
	for i in 7:
		var py: float = 1096.0 + float(i) * 28.0
		c.draw_line(Vector2(0, py), Vector2(720, py),
			Color(0.38, 0.26, 0.15), 4.0, true)
	for i in 6:
		var px: float = 60.0 + float(i) * 124.0
		c.draw_line(Vector2(px, 1084), Vector2(px, 1280),
			Color(0.40, 0.28, 0.16, 0.6), 3.0, true)
	c.draw_rect(Rect2(0, 1084, 720, 14), Color(0.58, 0.42, 0.25))
	# bucket with the catch
	rrect(c, Rect2(448, 1152, 92, 84), 14, Color(0.30, 0.52, 0.66),
		Color(0.20, 0.38, 0.50), 4)
	c.draw_arc(Vector2(494, 1152), 40.0, PI, TAU, 22,
		Color(0.75, 0.78, 0.82), 5.0, true)
	for i in mini(caught, 4):
		var fp := Vector2(470.0 + float(i) * 17.0, 1150.0)
		c.draw_polygon(ellipse_pts(fp, 15.0, 7.0),
			PackedColorArray([Color(0.62, 0.82, 0.86)]))
		c.draw_polygon(PackedVector2Array([fp + Vector2(-14, 0),
			fp + Vector2(-24, -8), fp + Vector2(-24, 8)]),
			PackedColorArray([Color(0.62, 0.82, 0.86)]))
	# angler: seated, hat, rod to the tip
	var base := Vector2(196, 1136)
	c.draw_line(base + Vector2(-8, 44), base + Vector2(52, 62),
		Color(0.30, 0.36, 0.52), 22.0, true)
	c.draw_line(base + Vector2(6, 52), base + Vector2(64, 44),
		Color(0.34, 0.40, 0.56), 22.0, true)
	rrect(c, Rect2(base.x - 30, base.y - 52, 62, 104), 24,
		Color(0.86, 0.48, 0.24))
	c.draw_circle(base + Vector2(2, -84), 30.0,
		Color(0.96, 0.78, 0.60))
	c.draw_arc(base + Vector2(2, -92), 34.0, PI, TAU, 22,
		Color(0.92, 0.80, 0.48), 16.0, true)
	c.draw_rect(Rect2(base.x - 44, base.y - 100, 92, 12),
		Color(0.92, 0.80, 0.48))
	var tip: Vector2 = rod_tip()
	c.draw_line(base + Vector2(26, -18), tip, Color(0.32, 0.22, 0.14),
		7.0, true)
	c.draw_circle(hand_pos() + Vector2(-14, -30), 13.0,
		Color(0.96, 0.78, 0.60))
	c.draw_circle(base + Vector2(48, 6), 12.0, Color(0.20, 0.20, 0.24))
	c.draw_arc(base + Vector2(48, 6), 8.0, 0, TAU, 18, accent(), 4.0, true)
	# bread bag beside the angler
	rrect(c, Rect2(96, 1180, 72, 62), 14, Color(0.88, 0.80, 0.64),
		Color(0.66, 0.56, 0.40), 3)
	draw_bread(c, Vector2(132, 1178), 0.8)

func draw_hud_pills(c: Control) -> void:
	# quota fish + casts under the core HUD
	rrect(c, Rect2(24, 92, 252, 50), 24, Color(0, 0, 0, 0.58))
	for i in quota:
		var fp := Vector2(58.0 + float(i) * 42.0, 117.0)
		var col: Color = accent2() if i < caught \
			else Color(1, 1, 1, 0.35)
		c.draw_polygon(ellipse_pts(fp, 16.0, 8.0),
			PackedColorArray([col]))
		c.draw_polygon(PackedVector2Array([fp + Vector2(-15, 0),
			fp + Vector2(-25, -8), fp + Vector2(-25, 8)]),
			PackedColorArray([col]))
	rrect(c, Rect2(292, 92, 196, 50), 24, Color(0, 0, 0, 0.58))
	dtext(c, "Casts %d" % casts_left, Vector2(390, 117), 27, Color.WHITE)
	rrect(c, Rect2(504, 92, 192, 50), 24, Color(0, 0, 0, 0.58))
	dtext(c, "Bread %d" % bread_left, Vector2(600, 117), 27,
		accent2() if bread_left > 0 else Color(1.0, 0.60, 0.52))
	if msg_t > 0.0 and msg != "":
		var mw: float = minf(660.0, 90.0 + float(msg.length()) * 13.5)
		rrect(c, Rect2(360.0 - mw / 2.0, 156, mw, 50), 24,
			Color(0, 0, 0, 0.58))
		dtext(c, msg, Vector2(360, 181), 26, Color.WHITE)
	# bread button + duckling status, bottom row
	var br: Rect2 = bread_rect()
	var can_bread: bool = bread_left > 0 and not bread_active \
		and bread_fly_t < 0.0
	rrect(c, br, 28,
		Color(0.62, 0.40, 0.13) if can_bread
		else Color(0.42, 0.40, 0.38),
		Color(1.0, 0.92, 0.45) if bread_mode
		else Color(1, 1, 1, 0.40),
		5 if bread_mode else 2)
	draw_bread(c, br.position + Vector2(52, 44), 0.95)
	dtext(c, "BREAD ×%d" % bread_left,
		br.position + Vector2(196, 44), 34, Color.WHITE)
	var status: String = "Ducklings with mum"
	var status_col: Color = Color.WHITE
	if ducklings_distracted():
		status = "Ducklings busy eating!"
		status_col = Color(0.55, 1.0, 0.65)
	elif bread_active or bread_fly_t >= 0.0:
		status = "Rushing to the bread!"
		status_col = accent2()
	elif phase == PH_WAIT or phase == PH_BITE:
		if nearest_duckling(land_pos) < 90.0:
			status = "Ducklings on the bobber!"
			status_col = Color(1.0, 0.70, 0.60)
		else:
			status = "Ducklings coming..."
			status_col = Color(1.0, 0.85, 0.55)
	rrect(c, Rect2(346, 992, 348, 88), 28, Color(0, 0, 0, 0.58))
	dtext(c, status, Vector2(520, 1036), 26, status_col, false)
	if phase == PH_WAIT:
		rrect(c, Rect2(186, 926, 348, 48), 22, Color(0, 0, 0, 0.58))
		dtext(c, "Tap water to reel in", Vector2(360, 950), 26,
			Color.WHITE)

func selftest_step(_i: int) -> void:
	if ended:
		return
	# Bot: toss bread to the far corner first, cast to the opposite
	# side while the ducklings rush the bread, tap on the bite. If
	# ducklings crowd the bobber with no bread out, toss a slice;
	# with no bread left, reel in before the tangle.
	match phase:
		PH_BITE:
			press(_scene_off() + (land_pos))
		PH_WAIT:
			if nearest_duckling(land_pos) < 70.0 \
					and not bread_active and bread_fly_t < 0.0:
				if bread_left > 0:
					press(_scene_off() + (bread_rect().get_center()))
					press(_scene_off() + (Vector2(150, 440)))
				elif tangle_t > 0.9:
					press(_scene_off() + (land_pos))
		PH_AIM:
			if clock < bot_next:
				return
			if bot_stage == 0:
				if bread_left > 0 and not bread_active \
						and bread_fly_t < 0.0:
					press(_scene_off() + (bread_rect().get_center()))
					press(_scene_off() + (Vector2(160, 460)))
				bot_stage = 1
				bot_next = clock + 0.9
			else:
				var target := Vector2(540, 800)
				bot_next = clock + 3.0
				press(_scene_off() + (target))
				release(_scene_off() + (target))

# Menu motif (extracted verbatim from core draw_menu_art, "pondduckling" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# village pond panel: cottages behind, mother duck and
	# ducklings rushing a bread slice, bobber ignored at right
	var pdl_panel := Rect2(center + Vector2(-196, -158),
		Vector2(392, 316))
	rrect(c, pdl_panel, 30, Color(0.35, 0.62, 0.70))
	# cottages along the far bank
	var pdl_houses: Array = [[-176.0, Color(0.78, 0.36, 0.28)],
		[-62.0, Color(0.62, 0.32, 0.30)],
		[52.0, Color(0.72, 0.40, 0.26)]]
	for pdl_h in pdl_houses:
		var pdl_hx: float = float(pdl_h[0])
		var pdl_roof: Color = pdl_h[1]
		c.draw_rect(Rect2(center + Vector2(pdl_hx, -118),
			Vector2(104, 74)), Color(0.97, 0.92, 0.82))
		c.draw_polygon(PackedVector2Array([
			center + Vector2(pdl_hx - 10, -114),
			center + Vector2(pdl_hx + 52, -156),
			center + Vector2(pdl_hx + 114, -114)]),
			PackedColorArray([pdl_roof]))
		c.draw_rect(Rect2(center + Vector2(pdl_hx + 38, -84),
			Vector2(28, 40)), Color(0.45, 0.30, 0.18))
		c.draw_rect(Rect2(center + Vector2(pdl_hx + 10, -102),
			Vector2(22, 22)), Color(0.65, 0.85, 0.92))
		c.draw_rect(Rect2(center + Vector2(pdl_hx + 72, -102),
			Vector2(22, 22)), Color(0.65, 0.85, 0.92))
	c.draw_circle(center + Vector2(162, -128), 26.0,
		Color(1.0, 0.90, 0.60))
	# grassy bank, then the pond
	c.draw_rect(Rect2(center + Vector2(-196, -52),
		Vector2(392, 26)), Color(0.34, 0.66, 0.34))
	rrect(c, Rect2(center + Vector2(-188, -34),
		Vector2(376, 184)), 52, Color(0.82, 0.74, 0.55))
	rrect(c, Rect2(center + Vector2(-178, -26),
		Vector2(356, 168)), 46, Color(0.16, 0.55, 0.62))
	rrect(c, Rect2(center + Vector2(-150, -8),
		Vector2(300, 132)), 40, Color(0.20, 0.62, 0.68))
	for pdl_i in 8:
		var pdl_sx: float = -150.0 + fmod(
			float(pdl_i) * 83.0 + time_alive * 16.0, 300.0)
		var pdl_sy: float = 6.0 + fmod(float(pdl_i) * 47.0,
			110.0)
		c.draw_line(center + Vector2(pdl_sx, pdl_sy),
			center + Vector2(pdl_sx + 24, pdl_sy),
			Color(1, 1, 1, 0.30), 3.5, true)
	# lily pad with a pink flower
	var pdl_lily: Vector2 = center + Vector2(128, 108)
	var pdl_lpts := PackedVector2Array()
	for pdl_i2 in 28:
		var pdl_a: float = float(pdl_i2) / 28.0 * TAU
		pdl_lpts.append(pdl_lily + Vector2(cos(pdl_a) * 38.0,
			sin(pdl_a) * 16.0))
	c.draw_polygon(pdl_lpts,
		PackedColorArray([Color(0.22, 0.62, 0.34)]))
	for pdl_petal in 5:
		var pdl_pa: float = float(pdl_petal) / 5.0 * TAU
		c.draw_circle(pdl_lily + Vector2(cos(pdl_pa) * 10.0,
			sin(pdl_pa) * 6.0 - 8.0), 8.0,
			Color(0.98, 0.62, 0.78))
	c.draw_circle(pdl_lily + Vector2(0, -8), 5.5, accent2())
	# bread slice the ducklings are rushing
	var pdl_bread: Vector2 = center + Vector2(-104, 44) \
		+ Vector2(0, sin(time_alive * 4.0) * 3.0)
	c.draw_arc(pdl_bread, 42.0 + sin(time_alive * 5.0) * 5.0,
		0, TAU, 32, Color(1, 1, 1, 0.55), 4.0, true)
	rrect(c, Rect2(pdl_bread + Vector2(-30, -23),
		Vector2(60, 46)), 16, Color(0.78, 0.54, 0.28))
	rrect(c, Rect2(pdl_bread + Vector2(-22, -15),
		Vector2(44, 30)), 12, Color(0.98, 0.90, 0.72))
	# mother duck watching from behind
	var pdl_mum: Vector2 = center + Vector2(58, 6)
	c.draw_polygon(PackedVector2Array([
		pdl_mum + Vector2(-38, -3), pdl_mum + Vector2(-60, -22),
		pdl_mum + Vector2(-48, 8)]),
		PackedColorArray([Color(0.58, 0.44, 0.32)]))
	var pdl_mpts := PackedVector2Array()
	for pdl_i3 in 28:
		var pdl_a2: float = float(pdl_i3) / 28.0 * TAU
		pdl_mpts.append(pdl_mum + Vector2(cos(pdl_a2) * 44.0,
			sin(pdl_a2) * 27.0))
	c.draw_polygon(pdl_mpts,
		PackedColorArray([Color(0.72, 0.58, 0.44)]))
	var pdl_wpts := PackedVector2Array()
	for pdl_i4 in 24:
		var pdl_a3: float = float(pdl_i4) / 24.0 * TAU
		pdl_wpts.append(pdl_mum + Vector2(-6, 3)
			+ Vector2(cos(pdl_a3) * 27.0, sin(pdl_a3) * 15.0))
	c.draw_polygon(pdl_wpts,
		PackedColorArray([Color(0.58, 0.44, 0.32)]))
	var pdl_mhead: Vector2 = pdl_mum + Vector2(40, -28)
	c.draw_line(pdl_mum + Vector2(26, -12), pdl_mhead,
		Color(0.72, 0.58, 0.44), 18.0, true)
	c.draw_circle(pdl_mhead, 21.0, Color(0.72, 0.58, 0.44))
	c.draw_polygon(PackedVector2Array([
		pdl_mhead + Vector2(14, -5), pdl_mhead + Vector2(42, 1),
		pdl_mhead + Vector2(14, 9)]),
		PackedColorArray([Color(0.98, 0.58, 0.18)]))
	c.draw_circle(pdl_mhead + Vector2(7, -7), 4.5,
		Color(0.10, 0.08, 0.06))
	# three ducklings crowding the bread, heads dipping
	var pdl_ducks: Array = [Vector2(-150, 92), Vector2(-58, 96),
		Vector2(-104, 118)]
	for pdl_d in pdl_ducks.size():
		var pdl_dp: Vector2 = center + (pdl_ducks[pdl_d]
			as Vector2) + Vector2(0,
			sin(time_alive * 4.5 + float(pdl_d) * 2.1) * 3.0)
		var pdl_dip: float = sin(time_alive * 9.0
			+ float(pdl_d) * 2.4) * 9.0
		c.draw_polygon(PackedVector2Array([
			pdl_dp + Vector2(-24, -2), pdl_dp + Vector2(-38, -14),
			pdl_dp + Vector2(-30, 6)]),
			PackedColorArray([Color(0.96, 0.76, 0.28)]))
		var pdl_dpts := PackedVector2Array()
		for pdl_i5 in 28:
			var pdl_a4: float = float(pdl_i5) / 28.0 * TAU
			pdl_dpts.append(pdl_dp + Vector2(cos(pdl_a4) * 28.0,
				sin(pdl_a4) * 18.0))
		c.draw_polygon(pdl_dpts,
			PackedColorArray([Color(1.0, 0.85, 0.35)]))
		var pdl_head: Vector2 = pdl_dp \
			+ Vector2(26, -18 + pdl_dip)
		c.draw_line(pdl_dp + Vector2(16, -8), pdl_head,
			Color(1.0, 0.85, 0.35), 12.0, true)
		c.draw_circle(pdl_head, 14.0, Color(1.0, 0.85, 0.35))
		c.draw_polygon(PackedVector2Array([
			pdl_head + Vector2(9, -4), pdl_head + Vector2(27, 1),
			pdl_head + Vector2(9, 6)]),
			PackedColorArray([Color(0.98, 0.58, 0.18)]))
		c.draw_circle(pdl_head + Vector2(5, -5), 3.2,
			Color(0.10, 0.08, 0.06))
	# the ignored bobber, rippling quietly at the right
	var pdl_bob: Vector2 = center + Vector2(142, 52) \
		+ Vector2(0, sin(time_alive * 5.0) * 3.0)
	c.draw_arc(pdl_bob, 24.0 + sin(time_alive * 6.0) * 4.0,
		0, TAU, 28, Color(1, 1, 1, 0.60), 4.0, true)
	c.draw_circle(pdl_bob, 12.0, Color(0.95, 0.32, 0.28))
	c.draw_circle(pdl_bob + Vector2(0, -7), 7.0, Color.WHITE)
	c.draw_line(pdl_bob + Vector2(0, -12),
		pdl_bob + Vector2(0, -24), Color(0.25, 0.20, 0.16), 4.0, true)
	rrect(c, pdl_panel, 30, Color(0, 0, 0, 0),
		Color(0.30, 0.52, 0.58), 8)
