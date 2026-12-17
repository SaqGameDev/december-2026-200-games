# Harbour Night Fishing — your lamp is the bait. Drag the harbour lamp
# across the dark water and the fish school gathers in its lit patch;
# cast into the light and tap when one bites. Shallow sprats, mid-water
# mackerel and deep sea bass, with a golden koi for a crowded, centred
# cast. The lamp battery and the turning tide are both running down.
extends "res://scripts/core.gd"

const PH_READY := 0
const PH_SINK := 1
const PH_WAIT := 2
const PH_BITE := 3
const PH_RESOLVE := 4

const WATER_TOP := 196.0
const LIGHT_R := 158.0
const SPECIES := ["Sprat", "Mackerel", "Sea Bass", "Golden Koi"]
const SPECIES_PTS := [45, 90, 160, 320]
const ZONE_NAMES := ["SHALLOW", "MID-WATER", "DEEP"]

var phase: int = PH_READY
var phase_t: float = 0.0
var lamp_pos := Vector2(660, 440)
var lamp_target := Vector2(660, 440)
var battery: float = 100.0
var tide: float = 100.0
var quota: int = 5
var caught: int = 0
var fish: Array = []       # {p, v, seed, tier}
var gather: int = 0
var hook_pos := Vector2(-100, -100)
var bite_in: float = -1.0
var bite_fish: Dictionary = {}
var press_pos := Vector2.ZERO
var press_moved: bool = false
var pressing: bool = false
var msg: String = ""
var msg_t: float = 0.0
var pending_end: int = 0
var ripple_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Harbour Night Fishing",
		"subtitle": "Move the lamp. Gather the school.",
		"howto": "Fish gather where the light is. DRAG to move your harbour lamp across the dark water and watch the school drift into its lit patch — the longer the lamp stays put, the more fish crowd in.\n\nTAP in the light to cast your hook there. Casting into darkness catches nothing. When a fish bites, tap again fast to hook it.\n\nDepth decides the catch: sprats in the shallows, mackerel mid-water, sea bass in the deep — and a golden koi may rise for a cast into the centre of a crowded patch.\n\nYour lamp battery drains as it burns (dragging it costs extra, each catch tops it up a little) and the tide turns soon. Fill the quota before either runs out.",
		"hint": "Drag lamp, tap light to cast",
		"motif": "harbournight",
		"has_levels": true,
		"bg_top": Color(0.02, 0.07, 0.13), "bg_bot": Color(0.05, 0.17, 0.23),
		"accent": Color(1.0, 0.76, 0.30), "accent2": Color(0.37, 0.83, 0.77),
		"panel": Color(0.03, 0.10, 0.16, 0.94),
	}

func hud_text() -> String:
	return "Fish %d/%d  %ds" % [caught, quota, maxi(0, int(ceil(tide)))]

func _zone_of(y: float) -> int:
	if y < 360.0:
		return 0
	if y < 510.0:
		return 1
	return 2

func reset_game() -> void:
	phase = PH_READY
	phase_t = 0.0
	quota = 4 + mini(level, 5)
	caught = 0
	battery = 100.0
	tide = 105.0 - minf(float(level - 1) * 4.0, 24.0)
	lamp_pos = Vector2(660, 440)
	lamp_target = lamp_pos
	hook_pos = Vector2(-100, -100)
	bite_in = -1.0
	bite_fish = {}
	pressing = false
	msg = ""
	msg_t = 0.0
	pending_end = 0
	fish.clear()
	var r := RandomNumberGenerator.new()
	r.seed = 10300 + level * 97
	# a few fish already near the lamp so the first cast teaches the loop
	for i in 11:
		var p: Vector2
		if i < 4:
			p = lamp_pos + Vector2(r.randf_range(-110.0, 110.0), r.randf_range(-60.0, 60.0))
		else:
			p = Vector2(r.randf_range(240.0, 1200.0), r.randf_range(250.0, 660.0))
		fish.append({"p": p, "v": Vector2(r.randf_range(-24.0, 24.0), 0.0),
			"seed": r.randf() * TAU, "tier": r.randi_range(0, 2)})

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.4

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if phase == PH_BITE:
		_hook_fish()
		return
	pressing = true
	press_moved = false
	press_pos = pos

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not pressing:
		return
	if pos.distance_to(press_pos) > 26.0:
		press_moved = true
	if press_moved:
		lamp_target = Vector2(clampf(pos.x, 230.0, 1190.0),
			clampf(pos.y, 270.0, 620.0))

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not pressing:
		return
	pressing = false
	if not press_moved and phase == PH_READY:
		_cast(Vector2(clampf(pos.x, 210.0, 1210.0),
			clampf(pos.y, WATER_TOP + 46.0, 668.0)))

