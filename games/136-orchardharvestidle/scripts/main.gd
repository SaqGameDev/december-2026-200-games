# Orchard Harvest Idle — pick, press and time the seasons.
# Tap the orchard to pick apples. Apples sell raw for coins, or cider
# presses slowly convert them into cider that sells for far more per
# apple — so every harvest is a choice: sell raw now to fund upgrades,
# or press and wait. The year runs summer, autumn, winter, spring,
# twenty seconds a season, and the seasons move both yield and prices:
# autumn is a glut (huge yield, raw apples nearly worthless), winter
# is scarce (thin picking, but stored cider sells at a premium),
# spring blossom yields little at middling prices. Plant rows of
# auto-pickers, add presses, climb with better ladders and baskets,
# and open a market stall that lifts every price. Reach the year's
# coin goal before spring ends.
extends "res://scripts/core.gd"

var coins: float = 20.0
var apples: float = 0.0
var cider: float = 0.0
var earned: float = 0.0
var goal: int = 1500
var season: int = 0            # 0 summer, 1 autumn, 2 winter, 3 spring
var season_t: float = 0.0      # seconds into the season
var elapsed: float = 0.0
var rows_planted: int = 0
var presses: int = 0
var ladder: int = 0
var stall: int = 0
var finished: bool = false
var tap_count: int = 0
var tap_accum: float = 0.0
var tap_popup_t: float = 0.0
var tree_pulse: float = 0.0
var press_anim: float = 0.0
var deny_t: float = 0.0
var popup_n: int = 0
var flash: Dictionary = {}
var bot_tap_every: int = 6  # self-test tap pace (scratch sims vary it)

const SEASON_LEN := 20.0
const SEASON_NAMES: Array = ["Summer", "Autumn", "Winter", "Spring"]
const SEASON_YIELD: Array = [1.0, 1.8, 0.35, 0.6]
const APPLE_PRICE: Array = [2.0, 1.0, 5.0, 3.0]
const CIDER_PRICE: Array = [10.0, 7.0, 22.0, 14.0]
const APPLES_PER_CIDER := 4.0
const PRESS_RATE := 3.0        # apples per second per press
const LADDER_MAX := 8
const STALL_MAX := 5
const INK := Color(0.16, 0.24, 0.14)
const CREAM := Color(1.0, 0.98, 0.92)

func game_config() -> Dictionary:
	return {
		"title": "Orchard Harvest Idle",
		"subtitle": "Pick apples, press cider, time the seasons!",
		"howto": "Tap the orchard to pick apples. Sell them raw for coins, or let cider presses convert them into cider worth far more per apple — but pressing takes time, so every harvest asks: sell now to fund upgrades, or press and wait?\n\nThe year runs summer, autumn, winter, spring, and the seasons move yield and prices. Autumn is a glut: trees drip with apples but raw fruit sells for almost nothing, so press it. Winter picking is thin, yet stored cider sells at a scarce-season premium. Spring blossom yields little at middling prices.\n\nSpend coins to plant rows of auto-pickers, add cider presses, climb with better ladders and baskets, and open a market stall that lifts every price. Reach the year's coin goal before spring ends. Later years set bigger goals and start with a head start.",
		"hint": "Sell cider in winter for premium",
		"motif": "orchardharvest",
		"has_levels": true,
		"bg_top": Color(0.13, 0.32, 0.20), "bg_bot": Color(0.24, 0.42, 0.18),
		"accent": Color(0.90, 0.22, 0.20), "accent2": Color(0.98, 0.72, 0.22),
		"panel": Color(0.10, 0.26, 0.16, 0.94),
	}

func reset_game() -> void:
	rows_planted = mini((level - 1) / 2, 4)
	presses = mini((level - 1) / 3, 3)
	ladder = mini((level - 1) / 3, 4)
	stall = mini((level - 1) / 4, 3)
	coins = 20.0 + 30.0 * float(mini(level - 1, 10))
	apples = 0.0
	cider = 0.0
	earned = 0.0
	# Patch 10: cap goal at L12 value — head start caps by ~L13 and
	# the year is fixed at 80s; uncapped L25 goal 12300 outran earn rate.
	goal = 1500 + 450 * mini(level - 1, 11)
	season = 0
	season_t = 0.0
	elapsed = 0.0
	finished = false
	tap_count = 0
	tap_accum = 0.0
	tap_popup_t = 0.0
	tree_pulse = 0.0
	press_anim = 0.0
	deny_t = 0.0
	popup_n = 0
	flash.clear()

# ---------------------------------------------------------------- economy
func _yield_mult() -> float:
	return float(SEASON_YIELD[season])

func _price_mult() -> float:
	return 1.0 + 0.25 * float(stall)

func _apple_price() -> float:
	return float(APPLE_PRICE[season]) * _price_mult()

func _cider_price() -> float:
	return float(CIDER_PRICE[season]) * _price_mult()

func _tap_yield() -> float:
	return float(2 + ladder) * _yield_mult()

func _auto_rate() -> float:
	# apples per second from planted rows
	return float(rows_planted) * 1.2 * _yield_mult()

func _press_capacity() -> float:
	return float(presses) * PRESS_RATE

func _cost(kind: String) -> int:
	match kind:
		"row":
			return int(round(30.0 * pow(1.8, float(rows_planted))))
		"press":
			return int(round(60.0 * pow(2.0, float(presses))))
		"ladder":
			return int(round(40.0 * pow(2.1, float(ladder))))
		"stall":
			return int(round(120.0 * pow(2.3, float(stall))))
	return 0

func _time_left() -> float:
	return SEASON_LEN * 4.0 - elapsed

func _popup_low(text: String, col: Color) -> void:
	# Alternating anchors 62px apart over the orchard grass, clear of
	# the stats pills and sell buttons below the scene.
	popup_n += 1
	var px: float = 720.0 / 2.0 + float((popup_n % 3) - 1) * 150.0
	var py: float = 470.0 if popup_n % 2 == 0 else 408.0
	popup(Vector2(px, py), text, col)

