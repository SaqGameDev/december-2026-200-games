# Lemonade Stand Idle — a fair-day idle clicker with a finish line.
# Tap the lemon to squeeze and sell cups. Spend coins on helpers and
# extra stalls that keep selling on their own, and on recipe upgrades
# that double your price per cup. Earn the day's target before the
# timer runs out — coins you spend still count toward the target.
# Each new day is a fresh stand (the economy resets) with a bigger
# starting crew, a longer day and a higher target.
extends "res://scripts/core.gd"

var coins: float = 0.0
var earned: float = 0.0
var target: float = 600.0
var day_len: float = 50.0
var time_left: float = 50.0
var helpers: int = 0
var stalls: int = 0
var recipe_lv: int = 0
var finished: bool = false
var squeeze_cd: float = 0.0
var squash: float = 0.0          # lemon squash animation 1 -> 0
var cust_hop: float = 0.0
var combo: int = 0
var combo_t: float = 0.0
var auto_accum: float = 0.0
var milestone: int = 0           # next 25% milestone index
var last_sec: int = -1
var flash: Dictionary = {}       # card kind -> seconds of buy flash left
var deny_t: float = 0.0

const RECIPE_NAMES: Array = ["Classic", "Honey", "Mint", "Berry", "Sparkling",
	"Golden", "Rainbow", "Royal", "Legendary", "Mythic", "Celestial", "Eternal",
	"Ultimate"]
const SKIN: Array = [Color(0.98, 0.80, 0.64), Color(0.85, 0.62, 0.45),
	Color(0.62, 0.42, 0.30), Color(0.98, 0.72, 0.58)]
const SHIRTS: Array = [Color(0.92, 0.36, 0.30), Color(0.20, 0.62, 0.72),
	Color(0.35, 0.72, 0.40), Color(0.95, 0.65, 0.20), Color(0.62, 0.45, 0.90),
	Color(0.95, 0.50, 0.70)]
const INK_DARK := Color(0.26, 0.17, 0.07)

func game_config() -> Dictionary:
	return {
		"title": "Lemonade Stand Idle",
		"subtitle": "Squeeze, hire, upgrade — beat the fair-day target!",
		"howto": "Tap the lemon to squeeze and sell\na cup. Earn the coin target before\ntime runs out.\n\nTap a card to buy: Helpers and\nStalls sell on their own, Recipe\ndoubles your price per cup. Spent\ncoins still count toward the\ntarget, so reinvest early!\n\nEach day resets your stand, but\nyou start with more crew, more\ntime and a higher target.",
		"hint": "Tap the lemon to squeeze and sell!",
		"motif": "lemonade",
		"has_levels": true,
		"bg_top": Color(0.227, 0.604, 0.851), "bg_bot": Color(1.0, 0.914, 0.722),
		"accent": Color(0.894, 0.341, 0.180), "accent2": Color(1.0, 0.773, 0.239),
		"panel": Color(0.05, 0.35, 0.38, 0.95),
	}

func reset_game() -> void:
	# fresh stand each day; bigger starting crew as days rise
	helpers = (level - 1) / 2
	stalls = (level - 1) / 4
	recipe_lv = (level - 1) / 3
	coins = float(25 * (level - 1))
	earned = 0.0
	var g1: int = mini(level - 1, 11)
	var g2: int = mini(maxi(0, level - 12), 13)  # cap target growth at its L25 rate; levels run past 25 and producers only grow linearly (Pass 10)
	target = round(600.0 * pow(1.30, float(g1)) * pow(1.22, float(g2)) / 10.0) * 10.0
	day_len = minf(50.0 + 3.0 * float(level - 1), 120.0)
	time_left = day_len
	finished = false
	squeeze_cd = 0.0
	squash = 0.0
	cust_hop = 0.0
	combo = 0
	combo_t = 0.0
	auto_accum = 0.0
	milestone = 0
	last_sec = -1
	flash.clear()
	deny_t = 0.0

# ---------------------------------------------------------------- economy
func _tap_value() -> float:
	return 2.0 * pow(2.0, float(recipe_lv))

func _auto_rate() -> float:
	return float(helpers) * 2.0 + float(stalls) * 14.0

