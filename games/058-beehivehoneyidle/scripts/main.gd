# Beehive Honey Idle — tap blooming flowers for nectar, let worker
# bees gather more on their own, and your hives turn nectar into jars
# of honey. Unlock wildflower, clover, heather and acacia varieties;
# each season (spring, summer, autumn, winter) demand surges for one
# variety, so choose what to produce and when to sell. Earn the
# season-cycle coin target before winter ends. Each level is a fresh
# apiary with a bigger starting crew and a higher target.
extends "res://scripts/core.gd"

var coins: float = 0.0
var earned: float = 0.0
var target: float = 1200.0
var season_len: float = 16.0
var time_left: float = 64.0
var elapsed: float = 0.0
var nectar: float = 0.0
var bees: int = 0
var hives: int = 1
var gloves: int = 0
var jars: Array = [0.0, 0.0, 0.0, 0.0]
var unlocked: Array = [true, false, false, false]
var active: int = 0
var bloom: Array = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
var golden: int = -1
var golden_timer: float = 9.0
var finished: bool = false
var tap_count: int = 0
var tap_accum: float = 0.0
var tap_popup_t: float = 0.0
var milestone: int = 0
var last_season: int = 0
var last_sec: int = -1
var flash: Dictionary = {}
var deny_t: float = 0.0
var popup_n: int = 0

const VARIETIES: Array = ["Wildflower", "Clover", "Heather", "Acacia"]
const BASE_PRICE: Array = [10.0, 16.0, 25.0, 40.0]
const UNLOCK_COST: Array = [0, 120, 320, 650]
const JAR_COLS: Array = [Color(1.0, 0.72, 0.20), Color(0.95, 0.55, 0.15),
	Color(0.72, 0.38, 0.12), Color(1.0, 0.85, 0.35)]
const SEASONS: Array = ["Spring", "Summer", "Autumn", "Winter"]
const SEASON_ICON: Array = ["✿", "☀", "❧", "❄"]
const REGROW: Array = [0.13, 0.11, 0.09, 0.06]
const PETAL_COLS: Array = [Color(1.0, 0.45, 0.62), Color(0.98, 0.60, 0.25),
	Color(0.78, 0.55, 0.98), Color(0.98, 0.97, 0.94), Color(0.95, 0.35, 0.35),
	Color(0.55, 0.80, 1.0), Color(1.0, 0.80, 0.30), Color(0.98, 0.55, 0.80)]
const INK_DARK := Color(0.30, 0.19, 0.05)
const NECTAR_PER_JAR := 6.0

func game_config() -> Dictionary:
	return {
		"title": "Beehive Honey Idle",
		"subtitle": "Tap flowers, fill jars, chase seasonal demand!",
		"howto": "Tap blooming flowers to gather nectar — full blooms pay most, tapped flowers wilt and regrow, and a golden flower pays five times. Your hives turn nectar into honey jars automatically.\n\nSpend coins on Worker Bees (gather nectar on their own), extra Hives (fill jars faster) and Nectar Gloves (richer taps). Tap a variety chip to unlock and produce it: Wildflower, Clover, Heather, then Acacia.\n\nDemand rotates with the seasons — spring loves Wildflower, summer Clover, autumn Heather, winter Acacia — and the favoured variety sells for double. Produce ahead, hold jars, and tap SELL ALL when the price is right. Earn the coin target before the four-season cycle ends; coins you spend still count.",
		"hint": "Tap flowers for nectar — sell jars in season!",
		"motif": "beehive",
		"has_levels": true,
		"bg_top": Color(0.435, 0.769, 0.910), "bg_bot": Color(0.976, 0.886, 0.561),
		"accent": Color(0.961, 0.620, 0.043), "accent2": Color(0.220, 0.690, 0.310),
		"panel": Color(0.30, 0.19, 0.05, 0.94),
	}

func reset_game() -> void:
	bees = (level - 1) / 2
	hives = 1 + (level - 1) / 4
	gloves = mini((level - 1) / 3, 6)
	coins = float(30 * mini(level - 1, 10))
	earned = 0.0
	nectar = 0.0
	var g1: int = mini(level - 1, 11)
	var g2: int = mini(maxi(0, level - 12), 1)  # cap target ~26240: jar prices/conversion do not scale like #32/#84; 285260 at L25 was ~8x bot earnings (37444) (Pass 10)
	target = round(1200.0 * pow(1.30, float(g1)) * pow(1.22, float(g2)) / 10.0) * 10.0
	season_len = 16.0 + float(mini(level - 1, 8)) * 0.75
	time_left = season_len * 4.0
	elapsed = 0.0
	jars = [0.0, 0.0, 0.0, 0.0]
	var n_unlock: int = mini(1 + (level - 1) / 2, 4)
	unlocked = [true, n_unlock > 1, n_unlock > 2, n_unlock > 3]
	active = 0
	bloom = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
	golden = -1
	golden_timer = 9.0
	finished = false
	tap_count = 0
	tap_accum = 0.0
	tap_popup_t = 0.0
	milestone = 0
	last_season = 0
	last_sec = -1
	flash.clear()
	deny_t = 0.0
	popup_n = 0