func _earn(amount: float) -> void:
	coins += amount
	earned += amount
	score = int(earned)

func _tap_trees() -> void:
	if finished:
		return
	var gain: float = _tap_yield()
	apples += gain
	tap_count += 1
	tap_accum += gain
	tree_pulse = 1.0
	var tx: float = rng.randf_range(90.0, 720.0 - 230.0)
	burst(Vector2(tx, rng.randf_range(280.0, 400.0)), accent(), 6, 190.0)
	sfx("pop", 0.95 + float(tap_count % 5) * 0.06)
	buzz(10)
	_update_hud()

func _sell_apples() -> void:
	if finished or apples < 1.0:
		if not finished and deny_t <= 0.0:
			deny_t = 0.8
			_popup_low("No apples to sell!", Color(1.0, 0.62, 0.52))
			sfx("fail", 0.85)
		return
	var amount: float = floor(apples) * _apple_price()
	apples -= floor(apples)
	_earn(amount)
	_popup_low("Sold apples +%dc" % int(amount), Color(0.62, 1.0, 0.68))
	burst(Vector2(180.0, 626.0), accent2(), 16, 260.0)
	sfx("collect", 1.05)
	buzz(20)
	_update_hud()
	_check_end()

func _sell_cider() -> void:
	if finished or cider < 1.0:
		if not finished and deny_t <= 0.0:
			deny_t = 0.8
			_popup_low("No cider yet — press apples!", Color(1.0, 0.62, 0.52))
			sfx("fail", 0.85)
		return
	var amount: float = floor(cider) * _cider_price()
	cider -= floor(cider)
	_earn(amount)
	_popup_low("Sold cider +%dc" % int(amount), Color(1.0, 0.86, 0.45))
	burst(Vector2(720.0 - 180.0, 626.0), accent2(), 18, 280.0)
	sfx("collect", 1.2)
	buzz(22)
	_update_hud()
	_check_end()

func _buy(kind: String) -> bool:
	if finished:
		return false
	if kind == "ladder" and ladder >= LADDER_MAX:
		return false
	if kind == "stall" and stall >= STALL_MAX:
		return false
	var cost: int = _cost(kind)
	if coins < float(cost):
		if deny_t <= 0.0:
			deny_t = 0.8
			_popup_low("Need %d more coins" % (cost - int(coins)),
				Color(1.0, 0.62, 0.52))
			sfx("fail", 0.85)
		return false
	coins -= float(cost)
	match kind:
		"row":
			rows_planted += 1
		"press":
			presses += 1
		"ladder":
			ladder += 1
		"stall":
			stall += 1
	flash[kind] = 0.35
	burst(_card_rect(_card_index(kind)).get_center(), accent2(), 18, 280.0)
	var names: Dictionary = {"row": "New row planted!",
		"press": "Cider press built!", "ladder": "Better ladders!",
		"stall": "Market stall upgraded!"}
	_popup_low(str(names[kind]), Color(0.62, 1.0, 0.68))
	sfx("success", 1.05)
	buzz(22)
	_update_hud()
	return true

func _card_index(kind: String) -> int:
	return 0 if kind == "row" else (1 if kind == "press"
		else (2 if kind == "ladder" else 3))

func _season_turn() -> void:
	season += 1
	season_t = 0.0
	if season >= 4:
		return
	var notes: Array = ["", "Autumn glut — press, don't sell raw!",
		"Winter — sell stored cider!", "Spring blossom — thin picking"]
	popup(Vector2(720.0 / 2.0, 292.0), str(notes[season]),
		Color(1.0, 0.94, 0.80))
	sfx("levelup", 0.9 + float(season) * 0.08)
	buzz(30)

func _check_end() -> void:
	if finished:
		return
	if earned >= float(goal):
		finished = true
		var bonus: int = int(_time_left()) * 5
		score = int(earned) + bonus
		for i in 4:
			burst(Vector2(720.0 * (0.2 + 0.2 * float(i)), 330.0),
				[accent(), accent2(), Color(0.55, 1.0, 0.65),
				Color(1.0, 0.85, 0.45)][i], 28, 350.0)
		game_over(true, "Year goal reached in %s!\nEarly bonus +%d  •  Earned %dc" % [
			str(SEASON_NAMES[season]), bonus, int(earned)])
	elif elapsed >= SEASON_LEN * 4.0:
		finished = true
		score = int(earned)
		game_over(false,
			"Spring ended at %dc of %dc.\nPress the autumn glut, sell cider in winter!" % [
			int(earned), goal])

func tick_game(delta: float) -> void:
	if finished:
		return
	elapsed += delta
	season_t += delta
	deny_t = maxf(0.0, deny_t - delta)
	tree_pulse = maxf(0.0, tree_pulse - delta * 5.0)
	for k in flash.keys():
		flash[k] = float(flash[k]) - delta
		if float(flash[k]) <= 0.0:
			flash.erase(k)
	if season_t >= SEASON_LEN and season < 3:
		_season_turn()
	# planted rows pick on their own
	if rows_planted > 0:
		apples += _auto_rate() * delta
	# presses convert apples to cider while stock lasts
	if presses > 0 and apples > 0.0:
		var pressed: float = minf(apples, _press_capacity() * delta)
		apples -= pressed
		cider += pressed / APPLES_PER_CIDER
		press_anim = minf(1.0, press_anim + delta * 3.0)
	else:
		press_anim = maxf(0.0, press_anim - delta * 2.0)
	# aggregated tap feedback over the grass
	tap_popup_t -= delta
	if tap_accum >= 6.0 and tap_popup_t <= 0.0:
		tap_popup_t = 0.85
		_popup_low("+%d apples" % int(tap_accum), Color(1.0, 0.88, 0.62))
		tap_accum = 0.0
	score = int(earned)
	_update_hud()
	_check_end()