func _cost(kind: String) -> int:
	match kind:
		"helper":
			return int(round(15.0 * pow(1.32, float(helpers))))
		"stall":
			return int(round(110.0 * pow(1.45, float(stalls))))
		"recipe":
			return int(round(60.0 * pow(2.6, float(recipe_lv))))
	return 0

func _lemon_center() -> Vector2:
	return Vector2(W() / 2.0, 415.0)

func _squeeze() -> void:
	if finished or squeeze_cd > 0.0:
		return
	squeeze_cd = 0.06
	var gain: float = _tap_value()
	coins += gain
	earned += gain
	squash = 1.0
	cust_hop = 1.0
	combo += 1
	combo_t = 1.0
	var p: Vector2 = _lemon_center() + Vector2(rng.randf_range(-70.0, 70.0), -96.0)
	popup(p, "+" + _fmt(gain), Color(0.85, 0.55, 0.05))
	burst(_lemon_center() + Vector2(0, -30), Color(1.0, 0.85, 0.30), 5, 190.0)
	sfx("pop", 0.92 + float(mini(combo, 24)) * 0.018)
	score = int(earned)
	_update_hud()
	_check_end()

func _buy(kind: String) -> bool:
	if finished:
		return false
	if kind == "recipe" and recipe_lv >= RECIPE_NAMES.size() - 1:
		return false
	var cost: int = _cost(kind)
	if coins < float(cost):
		if deny_t <= 0.0:
			deny_t = 0.8
			popup(Vector2(W() / 2.0, 660.0), "Need %s more coins" % _fmt(float(cost) - coins),
				Color(0.85, 0.30, 0.22))
			sfx("fail", 0.85)
		return false
	coins -= float(cost)
	match kind:
		"helper":
			helpers += 1
		"stall":
			stalls += 1
		"recipe":
			recipe_lv += 1
	flash[kind] = 0.35
	var rect: Rect2 = _card_rect(_card_index(kind))
	burst(rect.get_center(), accent2(), 20, 280.0)
	popup(rect.get_center() + Vector2(0, -70),
		"Recipe: " + str(RECIPE_NAMES[recipe_lv]) + "!" if kind == "recipe"
		else ("Helper hired!" if kind == "helper" else "New stall!"),
		Color(0.16, 0.55, 0.30))
	sfx("success" if kind != "recipe" else "merge", 1.05)
	buzz(22)
	_update_hud()
	return true

func _card_index(kind: String) -> int:
	return 0 if kind == "helper" else (1 if kind == "stall" else 2)

func _check_end() -> void:
	if finished:
		return
	if earned >= target:
		finished = true
		var bonus: int = int(time_left) * 15
		score = int(earned) + bonus
		for i in 4:
			burst(Vector2(W() * (0.2 + 0.2 * float(i)), 360.0),
				[accent(), accent2(), Color(0.35, 0.80, 0.45), Color(0.40, 0.75, 1.0)][i],
				28, 350.0)
		game_over(true, "Target smashed with %ds to spare!\nEarned %s coins  •  Time bonus +%d" % [
			int(time_left), _fmt(earned), bonus])
	elif time_left <= 0.0:
		finished = true
		score = int(earned)
		game_over(false, "The fair day ended at %s of %s coins.\nHire earlier and upgrade the recipe!" % [
			_fmt(earned), _fmt(target)])

func tick_game(delta: float) -> void:
	if finished:
		return
	time_left -= delta
	squeeze_cd = maxf(0.0, squeeze_cd - delta)
	squash = maxf(0.0, squash - delta * 6.0)
	cust_hop = maxf(0.0, cust_hop - delta * 4.0)
	deny_t = maxf(0.0, deny_t - delta)
	combo_t -= delta
	if combo_t <= 0.0:
		combo = 0
	for k in flash.keys():
		flash[k] = float(flash[k]) - delta
		if float(flash[k]) <= 0.0:
			flash.erase(k)
	# idle income from helpers + stalls
	var rate: float = _auto_rate()
	if rate > 0.0:
		var inc: float = rate * delta
		coins += inc
		earned += inc
		auto_accum += inc
		if auto_accum >= maxf(12.0, rate * 0.7):
			popup(Vector2(W() / 2.0 + rng.randf_range(-150.0, 150.0), 500.0),
				"+" + _fmt(auto_accum), Color(0.80, 0.58, 0.08))
			auto_accum = 0.0
	# milestones at 25 / 50 / 75 percent
	if milestone < 3 and earned >= target * 0.25 * float(milestone + 1):
		milestone += 1
		popup(Vector2(W() / 2.0, 250.0), "%d%% of target!" % (milestone * 25),
			Color(0.16, 0.60, 0.32))
		sfx("collect", 0.95 + float(milestone) * 0.12)
		burst(_lemon_center(), accent2(), 22, 320.0)
	# last-seconds ticking
	var sec: int = int(ceil(time_left))
	if sec != last_sec:
		last_sec = sec
		if sec <= 10 and sec > 0:
			sfx("tap", 1.5)
	score = int(earned)
	_check_end()