# ---------------------------------------------------------------- economy
func _season() -> int:
	return mini(3, int(elapsed / season_len))

func _demand_mult(v: int) -> float:
	var s: int = _season()
	if v == s:
		return 2.0
	if v == (s + 1) % 4:
		return 1.25
	return 0.85

func _price(v: int) -> float:
	return float(BASE_PRICE[v]) * _demand_mult(v)

func _jars_total() -> float:
	var n: float = 0.0
	for v in 4:
		n += float(jars[v])
	return n

func _sell_value() -> float:
	var n: float = 0.0
	for v in 4:
		n += float(jars[v]) * _price(v)
	return n

func _conv_rate() -> float:
	return 2.0 + 1.1 * float(hives - 1)  # jars per second

func _nectar_cap() -> float:
	return 120.0 + 60.0 * float(hives)

func _cost(kind: String) -> int:
	match kind:
		"bee":
			return int(round(40.0 * pow(1.45, float(bees))))
		"hive":
			return int(round(80.0 * pow(1.8, float(hives - 1))))
		"glove":
			return int(round(65.0 * pow(2.6, float(gloves))))
	return 0

func _flower_pos(i: int) -> Vector2:
	var col_i: int = i % 4
	var row_i: int = i / 4
	return Vector2(105.0 + float(col_i) * 170.0, 318.0 + float(row_i) * 158.0)

func _popup_low(text: String, col: Color) -> void:
	popup_n += 1
	var px: float = W() / 2.0 + float((popup_n % 3) - 1) * 140.0
	popup(Vector2(px, 548.0), text, col)

func _tap_flower(i: int) -> void:
	if finished or i < 0 or i >= 8:
		return
	var b: float = float(bloom[i])
	var is_golden: bool = i == golden
	var gain: float = (3.0 + 2.0 * float(gloves)) * (0.45 + 0.85 * b)
	if is_golden:
		gain *= 5.0
		golden = -1
		golden_timer = rng.randf_range(12.0, 17.0)
	nectar = minf(nectar + gain, _nectar_cap())
	bloom[i] = maxf(0.0, b - 0.16)
	tap_count += 1
	tap_accum += gain
	var pos: Vector2 = _flower_pos(i)
	burst(pos + Vector2(0, -34), Color(1.0, 0.85, 0.30) if is_golden
		else PETAL_COLS[i], 14 if is_golden else 6, 240.0 if is_golden else 170.0)
	if is_golden:
		popup(pos + Vector2(0, -64), "Golden! +%d" % int(round(gain)),
			Color(0.85, 0.58, 0.02))
		sfx("collect", 1.30)
		buzz(35)
	else:
		sfx("pop", 0.92 + b * 0.35)
		buzz(10)
	_update_hud()

func _sell_all(quiet: bool = false) -> void:
	if finished:
		return
	var value: float = _sell_value()
	if value < 1.0:
		if not quiet and deny_t <= 0.0:
			deny_t = 0.8
			_popup_low("No jars to sell yet", Color(0.80, 0.32, 0.20))
			sfx("fail", 0.85)
		return
	coins += value
	earned += value
	jars = [0.0, 0.0, 0.0, 0.0]
	score = int(earned)
	if not quiet:
		_popup_low("Sold +%s coins" % _fmt(value), Color(0.16, 0.55, 0.28))
		burst(Vector2(W() / 2.0, 730.0), accent(), 22, 300.0)
		sfx("success", 1.10)
		buzz(24)
	_update_hud()
	_check_end()

func _buy(kind: String) -> bool:
	if finished:
		return false
	if kind == "glove" and gloves >= 6:
		return false
	var cost: int = _cost(kind)
	if coins < float(cost):
		if deny_t <= 0.0:
			deny_t = 0.8
			_popup_low("Need %s more coins" % _fmt(float(cost) - coins),
				Color(0.80, 0.32, 0.20))
			sfx("fail", 0.85)
		return false
	coins -= float(cost)
	match kind:
		"bee":
			bees += 1
		"hive":
			hives += 1
		"glove":
			gloves += 1
	flash[kind] = 0.35
	var rect: Rect2 = _card_rect(_card_index(kind))
	burst(rect.get_center(), accent(), 18, 280.0)
	_popup_low("Worker bee!" if kind == "bee" else
		("New hive!" if kind == "hive" else "Richer taps!"), Color(0.16, 0.55, 0.28))
	sfx("success", 1.05)
	buzz(22)
	_update_hud()
	return true

func _card_index(kind: String) -> int:
	return 0 if kind == "bee" else (1 if kind == "hive" else 2)

func _tap_chip(v: int) -> void:
	if finished:
		return
	if not bool(unlocked[v]):
		var cost: int = int(UNLOCK_COST[v])
		if coins < float(cost):
			if deny_t <= 0.0:
				deny_t = 0.8
				_popup_low("%s needs %s coins" % [str(VARIETIES[v]), _fmt(float(cost))],
					Color(0.80, 0.32, 0.20))
				sfx("fail", 0.85)
			return
		coins -= float(cost)
		unlocked[v] = true
		active = v
		flash["chip%d" % v] = 0.4
		_popup_low("%s honey unlocked!" % str(VARIETIES[v]), Color(0.16, 0.55, 0.28))
		burst(_chip_rect(v).get_center(), JAR_COLS[v], 24, 300.0)
		sfx("merge", 1.10)
		buzz(28)
	else:
		active = v
		sfx("select", 1.15)
	_update_hud()