func hud_text() -> String:
	return "Lv%d %s %ds" % [level, str(SEASON_NAMES[season]),
		maxi(0, int(ceil(_time_left())))]

func _fmt(n: float) -> String:
	if n < 1000.0:
		return str(int(n))
	if n < 1000000.0:
		var v: float = n / 1000.0
		return ("%.1fk" % v).replace(".0k", "k")
	var v2: float = n / 1000000.0
	return ("%.2fM" % v2).replace(".00M", "M")

# ---------------------------------------------------------------- input
func _scene_rect() -> Rect2:
	return Rect2(28.0, 182.0, 720.0 - 56.0, 338.0)

func _sell_rect(i: int) -> Rect2:
	var bw: float = (720.0 - 56.0 - 16.0) / 2.0
	return Rect2(28.0 + float(i) * (bw + 16.0), 590.0, bw, 72.0)

func _card_rect(i: int) -> Rect2:
	return Rect2(28.0, 676.0 + float(i) * 104.0, 720.0 - 56.0, 96.0)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if finished:
		return
	if _sell_rect(0).has_point(pos):
		_sell_apples()
		return
	if _sell_rect(1).has_point(pos):
		_sell_cider()
		return
	var kinds: Array = ["row", "press", "ladder", "stall"]
	for i in 4:
		if _card_rect(i).has_point(pos):
			_buy(kinds[i])
			return
	if _scene_rect().has_point(pos):
		_tap_trees()

# ---------------------------------------------------------------- drawing
func _hash(v: float) -> float:
	var x: float = sin(v * 127.1) * 43758.5453
	return x - floor(x)

func _season_sky() -> Color:
	return [Color(0.45, 0.78, 0.94), Color(0.96, 0.72, 0.44),
		Color(0.72, 0.80, 0.92), Color(0.62, 0.86, 0.82)][season]

func _season_grass() -> Color:
	return [Color(0.36, 0.72, 0.32), Color(0.66, 0.62, 0.28),
		Color(0.90, 0.93, 0.97), Color(0.44, 0.78, 0.40)][season]

func _canopy_col() -> Color:
	return [Color(0.22, 0.58, 0.26), Color(0.86, 0.48, 0.16),
		Color(0.42, 0.34, 0.30), Color(0.96, 0.72, 0.80)][season]

func _draw_tree(c: Control, base: Vector2, s: float, seed_i: int) -> void:
	var sway: float = sin(time_alive * 1.2 + float(seed_i) * 1.7) * 3.0 \
		+ tree_pulse * sin(float(seed_i) * 2.3) * 4.0
	c.draw_circle(base + Vector2(0, 4), s * 0.62, Color(0, 0, 0, 0.16))
	c.draw_polygon(PackedVector2Array([base + Vector2(-s * 0.13, 0),
		base + Vector2(-s * 0.07, -s * 1.05), base + Vector2(s * 0.07, -s * 1.05),
		base + Vector2(s * 0.13, 0)]), PackedColorArray([Color(0.44, 0.30, 0.18)]))
	var canopy: Vector2 = base + Vector2(sway, -s * 1.45)
	if season == 2:
		# bare winter branches with snow caps
		for k in 5:
			var a: float = -PI / 2.0 + (float(k) - 2.0) * 0.55
			var tip: Vector2 = canopy + Vector2(cos(a), sin(a)) * s * 0.85
			c.draw_line(base + Vector2(0, -s * 0.95), tip,
				Color(0.38, 0.29, 0.24), 7.0, true)
			c.draw_circle(tip, s * 0.13, Color(0.96, 0.97, 1.0))
		c.draw_circle(canopy + Vector2(0, -s * 0.30), s * 0.20,
			Color(0.96, 0.97, 1.0))
	else:
		var blobs: Array = [Vector2(0, -0.42), Vector2(-0.55, 0.02),
			Vector2(0.55, 0.02), Vector2(-0.30, 0.38), Vector2(0.30, 0.38),
			Vector2(0, 0.10)]
		for bi in blobs.size():
			var bp: Vector2 = canopy + (blobs[bi] as Vector2) * s
			var br: float = s * (0.58 if bi == 0 else 0.44)
			c.draw_circle(bp, br, _canopy_col())
			c.draw_circle(bp + Vector2(-br * 0.28, -br * 0.30), br * 0.58,
				_canopy_col().lightened(0.22))
		# fruit: thick in autumn, sparse blossom-time in spring
		var fruit_n: int = [7, 12, 0, 3][season]
		for k in fruit_n:
			var fa: float = _hash(float(seed_i * 31 + k * 7)) * TAU
			var fr: float = s * (0.25 + _hash(float(seed_i * 17 + k * 13)) * 0.62)
			var fp: Vector2 = canopy + Vector2(cos(fa) * fr, sin(fa) * fr * 0.85)
			c.draw_circle(fp, s * 0.10, accent())
			c.draw_circle(fp + Vector2(-s * 0.035, -s * 0.04), s * 0.035,
				Color(1, 1, 1, 0.55))