func hud_text() -> String:
	return "Day %d  ◷%ds" % [level, maxi(0, int(ceil(time_left)))]

func _fmt(n: float) -> String:
	if n < 1000.0:
		return str(int(n))
	if n < 1000000.0:
		var v: float = n / 1000.0
		return ("%.1fk" % v).replace(".0k", "k")
	var v2: float = n / 1000000.0
	return ("%.2fM" % v2).replace(".00M", "M")

# ---------------------------------------------------------------- input
func _card_rect(i: int) -> Rect2:
	return Rect2(28.0, 696.0 + float(i) * 136.0, W() - 56.0, 122.0)

func press(pos: Vector2) -> void:
	if finished:
		return
	var kinds: Array = ["helper", "stall", "recipe"]
	for i in 3:
		if _card_rect(i).has_point(pos):
			_buy(kinds[i])
			return
	if pos.y > 190.0 and pos.y < 640.0:
		_squeeze()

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
	dtext(c, "¢", center, int(r * 1.25), Color(0.72, 0.48, 0.05))

func _draw_person(c: Control, center: Vector2, s: float, idx: int, wave: bool) -> void:
	# center = head centre; body hangs below
	var bob: float = sin(time_alive * 3.2 + float(idx) * 1.7) * 3.0
	var p: Vector2 = center + Vector2(0, bob)
	var shirt: Color = SHIRTS[idx % SHIRTS.size()]
	rrect(c, Rect2(p + Vector2(-s * 0.52, s * 0.72), Vector2(s * 1.04, s * 1.15)),
		int(s * 0.34), shirt)
	if wave:
		var wa: float = sin(time_alive * 6.0 + float(idx) * 2.1) * 0.5
		c.draw_line(p + Vector2(s * 0.48, s * 0.95),
			p + Vector2(s * 0.48 + cos(-1.1 + wa) * s * 0.72, s * 0.95 + sin(-1.1 + wa) * s * 0.72),
			SKIN[idx % SKIN.size()], s * 0.30, true)
	c.draw_circle(p, s * 0.62, SKIN[idx % SKIN.size()])
	# hair cap
	c.draw_arc(p + Vector2(0, -s * 0.08), s * 0.60, PI * 1.02, PI * 1.98, 20,
		Color(0.30, 0.20, 0.12) if idx % 2 == 0 else Color(0.55, 0.38, 0.18), s * 0.34, true)
	c.draw_circle(p + Vector2(-s * 0.22, s * 0.02), s * 0.075, Color(0.16, 0.12, 0.10))
	c.draw_circle(p + Vector2(s * 0.22, s * 0.02), s * 0.075, Color(0.16, 0.12, 0.10))
	c.draw_arc(p + Vector2(0, s * 0.16), s * 0.26, 0.15 * PI, 0.85 * PI, 14,
		Color(0.55, 0.30, 0.20), 3.5, true)
	c.draw_circle(p + Vector2(-s * 0.40, s * 0.24), s * 0.13, Color(1.0, 0.62, 0.58, 0.55))
	c.draw_circle(p + Vector2(s * 0.40, s * 0.24), s * 0.13, Color(1.0, 0.62, 0.58, 0.55))