func _check_end() -> void:
	if finished:
		return
	if earned >= target:
		finished = true
		var bonus: int = int(time_left) * 10
		score = int(earned) + bonus
		for i in 4:
			burst(Vector2(W() * (0.2 + 0.2 * float(i)), 340.0),
				[accent(), accent2(), Color(1.0, 0.55, 0.70), Color(0.55, 0.80, 1.0)][i],
				28, 350.0)
		game_over(true, "Honey target smashed with %ds to spare!\nEarned %s coins  •  Time bonus +%d" % [
			int(time_left), _fmt(earned), bonus])
	elif time_left <= 0.0:
		finished = true
		score = int(earned)
		game_over(false, "Winter ended at %s of %s coins.\nSell in season and expand earlier!" % [
			_fmt(earned), _fmt(target)])

func tick_game(delta: float) -> void:
	if finished:
		return
	elapsed += delta
	time_left -= delta
	deny_t = maxf(0.0, deny_t - delta)
	for k in flash.keys():
		flash[k] = float(flash[k]) - delta
		if float(flash[k]) <= 0.0:
			flash.erase(k)
	var season: int = _season()
	if season != last_season:
		last_season = season
		_popup_low("%s! %s demand x2" % [str(SEASONS[season]), str(VARIETIES[season])],
			Color(0.75, 0.45, 0.05))
		sfx("collect", 0.95 + float(season) * 0.12)
		burst(Vector2(W() / 2.0, 250.0), accent(), 20, 300.0)
	# flowers regrow (fastest in spring, slowest in winter)
	for i in 8:
		bloom[i] = minf(1.0, float(bloom[i]) + float(REGROW[season]) * delta)
	# golden flower cycle
	golden_timer -= delta
	if golden_timer <= 0.0:
		if golden >= 0:
			golden = -1
			golden_timer = rng.randf_range(10.0, 15.0)
		else:
			golden = rng.randi() % 8
			golden_timer = 6.0
			bloom[golden] = 1.0
	# worker bees gather; hives convert nectar to jars of active variety
	nectar = minf(nectar + float(bees) * 1.4 * delta, _nectar_cap())
	var conv: float = minf(nectar, _conv_rate() * NECTAR_PER_JAR * delta)
	nectar -= conv
	jars[active] = float(jars[active]) + conv / NECTAR_PER_JAR
	# aggregated tap feedback, de-stacked at the hive
	tap_popup_t -= delta
	if tap_accum >= 6.0 and tap_popup_t <= 0.0:
		tap_popup_t = 0.85
		popup(Vector2(W() / 2.0 + float((tap_count % 3) - 1) * 150.0, 560.0),
			"+%d nectar" % int(round(tap_accum)), Color(0.80, 0.55, 0.05))
		tap_accum = 0.0
	if milestone < 3 and earned >= target * 0.25 * float(milestone + 1):
		milestone += 1
		_popup_low("%d%% of target!" % (milestone * 25), Color(0.16, 0.60, 0.30))
		sfx("collect", 0.95 + float(milestone) * 0.12)
	var sec: int = int(ceil(time_left))
	if sec != last_sec:
		last_sec = sec
		if sec <= 10 and sec > 0:
			sfx("tap", 1.5)
	score = int(earned)
	_check_end()

func hud_text() -> String:
	return "Yr%d %s %ds" % [level, str(SEASONS[_season()]), maxi(0, int(ceil(time_left)))]

func _fmt(n: float) -> String:
	if n < 1000.0:
		return str(int(n))
	if n < 1000000.0:
		var v: float = n / 1000.0
		return ("%.1fk" % v).replace(".0k", "k")
	var v2: float = n / 1000000.0
	return ("%.2fM" % v2).replace(".00M", "M")

# ---------------------------------------------------------------- input
func _chip_rect(v: int) -> Rect2:
	return Rect2(28.0 + float(v) * 170.0, 592.0, 162.0, 92.0)

func _sell_rect() -> Rect2:
	return Rect2(28.0, 696.0, W() - 56.0, 76.0)

func _card_rect(i: int) -> Rect2:
	return Rect2(28.0, 784.0 + float(i) * 122.0, W() - 56.0, 112.0)

func press(pos: Vector2) -> void:
	if finished:
		return
	for v in 4:
		if _chip_rect(v).has_point(pos):
			_tap_chip(v)
			return
	if _sell_rect().has_point(pos):
		_sell_all()
		return
	var kinds: Array = ["bee", "hive", "glove"]
	for i in 3:
		if _card_rect(i).has_point(pos):
			_buy(kinds[i])
			return
	# nearest flower within a generous touch radius
	var best: int = -1
	var best_d: float = 92.0
	for i in 8:
		var d: float = pos.distance_to(_flower_pos(i) + Vector2(0, -30))
		if d < best_d:
			best_d = d
			best = i
	if best >= 0:
		_tap_flower(best)