func _draw_press(c: Control, base: Vector2, s: float) -> void:
	# Screw cider press: frame, slatted barrel of apples, jug filling.
	var squash: float = press_anim * sin(time_alive * 9.0) * 3.0
	c.draw_circle(base + Vector2(0, 4), s * 0.72, Color(0, 0, 0, 0.16))
	# posts + top beam + screw
	for side in [-1.0, 1.0]:
		rrect(c, Rect2(base + Vector2(side * s * 0.52 - 7, -s * 1.72),
			Vector2(14, s * 1.72)), 6, Color(0.42, 0.29, 0.17))
	rrect(c, Rect2(base + Vector2(-s * 0.66, -s * 1.86),
		Vector2(s * 1.32, 18)), 8, Color(0.50, 0.35, 0.20))
	var screw_top: Vector2 = base + Vector2(0, -s * 2.06 + squash)
	c.draw_line(screw_top, base + Vector2(0, -s * 0.92 + squash),
		Color(0.36, 0.36, 0.40), 10.0, true)
	c.draw_line(screw_top + Vector2(-s * 0.34, 0), screw_top + Vector2(s * 0.34, 0),
		Color(0.50, 0.35, 0.20), 9.0, true)
	c.draw_circle(screw_top + Vector2(s * 0.34, 0), 8.0, accent())
	# press plate + barrel
	rrect(c, Rect2(base + Vector2(-s * 0.44, -s * 0.98 + squash),
		Vector2(s * 0.88, 14)), 6, Color(0.58, 0.42, 0.26))
	var barrel := Rect2(base + Vector2(-s * 0.46, -s * 0.86),
		Vector2(s * 0.92, s * 0.86))
	rrect(c, barrel, 12, Color(0.66, 0.47, 0.28), Color(0.44, 0.30, 0.17), 3)
	for k in 4:
		var lx: float = barrel.position.x + barrel.size.x * (0.2 + float(k) * 0.2)
		c.draw_line(Vector2(lx, barrel.position.y + 6),
			Vector2(lx, barrel.position.y + barrel.size.y - 6),
			Color(0.50, 0.35, 0.20), 4.0, true)
	for k in 2:
		var ly: float = barrel.position.y + barrel.size.y * (0.30 + float(k) * 0.42)
		c.draw_line(Vector2(barrel.position.x + 4, ly),
			Vector2(barrel.position.x + barrel.size.x - 4, ly),
			Color(0.34, 0.34, 0.38), 5.0, true)
	# apples waiting on top of the barrel
	for k in 3:
		var ap: Vector2 = base + Vector2((float(k) - 1.0) * s * 0.26,
			-s * 0.94 + squash * 0.4)
		c.draw_circle(ap, s * 0.12, accent())
		c.draw_circle(ap + Vector2(-s * 0.04, -s * 0.045), s * 0.04,
			Color(1, 1, 1, 0.55))
	# cider jug beside the press, fill level tracks stock
	var jug := Vector2(base.x + s * 0.82, base.y)
	c.draw_polygon(PackedVector2Array([jug + Vector2(-s * 0.20, 0),
		jug + Vector2(-s * 0.24, -s * 0.42), jug + Vector2(-s * 0.10, -s * 0.62),
		jug + Vector2(s * 0.10, -s * 0.62), jug + Vector2(s * 0.24, -s * 0.42),
		jug + Vector2(s * 0.20, 0)]), PackedColorArray([Color(0.82, 0.90, 0.94)]))
	var fill: float = clampf(cider / 20.0, 0.0, 1.0)
	if fill > 0.02:
		var fh: float = s * 0.52 * fill
		rrect(c, Rect2(jug + Vector2(-s * 0.19, -fh), Vector2(s * 0.38, fh)),
			8, Color(0.94, 0.62, 0.14))
	c.draw_arc(jug + Vector2(s * 0.26, -s * 0.34), s * 0.13, -PI / 2.0,
		PI / 2.0, 16, Color(0.62, 0.72, 0.78), 5.0, true)

func _draw_apple_icon(c: Control, ctr: Vector2, s: float) -> void:
	c.draw_line(ctr + Vector2(0, -s * 0.34), ctr + Vector2(s * 0.10, -s * 0.58),
		Color(0.42, 0.28, 0.16), 5.0, true)
	c.draw_polygon(PackedVector2Array([ctr + Vector2(s * 0.08, -s * 0.52),
		ctr + Vector2(s * 0.48, -s * 0.66), ctr + Vector2(s * 0.34, -s * 0.30)]),
		PackedColorArray([Color(0.28, 0.66, 0.30)]))
	c.draw_circle(ctr + Vector2(-s * 0.20, s * 0.08), s * 0.40, accent())
	c.draw_circle(ctr + Vector2(s * 0.20, s * 0.08), s * 0.40, accent())
	c.draw_circle(ctr + Vector2(-s * 0.34, -s * 0.12), s * 0.13,
		Color(1, 1, 1, 0.55))

func _draw_coin(c: Control, ctr: Vector2, s: float) -> void:
	c.draw_circle(ctr, s, Color(1.0, 0.82, 0.30))
	c.draw_arc(ctr, s, 0, TAU, 28, Color(0.82, 0.58, 0.12), 3.0, true)
	c.draw_arc(ctr, s * 0.68, 0, TAU, 24, Color(0.92, 0.68, 0.18), 2.5, true)
	dtext(c, "c", ctr, int(s * 1.1), Color(0.62, 0.42, 0.05))

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release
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
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w: float = 720.0
	_draw_progress(c)
	_draw_scene(c)
	_draw_stats(c)
	_draw_sell(c, 0)
	_draw_sell(c, 1)
	var kinds: Array = ["row", "press", "ladder", "stall"]
	for i in 4:
		_draw_card(c, i, kinds[i])
	dtext(c, "Autumn glut: press it. Winter: sell the cider.",
		Vector2(w / 2.0, 1118.0), 27, Color(1.0, 0.96, 0.86, 1.0), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_progress(c: Control) -> void:
	var w: float = 720.0
	rrect(c, Rect2(28, 100, w - 56, 70), 22, CREAM, Color(0.62, 0.72, 0.52), 2)
	_draw_coin(c, Vector2(66, 121), 17.0)
	dtext(c, "%s / %s" % [_fmt(earned), _fmt(float(goal))],
		Vector2(170, 121), 29, INK)
	dtext(c, str(SEASON_NAMES[season]), Vector2(w / 2.0 + 30, 121), 30,
		[Color(0.14, 0.52, 0.24), Color(0.80, 0.42, 0.10),
		Color(0.30, 0.42, 0.72), Color(0.82, 0.42, 0.58)][season])
	var urgent: bool = _time_left() <= 12.0
	dtext(c, "%ds left" % maxi(0, int(ceil(_time_left()))),
		Vector2(w - 104, 121), 28,
		Color(0.88, 0.24, 0.18) if urgent else INK)
	var bar := Rect2(48, 138, w - 96, 22)
	rrect(c, bar, 11, Color(0.88, 0.90, 0.82))
	var frac: float = clampf(earned / float(goal), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)),
			11, Color(0.32, 0.74, 0.34))
		rrect(c, Rect2(bar.position + Vector2(4, 3),
			Vector2(maxf(0.0, bar.size.x * frac - 8), 8)), 4,
			Color(1, 1, 1, 0.45))
	# season pips on the bar track: where the year stands
	for k in 4:
		var px: float = bar.position.x + bar.size.x * float(k + 1) / 4.0
		c.draw_line(Vector2(px, 138), Vector2(px, 160),
			Color(0.45, 0.52, 0.40, 0.7), 3.0, true)