func _draw_lemon(c: Control, center: Vector2, r: float) -> void:
	var rx: float = r * (1.06 + squash * 0.13)
	var ry: float = r * (0.94 - squash * 0.17)
	var p: Vector2 = center + Vector2(0, squash * r * 0.10)
	# glow ring inviting taps
	c.draw_arc(center, r * 1.22 + sin(time_alive * 3.4) * 5.0, 0, TAU, 48,
		Color(1, 1, 1, 0.35 + 0.16 * sin(time_alive * 3.4)), 5.0, true)
	# end nubs + body layers
	c.draw_circle(p + Vector2(-rx * 0.98, 0), r * 0.20, Color(0.95, 0.74, 0.10))
	c.draw_circle(p + Vector2(rx * 0.98, 0), r * 0.20, Color(0.95, 0.74, 0.10))
	c.draw_polygon(_ellipse_pts(p, rx, ry), PackedColorArray([Color(0.97, 0.78, 0.12)]))
	c.draw_polygon(_ellipse_pts(p + Vector2(-rx * 0.10, -ry * 0.14), rx * 0.86, ry * 0.82),
		PackedColorArray([Color(1.0, 0.86, 0.28)]))
	c.draw_polygon(_ellipse_pts(p + Vector2(-rx * 0.34, -ry * 0.42), rx * 0.34, ry * 0.20),
		PackedColorArray([Color(1, 1, 1, 0.55)]))
	# leaf + stem
	c.draw_line(p + Vector2(0, -ry * 0.92), p + Vector2(r * 0.10, -ry * 1.14),
		Color(0.40, 0.28, 0.14), 7.0, true)
	c.draw_polygon(PackedVector2Array([p + Vector2(r * 0.08, -ry * 1.10),
		p + Vector2(r * 0.62, -ry * 1.28), p + Vector2(r * 0.56, -ry * 0.86),
		p + Vector2(r * 0.16, -ry * 0.88)]), PackedColorArray([Color(0.30, 0.72, 0.36)]))
	# happy face (eyes squeeze shut while squashing)
	if squash > 0.45:
		for sx in [-1.0, 1.0]:
			c.draw_arc(p + Vector2(sx * rx * 0.34, -ry * 0.10), r * 0.13, PI * 1.08, PI * 1.92,
				14, Color(0.30, 0.22, 0.06), 6.0, true)
	else:
		for sx in [-1.0, 1.0]:
			c.draw_circle(p + Vector2(sx * rx * 0.34, -ry * 0.12), r * 0.085,
				Color(0.30, 0.22, 0.06))
			c.draw_circle(p + Vector2(sx * rx * 0.34 - 3, -ry * 0.12 - 4), r * 0.03, Color.WHITE)
	c.draw_arc(p + Vector2(0, ry * 0.08), r * 0.30, 0.12 * PI, 0.88 * PI, 20,
		Color(0.62, 0.38, 0.08), 7.0, true)
	c.draw_circle(p + Vector2(-rx * 0.58, ry * 0.22), r * 0.14, Color(1.0, 0.58, 0.45, 0.65))
	c.draw_circle(p + Vector2(rx * 0.58, ry * 0.22), r * 0.14, Color(1.0, 0.58, 0.45, 0.65))

func _draw_mini_stall(c: Control, base: Vector2, s: float) -> void:
	# base = ground centre of a little side stall
	c.draw_line(base + Vector2(-s * 0.62, 0), base + Vector2(-s * 0.62, -s * 1.5),
		Color(0.55, 0.38, 0.20), 7.0, true)
	c.draw_line(base + Vector2(s * 0.62, 0), base + Vector2(s * 0.62, -s * 1.5),
		Color(0.55, 0.38, 0.20), 7.0, true)
	for i in 5:
		var x0: float = base.x - s * 0.85 + float(i) * s * 0.34
		c.draw_polygon(PackedVector2Array([Vector2(x0, base.y - s * 1.5),
			Vector2(x0 + s * 0.34, base.y - s * 1.5),
			Vector2(x0 + s * 0.26, base.y - s * 1.92),
			Vector2(x0 + s * 0.08, base.y - s * 1.92)]),
			PackedColorArray([accent() if i % 2 == 0 else Color(1.0, 0.97, 0.90)]))
	rrect(c, Rect2(base + Vector2(-s * 0.72, -s * 0.78), Vector2(s * 1.44, s * 0.78)),
		8, Color(0.72, 0.50, 0.28), Color(0.50, 0.34, 0.18), 2)
	c.draw_circle(base + Vector2(-s * 0.34, -s * 0.92), s * 0.20, Color(1.0, 0.85, 0.28))
	c.draw_circle(base + Vector2(s * 0.30, -s * 0.92), s * 0.20, Color(1.0, 0.85, 0.28))

