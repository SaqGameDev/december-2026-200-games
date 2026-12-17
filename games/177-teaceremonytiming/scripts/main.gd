# Tea Ceremony Timing — one guest, one cup, two timings in sequence.
# Stage one: the kettle temperature sweeps up and down; tap POUR inside
# the guest's temperature band for their tea. Stage two: the cup steeps
# and deepens in colour; tap SERVE inside the steep window. The guest
# rates the cup, and that rating feeds the room's calmness: serene cups
# bank calm, harsh cups drain it, and calm can be spent on a BREATHE
# pause that freezes every patience meter. Distinct from the grill /
# skillet / oven / sushi / noodle / campfire timers: nothing cooks in
# parallel here — it is a single sequential ceremony with a calmness
# economy, and a scalded pour caps how good the cup can ever be.
extends "res://scripts/core.gd"

const STAGE_HEAT := 0
const STAGE_STEEP := 1
const TEAS: Array = [
	{"name": "WHITE", "centre": 72.0, "steep": 3.6,
		"col": Color(0.92, 0.82, 0.55), "deep": Color(0.78, 0.58, 0.28)},
	{"name": "GREEN", "centre": 78.0, "steep": 3.0,
		"col": Color(0.72, 0.85, 0.45), "deep": Color(0.42, 0.62, 0.22)},
	{"name": "HERBAL", "centre": 88.0, "steep": 4.2,
		"col": Color(0.95, 0.62, 0.35), "deep": Color(0.72, 0.34, 0.16)},
	{"name": "BLACK", "centre": 96.0, "steep": 3.4,
		"col": Color(0.85, 0.52, 0.24), "deep": Color(0.45, 0.22, 0.10)},
]
const SKINS: Array = [Color(0.96, 0.78, 0.60), Color(0.82, 0.60, 0.42),
	Color(0.62, 0.42, 0.28), Color(0.98, 0.84, 0.68)]
const ROBES: Array = [Color(0.55, 0.30, 0.55), Color(0.25, 0.45, 0.65),
	Color(0.72, 0.38, 0.28), Color(0.30, 0.58, 0.42),
	Color(0.85, 0.62, 0.25), Color(0.45, 0.35, 0.70)]

var guests: Array = []      # front guest is guests[0]
var stage: int = STAGE_HEAT
var temp: float = 58.0      # kettle temperature, sweeps 40..105
var temp_dir: float = 1.0
var pour_temp: float = 0.0
var steep_t: float = 0.0
var served: int = 0
var target_served: int = 8
var strikes: int = 0
var combo: int = 0
var calm: float = 50.0      # 0..100, the ceremony economy
var breathe_t: float = 0.0
var time_left: float = 120.0
var clock: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var ended: bool = false
var steam: Array = []
var steam_t: float = 0.0
var pour_anim: float = 0.0
var bot_next: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Tea Ceremony Timing",
		"subtitle": "Pour at the right heat. Steep in peace.",
		"howto": "Each guest asks for one tea, brewed in two timings. First the kettle temperature sweeps up and down — tap POUR while the needle sits inside the guest's temperature band. Too hot scalds the leaves and caps the cup; too cool leaves it flat.\n\nThen the cup steeps and deepens in colour — tap SERVE inside the steep window. Early is weak, late is bitter. The guest rates every cup, and the rating moves the room's CALM meter: serene cups bank calm, harsh cups drain it.\n\nSpend 25 calm on BREATHE to freeze every patience meter for a few seconds. If calm hits zero, patience drains twice as fast until you earn it back. Guests only accept a pleasant cup or better — flat and harsh cups are sent back to brew again, and do not count. Serve the target number of guests before closing; three guests walking out ends the ceremony.",
		"hint": "Tap pour, then tap to serve",
		"motif": "teaceremony",
		"has_levels": true,
		"bg_top": Color(0.09, 0.21, 0.17), "bg_bot": Color(0.18, 0.35, 0.26),
		"accent": Color(0.91, 0.70, 0.29), "accent2": Color(0.66, 0.84, 0.63),
		"panel": Color(0.08, 0.18, 0.14, 0.94),
	}

func hud_text() -> String:
	return "Cups %d/%d Calm %d" % [served, target_served, int(calm)]

func _band_half() -> float:
	return maxf(2.6, 4.2 - float(level - 1) * 0.35)

func _steep_half() -> float:
	return maxf(0.34, 0.58 - float(level - 1) * 0.05)

func _sweep_speed() -> float:
	var sp := 29.0 + float(mini(level, 6)) * 2.2
	if breathe_t > 0.0:
		sp *= 0.72
	return sp

func _make_guest(tea_idx: int) -> Dictionary:
	var pat := maxf(19.0, 27.0 - float(level - 1) * 1.1)
	return {"tea": tea_idx, "pat": pat, "max_pat": pat,
		"face": rng.randi_range(0, 3), "robe": rng.randi_range(0, 5),
		"pop": 0.0, "mood": 0.75}

func _random_tea() -> int:
	# Later levels unlock the hotter, fussier teas more often.
	var pool := 2 + mini(level, 2)
	return rng.randi_range(0, pool - 1)

