# Campfire Cooking Timing — four skewers over one fire. The side facing
# the flames cooks; tap a skewer to turn it, tap SERVE when both sides
# are golden. Wind gusts are warned by drifting leaves, then the fire
# flares and everything cooks more than twice as fast — windows shrink.
extends "res://scripts/core.gd"

const ROW_Y := [178.0, 278.0, 378.0, 478.0]
const ROW_RATE := [0.052, 0.068, 0.088, 0.112]  # bottom row hugs the fire
const GOLD_LO := 0.72
const GOLD_HI := 1.00
const PERF_LO := 0.82
const PERF_HI := 0.94
const BURNT := 1.22

var skewers: Array = []    # {down, up, seed, flip_t, warned}
var time_left: float = 95.0
var target_served: int = 8
var served: int = 0
var strikes: int = 0
var combo: int = 0
var wind_state: int = 0    # 0 calm, 1 warning, 2 gust
var wind_t: float = 7.0
var wind_dir: float = 1.0
var sparks: Array = []     # {p, v, t, life}
var spark_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var ended: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Campfire Cooking Timing",
		"subtitle": "Turn the skewers. Mind the wind.",
		"howto": "Four skewers roast over the campfire. Only the side facing the flames cooks — the top side just rests. TAP a skewer to turn it over, and tap SERVE when BOTH sides are in the golden zone on its meters.\n\nThe bottom skewer hugs the fire and cooks fastest; the top one is gentle. Leave a side too long and it burns: serving burnt food is a strike, and three strikes end the night.\n\nWatch the leaves: drifting leaves warn that a wind gust is coming. When it hits, the flames flare and every skewer cooks more than twice as fast, so golden windows pass in a blink. Turn early or serve before the gust.\n\nOnly golden serves count toward the target — serve that many before the fire dies down.",
		"hint": "Tap skewer to turn, serve golden",
		"motif": "campfirecook",
		"has_levels": true,
		"bg_top": Color(0.05, 0.06, 0.16), "bg_bot": Color(0.16, 0.08, 0.10),
		"accent": Color(1.0, 0.62, 0.24), "accent2": Color(0.45, 0.85, 0.55),
		"panel": Color(0.10, 0.07, 0.10, 0.94),
	}

func hud_text() -> String:
	return "Served %d/%d %ds" % [served, target_served, maxi(0, int(ceil(time_left)))]

func _serve_rect(i: int) -> Rect2:
	return Rect2(1078.0, ROW_Y[i] - 42.0, 176.0, 84.0)

func _rate(i: int) -> float:
	var r: float = ROW_RATE[i] * (1.0 + minf(float(level - 1) * 0.06, 0.36))
	if wind_state == 2:
		r *= 2.3
	return r

func reset_game() -> void:
	skewers.clear()
	# staggered starts teach turning and serving in the first seconds
	var starts := [[0.10, 0.0], [0.45, 0.20], [0.80, 0.30], [0.86, 0.88]]
	for i in 4:
		skewers.append({"down": starts[i][0], "up": starts[i][1],
			"seed": rng.randf() * TAU, "flip_t": 0.0, "warned": false})
	time_left = 95.0
	# Patch 10: cap target — 4 skewers in 95s, cook rates cap +36%
	# (~L7); golden throughput ~30/95s, uncapped L25 asked 56.
	target_served = mini(6 + level * 2, 24)
	served = 0
	strikes = 0
	combo = 0
	wind_state = 0
	wind_t = 6.5
	wind_dir = 1.0
	sparks.clear()
	msg = ""
	msg_t = 0.0
	ended = false

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.4

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if ended:
		return
	for i in 4:
		if _serve_rect(i).has_point(pos):
			_serve(i)
			return
	for i in 4:
		if absf(pos.y - ROW_Y[i]) < 50.0 and pos.x > 180.0 and pos.x < 1060.0:
			_turn(i)
			return