func draw_game(c: Control) -> void:
	var w: float = W()
	_draw_progress(c)
	# sun + clouds
	c.draw_circle(Vector2(w - 82, 258), 58, Color(1.0, 0.90, 0.45, 0.35))
	c.draw_circle(Vector2(w - 82, 258), 42, Color(1.0, 0.88, 0.40))
	for i in 3:
		var cx: float = fmod(float(i) * 300.0 + time_alive * (10.0 + float(i) * 4.0), w + 260.0) - 130.0
		var cy: float = 232.0 + float(i) * 58.0
		c.draw_circle(Vector2(cx, cy), 30, Color(1, 1, 1, 0.80))
		c.draw_circle(Vector2(cx + 36, cy + 5), 23, Color(1, 1, 1, 0.75))
		c.draw_circle(Vector2(cx - 36, cy + 6), 21, Color(1, 1, 1, 0.70))
	# bunting across the top (awning covers the middle)
	var prev := Vector2(-10, 206)
	for i in range(1, 17):
		var t: float = float(i) / 16.0
		var p := Vector2(-10.0 + t * (w + 20.0), 206.0 + sin(t * PI) * 26.0)
		c.draw_line(prev, p, Color(0.45, 0.32, 0.18, 0.8), 3.0, true)
		if i < 16:
			c.draw_polygon(PackedVector2Array([p + Vector2(-13, 0), p + Vector2(13, 0),
				p + Vector2(0, 30)]), PackedColorArray([SHIRTS[i % SHIRTS.size()]]))
		prev = p
	# ground
	c.draw_rect(Rect2(0, 580, w, 60), Color(0.42, 0.76, 0.38))
	c.draw_rect(Rect2(0, 580, w, 12), Color(0.52, 0.84, 0.44))
	c.draw_polygon(_ellipse_pts(Vector2(w / 2.0, 624), 300, 22),
		PackedColorArray([Color(0.94, 0.84, 0.60)]))
	# side stalls bought so far
	if stalls >= 1:
		_draw_mini_stall(c, Vector2(74, 606), 62.0)
	if stalls >= 2:
		_draw_mini_stall(c, Vector2(w - 74, 606), 62.0)
	if stalls > 2:
		dtext(c, "x%d stalls" % stalls, Vector2(w - 74, 462), 26, INK_DARK)
	# helpers behind the counter
	var helper_x: Array = [-205.0, -140.0, 140.0, 205.0]
	for i in mini(helpers, 4):
		_draw_person(c, Vector2(w / 2.0 + float(helper_x[i]), 492), 42.0, i + 1, true)
	if helpers > 4:
		c.draw_circle(Vector2(122, 492), 27, accent())
		dtext(c, "x%d" % helpers, Vector2(122, 492), 27, Color.WHITE)
	# stand posts + awning
	for px in [118.0, w - 118.0]:
		rrect(c, Rect2(px - 9, 292, 18, 306), 7, Color(0.55, 0.38, 0.20),
			Color(0.40, 0.26, 0.13), 2)
	for i in 9:
		var t0: float = float(i) / 9.0
		var t1: float = float(i + 1) / 9.0
		var top0: float = lerpf(128.0, w - 128.0, t0)
		var top1: float = lerpf(128.0, w - 128.0, t1)
		var bot0: float = lerpf(78.0, w - 78.0, t0)
		var bot1: float = lerpf(78.0, w - 78.0, t1)
		c.draw_polygon(PackedVector2Array([Vector2(top0, 216), Vector2(top1, 216),
			Vector2(bot1, 298), Vector2(bot0, 298)]),
			PackedColorArray([accent() if i % 2 == 0 else Color(1.0, 0.97, 0.90)]))
	for i in 9:
		var sx: float = lerpf(78.0, w - 78.0, (float(i) + 0.5) / 9.0)
		c.draw_circle(Vector2(sx, 298), 30, accent() if i % 2 == 0 else Color(1.0, 0.97, 0.90))
	# sign
	rrect(c, Rect2(w / 2.0 - 158, 230, 316, 56), 26, Color(1.0, 0.98, 0.90),
		accent().darkened(0.12), 4)
	dtext(c, "LEMONADE", Vector2(w / 2.0, 258), 38, accent().darkened(0.18))
	# the big lemon
	_draw_lemon(c, _lemon_center(), 102.0)
	# pitcher + cups on the counter
	_draw_pitcher(c, Vector2(232, 516))
	_draw_cups(c, Vector2(488, 516))
	# counter
	rrect(c, Rect2(92, 516, w - 184, 26), 10, Color(0.78, 0.56, 0.32),
		Color(0.55, 0.38, 0.20), 2)
	rrect(c, Rect2(108, 542, w - 216, 64), 10, Color(0.66, 0.45, 0.25),
		Color(0.48, 0.32, 0.17), 2)
	for i in 7:
		var lx: float = 140.0 + float(i) * (w - 280.0) / 6.0
		c.draw_line(Vector2(lx, 548), Vector2(lx, 600), Color(0.52, 0.35, 0.19, 0.8), 4.0, true)
	# customer queue
	var cust_x: Array = [96.0, 216.0, 360.0, 504.0, 624.0]
	for i in 5:
		var hop: float = cust_hop * 14.0 if i == 2 else cust_hop * 6.0
		_draw_person(c, Vector2(float(cust_x[i]) * w / 720.0, 590.0 - hop), 38.0, i + 2, false)
	# price sign hanging on the counter edge
	rrect(c, Rect2(w / 2.0 - 262, 502, 524, 40), 19, Color(1.0, 0.98, 0.90),
		accent().darkened(0.12), 3)
	dtext(c, "%s coins a cup — %s recipe" % [_fmt(_tap_value()), str(RECIPE_NAMES[recipe_lv])],
		Vector2(w / 2.0, 522), 26, INK_DARK)
	_draw_stats(c)
	var kinds: Array = ["helper", "stall", "recipe"]
	for i in 3:
		_draw_card(c, i, kinds[i])
	dtext(c, "Coins you spend still count toward the target!",
		Vector2(w / 2.0, 1124), 26, Color(0.40, 0.28, 0.12, 0.9), false)

