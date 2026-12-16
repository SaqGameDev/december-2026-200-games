# Bakery Oven Timing — six ovens, three heat zones, loaves browning in
# real time. Load dough with a tap, pull each loaf in the bake window the
# order asks for (light / golden / dark). Leave it and it burns, smoking,
# until you clear it. Pulled loaves wait on the cooling tray.
extends "res://scripts/core.gd"

const ST_LIGHT := 0
const ST_GOLDEN := 1
const ST_DARK := 2
const STAGE_NAMES := ["LIGHT", "GOLDEN", "DARK"]
const STAGE_LO := [0.50, 0.75, 1.00]
const STAGE_HI := [0.75, 1.00, 1.22]
const ZONE_NAMES := ["HOT", "MEDIUM", "GENTLE"]
const ZONE_RATES := [0.155, 0.118, 0.088]

var ovens: Array = []    # 6 dicts: {} empty, else {bake, seed, pop, burnt_warned}
var orders: Array = []   # {stage, patience, max_pat, pop}
var tray: Array = []     # {stage, bake, age, seed}
var time_left: float = 95.0
var target_served: int = 8
var served: int = 0
var strikes: int = 0
var combo: int = 0
var steam: Array = []    # {p, v, t, life, r, dark}
var steam_t: float = 0.0
var ended: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Bakery Oven Timing",
		"subtitle": "Pull every loaf at its golden moment.",
		"howto": "Tap an empty oven to load dough. Every loaf browns in real time: pale, then LIGHT, GOLDEN, DARK — and then burnt and smoking.\n\nOrders ask for a bake level. Tap a loaf to pull it while it matches an order: the closer to the middle of its window, the bigger the tip. Pulled loaves with no matching order wait on the cooling tray — tap them when an order matches, before they go stale.\n\nThe top ovens run HOT and brown fast, the bottom row is GENTLE and slow. Burnt loaves and expired orders are strikes: three and the day is over.\n\nServe the day's target before closing time.",
		"hint": "Tap oven to load, tap loaf to pull",
		"motif": "bakeryoven",
		"has_levels": true,
		"bg_top": Color(0.23, 0.11, 0.07), "bg_bot": Color(0.42, 0.20, 0.09),
		"accent": Color(1.0, 0.70, 0.28), "accent2": Color(1.0, 0.48, 0.35),
		"panel": Color(0.26, 0.13, 0.08, 0.94),
	}

func hud_text() -> String:
	return "Served %d/%d %ds" % [served, target_served, maxi(0, int(ceil(time_left)))]

func _oven_rect(i: int) -> Rect2:
	var col := i % 2
	var row := i / 2
	return Rect2(36.0 + float(col) * 338.0, 264.0 + float(row) * 214.0, 310.0, 200.0)

func _oven_center(i: int) -> Vector2:
	var r := _oven_rect(i)
	return r.position + Vector2(r.size.x / 2.0, r.size.y / 2.0 + 14.0)

func _order_rect(i: int) -> Rect2:
	return Rect2(24.0 + float(i) * 228.0, 100.0, 216.0, 126.0)

func _tray_rect(i: int) -> Rect2:
	return Rect2(36.0 + float(i) * 228.0, 928.0, 216.0, 138.0)

func _rate(i: int) -> float:
	var row := i / 2
	return ZONE_RATES[row] * (1.0 + minf(float(level - 1) * 0.05, 0.35))

func _stage_of(bake: float) -> int:
	if bake < STAGE_LO[0]:
		return -1
	if bake < STAGE_HI[0]:
		return ST_LIGHT
	if bake < STAGE_HI[1]:
		return ST_GOLDEN
	if bake < STAGE_HI[2]:
		return ST_DARK
	return 3

func _loaf_color(bake: float) -> Color:
	var stops := [Color(0.97, 0.90, 0.74), Color(0.96, 0.80, 0.52),
		Color(0.90, 0.62, 0.28), Color(0.62, 0.36, 0.16), Color(0.16, 0.11, 0.09)]
	var pts := [0.0, 0.55, 0.87, 1.12, 1.30]
	for i in range(pts.size() - 1):
		if bake <= pts[i + 1]:
			var t := clampf((bake - pts[i]) / (pts[i + 1] - pts[i]), 0.0, 1.0)
			return stops[i].lerp(stops[i + 1], t)
	return stops[stops.size() - 1]