# ---------------------------------------------------------------- drawing
func _ellipse_pts(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 36:
		var a: float = float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func _draw_coin(c: Control, center: Vector2, r: float) -> void:
	c.draw_circle(center, r, Color(0.92, 0.68, 0.12))
	c.draw_circle(center, r * 0.78, Color(1.0, 0.82, 0.28))
	c.draw_arc(center, r * 0.78, 0, TAU, 28, Color(0.80, 0.56, 0.08), 2.5, true)
	dtext(c, "¢", center, int(r * 1.35), Color(0.52, 0.34, 0.03))

func _draw_bee(c: Control, pos: Vector2, s: float, phase: float) -> void:
	var flap: float = sin(time_alive * 34.0 + phase) * 0.35
	c.draw_polygon(_ellipse_pts(pos + Vector2(-s * 0.35, -s * 0.55), s * 0.42, s * 0.24),
		PackedColorArray([Color(1, 1, 1, 0.75)]))
	c.draw_polygon(_ellipse_pts(pos + Vector2(s * 0.30, -s * 0.60 - flap * s * 0.2),
		s * 0.42, s * 0.24), PackedColorArray([Color(1, 1, 1, 0.65)]))
	c.draw_polygon(_ellipse_pts(pos, s * 0.78, s * 0.58),
		PackedColorArray([Color(1.0, 0.78, 0.18)]))
	for k in 2:
		var sx: float = pos.x + (float(k) - 0.5) * s * 0.55
		c.draw_line(Vector2(sx, pos.y - s * 0.50), Vector2(sx, pos.y + s * 0.50),
			Color(0.22, 0.16, 0.08), s * 0.26, true)
	c.draw_circle(pos + Vector2(s * 0.62, -s * 0.10), s * 0.34, Color(0.25, 0.18, 0.10))
	c.draw_circle(pos + Vector2(s * 0.72, -s * 0.20), s * 0.10, Color.WHITE)
	c.draw_polygon(PackedVector2Array([pos + Vector2(-s * 0.78, 0),
		pos + Vector2(-s * 1.05, s * 0.12), pos + Vector2(-s * 0.74, s * 0.28)]),
		PackedColorArray([Color(0.22, 0.16, 0.08)]))

func _draw_flower(c: Control, i: int) -> void:
	var base: Vector2 = _flower_pos(i)
	var b: float = float(bloom[i])
	var is_golden: bool = i == golden
	var sway: float = sin(time_alive * 1.9 + float(i) * 1.4) * 5.0
	var head: Vector2 = base + Vector2(sway, -52.0 - b * 22.0)
	# stem + leaves
	c.draw_line(base + Vector2(0, 46), head, Color(0.24, 0.58, 0.28), 8.0, true)
	c.draw_polygon(PackedVector2Array([base + Vector2(0, 30),
		base + Vector2(-42, 6), base + Vector2(-6, -2)]),
		PackedColorArray([Color(0.32, 0.70, 0.34)]))
	c.draw_polygon(PackedVector2Array([base + Vector2(0, 36),
		base + Vector2(42, 12), base + Vector2(6, 4)]),
		PackedColorArray([Color(0.26, 0.62, 0.30)]))
	if is_golden:
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 6.0)
		c.draw_circle(head, 62.0 + pulse * 8.0, Color(1.0, 0.85, 0.25, 0.30))
		c.draw_arc(head, 58.0 + pulse * 6.0, 0, TAU, 40, Color(1.0, 0.80, 0.20, 0.9), 5.0, true)
	# petals scale with bloom; wilted flowers droop small and pale
	var petal_r: float = 13.0 + b * 19.0
	var ring: float = 12.0 + b * 22.0
	var col: Color = Color(1.0, 0.80, 0.18) if is_golden else PETAL_COLS[i]
	if b < 0.35 and not is_golden:
		col = col.lerp(Color(0.72, 0.68, 0.60), 0.55)
	for k in 6:
		var a: float = float(k) * TAU / 6.0 + float(i) * 0.4
		c.draw_circle(head + Vector2(cos(a), sin(a)) * ring, petal_r, col)
		c.draw_circle(head + Vector2(cos(a), sin(a)) * ring + Vector2(-4, -5),
			petal_r * 0.35, Color(1, 1, 1, 0.45))
	c.draw_circle(head, 12.0 + b * 10.0, Color(1.0, 0.62, 0.12) if is_golden
		else Color(0.55, 0.34, 0.14))
	for k in 5:
		var a2: float = float(k) * TAU / 5.0
		c.draw_circle(head + Vector2(cos(a2), sin(a2)) * (6.0 + b * 5.0), 3.2,
			Color(1.0, 0.88, 0.40))
	if is_golden:
		c.draw_polygon(star_points(head + Vector2(44, -44), 18, 8),
			PackedColorArray([Color(1.0, 0.85, 0.25)]))