func _draw_scene(c: Control) -> void:
	var w: float = 720.0
	var scene := _scene_rect()
	rrect(c, scene, 26, _season_sky(), Color(1, 1, 1, 0.45), 2)
	# sun, lower and paler in winter
	var sun := Vector2(w - 150.0, 248.0 + float(season) * 14.0)
	c.draw_circle(sun, 44.0, Color(1.0, 0.90, 0.50, 0.35))
	c.draw_circle(sun, 30.0, Color(1.0, 0.92, 0.58))
	# distant hill + grass
	var hill := PackedVector2Array()
	for i in 13:
		var hx: float = 28.0 + float(i) * (w - 56.0) / 12.0
		hill.append(Vector2(hx, 392.0 + sin(float(i) * 0.9) * 14.0))
	hill.append(Vector2(w - 28.0, 520.0))
	hill.append(Vector2(28.0, 520.0))
	c.draw_polygon(hill, PackedColorArray([_season_grass().darkened(0.12)]))
	rrect(c, Rect2(28, 448, w - 56, 72), 20, _season_grass())
	# orchard trees: three old trees plus planted rows behind
	var back_n: int = mini(rows_planted, 5)
	for i in back_n:
		_draw_tree(c, Vector2(110.0 + float(i) * 92.0, 452.0), 44.0, 20 + i)
	var tree_x: Array = [118.0, 248.0, 378.0]
	for i in 3:
		var squash: float = 1.0 + tree_pulse * 0.04
		_draw_tree(c, Vector2(float(tree_x[i]), 506.0), 72.0 * squash, i)
	# fallen apples on the grass scale with stock
	var fallen: int = mini(int(apples) / 6, 14)
	for k in fallen:
		var fx: float = 70.0 + _hash(float(k * 3 + 1)) * 420.0
		var fy: float = 486.0 + _hash(float(k * 5 + 2)) * 26.0
		c.draw_circle(Vector2(fx, fy), 8.0, accent())
		c.draw_circle(Vector2(fx - 3, fy - 3), 2.6, Color(1, 1, 1, 0.55))
	# cider press on the right (ghost outline until the first is built)
	if presses > 0:
		_draw_press(c, Vector2(w - 168.0, 508.0), 74.0)
		if presses > 1:
			var pill := Rect2(w - 236, 468, 64, 34)
			rrect(c, pill, 17, Color(0.10, 0.20, 0.12, 0.88),
				Color(1, 1, 1, 0.45), 2)
			dtext(c, "x%d" % presses, pill.get_center(), 25, Color.WHITE)
	else:
		_draw_press(c, Vector2(w - 168.0, 508.0), 74.0)
		rrect(c, Rect2(w - 268, 330, 200, 182), 20,
			Color(0.10, 0.16, 0.12, 0.45))
		var pill2 := Rect2(w - 252, 402, 168, 40)
		rrect(c, pill2, 20, Color(0.10, 0.20, 0.12, 0.90),
			Color(1, 1, 1, 0.45), 2)
		dtext(c, "press: %dc" % _cost("press"), pill2.get_center(), 25,
			Color(1.0, 0.94, 0.82))
	# drifting season motes: petals, leaves or snow
	for k in 16:
		var mx: float = 48.0 + fmod(_hash(float(k * 7)) * (w - 96.0)
			+ time_alive * (10.0 + float(k % 4) * 4.0), w - 96.0)
		var my: float = 210.0 + fmod(_hash(float(k * 11)) * 280.0
			+ time_alive * (16.0 + float(k % 3) * 7.0), 292.0)
		var mc: Color = [Color(1, 1, 1, 0.35), Color(0.92, 0.55, 0.18, 0.75),
			Color(1, 1, 1, 0.90), Color(1.0, 0.80, 0.86, 0.85)][season]
		c.draw_circle(Vector2(mx, my), 3.5 + float(k % 3), mc)
	# scene pills: season yield (left), prices (right)
	var ypill := Rect2(44, 194, 208, 46)
	rrect(c, ypill, 23, Color(0.10, 0.20, 0.12, 0.88),
		Color(1, 1, 1, 0.40), 2)
	dtext(c, "Yield x" + str(snappedf(_yield_mult(), 0.01)),
		ypill.get_center(), 26,
		Color(1.0, 0.94, 0.82))
	var ppill := Rect2(w - 336, 194, 292, 46)
	rrect(c, ppill, 23, Color(0.10, 0.20, 0.12, 0.88),
		Color(1, 1, 1, 0.40), 2)
	dtext(c, "Apple %dc  Cider %dc" % [int(round(_apple_price())),
		int(round(_cider_price()))], ppill.get_center(), 24,
		Color(1.0, 0.94, 0.82))