func reset_game() -> void:
	ovens.clear()
	for i in 6:
		ovens.append({})
	orders.clear()
	tray.clear()
	steam.clear()
	time_left = 95.0
	target_served = mini(14 + level * 2, 34)  # cap: rate/patience stop scaling ~L8; 64 in 95s was beyond human tap speed (Pass 9)
	served = 0
	strikes = 0
	combo = 0
	ended = false
	steam_t = 0.0
	# opening orders teach all three bake levels
	_add_order(ST_GOLDEN)
	_add_order(ST_LIGHT)
	_add_order(ST_DARK)

func _add_order(force_stage: int = -1) -> void:
	var stage := force_stage
	if stage < 0:
		var roll := rng.randf()
		stage = ST_GOLDEN if roll < 0.45 else (ST_LIGHT if roll < 0.72 else ST_DARK)
	var pat := rng.randf_range(38.0, 52.0) - minf(float(level - 1) * 2.0, 12.0)
	orders.append({"stage": stage, "patience": pat, "max_pat": pat, "pop": 0.0})

func _order_for(stage: int) -> int:
	var best := -1
	var best_pat := 1e9
	for i in orders.size():
		if int(orders[i]["stage"]) == stage and float(orders[i]["patience"]) < best_pat:
			best_pat = float(orders[i]["patience"])
			best = i
	return best

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if ended:
		return
	# tray loaves first (they sit below the ovens)
	for i in tray.size():
		if _tray_rect(i).grow(6).has_point(pos):
			_serve_tray(i)
			return
	for i in 6:
		if _oven_rect(i).grow(4).has_point(pos):
			_tap_oven(i)
			return

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

func release(_pos: Vector2) -> void:
	pass

func _tap_oven(i: int) -> void:
	var o: Dictionary = ovens[i]
	var center := _oven_center(i)
	if o.is_empty():
		ovens[i] = {"bake": 0.0, "seed": rng.randf() * TAU, "pop": 0.25,
			"burnt_warned": false}
		sfx("pop", 0.85 + float(i / 2) * 0.12)
		burst(center + Vector2(0, -30), Color(1, 0.95, 0.85), 8, 130.0)
		return
	var bake := float(o["bake"])
	var stage := _stage_of(bake)
	if stage == 3:
		ovens[i] = {}
		sfx("hit", 0.7)
		buzz(35)
		burst(center, Color(0.35, 0.32, 0.30), 20, 200.0)
		popup(center + Vector2(0, -64), "CLEARED", Color(0.85, 0.8, 0.75))
		return
	if stage < 0:
		sfx("tap", 0.7)
		popup(center + Vector2(0, -64), "TOO PALE!", Color(1, 0.85, 0.6))
		return
	var oi := _order_for(stage)
	if oi >= 0:
		ovens[i] = {}
		_serve(oi, stage, bake, center, true)
	elif tray.size() < 3:
		ovens[i] = {}
		tray.append({"stage": stage, "bake": bake, "age": 0.0,
			"seed": float(o["seed"])})
		sfx("bounce", 1.1)
		popup(center + Vector2(0, -64), "ON TRAY", accent2())
	else:
		sfx("fail", 1.2)
		popup(center + Vector2(0, -64), "TRAY FULL!", Color(1, 0.5, 0.42))

func _serve(oi: int, stage: int, bake: float, at: Vector2, fresh: bool) -> void:
	var order: Dictionary = orders[oi]
	var pat_frac := clampf(float(order["patience"]) / float(order["max_pat"]), 0.0, 1.0)
	var pts := 80 + stage * 20 + int(pat_frac * 40.0)
	var perfect := false
	if fresh:
		var mid: float = (float(STAGE_LO[stage]) + float(STAGE_HI[stage])) / 2.0
		var half: float = (float(STAGE_HI[stage]) - float(STAGE_LO[stage])) / 2.0
		if absf(bake - mid) < half * 0.45:
			perfect = true
			pts += 40
	combo = combo + 1 if perfect else maxi(combo, 1)
	pts += mini(combo, 6) * 5
	orders.remove_at(oi)
	_add_order()
	served += 1
	add_score(pts, at + Vector2(0, -64), accent() if perfect else Color.WHITE)
	if perfect:
		popup(at + Vector2(0, 8), "PERFECT BAKE!", accent2())
		sfx("success")
	else:
		sfx("collect")
	buzz(30)
	burst(at, accent(), 22, 280.0)
	if served >= target_served and not ended:
		ended = true
		game_over(true, "Day complete — %d loaves served!" % served)