func reset_game() -> void:
	guests.clear()
	guests.append(_make_guest(1))            # first guest: GREEN
	guests.append(_make_guest(_random_tea()))
	guests.append(_make_guest(_random_tea()))
	stage = STAGE_HEAT
	temp = 58.0
	temp_dir = 1.0
	pour_temp = 0.0
	steep_t = 0.0
	served = 0
	target_served = 7 + mini(level, 3)
	strikes = 0
	combo = 0
	calm = 50.0
	breathe_t = 0.0
	time_left = 120.0
	clock = 0.0
	msg = ""
	msg_t = 0.0
	ended = false
	steam.clear()
	pour_anim = 0.0
	bot_next = 0.0

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.8

func _action_rect() -> Rect2:
	return Rect2(70, 985, 380, 104)

func _breathe_rect() -> Rect2:
	return Rect2(470, 985, 180, 104)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if ended or guests.is_empty():
		return
	if _breathe_rect().has_point(pos):
		_breathe()
		return
	# The whole ceremony table is the timing button.
	if pos.y > 140.0:
		_tap_action()

func _breathe() -> void:
	if breathe_t > 0.0:
		return
	if calm < 25.0:
		sfx("tap", 0.6)
		popup(Vector2(360, 396), "Need 25 calm",
			Color(0.45, 0.20, 0.14))
		return
	calm -= 25.0
	breathe_t = 5.0
	sfx("success", 0.8)
	burst(Vector2(360, 560), accent2(), 22, 200.0)
	popup(Vector2(360, 396), "Breathe...", Color(0.14, 0.38, 0.26))
	_set_msg("The room breathes — patience frozen")
	_update_hud()

func _tap_action() -> void:
	if stage == STAGE_HEAT:
		pour_temp = temp
		stage = STAGE_STEEP
		steep_t = 0.0
		pour_anim = 0.7
		var tea: Dictionary = TEAS[int(guests[0]["tea"])]
		var err := absf(pour_temp - float(tea["centre"]))
		sfx("pop", 1.15 if err <= _band_half() else 0.8)
		buzz(25)
		burst(Vector2(360, 620), Color(0.95, 0.88, 0.70), 14, 170.0)
		if err <= _band_half() * 0.45:
			_set_msg("Perfect heat — now steep it")
		elif pour_temp > float(tea["centre"]) + _band_half():
			_set_msg("Scalding! The leaves are hurt")
		elif pour_temp < float(tea["centre"]) - _band_half():
			_set_msg("Too cool — a flat cup brews")
		else:
			_set_msg("Good heat — watch the steep")
	else:
		_serve()

func _serve() -> void:
	var g: Dictionary = guests[0]
	var tea: Dictionary = TEAS[int(g["tea"])]
	var centre := float(tea["centre"])
	var temp_err := absf(pour_temp - centre)
	# Temperature score 0..50, steep score 0..50. A scalded pour
	# (over the band) caps the temperature half hard.
	var temp_score := 50.0 * clampf(
		1.0 - temp_err / (_band_half() * 3.2), 0.0, 1.0)
	if pour_temp > centre + _band_half():
		temp_score = minf(temp_score, 16.0)
	var steep_err := absf(steep_t - float(tea["steep"]))
	var steep_score := 50.0 * clampf(
		1.0 - steep_err / (_steep_half() * 3.4), 0.0, 1.0)
	var rating := int(round(temp_score + steep_score))
	var label := "Harsh"
	var calm_delta := -10.0
	if rating >= 85:
		label = "Serene"
		calm_delta = 18.0
	elif rating >= 65:
		label = "Pleasant"
		calm_delta = 10.0
	elif rating >= 45:
		label = "Flat"
		calm_delta = 2.0
	if rating >= 65:
		combo += 1
	else:
		combo = 0
	calm = clampf(calm + calm_delta, 0.0, 100.0)
	# Patch 14: only a pleasant-or-better cup counts. Before,
	# every cup counted, so double-tapping pour/serve won in
	# ~1.3s with harsh cups. A sent-back cup earns no score
	# and the guest stays to be brewed for again.
	var accepted := rating >= 65
	if accepted:
		served += 1
	var pts := 40 + rating + int(float(g["pat"]) * 0.8) \
		+ mini(combo - 1, 5) * 10
	# Popups centre-clamped, 64px apart, dark on the cream card.
	if accepted:
		add_score(pts, Vector2(360, 268), Color(0.16, 0.38, 0.24))
	popup(Vector2(360, 332), "%s cup! %d%s" % [label, rating,
		"" if accepted else " — sent back"],
		Color(0.50, 0.32, 0.08) if rating >= 65
		else Color(0.55, 0.22, 0.16))
	burst(Vector2(360, 620), accent() if rating >= 65 else accent2(),
		26, 260.0)
	sfx("collect" if rating >= 65 else "fail",
		0.9 + float(rating) / 220.0)
	buzz(45 if rating >= 65 else 70)
	if rating < 45:
		do_shake(5.0)
	if accepted:
		guests.pop_front()
		guests.append(_make_guest(_random_tea()))
	stage = STAGE_HEAT
	steep_t = 0.0
	_update_hud()
	if accepted and served >= target_served:
		ended = true
		add_score(int(time_left) * 2 + int(calm))
		game_over(true,
			"The room is serene — %d cups served." % served)
	elif accepted:
		_set_msg("%s — calm %s%d" % [label,
			"+" if calm_delta >= 0.0 else "", int(calm_delta)])
	else:
		_set_msg("%s — sent back, brew it again" % label)