func _draw_stats(c: Control) -> void:
	var pills: Array = [Rect2(28, 532, 212, 46), Rect2(254, 532, 212, 46),
		Rect2(480, 532, 212, 46)]
	for r in pills:
		rrect(c, r, 23, CREAM, Color(0.62, 0.72, 0.52), 2)
	_draw_coin(c, Vector2(64, 555), 16.0)
	dtext(c, _fmt(coins), Vector2(152, 555), 32, INK)
	_draw_apple_icon(c, Vector2(292, 556), 30.0)
	dtext(c, _fmt(apples), Vector2(378, 555), 32, INK)
	# cider jug mini
	var jug := Vector2(518, 570)
	c.draw_polygon(PackedVector2Array([jug + Vector2(-13, 0),
		jug + Vector2(-15, -24), jug + Vector2(-7, -34),
		jug + Vector2(7, -34), jug + Vector2(15, -24),
		jug + Vector2(13, 0)]), PackedColorArray([Color(0.82, 0.90, 0.94)]))
	if cider >= 1.0:
		rrect(c, Rect2(jug + Vector2(-12, -20), Vector2(24, 20)), 6,
			Color(0.94, 0.62, 0.14))
	dtext(c, _fmt(cider), Vector2(600, 555), 32, INK)

func _draw_sell(c: Control, i: int) -> void:
	var rect: Rect2 = _sell_rect(i)
	var is_apple: bool = i == 0
	var stock: float = apples if is_apple else cider
	var value: int = int(floor(stock) * (_apple_price() if is_apple
		else _cider_price()))
	var ready: bool = stock >= 1.0 and not finished
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	var base: Color = Color(0.72, 0.76, 0.70)
	if ready:
		base = Color(0.18, 0.52, 0.25).lightened(pulse * 0.12) if is_apple \
			else Color(0.70, 0.42, 0.08).lightened(pulse * 0.12)
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.75 if ready else 0.35),
		3 if ready else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6),
		Vector2(rect.size.x - 16, 24)), 12, Color(1, 1, 1, 0.18))
	var ctr: Vector2 = rect.get_center()
	if is_apple:
		_draw_apple_icon(c, ctr + Vector2(-118, 2), 34.0)
	else:
		_draw_coin(c, ctr + Vector2(-118, 0), 17.0)
	dtext(c, "SELL %s +%dc" % ["APPLES" if is_apple else "CIDER", value],
		ctr + Vector2(22, 0), 30,
		Color.WHITE if ready else INK)

func _draw_card(c: Control, i: int, kind: String) -> void:
	var rect: Rect2 = _card_rect(i)
	var cost: int = _cost(kind)
	var maxed: bool = (kind == "ladder" and ladder >= LADDER_MAX) \
		or (kind == "stall" and stall >= STALL_MAX)
	var afford: bool = not maxed and coins >= float(cost)
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	rrect(c, rect, 24, CREAM, accent2() if afford
		else Color(0.68, 0.74, 0.62), 4 if afford and pulse > 0.5 else 2)
	if flash.has(kind):
		rrect(c, rect, 24, Color(1.0, 0.90, 0.45,
			clampf(float(flash[kind]) * 1.6, 0.0, 0.55)))
	var icon_c: Vector2 = rect.position + Vector2(62, 50)
	match kind:
		"row":
			_draw_tree(c, icon_c + Vector2(0, 40), 34.0, 9)
		"press":
			_draw_press(c, icon_c + Vector2(-8, 42), 40.0)
		"ladder":
			_draw_ladder(c, icon_c)
		"stall":
			_draw_stall(c, icon_c)
	var title: String = ""
	var sub: String = ""
	match kind:
		"row":
			title = "Orchard Rows  x%d" % rows_planted
			sub = "Auto-pick +1.2 apples/s"
		"press":
			title = "Cider Presses  x%d" % presses
			sub = "Press 3 apples/s into cider"
		"ladder":
			title = "Ladders & Baskets  Lv%d" % ladder
			sub = "Finest kit!" if maxed else "Tap picks +1 apple"
		"stall":
			title = "Market Stall  Lv%d" % stall
			sub = "Best stall in the county!" if maxed \
				else "All prices +25%"
	dtext(c, title, rect.position + Vector2(288, 34), 31, INK)
	dtext(c, sub, rect.position + Vector2(288, 72), 26,
		Color(0.30, 0.40, 0.28), false)
	var pill := Rect2(rect.position.x + rect.size.x - 170,
		rect.position.y + 20, 142, 56)
	rrect(c, pill, 28, Color(0.20, 0.56, 0.26) if afford
		else Color(0.78, 0.80, 0.76), Color(1, 1, 1, 0.6), 2)
	if maxed:
		dtext(c, "MAX", pill.get_center(), 31, Color.WHITE)
	else:
		_draw_coin(c, pill.position + Vector2(32, 28), 15.0)
		dtext(c, _fmt(float(cost)), pill.get_center() + Vector2(17, 0), 31,
			Color.WHITE if afford else Color(0.44, 0.48, 0.42))

func _draw_ladder(c: Control, ctr: Vector2) -> void:
	# leaning ladder with a basket of apples at its foot
	var top: Vector2 = ctr + Vector2(16, -42)
	var foot: Vector2 = ctr + Vector2(-24, 42)
	for side in [-13.0, 13.0]:
		c.draw_line(top + Vector2(side, 0), foot + Vector2(side, 0),
			Color(0.55, 0.38, 0.22), 7.0, true)
	for k in 5:
		var t: float = float(k) / 4.0
		var rp: Vector2 = top.lerp(foot, t)
		c.draw_line(rp + Vector2(-13, 0), rp + Vector2(13, 0),
			Color(0.68, 0.50, 0.30), 6.0, true)
	var basket := Rect2(ctr + Vector2(8, 16), Vector2(46, 30))
	rrect(c, basket, 6, Color(0.72, 0.52, 0.30), Color(0.50, 0.35, 0.19), 3)
	for k in 3:
		c.draw_circle(basket.position + Vector2(10 + k * 14, 0), 8.0, accent())