func _draw_progress(c: Control) -> void:
	var w: float = W()
	rrect(c, Rect2(28, 108, w - 56, 72), 22, Color(1.0, 0.98, 0.90, 0.96),
		Color(0.85, 0.65, 0.35), 2)
	dtext(c, "◎ " + _fmt(target), Vector2(128, 128), 29, INK_DARK)
	dtext(c, _fmt(earned) + " earned", Vector2(w / 2.0, 128), 29,
		Color(0.16, 0.55, 0.30))
	var urgent: bool = time_left <= 10.0
	dtext(c, "◷ %ds" % maxi(0, int(ceil(time_left))), Vector2(w - 112, 128), 29,
		Color(0.88, 0.24, 0.18) if urgent else INK_DARK)
	var bar := Rect2(48, 146, w - 96, 24)
	rrect(c, bar, 12, Color(0.90, 0.84, 0.68))
	var frac: float = clampf(earned / target, 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 12,
			Color(0.45, 0.80, 0.35))
		rrect(c, Rect2(bar.position + Vector2(4, 3),
			Vector2(maxf(0.0, bar.size.x * frac - 8), 9)), 5, Color(1, 1, 1, 0.45))

func _draw_pitcher(c: Control, base: Vector2) -> void:
	# base = bottom centre on the counter top
	c.draw_polygon(PackedVector2Array([base + Vector2(-30, 0), base + Vector2(30, 0),
		base + Vector2(24, -62), base + Vector2(-24, -62)]),
		PackedColorArray([Color(0.85, 0.94, 1.0, 0.75)]))
	c.draw_polygon(PackedVector2Array([base + Vector2(-27, -4), base + Vector2(27, -4),
		base + Vector2(23, -46), base + Vector2(-23, -46)]),
		PackedColorArray([Color(1.0, 0.85, 0.30, 0.92)]))
	c.draw_arc(base + Vector2(36, -34), 17, -PI * 0.55, PI * 0.55, 16,
		Color(0.70, 0.85, 0.95), 6.0, true)
	c.draw_line(base + Vector2(10, -58), base + Vector2(26, -96), accent(), 8.0, true)
	c.draw_circle(base + Vector2(-16, -56), 13, Color(1.0, 0.88, 0.35))
	c.draw_arc(base + Vector2(-16, -56), 13, 0, TAU, 20, Color(0.92, 0.72, 0.12), 3.0, true)