func _guest_leaves() -> void:
	guests.pop_front()
	guests.append(_make_guest(_random_tea()))
	strikes += 1
	combo = 0
	calm = clampf(calm - 15.0, 0.0, 100.0)
	stage = STAGE_HEAT
	steep_t = 0.0
	sfx("fail", 0.75)
	buzz(85)
	do_shake(8.0)
	popup(Vector2(360, 268), "Guest left!", Color(0.55, 0.22, 0.16))
	_set_msg("A guest bowed out — calm -15")
	_update_hud()
	if strikes >= 3 and not ended:
		ended = true
		game_over(false, "Three guests left. The ceremony ends.")

func tick_game(delta: float) -> void:
	if ended:
		return
	clock += delta
	if msg_t > 0.0:
		msg_t -= delta
	if breathe_t > 0.0:
		breathe_t -= delta
	if pour_anim > 0.0:
		pour_anim -= delta
	time_left -= delta
	# Kettle sweep, ping-pong between 40 and 105.
	temp += temp_dir * _sweep_speed() * delta
	if temp >= 105.0:
		temp = 105.0
		temp_dir = -1.0
	elif temp <= 40.0:
		temp = 40.0
		temp_dir = 1.0
	if stage == STAGE_STEEP and not guests.is_empty():
		steep_t += delta
		var tea: Dictionary = TEAS[int(guests[0]["tea"])]
		if steep_t >= float(tea["steep"]) + 2.6:
			_set_msg("Over-steeped — served bitter")
			_serve()
			if ended:
				return
	# Patience: front guest drains fully, queue slowly. No calm in
	# the room doubles the drain; BREATHE freezes everyone.
	var drain := 1.0
	if calm <= 0.0:
		drain = 2.0
	if breathe_t > 0.0:
		drain = 0.0
	for i in guests.size():
		var g: Dictionary = guests[i]
		g["pop"] = minf(1.0, float(g["pop"]) + delta * 3.0)
		var rate := drain if i == 0 else drain * 0.32
		g["pat"] = float(g["pat"]) - delta * rate
		g["mood"] = clampf(float(g["pat"]) / float(g["max_pat"]),
			0.0, 1.0)
	if not guests.is_empty() and float(guests[0]["pat"]) <= 0.0:
		_guest_leaves()
		if ended:
			return
	# Steam wisps from kettle and cup.
	steam_t -= delta
	if steam_t <= 0.0:
		steam_t = 0.10
		var src := Vector2(212, 520) if stage == STAGE_HEAT \
			else Vector2(360, 612)
		steam.append({"p": src + Vector2(rng.randf_range(-16, 16), 0),
			"v": Vector2(rng.randf_range(-10, 14),
				rng.randf_range(-88, -55)),
			"t": 0.0, "life": rng.randf_range(0.8, 1.4),
			"r": rng.randf_range(7.0, 13.0)})
	var si := steam.size() - 1
	while si >= 0:
		var sm: Dictionary = steam[si]
		sm["t"] = float(sm["t"]) + delta
		sm["p"] = (sm["p"] as Vector2) + (sm["v"] as Vector2) * delta
		if float(sm["t"]) >= float(sm["life"]):
			steam.remove_at(si)
		si -= 1
	if time_left <= 0.0 and not ended:
		ended = true
		game_over(false, "Closing time — %d of %d cups served."
			% [served, target_served])

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, centre: Vector2, rx: float, ry: float,
		col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([col]))

func _guest(c: Control, centre: Vector2, s: float, g: Dictionary) -> void:
	var robe: Color = ROBES[int(g["robe"]) % ROBES.size()]
	var skin: Color = SKINS[int(g["face"]) % SKINS.size()]
	var mood := float(g["mood"])
	# robe with crossed collar
	c.draw_polygon(PackedVector2Array([
		centre + Vector2(-s * 0.62, s * 0.95),
		centre + Vector2(-s * 0.34, -s * 0.18),
		centre + Vector2(s * 0.34, -s * 0.18),
		centre + Vector2(s * 0.62, s * 0.95)]),
		PackedColorArray([robe]))
	c.draw_line(centre + Vector2(-s * 0.30, -s * 0.14),
		centre + Vector2(s * 0.10, s * 0.42), robe.lightened(0.35),
		s * 0.11, true)
	c.draw_line(centre + Vector2(s * 0.30, -s * 0.14),
		centre + Vector2(-s * 0.10, s * 0.42), robe.darkened(0.18),
		s * 0.11, true)
	rrect(c, Rect2(centre + Vector2(-s * 0.46, s * 0.48),
		Vector2(s * 0.92, s * 0.20)), int(s * 0.08), accent())
	# head, hair bun, face by mood
	c.draw_circle(centre + Vector2(0, -s * 0.52), s * 0.34, skin)
	c.draw_arc(centre + Vector2(0, -s * 0.58), s * 0.34, PI * 1.02,
		PI * 1.98, 22, Color(0.16, 0.12, 0.10), s * 0.20, true)
	c.draw_circle(centre + Vector2(0, -s * 0.92), s * 0.15,
		Color(0.16, 0.12, 0.10))
	c.draw_circle(centre + Vector2(s * 0.16, -s * 0.96), s * 0.07,
		accent())
	var eye_y := centre.y - s * 0.52
	if mood > 0.45:
		# serene closed-eye arcs
		c.draw_arc(Vector2(centre.x - s * 0.14, eye_y), s * 0.08,
			PI * 0.1, PI * 0.9, 10, Color(0.20, 0.14, 0.10), 3.5, true)
		c.draw_arc(Vector2(centre.x + s * 0.14, eye_y), s * 0.08,
			PI * 0.1, PI * 0.9, 10, Color(0.20, 0.14, 0.10), 3.5, true)
		c.draw_arc(centre + Vector2(0, -s * 0.40), s * 0.11,
			PI * 0.15, PI * 0.85, 12, Color(0.55, 0.28, 0.20), 3.5, true)
	else:
		c.draw_circle(Vector2(centre.x - s * 0.14, eye_y), 3.6,
			Color(0.20, 0.14, 0.10))
		c.draw_circle(Vector2(centre.x + s * 0.14, eye_y), 3.6,
			Color(0.20, 0.14, 0.10))
		c.draw_line(centre + Vector2(-s * 0.11, -s * 0.32),
			centre + Vector2(s * 0.11, -s * 0.32),
			Color(0.55, 0.28, 0.20), 3.5, true)
	c.draw_circle(centre + Vector2(-s * 0.24, -s * 0.40), s * 0.07,
		Color(0.96, 0.62, 0.55, 0.55))
	c.draw_circle(centre + Vector2(s * 0.24, -s * 0.40), s * 0.07,
		Color(0.96, 0.62, 0.55, 0.55))