func _draw_hive(c: Control, base: Vector2, s: float, boxes: int) -> void:
	# base = ground centre; stacked hive boxes with a roof
	var shown: int = mini(boxes, 4)
	for i in shown:
		var y0: float = base.y - float(i + 1) * s * 0.34
		var wdt: float = s * (1.30 - float(i) * 0.10)
		rrect(c, Rect2(base.x - wdt / 2.0, y0, wdt, s * 0.34), 8,
			Color(0.98, 0.72, 0.22) if i % 2 == 0 else Color(0.94, 0.62, 0.16),
			Color(0.62, 0.40, 0.10), 2)
	var roof_y: float = base.y - float(shown) * s * 0.34
	c.draw_polygon(PackedVector2Array([base + Vector2(-s * 0.78, roof_y - s * 0.34),
		base + Vector2(s * 0.78, roof_y - s * 0.34),
		base + Vector2(s * 0.52, roof_y - s * 0.72),
		base + Vector2(-s * 0.52, roof_y - s * 0.72)]),
		PackedColorArray([Color(0.55, 0.36, 0.18)]))
	# entrance slot + honey drip
	rrect(c, Rect2(base.x - s * 0.30, base.y - s * 0.20, s * 0.60, s * 0.13), 6,
		Color(0.30, 0.19, 0.08))
	c.draw_circle(base + Vector2(s * 0.42, base.y - s * 0.30), s * 0.09,
		Color(1.0, 0.72, 0.18))

func _draw_jar(c: Control, center: Vector2, s: float, col: Color) -> void:
	rrect(c, Rect2(center + Vector2(-s * 0.34, -s * 0.28), Vector2(s * 0.68, s * 0.72)),
		int(s * 0.16), Color(0.92, 0.97, 1.0, 0.85), Color(0.65, 0.72, 0.78), 2)
	rrect(c, Rect2(center + Vector2(-s * 0.28, -s * 0.08), Vector2(s * 0.56, s * 0.46)),
		int(s * 0.12), col)
	rrect(c, Rect2(center + Vector2(-s * 0.38, -s * 0.46), Vector2(s * 0.76, s * 0.20)),
		int(s * 0.08), Color(0.72, 0.48, 0.22), Color(0.50, 0.32, 0.14), 2)
	c.draw_circle(center + Vector2(-s * 0.14, s * 0.02), s * 0.08, Color(1, 1, 1, 0.65))

func draw_game(c: Control) -> void:
	var w: float = W()
	var season: int = _season()
	_draw_progress(c, season)
	# seasonal sky tint + sun / snow / leaves
	var tints: Array = [Color(1.0, 0.75, 0.85, 0.20), Color(1.0, 0.90, 0.45, 0.22),
		Color(0.95, 0.55, 0.25, 0.22), Color(0.85, 0.92, 1.0, 0.30)]
	c.draw_rect(Rect2(0, 176, w, 372), tints[season])
	c.draw_circle(Vector2(w - 76, 232), 40, Color(1.0, 0.90, 0.45, 0.40))
	c.draw_circle(Vector2(w - 76, 232), 30, Color(1.0, 0.88, 0.40))
	for i in 14:
		var fx: float = fmod(float(i) * 97.0 + time_alive * (14.0 + float(i % 4) * 5.0), w + 40.0) - 20.0
		var fy: float = 196.0 + fmod(float(i) * 53.0 + time_alive * 22.0, 330.0)
		match season:
			0:
				c.draw_circle(Vector2(fx, fy), 5.0, Color(1.0, 0.70, 0.82, 0.75))
			2:
				c.draw_polygon(PackedVector2Array([Vector2(fx, fy - 7), Vector2(fx + 6, fy),
					Vector2(fx, fy + 7), Vector2(fx - 6, fy)]),
					PackedColorArray([Color(0.92, 0.52, 0.20, 0.80)]))
			3:
				c.draw_circle(Vector2(fx, fy), 4.5, Color(1, 1, 1, 0.90))
	# season banner
	rrect(c, Rect2(w / 2.0 - 252, 168, 504, 48), 24, Color(1.0, 0.98, 0.90, 0.94),
		accent().darkened(0.10), 2)
	dtext(c, "%s %s — %s demand x2!" % [str(SEASON_ICON[season]), str(SEASONS[season]),
		str(VARIETIES[season])], Vector2(w / 2.0, 192), 28, INK_DARK)
	# meadow ground
	c.draw_rect(Rect2(0, 500, w, 52), Color(0.40, 0.74, 0.36) if season != 3
		else Color(0.88, 0.93, 0.98))
	c.draw_rect(Rect2(0, 500, w, 10), Color(0.52, 0.84, 0.44) if season != 3
		else Color(0.96, 0.98, 1.0))
	for i in 8:
		_draw_flower(c, i)
	# hive at meadow centre-back + count label
	_draw_hive(c, Vector2(w / 2.0, 548), 74.0, hives)
	if hives > 1:
		c.draw_circle(Vector2(w / 2.0 + 62, 470), 24, accent())
		dtext(c, "x%d" % hives, Vector2(w / 2.0 + 62, 470), 25, INK_DARK)
	# worker bees looping between hive and flowers
	var shown_bees: int = mini(bees + 2, 9)
	for i in shown_bees:
		var ph: float = time_alive * (0.55 + float(i % 3) * 0.13) + float(i) * 1.37
		var target_f: Vector2 = _flower_pos(i % 8) + Vector2(0, -86)
		var hive_p := Vector2(w / 2.0, 478)
		var tt: float = 0.5 + 0.5 * sin(ph)
		var pos: Vector2 = hive_p.lerp(target_f, tt) + Vector2(0, -sin(tt * PI) * 46.0)
		_draw_bee(c, pos, 17.0, float(i) * 2.1)
	_draw_stats(c)
	for v in 4:
		_draw_chip(c, v)
	_draw_sell(c)
	var kinds: Array = ["bee", "hive", "glove"]
	for i in 3:
		_draw_card(c, i, kinds[i])
	dtext(c, "Hold jars for their season — favoured honey x2!",
		Vector2(w / 2.0, 1256), 27, Color(0.34, 0.22, 0.08, 0.96), false)