func _draw_stall(c: Control, ctr: Vector2) -> void:
	# market stall: striped awning, counter, crates of apples
	for k in 5:
		var ax: float = ctr.x - 46.0 + float(k) * 18.4
		c.draw_polygon(PackedVector2Array([Vector2(ax, ctr.y - 18),
			Vector2(ax + 18.4, ctr.y - 18), Vector2(ax + 14, ctr.y - 44),
			Vector2(ax + 4, ctr.y - 44)]),
			PackedColorArray([accent() if k % 2 == 0 else CREAM]))
	for side in [-40.0, 40.0]:
		c.draw_line(ctr + Vector2(side, -20), ctr + Vector2(side, 42),
			Color(0.50, 0.35, 0.20), 7.0, true)
	rrect(c, Rect2(ctr + Vector2(-46, 8), Vector2(92, 34)), 6,
		Color(0.66, 0.47, 0.28), Color(0.46, 0.32, 0.18), 3)
	for k in 4:
		var ap: Vector2 = ctr + Vector2(-33.0 + float(k) * 22.0, 4.0)
		c.draw_circle(ap, 10.0, accent())
		c.draw_circle(ap + Vector2(-3.5, -3.5), 3.2, Color(1, 1, 1, 0.55))
	_draw_coin(c, ctr + Vector2(30, 26), 11.0)

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Orchardist bot: picks steadily, sells raw apples to fund the
	# first row and press, then lets presses work; sells cider when
	# winter premium arrives (or in spring), dumps raw apples in
	# winter, and buys the sensible upgrade ladder.
	if finished:
		return
	# season-aware selling
	if season == 2:
		if cider >= 1.0:
			_sell_cider()
		elif apples >= 8.0:
			_sell_apples()
	elif season == 3 and cider >= 4.0:
		_sell_cider()
	elif presses == 0 and apples >= 24.0:
		_sell_apples()
	elif apples >= 110.0:
		# far beyond press capacity: sell the raw surplus
		_sell_apples()
	# buy ladder: row, press, then cheapest useful upgrade
	if _time_left() > 14.0:
		var order: Array = ["row", "press", "ladder", "row", "press",
			"stall", "ladder", "row", "press", "stall"]
		for kind in order:
			var k: String = str(kind)
			if k == "ladder" and ladder >= LADDER_MAX:
				continue
			if k == "stall" and stall >= STALL_MAX:
				continue
			if coins >= float(_cost(k)):
				_buy(k)
				break
	if i % bot_tap_every == 0:
		_tap_trees()