func _teapot(c: Control, centre: Vector2, tilt: float) -> void:
	var iron := Color(0.22, 0.24, 0.27)
	var iron_l := Color(0.36, 0.39, 0.43)
	# spout (right, toward the cup) and handle arc
	c.draw_polygon(PackedVector2Array([
		centre + Vector2(62, -6), centre + Vector2(128, -52 - tilt * 30.0),
		centre + Vector2(140, -38 - tilt * 30.0),
		centre + Vector2(70, 26)]), PackedColorArray([iron]))
	c.draw_arc(centre + Vector2(-58, -34), 44.0, PI * 0.55, PI * 1.65,
		24, iron_l, 13.0, true)
	_ellipse(c, centre + Vector2(0, 16), 88.0, 62.0, iron)
	_ellipse(c, centre + Vector2(-22, -6), 52.0, 34.0, iron_l)
	# hobnail dots
	for k in 12:
		var a := float(k) / 12.0 * TAU
		c.draw_circle(centre + Vector2(cos(a) * 62.0,
			16.0 + sin(a) * 40.0), 4.5, Color(0.55, 0.58, 0.62, 0.8))
	_ellipse(c, centre + Vector2(0, -44), 40.0, 15.0, iron_l)
	c.draw_circle(centre + Vector2(0, -58), 11.0, accent())
	# pour stream
	if pour_anim > 0.0:
		var spout := centre + Vector2(136, -44)
		var pts := PackedVector2Array()
		for k in 13:
			var t := float(k) / 12.0
			pts.append(Vector2(lerpf(spout.x, 360.0, t),
				lerpf(spout.y, 618.0, t * t)))
		c.draw_polyline(pts, Color(0.85, 0.68, 0.35, 0.9), 7.0, true)

func _cup(c: Control, centre: Vector2) -> void:
	var tea: Dictionary = TEAS[int(guests[0]["tea"])] \
		if not guests.is_empty() else TEAS[1]
	# saucer and bowl
	_ellipse(c, centre + Vector2(0, 44), 92.0, 20.0,
		Color(0.45, 0.30, 0.18))
	_ellipse(c, centre + Vector2(0, 38), 78.0, 16.0,
		Color(0.60, 0.42, 0.24))
	var bowl := PackedVector2Array()
	for k in 17:
		var t := float(k) / 16.0
		var a := PI * t
		bowl.append(centre + Vector2(cos(a) * 74.0,
			-6.0 + sin(a) * 52.0))
	bowl.append(centre + Vector2(-74, -6))
	c.draw_polygon(bowl, PackedColorArray([Color(0.30, 0.42, 0.52)]))
	c.draw_polyline(bowl, Color(0.18, 0.28, 0.36), 4.0, true)
	# tea surface deepens with the steep
	var frac := 0.0
	if stage == STAGE_STEEP:
		frac = clampf(steep_t / (float(tea["steep"]) + 1.2), 0.0, 1.0)
	var surf: Color = (tea["col"] as Color).lerp(tea["deep"], frac) \
		if stage == STAGE_STEEP else Color(0.88, 0.84, 0.74)
	_ellipse(c, centre + Vector2(0, -6), 74.0, 17.0, surf)
	_ellipse(c, centre + Vector2(-20, -10), 34.0, 8.0,
		surf.lightened(0.25))
	if stage == STAGE_HEAT:
		dtext(c, "empty", centre + Vector2(0, 94), 26,
			Color(0.34, 0.26, 0.16))