func _draw_progress(c: Control, season: int) -> void:
	var w: float = W()
	# dark backing behind the white/amber core HUD labels so the sky
	# cannot swallow the Score/season text (Patch 5)
	rrect(c, Rect2(14.0, 10.0, w - 132.0, 64.0), 20,
		Color(0.30, 0.19, 0.05, 0.88), Color(1, 1, 1, 0.45), 2)
	rrect(c, Rect2(28, 100, w - 56, 70), 22, Color(1.0, 0.98, 0.90, 0.96),
		Color(0.85, 0.65, 0.35), 2)
	dtext(c, "◎ " + _fmt(target), Vector2(122, 121), 28, INK_DARK)
	dtext(c, _fmt(earned) + " earned", Vector2(w / 2.0, 121), 28, Color(0.16, 0.55, 0.28))
	var urgent: bool = time_left <= 10.0
	dtext(c, "◷ %ds" % maxi(0, int(ceil(time_left))), Vector2(w - 106, 121), 28,
		Color(0.88, 0.24, 0.18) if urgent else INK_DARK)
	var bar := Rect2(48, 138, w - 96, 22)
	rrect(c, bar, 11, Color(0.90, 0.84, 0.68))
	var frac: float = clampf(earned / target, 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 11,
			Color(0.98, 0.72, 0.18))
		rrect(c, Rect2(bar.position + Vector2(4, 3),
			Vector2(maxf(0.0, bar.size.x * frac - 8), 8)), 4, Color(1, 1, 1, 0.45))
	# season pips on the bar track
	for s in 4:
		var px: float = bar.position.x + bar.size.x * (float(s) + 0.5) / 4.0
		c.draw_circle(Vector2(px, bar.position.y + 11), 7.0,
			accent() if s == season else Color(0.75, 0.68, 0.52))

func _draw_stats(c: Control) -> void:
	var pills: Array = [Rect2(28, 556, 212, 46), Rect2(254, 556, 212, 46),
		Rect2(480, 556, 212, 46)]
	for r in pills:
		rrect(c, r, 23, Color(1.0, 0.98, 0.90, 0.94), Color(0.85, 0.65, 0.35), 2)
	_draw_coin(c, Vector2(64, 579), 16.0)
	dtext(c, _fmt(coins), Vector2(150, 579), 32, INK_DARK)
	dtext(c, "✿ %s nectar" % _fmt(nectar), Vector2(360, 579), 27, Color(0.62, 0.36, 0.04))
	dtext(c, "%s jars" % _fmt(_jars_total()), Vector2(586, 579), 29, Color(0.16, 0.55, 0.28))

func _draw_chip(c: Control, v: int) -> void:
	var rect: Rect2 = _chip_rect(v)
	var is_unlocked: bool = bool(unlocked[v])
	var is_active: bool = active == v and is_unlocked
	var favoured: bool = v == _season()
	var base: Color = Color(1.0, 0.98, 0.90, 0.97) if is_unlocked else Color(0.88, 0.84, 0.76, 0.95)
	rrect(c, rect, 20, base,
		accent() if is_active else (Color(0.98, 0.72, 0.18) if favoured and is_unlocked
			else Color(0.80, 0.72, 0.58)),
		4 if is_active or (favoured and is_unlocked) else 2)
	if flash.has("chip%d" % v):
		rrect(c, rect, 20, Color(1.0, 0.90, 0.45,
			clampf(float(flash["chip%d" % v]) * 1.4, 0.0, 0.55)))
	_draw_jar(c, rect.position + Vector2(31, 50), 46.0, JAR_COLS[v]
		if is_unlocked else Color(0.70, 0.66, 0.60))
	dtext(c, str(VARIETIES[v]), rect.position + Vector2(105, 24), 19,
		INK_DARK if is_unlocked else Color(0.38, 0.33, 0.26))
	if is_unlocked:
		dtext(c, "%s jars" % _fmt(float(jars[v])), rect.position + Vector2(105, 50), 25,
			Color(0.13, 0.47, 0.24))
		dtext(c, "%s¢ x%s" % [_fmt(_price(v)), str(_demand_mult(v))],
			rect.position + Vector2(105, 75), 22,
			Color(0.68, 0.35, 0.03) if favoured else Color(0.45, 0.36, 0.22))
		if is_active:
			dtext(c, "▶", rect.position + Vector2(18, 80), 24, accent().darkened(0.35))
	else:
		dtext(c, "Lock " + _fmt(float(int(UNLOCK_COST[v]))),
			rect.position + Vector2(105, 58), 22, Color(0.40, 0.32, 0.20))
	if favoured:
		c.draw_polygon(star_points(rect.position + Vector2(18, 16), 12, 6),
			PackedColorArray([Color(1.0, 0.80, 0.20)]))