func _turn(i: int) -> void:
	var s: Dictionary = skewers[i]
	var tmp := float(s["down"])
	s["down"] = s["up"]
	s["up"] = tmp
	s["flip_t"] = 0.32
	s["warned"] = false
	sfx("tap", 0.9 + float(i) * 0.08)
	burst(Vector2(560, ROW_Y[i]), Color(1.0, 0.75, 0.40), 6, 120.0)

func _side_points(v: float) -> int:
	if v >= BURNT:
		return 0
	if v >= PERF_LO and v <= PERF_HI:
		return 140
	if v >= GOLD_LO and v <= GOLD_HI:
		return 100
	if v > GOLD_HI:
		return 55
	if v >= 0.50:
		return 40
	return 10

func _serve(i: int) -> void:
	var s: Dictionary = skewers[i]
	var down := float(s["down"])
	var up := float(s["up"])
	var y: float = ROW_Y[i]
	var burnt := down >= BURNT or up >= BURNT
	var both_gold := down >= GOLD_LO and down <= GOLD_HI \
		and up >= GOLD_LO and up <= GOLD_HI
	var pts := _side_points(down) + _side_points(up)
	if both_gold:
		pts += 60
		combo += 1
		pts += mini(combo, 6) * 15
	else:
		combo = 0
	if both_gold:
		served += 1  # Patch 10: raw/underdone serves don't count (no SERVE spam)
	add_score(pts, Vector2(960, y - 58.0), accent())
	if burnt:
		strikes += 1
		popup(Vector2(960, y + 14.0), "BURNT! X%d" % strikes, Color(1, 0.45, 0.4))
		sfx("fail")
		buzz(70)
		do_shake(7.0)
		burst(Vector2(560, y), Color(0.25, 0.22, 0.20), 22, 200.0)
	elif both_gold:
		popup(Vector2(960, y + 14.0), "GOLDEN! x%d" % combo, accent2())
		sfx("collect", 1.0 + float(mini(combo, 6)) * 0.06)
		buzz(35)
		burst(Vector2(560, y), accent(), 26, 300.0)
	else:
		popup(Vector2(960, y + 14.0), "Not golden — no count", Color.WHITE)
		sfx("pop", 0.9)
		burst(Vector2(560, y), Color(1.0, 0.85, 0.55), 14, 210.0)
	# a fresh raw skewer takes its place
	skewers[i] = {"down": 0.0, "up": 0.0, "seed": rng.randf() * TAU,
		"flip_t": 0.0, "warned": false}
	if strikes >= 3:
		ended = true
		game_over(false, "Three burnt skewers — night over")
	elif served >= target_served:
		ended = true
		add_score(int(time_left) * 2, Vector2(640.0, 250.0), accent2())
		game_over(true, "Everyone fed by firelight!")

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	if ended:
		return
	time_left -= delta
	if time_left <= 0.0:
		ended = true
		game_over(false, "The fire died — %d of %d served" % [served, target_served])
		return
	# wind cycle: calm -> leaf warning -> gust flare
	wind_t -= delta
	if wind_t <= 0.0:
		if wind_state == 0:
			wind_state = 1
			wind_t = 1.7
			wind_dir = -wind_dir
			sfx("bounce", 0.55)
			_set_msg("Leaves stir — gust coming!")
		elif wind_state == 1:
			wind_state = 2
			wind_t = 2.7
			sfx("shoot", 0.6)
			buzz(30)
			_set_msg("GUST! Flames flare!")
		else:
			wind_state = 0
			wind_t = maxf(6.0, rng.randf_range(9.0, 13.0) - float(level - 1) * 0.7)
			_set_msg("The fire settles")
	for i in 4:
		var s: Dictionary = skewers[i]
		s["down"] = float(s["down"]) + _rate(i) * delta
		# resting side carries over a little heat
		s["up"] = float(s["up"]) + _rate(i) * 0.07 * delta
		if float(s["flip_t"]) > 0.0:
			s["flip_t"] = float(s["flip_t"]) - delta
		if float(s["down"]) > GOLD_HI and not bool(s["warned"]):
			s["warned"] = true
			sfx("hit", 1.3)
			popup(Vector2(560, ROW_Y[i] - 62.0), "TURN!", Color(1, 0.55, 0.42))
	# fire sparks, blown sideways in a gust
	spark_t -= delta
	if spark_t <= 0.0:
		spark_t = 0.05 if wind_state == 2 else 0.14
		sparks.append({"p": Vector2(rng.randf_range(430.0, 850.0), 648.0),
			"v": Vector2(wind_dir * (190.0 if wind_state == 2 else 16.0)
				+ rng.randf_range(-24.0, 24.0), rng.randf_range(-230.0, -130.0)),
			"t": 0.0, "life": rng.randf_range(0.7, 1.5)})
	var i := sparks.size() - 1
	while i >= 0:
		var sp: Dictionary = sparks[i]
		sp["t"] = float(sp["t"]) + delta
		sp["p"] = (sp["p"] as Vector2) + (sp["v"] as Vector2) * delta
		if float(sp["t"]) >= float(sp["life"]):
			sparks.remove_at(i)
		i -= 1