func _draw_cups(c: Control, base: Vector2) -> void:
	for i in 3:
		var p: Vector2 = base + Vector2(float(i - 1) * 40.0, 0)
		c.draw_polygon(PackedVector2Array([p + Vector2(-15, 0), p + Vector2(15, 0),
			p + Vector2(19, -40), p + Vector2(-19, -40)]),
			PackedColorArray([Color(1.0, 0.98, 0.94)]))
		c.draw_polygon(PackedVector2Array([p + Vector2(-17, -26), p + Vector2(17, -26),
			p + Vector2(19, -40), p + Vector2(-19, -40)]),
			PackedColorArray([Color(1.0, 0.85, 0.30)]))
		c.draw_line(p + Vector2(4, -38), p + Vector2(16, -66), accent(), 6.0, true)

func _draw_stats(c: Control) -> void:
	var pills: Array = [Rect2(28, 642, 212, 46), Rect2(254, 642, 212, 46),
		Rect2(480, 642, 212, 46)]
	for r in pills:
		rrect(c, r, 23, Color(1.0, 0.98, 0.90, 0.92), Color(0.85, 0.65, 0.35), 2)
	_draw_coin(c, Vector2(66, 665), 17.0)
	dtext(c, _fmt(coins), Vector2(152, 665), 33, INK_DARK)
	dtext(c, "+%s/sec" % _fmt(_auto_rate()), Vector2(360, 665), 31,
		Color(0.16, 0.55, 0.30))
	dtext(c, "Tap +%s" % _fmt(_tap_value()), Vector2(586, 665), 31, accent().darkened(0.05))
	if combo >= 12:
		rrect(c, Rect2(234, 186, 252, 42), 21, Color(1.0, 0.98, 0.90, 0.92),
			Color(0.85, 0.65, 0.35), 2)
		dtext(c, "%d squeezes in a row!" % combo, Vector2(360, 207), 27,
			Color(0.88, 0.45, 0.10))

func _draw_card(c: Control, i: int, kind: String) -> void:
	var rect: Rect2 = _card_rect(i)
	var cost: int = _cost(kind)
	var maxed: bool = kind == "recipe" and recipe_lv >= RECIPE_NAMES.size() - 1
	var afford: bool = not maxed and coins >= float(cost)
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	rrect(c, rect, 24, Color(1.0, 0.98, 0.90, 0.97),
		accent2() if afford else Color(0.80, 0.72, 0.58),
		4 if afford and pulse > 0.5 else 2)
	if flash.has(kind):
		rrect(c, rect, 24, Color(1.0, 0.90, 0.45, clampf(float(flash[kind]) * 1.6, 0.0, 0.55)))
	var icon_c: Vector2 = rect.position + Vector2(64, 58)
	match kind:
		"helper":
			_draw_person(c, icon_c + Vector2(0, -16), 40.0, 0, true)
		"stall":
			_draw_mini_stall(c, icon_c + Vector2(0, 44), 52.0)
		"recipe":
			_draw_cups(c, icon_c + Vector2(0, 42))
			c.draw_polygon(star_points(icon_c + Vector2(34, -34), 19, 9),
				PackedColorArray([accent2()]))
	var title: String = ""
	var sub: String = ""
	match kind:
		"helper":
			title = "Helper  x%d" % helpers
			sub = "+2 coins/sec each"
		"stall":
			title = "Extra Stall  x%d" % stalls
			sub = "+14 coins/sec each"
		"recipe":
			title = "Recipe: " + str(RECIPE_NAMES[recipe_lv])
			sub = "MAX recipe!" if maxed else "Next: %s • tap x2" % str(
				RECIPE_NAMES[recipe_lv + 1])
	dtext(c, title, rect.position + Vector2(292, 40), 33, INK_DARK)
	dtext(c, sub, rect.position + Vector2(292, 84), 26, Color(0.48, 0.38, 0.24), false)
	# cost pill
	var pill := Rect2(rect.position.x + rect.size.x - 176, rect.position.y + 31, 148, 60)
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
	# Greedy idle bot: buy the best payback upgrade whenever affordable,
	# then squeeze. The squeeze cooldown paces taps like a fast player.
	if finished:
		return
	while true:
		var best_kind: String = ""
		var best_payback: float = 1e18
		var options: Array = [["helper", 2.0], ["stall", 14.0],
			["recipe", 12.0 * _tap_value()]]
		for opt in options:
			var kind: String = str(opt[0])
			if kind == "recipe" and recipe_lv >= RECIPE_NAMES.size() - 1:
				continue
			var cost: int = _cost(kind)
			if coins >= float(cost):
				var payback: float = float(cost) / float(opt[1])
				if payback < best_payback:
					best_payback = payback
					best_kind = kind
		if best_kind == "":
			break
		if best_payback > time_left * 0.95 and earned > target * 0.5:
			break
		if not _buy(best_kind):
			break
	_squeeze()