func _draw_sell(c: Control) -> void:
	var rect: Rect2 = _sell_rect()
	var value: float = _sell_value()
	var ready: bool = value >= 1.0
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	rrect(c, rect, 26, Color(0.30, 0.72, 0.38) if ready else Color(0.78, 0.74, 0.66),
		Color(1, 1, 1, 0.75 if ready and pulse > 0.5 else 0.35), 3 if ready else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6), Vector2(rect.size.x - 16, 24)), 12,
		Color(1, 1, 1, 0.22 if ready else 0.10))
	_draw_jar(c, rect.position + Vector2(58, 40), 56.0, JAR_COLS[active])
	dtext(c, "SELL ALL JARS  +%s coins" % _fmt(value), rect.get_center() + Vector2(24, 0),
		36, Color.WHITE if ready else Color(0.45, 0.42, 0.36))

func _draw_card(c: Control, i: int, kind: String) -> void:
	var rect: Rect2 = _card_rect(i)
	var cost: int = _cost(kind)
	var maxed: bool = kind == "glove" and gloves >= 6
	var afford: bool = not maxed and coins >= float(cost)
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	rrect(c, rect, 24, Color(1.0, 0.98, 0.90, 0.97),
		accent() if afford else Color(0.80, 0.72, 0.58),
		4 if afford and pulse > 0.5 else 2)
	if flash.has(kind):
		rrect(c, rect, 24, Color(1.0, 0.90, 0.45,
			clampf(float(flash[kind]) * 1.6, 0.0, 0.55)))
	var icon_c: Vector2 = rect.position + Vector2(66, 56)
	match kind:
		"bee":
			_draw_bee(c, icon_c, 40.0, 1.0)
		"hive":
			_draw_hive(c, icon_c + Vector2(0, 40), 62.0, 3)
		"glove":
			# nectar glove: mitten with honey drop
			rrect(c, Rect2(icon_c + Vector2(-26, -38), Vector2(52, 66)), 24,
				Color(0.35, 0.72, 0.40), Color(0.22, 0.52, 0.28), 3)
			c.draw_circle(icon_c + Vector2(30, 2), 17, Color(0.35, 0.72, 0.40))
			rrect(c, Rect2(icon_c + Vector2(-28, 26), Vector2(56, 20)), 9,
				Color(0.98, 0.72, 0.22), Color(0.70, 0.48, 0.12), 2)
			c.draw_polygon(PackedVector2Array([icon_c + Vector2(0, -26),
				icon_c + Vector2(13, -4), icon_c + Vector2(-13, -4)]),
				PackedColorArray([Color(1.0, 0.78, 0.20)]))
			c.draw_circle(icon_c + Vector2(0, 2), 12, Color(1.0, 0.72, 0.18))
	var title: String = ""
	var sub: String = ""
	match kind:
		"bee":
			title = "Worker Bees  x%d" % bees
			sub = "+1.4 nectar/sec each"
		"hive":
			title = "Hives  x%d" % hives
			sub = "Fill jars faster (+1.1/sec)"
		"glove":
			title = "Nectar Gloves  Lv%d" % gloves
			sub = "MAX gloves!" if maxed else "Tap flowers for +2 nectar"
	dtext(c, title, rect.position + Vector2(296, 38), 32, INK_DARK)
	dtext(c, sub, rect.position + Vector2(296, 80), 27, Color(0.40, 0.30, 0.18), false)
	var pill := Rect2(rect.position.x + rect.size.x - 176, rect.position.y + 26, 148, 60)
	rrect(c, pill, 30, Color(0.30, 0.72, 0.38) if afford else Color(0.78, 0.74, 0.68),
		Color(1, 1, 1, 0.6), 2)
	if maxed:
		dtext(c, "MAX", pill.get_center(), 32, Color.WHITE)
	else:
		_draw_coin(c, pill.position + Vector2(34, 30), 16.0)
		dtext(c, _fmt(float(cost)), pill.get_center() + Vector2(18, 0), 32,
			Color.WHITE if afford else Color(0.45, 0.40, 0.34))