func _gauge(c: Control, rect: Rect2, frac: float, band_lo: float,
		band_hi: float, label: String, value: String,
		active: bool) -> void:
	rrect(c, rect, 20, Color(0, 0, 0, 0.42),
		accent() if active else Color(1, 1, 1, 0.18), 3 if active else 2)
	dtext(c, label, rect.position + Vector2(96, rect.size.y / 2.0), 27,
		Color.WHITE if active else Color(1, 1, 1, 0.78))
	var bar := Rect2(rect.position + Vector2(196, 16),
		Vector2(rect.size.x - 330.0, rect.size.y - 32.0))
	rrect(c, bar, 12, Color(0.10, 0.12, 0.12, 0.9))
	var bx0 := bar.position.x + band_lo * bar.size.x
	var bx1 := bar.position.x + band_hi * bar.size.x
	rrect(c, Rect2(bx0, bar.position.y + 2, bx1 - bx0,
		bar.size.y - 4), 9, Color(0.45, 0.90, 0.55, 0.75))
	var nx := bar.position.x + clampf(frac, 0.0, 1.0) * bar.size.x
	var in_band := frac >= band_lo and frac <= band_hi
	c.draw_line(Vector2(nx, bar.position.y - 6),
		Vector2(nx, bar.position.y + bar.size.y + 6),
		Color(0.55, 1.0, 0.60) if in_band else Color(1.0, 0.72, 0.35),
		7.0, true)
	c.draw_circle(Vector2(nx, bar.position.y - 10), 8.0,
		Color(0.55, 1.0, 0.60) if in_band else Color(1.0, 0.72, 0.35))
	dtext(c, value, rect.position + Vector2(rect.size.x - 62,
		rect.size.y / 2.0), 27,
		Color(0.55, 1.0, 0.60) if in_band else Color.WHITE)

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
		# stretch shoji + tatami bands to the screen edges
		c.draw_rect(Rect2(0, 136 + oy(), W(), 216), Color(0.94, 0.89, 0.78))
		c.draw_rect(Rect2(0, 422 + oy(), W(), 348), Color(0.82, 0.74, 0.55))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 720.0  # fixed scene width, Patch Pass 3
	# shoji screen backdrop
	rrect(c, Rect2(24, 136, w - 48, 216), 26, Color(0.94, 0.89, 0.78),
		Color(0.45, 0.32, 0.20), 4)
	for i in 6:
		var x := 24.0 + float(i) * (w - 48.0) / 5.0
		c.draw_line(Vector2(x, 140), Vector2(x, 348),
			Color(0.62, 0.48, 0.32, 0.65), 5.0, true)
	c.draw_line(Vector2(28, 244), Vector2(w - 28, 244),
		Color(0.62, 0.48, 0.32, 0.5), 5.0, true)
	if guests.is_empty():
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var g: Dictionary = guests[0]
	var tea: Dictionary = TEAS[int(g["tea"])]
	# front guest, order card, queue
	_guest(c, Vector2(128, 268), 74.0, g)
	var card := Rect2(216, 152, 268, 184)
	rrect(c, card, 22, Color(0.98, 0.95, 0.88),
		Color(0.55, 0.40, 0.24), 3)
	dtext(c, str(tea["name"]) + " TEA", card.get_center() + Vector2(0, -62),
		34, Color(0.30, 0.22, 0.14))
	c.draw_circle(card.get_center() + Vector2(-118, -62), 15.0,
		tea["deep"])
	dtext(c, "Pour %d-%dC" % [int(float(tea["centre"]) - _band_half()),
		int(float(tea["centre"]) + _band_half())],
		card.get_center() + Vector2(0, -18), 28, Color(0.42, 0.30, 0.18))
	dtext(c, "Steep %.1fs" % float(tea["steep"]),
		card.get_center() + Vector2(0, 20), 28, Color(0.42, 0.30, 0.18))
	# patience bar on the card
	var pfrac := clampf(float(g["pat"]) / float(g["max_pat"]), 0.0, 1.0)
	rrect(c, Rect2(card.position + Vector2(24, 140),
		Vector2(card.size.x - 48, 18)), 9, Color(0, 0, 0, 0.14))
	rrect(c, Rect2(card.position + Vector2(24, 140),
		Vector2((card.size.x - 48) * pfrac, 18)), 9,
		accent2().darkened(0.12) if pfrac > 0.3
		else Color(0.90, 0.36, 0.28))
	for qi in range(1, guests.size()):
		var qg: Dictionary = guests[qi]
		var qtea: Dictionary = TEAS[int(qg["tea"])]
		var qpos := Vector2(548.0 + float(qi - 1) * 104.0, 252)
		_guest(c, qpos, 46.0, qg)
		c.draw_circle(qpos + Vector2(34, 52), 14.0, qtea["deep"])
		c.draw_arc(qpos + Vector2(34, 52), 14.0, 0, TAU, 20,
			Color.WHITE, 3.0, true)
	dtext(c, "waiting", Vector2(600, 330), 26, Color(0.32, 0.24, 0.15))
	# calm meter strip
	rrect(c, Rect2(24, 362, w - 48, 46), 22, Color(0, 0, 0, 0.42))
	dtext(c, "CALM", Vector2(84, 385), 27, accent2())
	var calm_bar := Rect2(140, 376, w - 330.0, 18)
	rrect(c, calm_bar, 9, Color(1, 1, 1, 0.16))
	rrect(c, Rect2(calm_bar.position,
		Vector2(calm_bar.size.x * calm / 100.0, 18)), 9,
		Color(0.55, 0.90, 0.60) if calm > 0.0
		else Color(0.92, 0.40, 0.32))
	# breathe cost marker at 25
	var mark_x := calm_bar.position.x + calm_bar.size.x * 0.25
	c.draw_line(Vector2(mark_x, 372), Vector2(mark_x, 398),
		Color.WHITE, 3.5, true)
	dtext(c, "%d" % int(calm), Vector2(w - 140, 385), 26, Color.WHITE)
	if breathe_t > 0.0:
		dtext(c, "frozen %.0fs" % ceil(breathe_t), Vector2(w - 62, 385),
			22, accent2())
	# tatami table
	rrect(c, Rect2(24, 422, w - 48, 348), 28, Color(0.82, 0.74, 0.55),
		Color(0.45, 0.38, 0.24), 4)
	for i in 4:
		var y := 422.0 + float(i) * 87.0
		c.draw_line(Vector2(30, y), Vector2(w - 30, y),
			Color(0.66, 0.58, 0.40, 0.7), 4.0, true)
	for i in 3:
		var x := 24.0 + float(i + 1) * (w - 48.0) / 3.0
		c.draw_line(Vector2(x, 428), Vector2(x, 764),
			Color(0.66, 0.58, 0.40, 0.7), 4.0, true)
	# bamboo mat under the cup, bonsai right, incense left
	rrect(c, Rect2(246, 664, 228, 52), 16, Color(0.62, 0.48, 0.30),
		Color(0.44, 0.32, 0.18), 3)
	for i in 7:
		var x := 262.0 + float(i) * 32.0
		c.draw_line(Vector2(x, 668), Vector2(x, 712),
			Color(0.44, 0.32, 0.18, 0.7), 4.0, true)
	_teapot(c, Vector2(196, 592), clampf(pour_anim, 0.0, 1.0))
	_cup(c, Vector2(360, 640))
	# bonsai
	rrect(c, Rect2(556, 664, 104, 44), 12, Color(0.42, 0.30, 0.36),
		Color(0.28, 0.20, 0.24), 3)
	c.draw_line(Vector2(608, 666), Vector2(596, 596),
		Color(0.38, 0.26, 0.16), 13.0, true)
	c.draw_line(Vector2(600, 622), Vector2(552, 588),
		Color(0.38, 0.26, 0.16), 9.0, true)
	c.draw_line(Vector2(602, 610), Vector2(652, 576),
		Color(0.38, 0.26, 0.16), 9.0, true)
	for bp in [Vector2(548, 578), Vector2(606, 556), Vector2(658, 566),
			Vector2(580, 592), Vector2(634, 590)]:
		c.draw_circle(bp, 30.0, Color(0.24, 0.52, 0.30))
		c.draw_circle(bp + Vector2(-9, -8), 19.0, Color(0.34, 0.66, 0.38))
	# incense burner with a thin smoke thread
	_ellipse(c, Vector2(104, 706), 40.0, 17.0, Color(0.50, 0.36, 0.22))
	c.draw_line(Vector2(104, 700), Vector2(104, 652),
		Color(0.62, 0.30, 0.20), 5.0, true)
	c.draw_circle(Vector2(104, 650), 6.0,
		Color(1.0, 0.55, 0.25, 0.75 + 0.25 * sin(clock * 6.0)))
	# steam
	for sm in steam:
		var t := float(sm["t"]) / float(sm["life"])
		c.draw_circle(sm["p"], float(sm["r"]) * (0.7 + t),
			Color(1, 1, 1, 0.30 * (1.0 - t)))
	# strikes + combo + clock pill
	rrect(c, Rect2(24, 782, w - 48, 44), 22, Color(0, 0, 0, 0.42))
	var strike_txt := ""
	for i in 3:
		strike_txt += "X " if i < strikes else "- "
	dtext(c, "Served %d/%d   Strikes %s  Combo x%d   %ds" % [served,
		target_served, strike_txt, maxi(combo, 1),
		maxi(0, int(ceil(time_left)))], Vector2(w / 2.0, 804), 25,
		Color.WHITE)
	# gauges: temperature then steep
	var centre := float(tea["centre"])
	_gauge(c, Rect2(24, 838, w - 48, 62), (temp - 40.0) / 65.0,
		(centre - _band_half() - 40.0) / 65.0,
		(centre + _band_half() - 40.0) / 65.0,
		"HEAT", "%dC" % int(round(temp)), stage == STAGE_HEAT)
	var steep_max := float(tea["steep"]) + 2.6
	_gauge(c, Rect2(24, 910, w - 48, 62),
		steep_t / steep_max if stage == STAGE_STEEP else 0.0,
		(float(tea["steep"]) - _steep_half()) / steep_max,
		(float(tea["steep"]) + _steep_half()) / steep_max,
		"STEEP", "%.1fs" % steep_t, stage == STAGE_STEEP)
	# message pill across the top of the tatami table
	if msg_t > 0.0 and msg != "":
		var mw := minf(660.0, 70.0 + float(msg.length()) * 15.0)
		rrect(c, Rect2(w / 2.0 - mw / 2.0, 434, mw, 42), 20,
			Color(0, 0, 0, 0.70))
		dtext(c, msg, Vector2(w / 2.0, 455), 27, accent())
	# action + breathe buttons (drawn; press() handles taps)
	var ar := _action_rect()
	rrect(c, ar, 30, accent().darkened(0.06), Color(1, 1, 1, 0.7), 3)
	dtext(c, "POUR" if stage == STAGE_HEAT else "SERVE",
		ar.get_center() + Vector2(0, -16), 42, Color(0.22, 0.16, 0.06))
	dtext(c, "in the green band" if stage == STAGE_HEAT
		else "in the steep window", ar.get_center() + Vector2(0, 26),
		27, Color(0.30, 0.22, 0.10))
	var br := _breathe_rect()
	var can_breathe := calm >= 25.0 and breathe_t <= 0.0
	rrect(c, br, 30, accent2().darkened(0.45) if can_breathe
		else Color(0.30, 0.34, 0.32, 0.9), Color(1, 1, 1, 0.5), 3)
	dtext(c, "BREATHE", br.get_center() + Vector2(0, -16), 30,
		Color.WHITE)
	dtext(c, "25 calm" if breathe_t <= 0.0 else "frozen",
		br.get_center() + Vector2(0, 24), 26,
		Color(1, 1, 1, 0.85))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	# Bot plays the real ceremony: pour near the band centre, serve
	# near the steep target, breathe only if patience is critical.
	if ended or guests.is_empty() or clock < bot_next:
		return
	var g: Dictionary = guests[0]
	var tea: Dictionary = TEAS[int(g["tea"])]
	if float(g["pat"]) < 5.0 and calm >= 25.0 and breathe_t <= 0.0:
		bot_next = clock + 0.4
		press(_scene_off() + (_breathe_rect().get_center()))
		return
	if stage == STAGE_HEAT:
		if absf(temp - float(tea["centre"])) <= 1.6:
			bot_next = clock + 0.45
			press(_scene_off() + (_action_rect().get_center()))
	else:
		if steep_t >= float(tea["steep"]) - 0.08:
			bot_next = clock + 0.45
			press(_scene_off() + (_action_rect().get_center()))