func _serve_tray(i: int) -> void:
	var t: Dictionary = tray[i]
	var stage := int(t["stage"])
	var oi := _order_for(stage)
	var rect := _tray_rect(i)
	var center := rect.position + rect.size / 2.0
	if oi < 0:
		sfx("tap", 0.7)
		popup(center + Vector2(0, -52), "NO ORDER", Color(1, 0.85, 0.6))
		return
	tray.remove_at(i)
	_serve(oi, stage, float(t["bake"]), center, false)

func _strike(at: Vector2, text: String) -> void:
	strikes += 1
	combo = 0
	sfx("fail")
	buzz(70)
	do_shake(7.0)
	popup(at, text, Color(1, 0.45, 0.4))
	if strikes >= 3 and not ended:
		ended = true
		game_over(false, "Three strikes — bakery closed early")

func tick_game(delta: float) -> void:
	if ended:
		return
	time_left -= delta
	if time_left <= 0.0:
		ended = true
		game_over(false, "Closing time — %d of %d served" % [served, target_served])
		return
	# loaves brown
	for i in 6:
		var o: Dictionary = ovens[i]
		if o.is_empty():
			continue
		o["bake"] = float(o["bake"]) + _rate(i) * delta
		o["pop"] = maxf(0.0, float(o["pop"]) - delta)
		if _stage_of(float(o["bake"])) == 3 and not bool(o["burnt_warned"]):
			o["burnt_warned"] = true
			_strike(_oven_center(i) + Vector2(0, -70), "BURNT!")
			if ended:
				return
	# orders lose patience
	var i := orders.size() - 1
	while i >= 0:
		var o: Dictionary = orders[i]
		o["patience"] = float(o["patience"]) - delta
		o["pop"] = minf(1.0, float(o["pop"]) + delta * 3.0)
		if float(o["patience"]) <= 0.0:
			var rect := _order_rect(i)
			orders.remove_at(i)
			_add_order()
			_strike(rect.position + Vector2(rect.size.x / 2.0, rect.size.y + 26.0),
				"ORDER LOST!")
			if ended:
				return
		i -= 1
	# tray loaves go stale
	i = tray.size() - 1
	while i >= 0:
		tray[i]["age"] = float(tray[i]["age"]) + delta
		if float(tray[i]["age"]) > 30.0:
			var rect := _tray_rect(i)
			tray.remove_at(i)
			sfx("fail", 1.15)
			popup(rect.position + Vector2(rect.size.x / 2.0, 20), "STALE!",
				Color(0.85, 0.8, 0.75))
		i -= 1
	# steam off baking loaves, smoke off burnt ones
	steam_t -= delta
	if steam_t <= 0.0:
		steam_t = 0.14
		for j in 6:
			var o: Dictionary = ovens[j]
			if o.is_empty():
				continue
			var burnt := _stage_of(float(o["bake"])) == 3
			if burnt or rng.randf() < 0.4:
				steam.append({
					"p": _oven_center(j) + Vector2(rng.randf_range(-40, 40), -34),
					"v": Vector2(rng.randf_range(-12, 12), -55.0 if burnt else -38.0),
					"t": 0.0, "life": rng.randf_range(0.8, 1.4),
					"r": rng.randf_range(9, 17), "dark": burnt})
	i = steam.size() - 1
	while i >= 0:
		var s: Dictionary = steam[i]
		s["t"] = float(s["t"]) + delta
		s["p"] = (s["p"] as Vector2) + (s["v"] as Vector2) * delta
		if float(s["t"]) >= float(s["life"]):
			steam.remove_at(i)
		i -= 1