func _cast(target: Vector2) -> void:
	phase = PH_SINK
	phase_t = 0.0
	hook_pos = target
	bite_in = -1.0
	bite_fish = {}
	sfx("shoot", 1.2)

func _resolve(text: String) -> void:
	_set_msg(text)
	phase = PH_RESOLVE
	phase_t = 0.0
	if caught >= quota:
		pending_end = 1

func _hook_fish() -> void:
	if bite_fish.is_empty():
		return
	var zone := _zone_of(hook_pos.y)
	var tier := zone
	var centre := hook_pos.distance_to(lamp_pos) < 52.0
	if zone == 2 and centre and gather >= 6 and rng.randf() < 0.4:
		tier = 3
	caught += 1
	battery = minf(100.0, battery + 5.0)
	var pts: int = SPECIES_PTS[tier] + gather * 4
	var pop_y := clampf(hook_pos.y - 104.0, 240.0, 560.0)
	add_score(pts, Vector2(hook_pos.x, pop_y), accent())
	popup(Vector2(hook_pos.x, pop_y + 68.0), SPECIES[tier] + "!", Color.WHITE)
	sfx("collect", 0.9 + float(tier) * 0.12)
	buzz(45)
	burst(hook_pos, Color(0.85, 0.97, 1.0), 30, 320.0)
	burst(hook_pos + Vector2(0, -30), accent(), 14, 220.0)
	# the caught fish slips away and a fresh one enters from the dark
	bite_fish["p"] = Vector2(1240.0 if rng.randf() < 0.5 else 220.0,
		rng.randf_range(280.0, 640.0))
	bite_fish = {}
	_resolve("Caught! %d of %d" % [caught, quota])

func tick_game(delta: float) -> void:
	phase_t += delta
	if msg_t > 0.0:
		msg_t -= delta
	ripple_t += delta
	# lamp glides toward the drag target; moving burns extra battery
	var before := lamp_pos
	lamp_pos = lamp_pos.move_toward(lamp_target, 330.0 * delta)
	var moving := lamp_pos.distance_to(before) > 0.4
	battery -= delta * (0.62 + minf(float(level - 1) * 0.05, 0.3)
		+ (0.85 if moving else 0.0))
	tide -= delta
	_tick_fish(delta)
	match phase:
		PH_SINK:
			if phase_t >= 0.55:
				phase = PH_WAIT
				phase_t = 0.0
				sfx("bounce", 0.65)
				burst(hook_pos, Color(0.85, 0.97, 1.0), 12, 160.0)
				_plan_bite()
		PH_WAIT:
			if bite_in > 0.0:
				bite_in -= delta
				if bite_in <= 0.0:
					phase = PH_BITE
					phase_t = 0.0
					sfx("pop", 1.25)
					buzz(50)
					burst(hook_pos, Color(1, 1, 1), 18, 240.0)
					popup(Vector2(hook_pos.x - 150.0, clampf(hook_pos.y - 170.0, 220.0, 520.0)),
						"BITE! TAP!", accent())
			elif phase_t > 2.6:
				sfx("fail", 0.9)
				if hook_pos.distance_to(lamp_pos) > LIGHT_R:
					_resolve("Too dark — cast in the light")
				else:
					_resolve("No fish here — let them gather")
		PH_BITE:
			if phase_t > 0.85:
				sfx("fail", 1.1)
				bite_fish = {}
				_resolve("It slipped the hook!")
		PH_RESOLVE:
			if phase_t > 0.95:
				if pending_end == 1:
					var bonus := int(battery) + int(tide)
					add_score(bonus, Vector2(640.0, 300.0), accent2())
					game_over(true, "Quota filled under the lamp!")
				else:
					phase = PH_READY
					hook_pos = Vector2(-100, -100)
	if phase != PH_RESOLVE and pending_end == 0:
		if battery <= 0.0:
			game_over(false, "The lamp died — %d of %d fish" % [caught, quota])
		elif tide <= 0.0:
			game_over(false, "The tide turned — %d of %d fish" % [caught, quota])