# Menu motif (extracted verbatim from core draw_menu_art, "lemonade" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	for px in [-80.0, 80.0]:
		c.draw_line(center + Vector2(px, -34), center + Vector2(px, 84), Color(0.55, 0.38, 0.20), 11.0, true)
	for i in 7:
		var t0 := float(i) / 7.0
		var t1 := float(i + 1) / 7.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(lerpf(-68.0, 68.0, t0), -94),
			center + Vector2(lerpf(-68.0, 68.0, t1), -94),
			center + Vector2(lerpf(-98.0, 98.0, t1), -40),
			center + Vector2(lerpf(-98.0, 98.0, t0), -40)]),
			PackedColorArray([accent() if i % 2 == 0 else Color(1.0, 0.97, 0.90)]))
	for i in 7:
		var sx := lerpf(-98.0, 98.0, (float(i) + 0.5) / 7.0)
		c.draw_circle(center + Vector2(sx, -40), 15,
			accent() if i % 2 == 0 else Color(1.0, 0.97, 0.90))
	rrect(c, Rect2(center + Vector2(-92, -82), Vector2(184, 38)), 18,
		Color(1.0, 0.98, 0.90), accent().darkened(0.12), 3)
	dtext(c, "LEMONADE", center + Vector2(0, -63), 26, accent().darkened(0.25))
	var lem_pts := PackedVector2Array()
	for i in 30:
		var lem_a := float(i) / 30.0 * TAU
		lem_pts.append(center + Vector2(cos(lem_a) * 60.0, 16.0 + sin(lem_a) * 52.0))
	c.draw_circle(center + Vector2(-60, 16), 12, Color(0.95, 0.74, 0.10))
	c.draw_circle(center + Vector2(60, 16), 12, Color(0.95, 0.74, 0.10))
	c.draw_polygon(lem_pts, PackedColorArray([Color(1.0, 0.84, 0.24)]))
	c.draw_circle(center + Vector2(-20, -8), 16, Color(1, 1, 1, 0.5))
	c.draw_polygon(PackedVector2Array([center + Vector2(4, -34),
		center + Vector2(38, -48), center + Vector2(34, -24),
		center + Vector2(10, -22)]), PackedColorArray([Color(0.30, 0.72, 0.36)]))
	c.draw_circle(center + Vector2(-20, 10), 5.5, Color(0.30, 0.22, 0.06))
	c.draw_circle(center + Vector2(20, 10), 5.5, Color(0.30, 0.22, 0.06))
	c.draw_arc(center + Vector2(0, 18), 17, 0.12 * PI, 0.88 * PI, 16, Color(0.62, 0.38, 0.08), 5.0, true)
	c.draw_circle(center + Vector2(-36, 26), 8, Color(1.0, 0.58, 0.45, 0.65))
	c.draw_circle(center + Vector2(36, 26), 8, Color(1.0, 0.58, 0.45, 0.65))
	rrect(c, Rect2(center + Vector2(-88, 66), Vector2(176, 16)), 7,
		Color(0.78, 0.56, 0.32), Color(1, 1, 1, 0.5), 2)
	rrect(c, Rect2(center + Vector2(-78, 82), Vector2(156, 26)), 8,
		Color(0.66, 0.45, 0.25), Color(0.48, 0.32, 0.17), 2)
	for px2 in [-66.0, 66.0]:
		c.draw_circle(center + Vector2(px2, 52), 15, accent2())
		c.draw_arc(center + Vector2(px2, 52), 11, 0, TAU, 20, Color(0.80, 0.56, 0.08), 3.0, true)
		dtext(c, "¢", center + Vector2(px2, 52), 24, Color(0.45, 0.28, 0.02))
	c.draw_polygon(star_points(center + Vector2(-92, -78), 18, 8), PackedColorArray([accent2()]))