# Menu motif (extracted verbatim from core draw_menu_art, "teaceremony" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# shoji room: guest, iron teapot pouring, cup, calm gauge
	var tct_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, tct_panel, 30, Color(0.94, 0.89, 0.78))
	for tct_i in 5:
		var tct_x: float = center.x - 196.0 \
			+ float(tct_i) * 98.0
		c.draw_line(Vector2(tct_x, center.y - 148),
			Vector2(tct_x, center.y + 52),
			Color(0.62, 0.48, 0.32, 0.6), 5.0, true)
	c.draw_line(center + Vector2(-192, -52),
		center + Vector2(192, -52),
		Color(0.62, 0.48, 0.32, 0.45), 5.0, true)
	# tatami floor
	rrect(c, Rect2(center + Vector2(-196, 52),
		Vector2(392, 100)), 24, Color(0.82, 0.74, 0.55))
	for tct_i2 in 3:
		var tct_y: float = center.y + 52.0 \
			+ float(tct_i2) * 34.0
		c.draw_line(center + Vector2(-188, tct_y),
			center + Vector2(188, tct_y),
			Color(0.66, 0.58, 0.40, 0.7), 4.0, true)
	# guest in a plum robe, serene closed eyes
	var tct_g := center + Vector2(-128, -6)
	c.draw_polygon(PackedVector2Array([
		tct_g + Vector2(-46, 78), tct_g + Vector2(-25, -14),
		tct_g + Vector2(25, -14), tct_g + Vector2(46, 78)]),
		PackedColorArray([Color(0.55, 0.30, 0.55)]))
	c.draw_line(tct_g + Vector2(-22, -10),
		tct_g + Vector2(8, 34), Color(0.78, 0.52, 0.78), 8.0, true)
	rrect(c, Rect2(tct_g + Vector2(-34, 36), Vector2(68, 15)),
		7, accent())
	c.draw_circle(tct_g + Vector2(0, -40), 26,
		Color(0.96, 0.78, 0.60))
	c.draw_arc(tct_g + Vector2(0, -46), 26, PI * 1.02,
		PI * 1.98, 20, Color(0.16, 0.12, 0.10), 15.0, true)
	c.draw_circle(tct_g + Vector2(0, -70), 11,
		Color(0.16, 0.12, 0.10))
	c.draw_circle(tct_g + Vector2(12, -74), 5, accent())
	for tct_s in [-1.0, 1.0]:
		c.draw_arc(tct_g + Vector2(tct_s * 11.0, -40), 6.0,
			PI * 0.1, PI * 0.9, 10, Color(0.20, 0.14, 0.10),
			3.5, true)
	c.draw_arc(tct_g + Vector2(0, -31), 8.0, PI * 0.15,
		PI * 0.85, 12, Color(0.55, 0.28, 0.20), 3.5, true)
	# iron teapot pouring toward the cup
	var tct_pot := center + Vector2(6, 18)
	c.draw_polygon(PackedVector2Array([
		tct_pot + Vector2(44, -4), tct_pot + Vector2(96, -44),
		tct_pot + Vector2(106, -32),
		tct_pot + Vector2(50, 20)]),
		PackedColorArray([Color(0.22, 0.24, 0.27)]))
	c.draw_arc(tct_pot + Vector2(-42, -26), 33.0, PI * 0.55,
		PI * 1.65, 22, Color(0.36, 0.39, 0.43), 10.0, true)
	var tct_body := PackedVector2Array()
	for tct_k in 36:
		var tct_a: float = float(tct_k) / 36.0 * TAU
		tct_body.append(tct_pot + Vector2(cos(tct_a) * 66.0,
			12.0 + sin(tct_a) * 47.0))
	c.draw_polygon(tct_body,
		PackedColorArray([Color(0.22, 0.24, 0.27)]))
	var tct_hi := PackedVector2Array()
	for tct_k2 in 36:
		var tct_a2: float = float(tct_k2) / 36.0 * TAU
		tct_hi.append(tct_pot + Vector2(-16.0
			+ cos(tct_a2) * 38.0, -4.0 + sin(tct_a2) * 25.0))
	c.draw_polygon(tct_hi,
		PackedColorArray([Color(0.36, 0.39, 0.43)]))
	for tct_k3 in 10:
		var tct_a3: float = float(tct_k3) / 10.0 * TAU
		c.draw_circle(tct_pot + Vector2(cos(tct_a3) * 47.0,
			12.0 + sin(tct_a3) * 31.0), 3.6,
			Color(0.55, 0.58, 0.62, 0.85))
	var tct_lid := PackedVector2Array()
	for tct_k4 in 36:
		var tct_a4: float = float(tct_k4) / 36.0 * TAU
		tct_lid.append(tct_pot + Vector2(cos(tct_a4) * 30.0,
			-34.0 + sin(tct_a4) * 11.0))
	c.draw_polygon(tct_lid,
		PackedColorArray([Color(0.36, 0.39, 0.43)]))
	c.draw_circle(tct_pot + Vector2(0, -45), 8.5, accent())
	# pour stream into the cup
	var tct_spout := tct_pot + Vector2(102, -38)
	var tct_cup := center + Vector2(138, 62)
	var tct_stream := PackedVector2Array()
	for tct_k5 in 13:
		var tct_t: float = float(tct_k5) / 12.0
		tct_stream.append(Vector2(
			lerpf(tct_spout.x, tct_cup.x, tct_t),
			lerpf(tct_spout.y, tct_cup.y - 8.0, tct_t * tct_t)))
	c.draw_polyline(tct_stream, Color(0.85, 0.68, 0.35, 0.92),
		6.0, true)
	# cup with deepening tea and steam
	var tct_saucer := PackedVector2Array()
	for tct_k6 in 36:
		var tct_a6: float = float(tct_k6) / 36.0 * TAU
		tct_saucer.append(tct_cup + Vector2(cos(tct_a6) * 62.0,
			34.0 + sin(tct_a6) * 13.0))
	c.draw_polygon(tct_saucer,
		PackedColorArray([Color(0.60, 0.42, 0.24)]))
	var tct_bowl := PackedVector2Array()
	for tct_k7 in 17:
		var tct_t7: float = float(tct_k7) / 16.0
		var tct_a7: float = PI * tct_t7
		tct_bowl.append(tct_cup + Vector2(cos(tct_a7) * 52.0,
			-6.0 + sin(tct_a7) * 38.0))
	tct_bowl.append(tct_cup + Vector2(-52, -6))
	c.draw_polygon(tct_bowl,
		PackedColorArray([Color(0.30, 0.42, 0.52)]))
	var tct_surf := PackedVector2Array()
	for tct_k8 in 36:
		var tct_a8: float = float(tct_k8) / 36.0 * TAU
		tct_surf.append(tct_cup + Vector2(cos(tct_a8) * 52.0,
			-6.0 + sin(tct_a8) * 12.0))
	c.draw_polygon(tct_surf,
		PackedColorArray([Color(0.42, 0.62, 0.22)]))
	for tct_k9 in 3:
		var tct_sx: float = tct_cup.x - 24.0 \
			+ float(tct_k9) * 24.0
		var tct_wob: float = sin(time_alive * 2.6
			+ float(tct_k9 * 2)) * 6.0
		c.draw_arc(Vector2(tct_sx + tct_wob, tct_cup.y - 34),
			13.0, PI * 0.9, PI * 1.9, 14,
			Color(0.45, 0.55, 0.50, 0.75), 4.5, true)
	# heat gauge with the green band and needle, top right
	var tct_gauge := Rect2(center + Vector2(52, -128),
		Vector2(128, 34))
	rrect(c, tct_gauge, 16, Color(0.10, 0.16, 0.14),
		accent(), 3)
	rrect(c, Rect2(tct_gauge.position + Vector2(58, 7),
		Vector2(30, 20)), 8, Color(0.45, 0.90, 0.55, 0.85))
	var tct_nx: float = tct_gauge.position.x + 72.0 \
		+ sin(time_alive * 1.7) * 16.0
	c.draw_line(Vector2(tct_nx, tct_gauge.position.y + 2),
		Vector2(tct_nx, tct_gauge.position.y + 32),
		Color(1.0, 0.85, 0.45), 5.0, true)
	dtext(c, "78C", tct_gauge.position + Vector2(28, 17), 24,
		Color.WHITE)
	# calm meter along the bottom
	rrect(c, Rect2(center + Vector2(-168, 112),
		Vector2(336, 30)), 15, Color(0.10, 0.16, 0.14, 0.92))
	dtext(c, "CALM", center + Vector2(-128, 127), 24,
		accent2())
	rrect(c, Rect2(center + Vector2(-88, 120),
		Vector2(196, 14)), 7, Color(1, 1, 1, 0.18))
	rrect(c, Rect2(center + Vector2(-88, 120),
		Vector2(150, 14)), 7, Color(0.55, 0.90, 0.60))
	c.draw_line(center + Vector2(-39, 117),
		center + Vector2(-39, 137), Color.WHITE, 3.0, true)
	rrect(c, tct_panel, 30, Color(0, 0, 0, 0),
		Color(0.45, 0.32, 0.20), 8)