func _plan_bite() -> void:
	# only a hook inside the lit patch, near gathered fish, gets a bite
	if hook_pos.distance_to(lamp_pos) > LIGHT_R:
		return
	var best: Dictionary = {}
	var best_d := 150.0
	for f in fish:
		var d: float = (f["p"] as Vector2).distance_to(hook_pos)
		if d < best_d:
			best_d = d
			best = f
	if not best.is_empty():
		bite_fish = best
		bite_in = clampf(1.35 - float(gather) * 0.11, 0.45, 1.35)

func _tick_fish(delta: float) -> void:
	gather = 0
	for f in fish:
		var p: Vector2 = f["p"]
		var v: Vector2 = f["v"]
		var seed := float(f["seed"])
		var d := p.distance_to(lamp_pos)
		if d < LIGHT_R:
			gather += 1
		# light pulls: fish within reach steer for a slot in the patch
		var slot := lamp_pos + Vector2(cos(seed + time_alive * 0.35),
			sin(seed + time_alive * 0.35) * 0.55) * (42.0 + fmod(seed * 37.0, 74.0))
		var want := Vector2.ZERO
		if d < 470.0:
			var pull := clampf(1.15 - d / 470.0, 0.0, 1.0)
			want = (slot - p).normalized() * lerpf(26.0, 118.0, pull)
		else:
			want = Vector2(sin(time_alive * 0.4 + seed) * 30.0,
				cos(time_alive * 0.31 + seed) * 12.0)
		v = v.lerp(want, clampf(delta * 1.6, 0.0, 1.0))
		p += v * delta
		p.x = clampf(p.x, 205.0, 1245.0)
		p.y = clampf(p.y, WATER_TOP + 34.0, 684.0)
		f["p"] = p
		f["v"] = v

# ------------------------------------------------------------------ drawing
func _ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 40:
		var a := float(i) / 40.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _fish_shape(c: Control, p: Vector2, size: float, col: Color, flip: float, wiggle: float) -> void:
	var pts := PackedVector2Array()
	for i in 17:
		var a := float(i) / 16.0 * TAU
		pts.append(p + Vector2(cos(a) * size, sin(a) * size * 0.40) * Vector2(flip, 1.0))
	c.draw_polygon(pts, PackedColorArray([col]))
	var tail := p + Vector2(-size * flip, sin(wiggle) * size * 0.16)
	c.draw_polygon(PackedVector2Array([tail,
		tail + Vector2(-size * 0.55 * flip, -size * 0.42),
		tail + Vector2(-size * 0.55 * flip, size * 0.42)]), PackedColorArray([col]))
	c.draw_circle(p + Vector2(size * 0.55 * flip, -size * 0.10), size * 0.10,
		Color(0.04, 0.08, 0.12))