# Menu motif (extracted verbatim from core draw_menu_art, "orchardharvest" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30.0  # clear the menu subtitle
	# apple tree, cider press with a filling jug, harvest
	# crate and drifting autumn leaves
	var ohi_sway: float = sin(time_alive * 1.1) * 4.0
	c.draw_circle(center + Vector2(150, -118), 44.0,
		Color(1.0, 0.90, 0.50, 0.30))
	c.draw_circle(center + Vector2(150, -118), 29.0,
		Color(1.0, 0.92, 0.58))
	var ohi_hill := PackedVector2Array()
	for ohi_i in 17:
		var ohi_hx: float = -200.0 + float(ohi_i) * 25.0
		ohi_hill.append(center + Vector2(ohi_hx,
			108.0 + sin(ohi_hx * 0.02) * 10.0))
	ohi_hill.append(center + Vector2(200, 160))
	ohi_hill.append(center + Vector2(-200, 160))
	c.draw_polygon(ohi_hill, PackedColorArray([Color(0.36, 0.70, 0.32)]))
	c.draw_rect(Rect2(center + Vector2(-200, 134), Vector2(400, 26)),
		Color(0.30, 0.62, 0.28))
	# main tree, left of centre
	var ohi_tx: float = -78.0
	c.draw_polygon(PackedVector2Array([
		center + Vector2(ohi_tx - 19, 142),
		center + Vector2(ohi_tx - 9, 16),
		center + Vector2(ohi_tx + 9, 16),
		center + Vector2(ohi_tx + 19, 142)]),
		PackedColorArray([Color(0.44, 0.30, 0.18)]))
	var ohi_canopy := center + Vector2(ohi_tx + ohi_sway, -56)
	var ohi_blobs: Array = [Vector2(0, -46), Vector2(-66, 0),
		Vector2(66, 0), Vector2(-38, 44), Vector2(38, 44),
		Vector2(0, 12)]
	for ohi_bi in ohi_blobs.size():
		var ohi_bp: Vector2 = ohi_canopy + (ohi_blobs[ohi_bi] as Vector2)
		var ohi_br: float = 72.0 if ohi_bi == 0 else 55.0
		c.draw_circle(ohi_bp, ohi_br, Color(0.22, 0.56, 0.26))
		c.draw_circle(ohi_bp + Vector2(-14, -16), ohi_br * 0.58,
			Color(0.32, 0.68, 0.32))
	var ohi_apples: Array = [Vector2(-84, -30), Vector2(-28, -112),
		Vector2(44, -92), Vector2(96, -24), Vector2(-56, 38),
		Vector2(64, 46), Vector2(4, -34), Vector2(-102, 30)]
	for ohi_ai in ohi_apples.size():
		var ohi_ap: Vector2 = ohi_canopy + (ohi_apples[ohi_ai] as Vector2)
		c.draw_line(ohi_ap + Vector2(0, -15), ohi_ap + Vector2(3, -24),
			Color(0.42, 0.28, 0.16), 4.0, true)
		c.draw_circle(ohi_ap, 18.0, accent())
		c.draw_circle(ohi_ap + Vector2(-6, -7), 5.5,
			Color(1, 1, 1, 0.55))
	# ladder leaning on the trunk
	var ohi_ltop := center + Vector2(ohi_tx + 44, -34)
	var ohi_lfoot := center + Vector2(ohi_tx + 78, 142)
	for ohi_side in [-12.0, 12.0]:
		c.draw_line(ohi_ltop + Vector2(ohi_side, 0),
			ohi_lfoot + Vector2(ohi_side, 0),
			Color(0.55, 0.38, 0.22), 6.0, true)
	for ohi_rung in 6:
		var ohi_rp: Vector2 = ohi_ltop.lerp(ohi_lfoot,
			float(ohi_rung) / 5.0)
		c.draw_line(ohi_rp + Vector2(-12, 0), ohi_rp + Vector2(12, 0),
			Color(0.68, 0.50, 0.30), 5.0, true)
	# cider press, right of centre
	var ohi_px: float = 104.0
	var ohi_base := center + Vector2(ohi_px, 142)
	var ohi_squash: float = sin(time_alive * 3.2) * 3.0
	for ohi_side2 in [-1.0, 1.0]:
		rrect(c, Rect2(ohi_base + Vector2(ohi_side2 * 46.0 - 7, -150),
			Vector2(14, 150)), 6, Color(0.42, 0.29, 0.17))
	rrect(c, Rect2(ohi_base + Vector2(-58, -164), Vector2(116, 18)),
		8, Color(0.50, 0.35, 0.20))
	var ohi_screw := ohi_base + Vector2(0, -182 + ohi_squash)
	c.draw_line(ohi_screw, ohi_base + Vector2(0, -82 + ohi_squash),
		Color(0.36, 0.36, 0.40), 10.0, true)
	c.draw_line(ohi_screw + Vector2(-32, 0),
		ohi_screw + Vector2(32, 0), Color(0.50, 0.35, 0.20), 9.0, true)
	c.draw_circle(ohi_screw + Vector2(32, 0), 8.0, accent())
	rrect(c, Rect2(ohi_base + Vector2(-40, -88 + ohi_squash),
		Vector2(80, 14)), 6, Color(0.58, 0.42, 0.26))
	var ohi_barrel := Rect2(ohi_base + Vector2(-42, -76),
		Vector2(84, 76))
	rrect(c, ohi_barrel, 12, Color(0.66, 0.47, 0.28),
		Color(0.44, 0.30, 0.17), 3)
	for ohi_k in 4:
		var ohi_lx: float = ohi_barrel.position.x \
			+ ohi_barrel.size.x * (0.2 + float(ohi_k) * 0.2)
		c.draw_line(Vector2(ohi_lx, ohi_barrel.position.y + 6),
			Vector2(ohi_lx,
				ohi_barrel.position.y + ohi_barrel.size.y - 6),
			Color(0.50, 0.35, 0.20), 4.0, true)
	for ohi_k2 in 2:
		var ohi_ly: float = ohi_barrel.position.y \
			+ ohi_barrel.size.y * (0.30 + float(ohi_k2) * 0.42)
		c.draw_line(Vector2(ohi_barrel.position.x + 4, ohi_ly),
			Vector2(ohi_barrel.position.x + ohi_barrel.size.x - 4,
				ohi_ly), Color(0.34, 0.34, 0.38), 5.0, true)
	for ohi_k3 in 3:
		var ohi_ap2: Vector2 = ohi_base + Vector2(
			(float(ohi_k3) - 1.0) * 24.0, -84 + ohi_squash * 0.4)
		c.draw_circle(ohi_ap2, 11.0, accent())
		c.draw_circle(ohi_ap2 + Vector2(-4, -4), 3.6,
			Color(1, 1, 1, 0.55))
	# cider jug beside the press
	var ohi_jug := ohi_base + Vector2(72, 0)
	c.draw_polygon(PackedVector2Array([
		ohi_jug + Vector2(-17, 0), ohi_jug + Vector2(-20, -36),
		ohi_jug + Vector2(-9, -54), ohi_jug + Vector2(9, -54),
		ohi_jug + Vector2(20, -36), ohi_jug + Vector2(17, 0)]),
		PackedColorArray([Color(0.82, 0.90, 0.94)]))
	rrect(c, Rect2(ohi_jug + Vector2(-16, -34), Vector2(32, 34)),
		8, Color(0.94, 0.62, 0.14))
	c.draw_arc(ohi_jug + Vector2(22, -30), 12.0, -PI / 2.0,
		PI / 2.0, 16, Color(0.62, 0.72, 0.78), 5.0, true)
	# harvest crate at the foot of the tree
	var ohi_crate := Rect2(center + Vector2(-176, 100), Vector2(66, 44))
	rrect(c, ohi_crate, 6, Color(0.72, 0.52, 0.30),
		Color(0.50, 0.35, 0.19), 4)
	c.draw_line(ohi_crate.position + Vector2(4, 15),
		ohi_crate.position + Vector2(62, 15),
		Color(0.50, 0.35, 0.19), 4.0, true)
	c.draw_line(ohi_crate.position + Vector2(4, 30),
		ohi_crate.position + Vector2(62, 30),
		Color(0.50, 0.35, 0.19), 4.0, true)
	for ohi_k4 in 3:
		c.draw_circle(ohi_crate.position
			+ Vector2(14 + ohi_k4 * 19, 0), 9.5, accent())
	# drifting leaves
	for ohi_k5 in 6:
		var ohi_leaf := center + Vector2(
			sin(time_alive * 0.9 + float(ohi_k5) * 1.7) * 130.0
				+ float(ohi_k5 % 3 - 1) * 60.0,
			-120.0 + fmod(time_alive * 22.0
				+ float(ohi_k5) * 47.0, 210.0))
		c.draw_circle(ohi_leaf, 5.0,
			Color(0.92, 0.55, 0.18, 0.85))