# ------------------------------------------------------------------ drawing
func _draw_loaf(c: Control, center: Vector2, bake: float, scale_f: float, seed: float) -> void:
	var col := _loaf_color(bake)
	var w := 150.0 * scale_f
	var h := 92.0 * scale_f
	# domed loaf body
	var pts := PackedVector2Array()
	for i in 25:
		var a := PI + float(i) / 24.0 * PI
		pts.append(center + Vector2(cos(a) * w / 2.0, sin(a) * h * 0.72))
	pts.append(center + Vector2(w / 2.0, h * 0.30))
	pts.append(center + Vector2(-w / 2.0, h * 0.30))
	c.draw_polygon(pts, PackedColorArray([col]))
	c.draw_arc(center + Vector2(0, 2), w / 2.0, PI * 1.08, PI * 1.92, 24,
		col.lightened(0.22), 7.0 * scale_f, true)
	# scoring slashes darken as it bakes
	var slash := col.darkened(0.38)
	for k in 3:
		var sx := center.x + (float(k) - 1.0) * w * 0.26
		var sy := center.y - h * 0.42 + absf(float(k) - 1.0) * h * 0.10
		c.draw_line(Vector2(sx - 17.0 * scale_f, sy + 9.0 * scale_f),
			Vector2(sx + 17.0 * scale_f, sy - 9.0 * scale_f), slash, 7.0 * scale_f, true)
	if bake > 0.75 and bake < 1.22:
		c.draw_circle(center + Vector2(-w * 0.28, -h * 0.48), 9.0 * scale_f,
			Color(1, 1, 1, 0.5))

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
		# extend the brick back wall to the screen edges
		for row in range(-2, 24):
			for col_i in range(-1, 9):
				var bx := ox() + float(col_i) * 150.0 \
					+ (75.0 if row % 2 == 1 else 0.0) - 40.0
				rrect(c, Rect2(bx, 88.0 + oy() + float(row) * 76.0,
					140, 66), 8, Color(0.34, 0.17, 0.11, 0.55))
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 720.0  # fixed scene width, Patch Pass 3
	# back wall bricks
	for row in 16:
		for col_i in 5:
			var bx := float(col_i) * 150.0 + (75.0 if row % 2 == 1 else 0.0) - 40.0
			rrect(c, Rect2(bx, 88.0 + float(row) * 76.0, 140, 66), 8,
				Color(0.34, 0.17, 0.11, 0.55))
	# order tickets
	for i in orders.size():
		var o: Dictionary = orders[i]
		var rect := _order_rect(i)
		var pop := float(o["pop"])
		var rr := Rect2(rect.position + Vector2(0, -14.0 * (1.0 - pop)), rect.size)
		rrect(c, rr, 18, Color(0.99, 0.95, 0.86), Color(0.72, 0.48, 0.28), 3)
		var stage := int(o["stage"])
		var mid_bake: float = (float(STAGE_LO[stage]) + float(STAGE_HI[stage])) / 2.0
		# loaf icon kept small/left so it clears the stage label
		# ("GOLDEN" at 27pt used to run under the loaf's right edge)
		_draw_loaf(c, rr.position + Vector2(50, 58), mid_bake, 0.54, 0.0)
		dtext(c, STAGE_NAMES[stage], rr.position + Vector2(158, 44), 26,
			Color(0.42, 0.24, 0.12), false)
		dtext(c, "loaf", rr.position + Vector2(158, 76), 25, Color(0.45, 0.28, 0.16))
		var pat := clampf(float(o["patience"]) / float(o["max_pat"]), 0.0, 1.0)
		rrect(c, Rect2(rr.position + Vector2(16, 102), Vector2(184, 14)), 7,
			Color(0.85, 0.78, 0.66))
		var pcol := Color(0.35, 0.75, 0.40) if pat > 0.35 else Color(0.92, 0.35, 0.30)
		if pat > 0.01:
			rrect(c, Rect2(rr.position + Vector2(16, 102), Vector2(184.0 * pat, 14)), 7, pcol)
	# served pips + strikes
	for i in target_served:
		var px := 40.0 + float(i) * 34.0
		if px > 470.0:
			break
		c.draw_circle(Vector2(px, 244), 11.0,
			accent() if i < served else Color(1, 1, 1, 0.28))
	for i in 3:
		var sx := w - 130.0 + float(i) * 42.0
		dtext(c, "✕", Vector2(sx, 244), 34,
			Color(1, 0.4, 0.35) if i < strikes else Color(1, 1, 1, 0.30))
	# ovens
	for i in 6:
		var rect := _oven_rect(i)
		var row := i / 2
		var center := _oven_center(i)
		rrect(c, rect, 26, Color(0.30, 0.16, 0.10), Color(0.16, 0.08, 0.05), 4)
		var cavity := Rect2(rect.position + Vector2(18, 44), Vector2(274, 138))
		var glow: float = [0.55, 0.38, 0.24][row]
		rrect(c, cavity, 60, Color(0.16 + glow * 0.5, 0.07 + glow * 0.22, 0.05))
		# flame glow along the cavity floor
		for k in 7:
			var fx := cavity.position.x + 30.0 + float(k) * 36.0
			var fh: float = (16.0 + sin(time_alive * 9.0 + float(k) * 1.7 + float(i)) * 6.0) * (0.6 + glow)
			c.draw_polygon(PackedVector2Array([Vector2(fx - 11, cavity.end.y - 4),
				Vector2(fx + 11, cavity.end.y - 4), Vector2(fx, cavity.end.y - 4 - fh)]),
				PackedColorArray([Color(1.0, 0.55, 0.18, 0.85)]))
		# zone label pill
		rrect(c, Rect2(rect.position + Vector2(16, 8), Vector2(128, 34)), 16,
			Color(0, 0, 0, 0.45))
		dtext(c, ZONE_NAMES[row], rect.position + Vector2(80, 25), 25,
			Color(1, 0.62, 0.4) if row == 0 else Color.WHITE)
		for k in 3 - row:
			c.draw_circle(rect.position + Vector2(238.0 + float(k) * 24.0, 25), 8.0,
				Color(1.0, 0.55, 0.18))
		var o: Dictionary = ovens[i]
		if o.is_empty():
			dtext(c, "TAP TO LOAD", center + Vector2(0, -6), 27, Color(1, 1, 1, 0.85))
			_draw_loaf(c, center + Vector2(0, 34), 0.05, 0.55, 0.0)
		else:
			var bake := float(o["bake"])
			var stage := _stage_of(bake)
			var pop_s := 1.0 + float(o["pop"]) * 0.5
			# shelf
			rrect(c, Rect2(center.x - 96, center.y + 34, 192, 12), 6, Color(0.45, 0.30, 0.18))
			_draw_loaf(c, center, bake, pop_s, float(o["seed"]))
			# browning ring with stage ticks
			var ring_c := center + Vector2(112, -34)
			c.draw_circle(ring_c, 30.0, Color(0, 0, 0, 0.5))
			var frac := clampf(bake / STAGE_HI[2], 0.0, 1.0)
			var rcol := Color(0.95, 0.85, 0.6)
			if stage == 3:
				rcol = Color(0.95, 0.3, 0.25)
			elif stage >= 0:
				rcol = [Color(0.98, 0.80, 0.45), accent(), Color(0.78, 0.45, 0.20)][stage]
			c.draw_arc(ring_c, 23.0, -PI / 2.0, -PI / 2.0 + frac * TAU, 32, rcol, 8.0, true)
			for k in 3:
				var ta: float = -PI / 2.0 + float(STAGE_LO[k]) / float(STAGE_HI[2]) * TAU
				c.draw_line(ring_c + Vector2(cos(ta), sin(ta)) * 16.0,
					ring_c + Vector2(cos(ta), sin(ta)) * 29.0, Color.WHITE, 3.0, true)
			# stage label pill
			var label := "PALE"
			if stage == 3:
				label = "BURNT!"
			elif stage >= 0:
				label = STAGE_NAMES[stage]
			var needed := stage >= 0 and stage < 3 and _order_for(stage) >= 0
			var pill_col := Color(0.13, 0.47, 0.24, 0.95) if needed else Color(0, 0, 0, 0.5)
			if needed and int(time_alive * 4.0) % 2 == 0:
				pill_col = Color(0.16, 0.58, 0.29, 0.95)
			rrect(c, Rect2(center.x - 110, center.y + 50, 220, 40), 19, pill_col)
			dtext(c, ("PULL! " + label) if needed else label,
				center + Vector2(0, 71), 25, Color.WHITE)
	# steam / smoke
	for s in steam:
		var t := float(s["t"]) / float(s["life"])
		var col := Color(0.25, 0.23, 0.22, 0.55 * (1.0 - t)) if bool(s["dark"]) \
			else Color(1, 1, 1, 0.30 * (1.0 - t))
		c.draw_circle(s["p"], float(s["r"]) * (0.7 + t * 0.8), col)
	# cooling tray
	rrect(c, Rect2(24, 912, 672, 170), 24, Color(0.38, 0.22, 0.13),
		Color(0.20, 0.11, 0.06), 3)
	rrect(c, Rect2(24, 912, 672, 40), 20, Color(0.48, 0.30, 0.17))
	dtext(c, "COOLING TRAY — tap to serve", Vector2(w / 2.0, 932), 27, Color.WHITE)
	for i in 3:
		var rect := _tray_rect(i)
		rrect(c, Rect2(rect.position + Vector2(8, 30), Vector2(200, 96)), 16,
			Color(0, 0, 0, 0.22))
		if i < tray.size():
			var t: Dictionary = tray[i]
			var stage := int(t["stage"])
			_draw_loaf(c, rect.position + Vector2(108, 82), float(t["bake"]), 0.85,
				float(t["seed"]))
			var needed := _order_for(stage) >= 0
			rrect(c, Rect2(rect.position + Vector2(10, 110), Vector2(196, 38)), 18,
				Color(0.13, 0.47, 0.24, 0.95) if needed else Color(0, 0, 0, 0.5))
			dtext(c, ("SERVE " if needed else "") + STAGE_NAMES[stage],
				rect.position + Vector2(108, 130), 22, Color.WHITE)
			var fresh := clampf(1.0 - float(t["age"]) / 30.0, 0.0, 1.0)
			rrect(c, Rect2(rect.position + Vector2(28, 34), Vector2(160.0 * fresh, 9)), 4,
				Color(0.55, 0.9, 0.6) if fresh > 0.3 else Color(0.95, 0.45, 0.35))
	# combo flame
	if combo >= 2:
		rrect(c, Rect2(w / 2.0 - 110, 1104, 220, 46), 22, Color(0, 0, 0, 0.45))
		dtext(c, "COMBO %d" % combo, Vector2(w / 2.0, 1127), 27, accent())
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	# 1) serve a tray loaf an order wants
	for i in tray.size():
		if _order_for(int(tray[i]["stage"])) >= 0:
			var rect := _tray_rect(i)
			press(_scene_off() + (rect.position + rect.size / 2.0))
			return
	# 2) clear burnt, pull loaves matching an order, rescue near-window-end
	for i in 6:
		var o: Dictionary = ovens[i]
		if o.is_empty():
			continue
		var bake := float(o["bake"])
		var stage := _stage_of(bake)
		if stage == 3:
			press(_scene_off() + (_oven_center(i)))
			return
		if stage >= 0 and _order_for(stage) >= 0 and bake > STAGE_LO[stage] + 0.04:
			press(_scene_off() + (_oven_center(i)))
			return
	for i in 6:
		var o: Dictionary = ovens[i]
		if o.is_empty():
			continue
		var bake := float(o["bake"])
		var stage := _stage_of(bake)
		# rescue to tray only if the NEXT stage is not ordered either —
		# otherwise let it keep browning into the wanted window
		if stage >= 0 and stage < 2 and tray.size() < 3 and bake > STAGE_HI[stage] - 0.05 \
				and _order_for(stage + 1) < 0:
			press(_scene_off() + (_oven_center(i)))
			return
	# 3) load empty ovens, hot row first
	for i in 6:
		if (ovens[i] as Dictionary).is_empty():
			press(_scene_off() + (_oven_center(i)))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "bakeryoven" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# brick oven with arched mouth, golden loaf on the shelf,
	# flames below, chimney smoke, order ticket pinned beside
	rrect(c, Rect2(center.x - 168, center.y - 108, 336, 252), 36,
		Color(0.38, 0.20, 0.12), Color(0.22, 0.11, 0.06), 4)
	for bov_row in 4:
		for bov_col in 4:
			rrect(c, Rect2(center.x - 152.0 + float(bov_col) * 80.0 + (40.0 if bov_row % 2 == 1 else 0.0),
				center.y - 92.0 + float(bov_row) * 60.0, 70, 50), 8,
				Color(0.45, 0.25, 0.15, 0.65))
	# chimney + smoke puffs
	rrect(c, Rect2(center.x + 92, center.y - 168, 54, 72), 10,
		Color(0.42, 0.23, 0.14), Color(0.22, 0.11, 0.06), 3)
	for bov_i in 3:
		var bov_sy := center.y - 182.0 - float(bov_i) * 30.0 \
			- fmod(time_alive * 24.0, 30.0)
		c.draw_circle(Vector2(center.x + 119.0 + sin(time_alive * 2.0 + float(bov_i)) * 8.0, bov_sy),
			13.0 + float(bov_i) * 5.0, Color(1, 1, 1, 0.35 - float(bov_i) * 0.08))
	# arched oven mouth with fire glow
	var bov_mouth := center + Vector2(0, 26)
	c.draw_circle(bov_mouth + Vector2(0, -34), 104.0, Color(0.20, 0.09, 0.05))
	rrect(c, Rect2(bov_mouth.x - 104, bov_mouth.y - 34, 208, 104), 18,
		Color(0.20, 0.09, 0.05))
	c.draw_circle(bov_mouth + Vector2(0, -30), 88.0, Color(0.42, 0.18, 0.07))
	rrect(c, Rect2(bov_mouth.x - 88, bov_mouth.y - 30, 176, 92), 16,
		Color(0.42, 0.18, 0.07))
	for bov_k in 6:
		var bov_fx := bov_mouth.x - 72.0 + float(bov_k) * 29.0
		var bov_fh := 30.0 + sin(time_alive * 9.0 + float(bov_k) * 1.7) * 9.0
		c.draw_polygon(PackedVector2Array([Vector2(bov_fx - 13, bov_mouth.y + 58),
			Vector2(bov_fx + 13, bov_mouth.y + 58),
			Vector2(bov_fx, bov_mouth.y + 58 - bov_fh)]),
			PackedColorArray([accent2()]))
		c.draw_polygon(PackedVector2Array([Vector2(bov_fx - 7, bov_mouth.y + 58),
			Vector2(bov_fx + 7, bov_mouth.y + 58),
			Vector2(bov_fx, bov_mouth.y + 58 - bov_fh * 0.62)]),
			PackedColorArray([accent()]))
	# golden loaf on the shelf
	var bov_loaf := bov_mouth + Vector2(0, 8)
	rrect(c, Rect2(bov_loaf.x - 92, bov_loaf.y + 30, 184, 13), 6,
		Color(0.50, 0.33, 0.19))
	var bov_pts := PackedVector2Array()
	for bov_i in 25:
		var bov_a := PI + float(bov_i) / 24.0 * PI
		bov_pts.append(bov_loaf + Vector2(cos(bov_a) * 78.0, sin(bov_a) * 56.0))
	bov_pts.append(bov_loaf + Vector2(78, 30))
	bov_pts.append(bov_loaf + Vector2(-78, 30))
	c.draw_polygon(bov_pts, PackedColorArray([Color(0.90, 0.62, 0.28)]))
	c.draw_arc(bov_loaf + Vector2(0, 2), 78.0, PI * 1.08, PI * 1.92, 24,
		Color(0.97, 0.76, 0.42), 8.0, true)
	for bov_k in 3:
		var bov_sx := bov_loaf.x + (float(bov_k) - 1.0) * 40.0
		var bov_sy2 := bov_loaf.y - 34.0 + absf(float(bov_k) - 1.0) * 9.0
		c.draw_line(Vector2(bov_sx - 17, bov_sy2 + 9), Vector2(bov_sx + 17, bov_sy2 - 9),
			Color(0.56, 0.35, 0.15), 7.0, true)
	c.draw_circle(bov_loaf + Vector2(-44, -40), 10.0, Color(1, 1, 1, 0.55))
	# browning ring badge, top-left of the oven
	var bov_ring := center + Vector2(-128, -128)
	c.draw_circle(bov_ring, 40.0, Color(0, 0, 0, 0.45))
	c.draw_arc(bov_ring, 30.0, -PI / 2.0, -PI / 2.0 + 0.72 * TAU, 36, accent(), 10.0, true)
	c.draw_polygon(star_points(bov_ring, 17, 8), PackedColorArray([accent()]))
	# order ticket pinned right
	var bov_t := center + Vector2(150, -66)
	rrect(c, Rect2(bov_t - Vector2(46, 58), Vector2(92, 116)), 12,
		Color(0.99, 0.95, 0.86), Color(0.72, 0.48, 0.28), 3)
	c.draw_circle(bov_t + Vector2(0, -46), 8.0, accent2())
	for bov_k in 3:
		var bov_w := 58.0 - float(bov_k) * 14.0
		rrect(c, Rect2(bov_t + Vector2(-bov_w / 2.0, -26.0 + float(bov_k) * 24.0),
			Vector2(bov_w, 11)), 5, Color(0.72, 0.55, 0.38))
	c.draw_circle(bov_t + Vector2(0, 38), 15.0, accent())