# ---------------------------------------------------------------- bot
func selftest_step(_i: int) -> void:
	# Greedy apiary bot: sell when jars are worth banking, unlock the
	# in-season variety, buy best-payback upgrades, tap the best flower.
	if finished:
		return
	var season: int = _season()
	# Bank jars when favoured stock is held or coins are needed.
	if _sell_value() >= 45.0 or (float(jars[season]) > 0.5 and _sell_value() >= 20.0):
		_sell_all(true)
	# Unlock current/next season variety when affordable (sell first if close).
	for v in range(1, 4):
		if not bool(unlocked[v]) and v in [season, (season + 1) % 4]:
			if coins < float(int(UNLOCK_COST[v])) and coins + _sell_value() >= float(int(UNLOCK_COST[v])):
				_sell_all(true)
			if coins >= float(int(UNLOCK_COST[v])):
				_tap_chip(v)
	# Produce the best-priced unlocked variety.
	var best_v: int = 0
	for v in 4:
		if bool(unlocked[v]) and _price(v) > _price(best_v):
			best_v = v
	active = best_v
	# Buy best payback while it pays back well before winter ends.
	while true:
		var options: Array = [["bee", 1.4 / NECTAR_PER_JAR * _price(active)],
			["hive", 1.1 * _price(active) if nectar > 15.0 else 0.2],
			["glove", 30.0 * 2.0 * 0.9 / NECTAR_PER_JAR * _price(active)]]
		var best_kind: String = ""
		var best_payback: float = 1e18
		for opt in options:
			var kind: String = str(opt[0])
			if kind == "glove" and gloves >= 6:
				continue
			var cost: int = _cost(kind)
			if coins >= float(cost) and float(opt[1]) > 0.0:
				var payback: float = float(cost) / float(opt[1])
				if payback < best_payback:
					best_payback = payback
					best_kind = kind
		if best_kind == "" or best_payback > time_left * 0.9:
			break
		if not _buy(best_kind):
			break
	# Tap golden, else fullest bloom.
	if golden >= 0:
		_tap_flower(golden)
	else:
		var best_i: int = 0
		for i in 8:
			if float(bloom[i]) > float(bloom[best_i]):
				best_i = i
		_tap_flower(best_i)

# Menu motif (extracted verbatim from core draw_menu_art, "beehive" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# stacked hive with roof, looping bees, flowers and a honey jar
	for bh_i in 3:
		var bh_w: float = 132.0 - float(bh_i) * 14.0
		rrect(c, Rect2(center + Vector2(-bh_w / 2.0, 58.0 - float(bh_i + 1) * 34.0),
			Vector2(bh_w, 34.0)), 10,
			Color(0.98, 0.72, 0.22) if bh_i % 2 == 0 else Color(0.94, 0.62, 0.16),
			Color(0.62, 0.40, 0.10), 2)
	c.draw_polygon(PackedVector2Array([center + Vector2(-82, -44),
		center + Vector2(82, -44), center + Vector2(54, -82),
		center + Vector2(-54, -82)]), PackedColorArray([Color(0.55, 0.36, 0.18)]))
	rrect(c, Rect2(center + Vector2(-30, 36), Vector2(60, 14)), 7,
		Color(0.30, 0.19, 0.08))
	c.draw_circle(center + Vector2(46, 24), 9.0, accent())
	for bh_i in 3:
		var bh_ph: float = time_alive * 1.6 + float(bh_i) * 2.1
		var bh_bp: Vector2 = center + Vector2(cos(bh_ph) * 104.0,
			-52.0 + sin(bh_ph * 1.7) * 30.0)
		c.draw_circle(bh_bp + Vector2(-8, -11), 9.0, Color(1, 1, 1, 0.75))
		c.draw_circle(bh_bp + Vector2(8, -11), 9.0, Color(1, 1, 1, 0.65))
		c.draw_circle(bh_bp, 15.0, Color(1.0, 0.78, 0.18))
		c.draw_line(bh_bp + Vector2(-5, -13), bh_bp + Vector2(-5, 13),
			Color(0.22, 0.16, 0.08), 6.0, true)
		c.draw_line(bh_bp + Vector2(6, -12), bh_bp + Vector2(6, 12),
			Color(0.22, 0.16, 0.08), 6.0, true)
		c.draw_circle(bh_bp + Vector2(14, -3), 8.0, Color(0.25, 0.18, 0.10))
	var bh_flowers: Array = [[Vector2(-96, 78), Color(1.0, 0.45, 0.62)],
		[Vector2(-58, 96), Color(0.78, 0.55, 0.98)],
		[Vector2(96, 84), Color(0.98, 0.60, 0.25)]]
	for bh_spec in bh_flowers:
		var bh_fp: Vector2 = center + (bh_spec[0] as Vector2)
		var bh_col: Color = bh_spec[1]
		c.draw_line(bh_fp + Vector2(0, 34), bh_fp, accent2(), 6.0, true)
		for bh_k in 6:
			var bh_a: float = float(bh_k) * TAU / 6.0
			c.draw_circle(bh_fp + Vector2(cos(bh_a), sin(bh_a)) * 17.0, 14.0, bh_col)
		c.draw_circle(bh_fp, 11.0, Color(1.0, 0.85, 0.35))
	# honey jar front-right
	var bh_jar: Vector2 = center + Vector2(58, 92)
	rrect(c, Rect2(bh_jar + Vector2(-24, -20), Vector2(48, 50)), 12,
		Color(0.92, 0.97, 1.0, 0.90), Color(0.65, 0.72, 0.78), 2)
	rrect(c, Rect2(bh_jar + Vector2(-19, -4), Vector2(38, 30)), 9, accent())
	rrect(c, Rect2(bh_jar + Vector2(-27, -34), Vector2(54, 15)), 7,
		Color(0.72, 0.48, 0.22), Color(0.50, 0.32, 0.14), 2)
	c.draw_circle(bh_jar + Vector2(-9, 6), 5.0, Color(1, 1, 1, 0.65))
	c.draw_polygon(star_points(center + Vector2(-104, -96), 17, 8),
		PackedColorArray([accent()]))