# Patch Pass 4 viewport: fixed base-size scene centred on wide/
# tall/tablet screens. draw_game draws at +_scene_off(),
# press/drag/release subtract it, and burst/popup positions
# (scene coords) gain it here. Strict no-op at base size,
# where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	var w := 1280.0  # fixed scene width, Patch Pass 4 viewport
	var h := 720.0  # fixed scene height, Patch Pass 4 viewport
	# night sky, stars, moon
	for i in 46:
		var sx := fmod(float(i) * 173.3, w)
		var sy := 14.0 + fmod(float(i) * 61.7, 150.0)
		var tw := 0.3 + 0.55 * (0.5 + 0.5 * sin(time_alive * 2.0 + float(i) * 1.7))
		c.draw_circle(Vector2(sx, sy), 2.2, Color(1, 1, 1, tw))
	c.draw_circle(Vector2(1152, 74), 34.0, Color(0.96, 0.93, 0.80))
	c.draw_circle(Vector2(1168, 62), 29.0, Color(0.02, 0.07, 0.13))
	# harbour skyline + moored boats
	var sky := Color(0.03, 0.08, 0.14)
	for i in 9:
		var bx := 210.0 + float(i) * 118.0
		var bh := 52.0 + fmod(float(i) * 47.0, 62.0)
		c.draw_rect(Rect2(bx, WATER_TOP - bh, 92, bh), sky)
		for k in 4:
			if (i * 4 + k) % 3 != 0:
				c.draw_rect(Rect2(bx + 12.0 + float(k % 2) * 38.0,
					WATER_TOP - bh + 12.0 + float(k / 2) * 26.0, 13, 16),
					Color(1.0, 0.78, 0.40, 0.85))
	for i in 3:
		var boat := Vector2(330.0 + float(i) * 360.0, WATER_TOP + 6.0)
		c.draw_polygon(PackedVector2Array([boat + Vector2(-64, 0), boat + Vector2(64, 0),
			boat + Vector2(42, 26), boat + Vector2(-42, 26)]),
			PackedColorArray([Color(0.05, 0.11, 0.17)]))
		c.draw_line(boat + Vector2(0, 0), boat + Vector2(0, -72), Color(0.10, 0.16, 0.22), 5.0, true)
		c.draw_circle(boat + Vector2(0, -76), 5.0, accent())
	# water with depth bands
	var bands := [Color(0.05, 0.20, 0.28), Color(0.04, 0.16, 0.25), Color(0.03, 0.11, 0.20)]
	var band_y := [WATER_TOP, 360.0, 510.0, h]
	for i in 3:
		c.draw_rect(Rect2(-ox(), band_y[i], w + 2.0 * ox(), band_y[i + 1] - band_y[i] + (oy() if i == 2 else 0.0)), bands[i])  # stretch bands to edges
		rrect(c, Rect2(w - 190, (band_y[i] + band_y[i + 1]) / 2.0 - 21.0, 178, 42),
			21, Color(0, 0, 0, 0.55))
		dtext(c, ZONE_NAMES[i], Vector2(w - 101, (band_y[i] + band_y[i + 1]) / 2.0),
			25, Color(1, 1, 1, 0.95))
	# gentle wave glints
	for i in 40:
		var wy := WATER_TOP + 18.0 + fmod(float(i) * 67.9, h - WATER_TOP - 36.0)
		var wx := fmod(float(i) * 211.7 + time_alive * 14.0, w + 60.0) - 30.0
		c.draw_line(Vector2(wx, wy), Vector2(wx + 26.0, wy), Color(1, 1, 1, 0.10), 3.0, true)
	# the lit patch
	var flick := 0.94 + 0.06 * sin(time_alive * 7.0)
	for k in 4:
		var rr := LIGHT_R * (1.18 - float(k) * 0.24) * flick
		c.draw_polygon(_ellipse_pts(lamp_pos, rr, rr * 0.62),
			PackedColorArray([Color(1.0, 0.76, 0.34, 0.055 + float(k) * 0.045)]))
	c.draw_polyline(_ellipse_pts(lamp_pos, LIGHT_R, LIGHT_R * 0.62)
		+ PackedVector2Array([lamp_pos + Vector2(LIGHT_R, 0)]),
		Color(1.0, 0.80, 0.40, 0.45), 3.0, true)
	# fish: bright in the light, faint shadows outside it
	for f in fish:
		var p: Vector2 = f["p"]
		var v: Vector2 = f["v"]
		var seed := float(f["seed"])
		var lit := clampf(1.15 - p.distance_to(lamp_pos) / (LIGHT_R * 1.25), 0.0, 1.0)
		var size := 21.0 + float(int(f["tier"])) * 6.0
		var col := Color(0.30, 0.55, 0.62).lerp(Color(0.95, 0.72, 0.38), lit)
		col.a = 0.16 + lit * 0.84
		_fish_shape(c, p, size, col, 1.0 if v.x >= 0.0 else -1.0,
			time_alive * 7.0 + seed)
	# pier + angler on the left
	c.draw_rect(Rect2(0, 470, 196, 26), Color(0.30, 0.21, 0.13))
	for i in 5:
		c.draw_rect(Rect2(18.0 + float(i) * 38.0, 496, 14, 224.0 + oy()), Color(0.22, 0.15, 0.09))
		c.draw_line(Vector2(float(i) * 40.0, 470), Vector2(float(i) * 40.0, 496),
			Color(0.18, 0.12, 0.07), 3.0, true)
	var base := Vector2(104, 392)
	rrect(c, Rect2(base.x - 25, base.y - 4, 50, 84), 19, Color(0.85, 0.45, 0.18))
	c.draw_circle(base + Vector2(0, -32), 26.0, Color(0.96, 0.78, 0.60))
	c.draw_arc(base + Vector2(0, -38), 29.0, PI, TAU, 20, Color(0.14, 0.32, 0.48), 13.0, true)
	var tip := Vector2(238, 300)
	if phase == PH_BITE:
		tip += Vector2(0, 16)
	c.draw_line(base + Vector2(16, 24), tip, Color(0.35, 0.24, 0.14), 7.0, true)
	c.draw_circle(base + Vector2(32, 32), 11.0, Color(0.96, 0.78, 0.60))
	# bucket of caught fish
	c.draw_polygon(PackedVector2Array([Vector2(24, 428), Vector2(76, 428),
		Vector2(68, 470), Vector2(32, 470)]), PackedColorArray([Color(0.42, 0.48, 0.55)]))
	for i in mini(caught, 5):
		_fish_shape(c, Vector2(38.0 + float(i) * 7.0, 424.0), 13.0, accent2(), 1.0,
			time_alive * 5.0 + float(i))
	# line + hook
	if phase != PH_READY:
		var mid := (tip + hook_pos) / 2.0 + Vector2(0, 30)
		c.draw_line(tip, mid, Color(1, 1, 1, 0.7), 2.5, true)
		c.draw_line(mid, hook_pos, Color(1, 1, 1, 0.7), 2.5, true)
		var rr := 15.0 + sin(time_alive * 6.0) * 3.0
		if phase == PH_BITE:
			rr = 26.0 + sin(time_alive * 16.0) * 6.0
		c.draw_arc(hook_pos, rr, 0, TAU, 28,
			accent() if phase == PH_BITE else Color(1, 1, 1, 0.55), 4.0, true)
		c.draw_circle(hook_pos, 9.0, Color(0.95, 0.30, 0.28))
		c.draw_circle(hook_pos + Vector2(0, -5), 5.5, Color.WHITE)
	# the lamp itself: buoy, cage and flame, riding the patch centre
	var bob := sin(time_alive * 2.1) * 4.0
	var lp := lamp_pos + Vector2(0, -64.0 + bob)
	c.draw_line(lp + Vector2(0, 26), lamp_pos + Vector2(0, 6),
		Color(0.55, 0.42, 0.24), 4.0, true)
	c.draw_polygon(_ellipse_pts(lamp_pos + Vector2(0, 8), 44.0, 13.0),
		PackedColorArray([Color(0.55, 0.30, 0.16)]))
	c.draw_circle(lp, 40.0, Color(1.0, 0.78, 0.36, 0.30))
	rrect(c, Rect2(lp.x - 21, lp.y - 30, 42, 56), 12, Color(0.16, 0.13, 0.10),
		accent(), 3)
	var fl := 1.0 + sin(time_alive * 9.0) * 0.14
	c.draw_circle(lp + Vector2(0, 2), 15.0 * fl, Color(1.0, 0.84, 0.42))
	c.draw_circle(lp + Vector2(0, 6), 8.0 * fl, Color(1.0, 0.96, 0.80))
	c.draw_arc(lp + Vector2(0, -32), 13.0, PI, TAU, 16, accent(), 4.0, true)
	# quota + battery + gather pills under the HUD
	rrect(c, Rect2(24, 92, 330, 48), 22, Color(0, 0, 0, 0.45))
	for i in quota:
		_fish_shape(c, Vector2(60.0 + float(i) * 42.0, 116.0), 16.0,
			accent() if i < caught else Color(1, 1, 1, 0.35), 1.0, time_alive * 4.0)
	rrect(c, Rect2(374, 92, 300, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "LAMP", Vector2(424, 116), 26, Color.WHITE)
	rrect(c, Rect2(472, 104, 184, 24), 12, Color(1, 1, 1, 0.20))
	var bcol := accent()
	if battery < 28.0:
		bcol = Color(0.95, 0.38, 0.32)
	rrect(c, Rect2(472, 104, 184.0 * clampf(battery / 100.0, 0.0, 1.0), 24), 12, bcol)
	rrect(c, Rect2(694, 92, 252, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "In light: %d" % gather, Vector2(820, 116), 27,
		accent2() if gather >= 6 else Color.WHITE)
	if msg_t > 0.0 and msg != "":
		var mw := minf(640.0, 60.0 + float(msg.length()) * 15.0)
		rrect(c, Rect2(w / 2.0 - mw / 2.0, 150, mw, 48), 22, Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(w / 2.0, 174), 26, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(i: int) -> void:
	match phase:
		PH_READY:
			# park the lamp deep, let the school gather, then cast centre
			var deep := Vector2(790, 548)
			if lamp_pos.distance_to(deep) > 30.0:
				press(_scene_off() + (lamp_pos))
				drag(_scene_off() + (deep), Vector2.ZERO)
				release(_scene_off() + (deep))
			elif gather >= 4 or i > 150:
				press(_scene_off() + (lamp_pos))
				release(_scene_off() + (lamp_pos))
		PH_BITE:
			press(_scene_off() + (hook_pos))

# Menu motif (extracted verbatim from core draw_menu_art, "harbournight" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# dark harbour: lit patch on the water, lamp buoy above
	# it, fish gathered in the light, skyline + moon behind
	for hnf_k in 18:
		var hnf_sx: float = -160.0 + float((hnf_k * 61) % 320)
		var hnf_sy: float = -138.0 + float((hnf_k * 37) % 92)
		var hnf_tw: float = 0.3 + 0.6 * (0.5 + 0.5 * sin(time_alive * 2.2 + float(hnf_k) * 1.6))
		c.draw_circle(center + Vector2(hnf_sx, hnf_sy), 2.3, Color(1, 1, 1, hnf_tw))
	var hnf_moon := center + Vector2(128, -104)
	c.draw_circle(hnf_moon, 27.0, Color(0.96, 0.93, 0.80))
	c.draw_circle(hnf_moon + Vector2(13, -8), 23.0, Color(0.03, 0.08, 0.15))
	# skyline with lit windows
	for hnf_k in 6:
		var hnf_bx: float = -168.0 + float(hnf_k) * 58.0
		var hnf_bh: float = 34.0 + float((hnf_k * 29) % 40)
		c.draw_rect(Rect2(center + Vector2(hnf_bx, -18.0 - hnf_bh), Vector2(48, hnf_bh)), Color(0.04, 0.09, 0.15))
		for hnf_w in 3:
			if (hnf_k * 3 + hnf_w) % 3 != 0:
				c.draw_rect(Rect2(center + Vector2(hnf_bx + 8.0 + float(hnf_w % 2) * 22.0, -12.0 - hnf_bh + float(hnf_w / 2) * 18.0), Vector2(9, 11)), Color(1.0, 0.78, 0.40, 0.9))
	# water
	c.draw_rect(Rect2(center + Vector2(-176, -18), Vector2(352, 168)), Color(0.04, 0.15, 0.23))
	for hnf_k in 14:
		var hnf_wx: float = -160.0 + float((hnf_k * 83) % 300)
		var hnf_wy: float = 6.0 + float((hnf_k * 47) % 128)
		c.draw_line(center + Vector2(hnf_wx, hnf_wy), center + Vector2(hnf_wx + 24.0, hnf_wy), Color(1, 1, 1, 0.12), 3.0, true)
	# lit patch, gently flickering
	var hnf_patch := center + Vector2(6, 78)
	var hnf_fl: float = 0.95 + 0.05 * sin(time_alive * 7.0)
	for hnf_k in 4:
		var hnf_rr: float = (128.0 - float(hnf_k) * 27.0) * hnf_fl
		var hnf_pts := PackedVector2Array()
		for hnf_a in 36:
			var hnf_ang: float = float(hnf_a) / 36.0 * TAU
			hnf_pts.append(hnf_patch + Vector2(cos(hnf_ang) * hnf_rr, sin(hnf_ang) * hnf_rr * 0.55))
		c.draw_polygon(hnf_pts, PackedColorArray([Color(1.0, 0.76, 0.34, 0.07 + float(hnf_k) * 0.06)]))
	# fish gathered in the light, one shadow outside it
	for hnf_k in 6:
		var hnf_fx: float = -84.0 + float((hnf_k * 41) % 176)
		var hnf_fy: float = 48.0 + float((hnf_k * 29) % 62)
		var hnf_fp := center + Vector2(hnf_fx + sin(time_alive * 1.4 + float(hnf_k) * 2.0) * 7.0, hnf_fy)
		var hnf_fs: float = 17.0 + float(hnf_k % 3) * 5.0
		var hnf_fc: Color = Color(0.95, 0.72, 0.38) if hnf_k < 5 else Color(0.30, 0.50, 0.58, 0.35)
		var hnf_body := PackedVector2Array()
		for hnf_a in 15:
			var hnf_ang2: float = float(hnf_a) / 14.0 * TAU
			hnf_body.append(hnf_fp + Vector2(cos(hnf_ang2) * hnf_fs, sin(hnf_ang2) * hnf_fs * 0.4))
		c.draw_polygon(hnf_body, PackedColorArray([hnf_fc]))
		c.draw_polygon(PackedVector2Array([hnf_fp + Vector2(-hnf_fs, 0), hnf_fp + Vector2(-hnf_fs * 1.55, -hnf_fs * 0.42), hnf_fp + Vector2(-hnf_fs * 1.55, hnf_fs * 0.42)]), PackedColorArray([hnf_fc]))
		c.draw_circle(hnf_fp + Vector2(hnf_fs * 0.55, -hnf_fs * 0.1), 2.6, Color(0.04, 0.08, 0.12))
	# lamp buoy riding above the patch
	var hnf_lp := center + Vector2(6, 6 + sin(time_alive * 2.1) * 4.0)
	c.draw_line(hnf_lp + Vector2(0, 24), hnf_patch + Vector2(0, -8), Color(0.55, 0.42, 0.24), 4.0, true)
	var hnf_buoy := PackedVector2Array()
	for hnf_a in 28:
		var hnf_ang3: float = float(hnf_a) / 28.0 * TAU
		hnf_buoy.append(hnf_patch + Vector2(cos(hnf_ang3) * 42.0, sin(hnf_ang3) * 12.0))
	c.draw_polygon(hnf_buoy, PackedColorArray([Color(0.55, 0.30, 0.16)]))
	c.draw_circle(hnf_lp, 44.0, Color(1.0, 0.78, 0.36, 0.28))
	rrect(c, Rect2(hnf_lp + Vector2(-22, -32), Vector2(44, 58)), 12, Color(0.16, 0.13, 0.10), accent(), 3)
	var hnf_flame: float = 1.0 + sin(time_alive * 9.0) * 0.14
	c.draw_circle(hnf_lp + Vector2(0, 2), 16.0 * hnf_flame, Color(1.0, 0.84, 0.42))
	c.draw_circle(hnf_lp + Vector2(0, 6), 8.5 * hnf_flame, Color(1.0, 0.96, 0.80))
	c.draw_arc(hnf_lp + Vector2(0, -34), 13.0, PI, TAU, 16, accent(), 4.0, true)
	# pier posts at the left
	c.draw_rect(Rect2(center + Vector2(-176, 44), Vector2(74, 14)), Color(0.30, 0.21, 0.13))
	for hnf_k in 3:
		c.draw_rect(Rect2(center + Vector2(-168.0 + float(hnf_k) * 26.0, 58), Vector2(11, 92)), Color(0.22, 0.15, 0.09))