# ------------------------------------------------------------------ drawing
func _cook_color(v: float) -> Color:
	var stops := [Color(0.92, 0.55, 0.48), Color(0.88, 0.52, 0.34),
		Color(0.80, 0.48, 0.22), Color(0.52, 0.30, 0.15), Color(0.13, 0.10, 0.09)]
	var pts := [0.0, 0.45, 0.86, 1.10, 1.28]
	for i in range(pts.size() - 1):
		if v <= pts[i + 1]:
			var t := clampf((v - pts[i]) / (pts[i + 1] - pts[i]), 0.0, 1.0)
			return stops[i].lerp(stops[i + 1], t)
	return stops[stops.size() - 1]

func _meter(c: Control, x: float, y: float, v: float, label: String) -> void:
	dtext(c, label, Vector2(x + 22.0, y), 22, Color.WHITE)
	var bx := x + 52.0
	var bw := 118.0
	rrect(c, Rect2(bx, y - 10.0, bw, 20.0), 10, Color(0, 0, 0, 0.45))
	# golden zone band
	rrect(c, Rect2(bx + bw * GOLD_LO / 1.35, y - 10.0,
		bw * (GOLD_HI - GOLD_LO) / 1.35, 20.0), 6, Color(0.45, 0.90, 0.50, 0.55))
	var frac := clampf(v / 1.35, 0.0, 1.0)
	var col := _cook_color(v)
	if v >= GOLD_LO and v <= GOLD_HI:
		col = Color(0.50, 0.95, 0.55)
	elif v > GOLD_HI:
		col = Color(0.96, 0.40, 0.32)
	rrect(c, Rect2(bx, y - 10.0, bw * frac, 20.0), 10, col)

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
	# night clearing: stars, moon, pine silhouettes
	for i in 40:
		var sx := fmod(float(i) * 191.3, w)
		var sy := 12.0 + fmod(float(i) * 53.7, 120.0)
		c.draw_circle(Vector2(sx, sy), 2.1,
			Color(1, 1, 1, 0.3 + 0.5 * (0.5 + 0.5 * sin(time_alive * 2.0 + float(i)))))
	c.draw_circle(Vector2(112, 70), 30.0, Color(0.96, 0.93, 0.80))
	c.draw_circle(Vector2(127, 59), 25.0, Color(0.05, 0.06, 0.16))
	for i in 7:
		var tx := 60.0 + float(i) * 200.0
		var th := 150.0 + fmod(float(i) * 61.0, 70.0)
		for tier in 3:
			var tw := 64.0 - float(tier) * 16.0
			var ty := 600.0 - float(tier) * th * 0.30
			c.draw_polygon(PackedVector2Array([Vector2(tx - tw, ty),
				Vector2(tx + tw, ty), Vector2(tx, ty - th * 0.46)]),
				PackedColorArray([Color(0.04, 0.10, 0.09)]))
	c.draw_rect(Rect2(-ox(), 596, w + 2.0 * ox(), h - 596 + oy()), Color(0.07, 0.09, 0.06))  # stretch ground to edges
	# drifting warning leaves
	if wind_state == 1 or wind_state == 2:
		var speed := 340.0 if wind_state == 2 else 150.0
		for i in 14:
			var lx := fmod(float(i) * 173.0 + time_alive * speed * wind_dir, w + 80.0)
			if lx < 0.0:
				lx += w + 80.0
			lx -= 40.0
			var ly := 130.0 + fmod(float(i) * 89.0, 420.0) \
				+ sin(time_alive * 3.0 + float(i) * 2.1) * 16.0
			c.draw_circle(Vector2(lx, ly), 7.0, Color(0.55, 0.75, 0.35, 0.9))
			c.draw_line(Vector2(lx, ly), Vector2(lx - wind_dir * 12.0, ly + 5.0),
				Color(0.40, 0.58, 0.26), 3.0, true)
	# support posts + skewers
	c.draw_rect(Rect2(232, 128, 18, 500), Color(0.32, 0.22, 0.14))
	c.draw_rect(Rect2(862, 128, 18, 500), Color(0.32, 0.22, 0.14))
	for i in 4:
		var s: Dictionary = skewers[i]
		var y: float = ROW_Y[i]
		var flip := 0.0
		if float(s["flip_t"]) > 0.0:
			flip = sin((0.32 - float(s["flip_t"])) / 0.32 * PI) * 26.0
		# heat shimmer under the lower rows / in a gust
		if i >= 2 or wind_state == 2:
			for k in 5:
				var hx := 330.0 + float(k) * 120.0 \
					+ sin(time_alive * 6.0 + float(k) * 1.9 + float(i)) * 9.0
				c.draw_arc(Vector2(hx, y + 44.0), 17.0, PI * 1.15, PI * 1.85, 12,
					Color(1.0, 0.66, 0.30, 0.35 if wind_state == 2 else 0.20), 4.0, true)
		c.draw_line(Vector2(196, y - flip * 0.3), Vector2(928, y - flip * 0.3),
			Color(0.72, 0.58, 0.40), 7.0, true)
		c.draw_circle(Vector2(196, y - flip * 0.3), 13.0, Color(0.45, 0.30, 0.17))
		# food chunks coloured by the fire side; peppers between
		var down := float(s["down"])
		for k in 6:
			var cx := 300.0 + float(k) * 104.0
			var cy := y - flip + sin(time_alive * 2.0 + float(s["seed"]) + float(k)) * 1.6
			if k % 2 == 1:
				rrect(c, Rect2(cx - 26, cy - 27, 52, 54), 16,
					Color(0.30, 0.72, 0.34) if k == 1 else Color(0.88, 0.32, 0.26))
			else:
				rrect(c, Rect2(cx - 38, cy - 34, 76, 68), 22, _cook_color(down),
					Color(0, 0, 0, 0.25), 2)
				c.draw_line(Vector2(cx - 24, cy - 12), Vector2(cx + 24, cy - 12),
					Color(0, 0, 0, 0.28), 6.0, true)
				c.draw_line(Vector2(cx - 24, cy + 10), Vector2(cx + 24, cy + 10),
					Color(0, 0, 0, 0.28), 6.0, true)
			if down >= BURNT:
				c.draw_circle(Vector2(cx + 12, cy - 52.0
					- fmod(time_alive * 36.0 + float(k) * 17.0, 34.0)), 10.0,
					Color(0.45, 0.45, 0.48, 0.5))
		# side meters + serve button
		rrect(c, Rect2(884, y - 46, 182, 92), 18, Color(0, 0, 0, 0.38))
		_meter(c, 892.0, y - 22.0, down, "FIRE")
		_meter(c, 892.0, y + 22.0, float(s["up"]), "TOP")
		var sr := _serve_rect(i)
		var ready := down >= GOLD_LO and down <= GOLD_HI \
			and float(s["up"]) >= GOLD_LO and float(s["up"]) <= GOLD_HI
		rrect(c, sr, 24, Color(0.12, 0.50, 0.23) if ready else Color(0.30, 0.34, 0.42),
			accent2() if ready else Color(1, 1, 1, 0.35), 3)
		dtext(c, "SERVE", sr.get_center() + Vector2(0, -14), 30, Color.WHITE)
		dtext(c, "golden!" if ready else "not golden", sr.get_center() + Vector2(0, 22),
			23, Color.WHITE)
	# campfire: stone ring, logs, leaning flames
	for i in 9:
		var a := float(i) / 9.0 * TAU
		var sp := Vector2(640.0 + cos(a) * 262.0, 664.0 + sin(a) * 34.0)
		c.draw_circle(sp, 24.0, Color(0.36, 0.38, 0.42))
		c.draw_circle(sp + Vector2(-6, -7), 13.0, Color(0.50, 0.52, 0.56))
	c.draw_circle(Vector2(640, 664), 250.0, Color(1.0, 0.55, 0.18, 0.10))
	for i in 4:
		var a := -0.5 + float(i) * 0.34
		var lp := Vector2(640, 668)
		c.draw_line(lp + Vector2(cos(a) * -150.0, sin(a) * 16.0),
			lp + Vector2(cos(a) * 150.0, -sin(a) * 16.0), Color(0.34, 0.20, 0.11), 26.0, true)
	var lean := wind_dir * (86.0 if wind_state == 2 else 10.0)
	var flare := 1.45 if wind_state == 2 else 1.0
	for i in 7:
		var fx := 470.0 + float(i) * 57.0
		var fh := (86.0 + fmod(float(i) * 41.0, 52.0)) * flare \
			* (1.0 + sin(time_alive * 8.0 + float(i) * 2.3) * 0.16)
		var tip := Vector2(fx + lean + sin(time_alive * 5.0 + float(i)) * 8.0, 662.0 - fh)
		c.draw_polygon(PackedVector2Array([Vector2(fx - 34, 664), Vector2(fx + 34, 664),
			tip]), PackedColorArray([Color(0.94, 0.42, 0.14, 0.92)]))
		c.draw_polygon(PackedVector2Array([Vector2(fx - 19, 664), Vector2(fx + 19, 664),
			Vector2(lerpf(fx, tip.x, 0.7), 662.0 - fh * 0.66)]),
			PackedColorArray([Color(1.0, 0.72, 0.24)]))
		c.draw_polygon(PackedVector2Array([Vector2(fx - 9, 664), Vector2(fx + 9, 664),
			Vector2(lerpf(fx, tip.x, 0.45), 662.0 - fh * 0.38)]),
			PackedColorArray([Color(1.0, 0.92, 0.58)]))
	for sp in sparks:
		var t := float(sp["t"]) / float(sp["life"])
		c.draw_circle(sp["p"], 4.5 * (1.0 - t * 0.6),
			Color(1.0, 0.76, 0.34, 1.0 - t))
	# wind banner + served/strikes pills
	rrect(c, Rect2(24, 92, 330, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "Served %d/%d" % [served, target_served], Vector2(132, 116), 27, Color.WHITE)
	for i in 3:
		dtext(c, "X", Vector2(252.0 + float(i) * 36.0, 116), 28,
			Color(1, 0.45, 0.4) if i < strikes else Color(1, 1, 1, 0.55))
	var wind_text := "Calm fire"
	var wind_col := Color(1, 1, 1, 0.9)
	if wind_state == 1:
		wind_text = "GUST COMING " + ("»»" if wind_dir > 0.0 else "««")
		wind_col = accent()
	elif wind_state == 2:
		wind_text = "GUST! COOKING x2 " + ("»»" if wind_dir > 0.0 else "««")
		wind_col = Color(1, 0.55, 0.42)
	rrect(c, Rect2(374, 92, 380, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, wind_text, Vector2(564, 116), 27, wind_col)
	if msg_t > 0.0 and msg != "":
		var mw := minf(620.0, 60.0 + float(msg.length()) * 16.0)
		rrect(c, Rect2(24, h - 60, mw, 48), 22, Color(0, 0, 0, 0.55))
		dtext(c, msg, Vector2(24.0 + mw / 2.0, h - 36), 27, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func selftest_step(_i: int) -> void:
	if ended:
		return
	for i in 4:
		var s: Dictionary = skewers[i]
		var down := float(s["down"])
		var up := float(s["up"])
		var down_gold := down >= GOLD_LO and down <= GOLD_HI
		var up_gold := up >= GOLD_LO and up <= GOLD_HI
		if down_gold and up_gold:
			press(_scene_off() + (_serve_rect(i).get_center()))
			return
		if down >= 0.86 and not up_gold:
			press(_scene_off() + (Vector2(560, ROW_Y[i])))
			return
		if down > GOLD_HI and up < BURNT:
			# salvage: turn the dark side up before it burns
			press(_scene_off() + (Vector2(560, ROW_Y[i])))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "campfirecook" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# night clearing: two skewers over a leaning campfire,
	# gust leaves streaming past, pines behind
	for cfc_k in 16:
		var cfc_sx: float = -160.0 + float((cfc_k * 67) % 320)
		var cfc_sy: float = -140.0 + float((cfc_k * 31) % 80)
		var cfc_tw: float = 0.3 + 0.6 * (0.5 + 0.5 * sin(time_alive * 2.0 + float(cfc_k) * 1.9))
		c.draw_circle(center + Vector2(cfc_sx, cfc_sy), 2.3, Color(1, 1, 1, cfc_tw))
	c.draw_circle(center + Vector2(-128, -106), 26.0, Color(0.96, 0.93, 0.80))
	c.draw_circle(center + Vector2(-115, -115), 22.0, Color(0.05, 0.06, 0.16))
	# pine silhouettes
	for cfc_k in 5:
		var cfc_tx: float = -150.0 + float(cfc_k) * 76.0
		var cfc_th: float = 118.0 + float((cfc_k * 37) % 52)
		for cfc_tier in 3:
			var cfc_tw2: float = 46.0 - float(cfc_tier) * 12.0
			var cfc_ty: float = 128.0 - float(cfc_tier) * cfc_th * 0.30
			c.draw_polygon(PackedVector2Array([center + Vector2(cfc_tx - cfc_tw2, cfc_ty), center + Vector2(cfc_tx + cfc_tw2, cfc_ty), center + Vector2(cfc_tx, cfc_ty - cfc_th * 0.46)]), PackedColorArray([Color(0.04, 0.10, 0.09)]))
	c.draw_rect(Rect2(center + Vector2(-176, 118), Vector2(352, 34)), Color(0.07, 0.09, 0.06))
	# gust leaves streaming sideways
	for cfc_k in 10:
		var cfc_lx: float = fmod(float(cfc_k) * 71.0 + time_alive * 150.0, 352.0) - 176.0
		var cfc_ly: float = -84.0 + float((cfc_k * 43) % 150) + sin(time_alive * 3.0 + float(cfc_k) * 2.1) * 10.0
		c.draw_circle(center + Vector2(cfc_lx, cfc_ly), 6.5, Color(0.55, 0.75, 0.35, 0.9))
		c.draw_line(center + Vector2(cfc_lx, cfc_ly), center + Vector2(cfc_lx - 13.0, cfc_ly + 5.0), Color(0.40, 0.58, 0.26), 3.0, true)
	# support posts
	c.draw_rect(Rect2(center + Vector2(-118, -78), Vector2(13, 206)), Color(0.32, 0.22, 0.14))
	c.draw_rect(Rect2(center + Vector2(105, -78), Vector2(13, 206)), Color(0.32, 0.22, 0.14))
	# two skewers: golden chunks, pepper pieces between
	for cfc_row in 2:
		var cfc_y: float = -52.0 + float(cfc_row) * 66.0
		c.draw_line(center + Vector2(-146, cfc_y), center + Vector2(146, cfc_y), Color(0.72, 0.58, 0.40), 6.0, true)
		c.draw_circle(center + Vector2(-146, cfc_y), 11.0, Color(0.45, 0.30, 0.17))
		for cfc_k in 5:
			var cfc_cx: float = -88.0 + float(cfc_k) * 44.0
			if cfc_k % 2 == 1:
				rrect(c, Rect2(center + Vector2(cfc_cx - 15, cfc_y - 17), Vector2(30, 34)), 10, Color(0.30, 0.72, 0.34) if cfc_k == 1 else Color(0.88, 0.32, 0.26))
			else:
				var cfc_col: Color = Color(0.80, 0.48, 0.22) if cfc_row == 1 else Color(0.88, 0.52, 0.34)
				rrect(c, Rect2(center + Vector2(cfc_cx - 21, cfc_y - 21), Vector2(42, 42)), 13, cfc_col, Color(0, 0, 0, 0.25), 2)
				c.draw_line(center + Vector2(cfc_cx - 13, cfc_y - 6), center + Vector2(cfc_cx + 13, cfc_y - 6), Color(0, 0, 0, 0.28), 5.0, true)
				c.draw_line(center + Vector2(cfc_cx - 13, cfc_y + 7), center + Vector2(cfc_cx + 13, cfc_y + 7), Color(0, 0, 0, 0.28), 5.0, true)
	# campfire: stone ring, logs, flames leaning with the gust
	for cfc_k in 8:
		var cfc_a: float = float(cfc_k) / 8.0 * TAU
		var cfc_sp := center + Vector2(cos(cfc_a) * 118.0, 122.0 + sin(cfc_a) * 17.0)
		c.draw_circle(cfc_sp, 15.0, Color(0.36, 0.38, 0.42))
		c.draw_circle(cfc_sp + Vector2(-4, -4), 8.0, Color(0.50, 0.52, 0.56))
	c.draw_circle(center + Vector2(0, 118), 112.0, Color(1.0, 0.55, 0.18, 0.12))
	for cfc_k in 3:
		var cfc_la: float = -0.42 + float(cfc_k) * 0.42
		c.draw_line(center + Vector2(cos(cfc_la) * -78.0, 124.0 + sin(cfc_la) * 10.0), center + Vector2(cos(cfc_la) * 78.0, 124.0 - sin(cfc_la) * 10.0), Color(0.34, 0.20, 0.11), 17.0, true)
	var cfc_lean: float = 34.0 + sin(time_alive * 2.6) * 8.0
	for cfc_k in 5:
		var cfc_fx: float = -64.0 + float(cfc_k) * 32.0
		var cfc_fh: float = (62.0 + float((cfc_k * 29) % 34)) * (1.0 + sin(time_alive * 8.0 + float(cfc_k) * 2.3) * 0.16)
		var cfc_tip := center + Vector2(cfc_fx + cfc_lean, 122.0 - cfc_fh)
		c.draw_polygon(PackedVector2Array([center + Vector2(cfc_fx - 22, 124), center + Vector2(cfc_fx + 22, 124), cfc_tip]), PackedColorArray([Color(0.94, 0.42, 0.14, 0.92)]))
		c.draw_polygon(PackedVector2Array([center + Vector2(cfc_fx - 12, 124), center + Vector2(cfc_fx + 12, 124), center + Vector2(lerpf(cfc_fx, cfc_fx + cfc_lean, 0.7), 122.0 - cfc_fh * 0.66)]), PackedColorArray([Color(1.0, 0.72, 0.24)]))
		c.draw_polygon(PackedVector2Array([center + Vector2(cfc_fx - 6, 124), center + Vector2(cfc_fx + 6, 124), center + Vector2(lerpf(cfc_fx, cfc_fx + cfc_lean, 0.45), 122.0 - cfc_fh * 0.38)]), PackedColorArray([Color(1.0, 0.92, 0.58)]))
	# sparks blown sideways
	for cfc_k in 9:
		var cfc_px: float = -40.0 + fmod(float(cfc_k) * 37.0 + time_alive * 90.0, 190.0)
		var cfc_py: float = 108.0 - fmod(float(cfc_k) * 23.0 + time_alive * 46.0, 96.0)
		c.draw_circle(center + Vector2(cfc_px, cfc_py), 3.6, Color(1.0, 0.76, 0.34, 0.85))
