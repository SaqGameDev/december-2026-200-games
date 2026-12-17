# Bakery Empire Idle — tap the big loaf to bake for coins, then build a
# chain: Ovens bake on their own, every Shop multiplies oven output,
# and every Delivery Cart multiplies the whole chain (and enriches your
# taps). A Golden Whisk upgrades tap value. Timed Rush Hour windows
# triple all earnings, so buying just before one pays off. Earn the
# day's coin target before closing time; each level is a new day with a
# bigger starting chain and a higher target.
extends "res://scripts/core.gd"

var coins: float = 0.0
var earned: float = 0.0
var target: float = 900.0
var day_len: float = 90.0
var time_left: float = 90.0
var elapsed: float = 0.0
var ovens: int = 0
var shops: int = 0
var carts: int = 0
var tap_lv: int = 0
var rush_next: float = 12.0     # elapsed time the next rush starts
var rush_end: float = -1.0      # elapsed time the current rush ends
var finished: bool = false
var tap_count: int = 0
var tap_accum: float = 0.0
var tap_popup_t: float = 0.0
var loaf_pulse: float = 0.0
var milestone: int = 0
var last_sec: int = -1
var flash: Dictionary = {}
var deny_t: float = 0.0
var popup_n: int = 0

const RUSH_LEN := 8.0
const RUSH_EVERY := 30.0
const RUSH_MULT := 3.0
const TAP_MAX := 8
const INK_DARK := Color(0.30, 0.18, 0.08)
const CREAM := Color(1.0, 0.97, 0.90)

func game_config() -> Dictionary:
	return {
		"title": "Bakery Empire Idle",
		"subtitle": "Tap, automate, and build a bakery chain!",
		"howto": "Tap the big loaf to bake loaves for coins. Spend coins to automate: Ovens bake on their own, every Shop multiplies your oven output, and every Delivery Cart multiplies the whole chain and makes your taps richer. The Golden Whisk upgrades your tap value.\n\nRush Hour strikes on a timer — for eight seconds every coin you earn is tripled, taps and automation alike, so expand just before a rush.\n\nEarn the day's coin target before closing time. Coins you spend still count toward the target. Each day: bigger chain, higher target.",
		"hint": "Tap the loaf — ovens automate it",
		"motif": "bakeryempire",
		"has_levels": true,
		"bg_top": Color(0.478, 0.290, 0.169), "bg_bot": Color(0.239, 0.141, 0.090),
		"accent": Color(1.0, 0.722, 0.302), "accent2": Color(1.0, 0.478, 0.349),
		"panel": Color(0.24, 0.14, 0.09, 0.94),
	}

func reset_game() -> void:
	ovens = level - 1
	shops = (level - 1) / 2
	carts = (level - 1) / 3
	tap_lv = mini((level - 1) / 2, 6)
	coins = 10.0 + 40.0 * float(mini(level - 1, 15))
	earned = 0.0
	var g1: int = mini(level - 1, 11)
	var g2: int = mini(maxi(level - 12, 0), 8)
	var g3: int = mini(maxi(level - 20, 0), 5)  # cap target growth at its L25 rate; levels run past 25 and producers only grow linearly (Pass 10)
	target = round(900.0 * pow(1.38, float(g1)) * pow(1.25, float(g2))
		* pow(1.13, float(g3)) / 10.0) * 10.0
	day_len = 90.0 + float(mini(level - 1, 6)) * 5.0
	time_left = day_len
	elapsed = 0.0
	rush_next = 12.0
	rush_end = -1.0
	finished = false
	tap_count = 0
	tap_accum = 0.0
	tap_popup_t = 0.0
	loaf_pulse = 0.0
	milestone = 0
	last_sec = -1
	flash.clear()
	deny_t = 0.0
	popup_n = 0

# ---------------------------------------------------------------- economy
func _rush_active() -> bool:
	return elapsed < rush_end

func _rush_mult() -> float:
	return RUSH_MULT if _rush_active() else 1.0

func _shop_mult() -> float:
	return 1.0 + 0.7 * float(shops)

func _cart_mult() -> float:
	return 1.0 + 0.9 * float(carts)

func _rate() -> float:
	# coins per second from automation, before any rush bonus
	return float(ovens) * 1.5 * _shop_mult() * _cart_mult()

func _tap_value() -> float:
	return float(2 + 2 * tap_lv) * (1.0 + 0.25 * float(carts))

func _cost(kind: String) -> int:
	match kind:
		"oven":
			return int(round(30.0 * pow(1.6, float(ovens))))
		"shop":
			return int(round(180.0 * pow(2.0, float(shops))))
		"cart":
			return int(round(700.0 * pow(2.3, float(carts))))
		"tap":
			return int(round(50.0 * pow(2.5, float(tap_lv))))
	return 0

func _loaf_pos() -> Vector2:
	return Vector2(W() / 2.0, 428.0)

func _popup_low(text: String, col: Color) -> void:
	# one anchor line under the loaf, x cycling so popups stay apart
	popup_n += 1
	var px: float = W() / 2.0 + float((popup_n % 3) - 1) * 150.0
	popup(Vector2(px, 592.0), text, col)

func _earn(amount: float) -> void:
	coins += amount
	earned += amount
	score = int(earned)

func _tap_loaf() -> void:
	if finished:
		return
	var gain: float = _tap_value() * _rush_mult()
	_earn(gain)
	tap_count += 1
	tap_accum += gain
	loaf_pulse = 1.0
	var pos: Vector2 = _loaf_pos()
	burst(pos + Vector2(rng.randf_range(-70.0, 70.0), -60.0),
		Color(1.0, 0.82, 0.35) if _rush_active() else Color(0.98, 0.78, 0.48),
		10 if _rush_active() else 5, 220.0)
	sfx("pop", 0.95 + float(tap_count % 5) * 0.06)
	buzz(10)
	_update_hud()
	_check_end()

func _buy(kind: String) -> bool:
	if finished:
		return false
	if kind == "tap" and tap_lv >= TAP_MAX:
		return false
	var cost: int = _cost(kind)
	if coins < float(cost):
		if deny_t <= 0.0:
			deny_t = 0.8
			_popup_low("Need %s more coins" % _fmt(float(cost) - coins),
				Color(1.0, 0.55, 0.48))
			sfx("fail", 0.85)
		return false
	coins -= float(cost)
	match kind:
		"oven":
			ovens += 1
		"shop":
			shops += 1
		"cart":
			carts += 1
		"tap":
			tap_lv += 1
	flash[kind] = 0.35
	var rect: Rect2 = _card_rect(_card_index(kind))
	burst(rect.get_center(), accent(), 18, 280.0)
	var names: Dictionary = {"oven": "New oven!", "shop": "New shop!",
		"cart": "Delivery cart!", "tap": "Richer taps!"}
	_popup_low(str(names[kind]), Color(0.55, 1.0, 0.65))
	sfx("success", 1.05)
	buzz(22)
	_update_hud()
	return true

func _card_index(kind: String) -> int:
	return 0 if kind == "oven" else (1 if kind == "shop"
		else (2 if kind == "cart" else 3))

func _check_end() -> void:
	if finished:
		return
	if earned >= target:
		finished = true
		var bonus: int = int(time_left) * 10
		score = int(earned) + bonus
		for i in 4:
			burst(Vector2(W() * (0.2 + 0.2 * float(i)), 360.0),
				[accent(), accent2(), Color(1.0, 0.85, 0.35),
				Color(0.55, 1.0, 0.65)][i], 28, 350.0)
		game_over(true, "Target smashed with %ds to spare!\nEarned %s coins  •  Time bonus +%d" % [
			int(time_left), _fmt(earned), bonus])
	elif time_left <= 0.0:
		finished = true
		score = int(earned)
		game_over(false, "Closing time at %s of %s coins.\nExpand earlier and ride Rush Hour!" % [
			_fmt(earned), _fmt(target)])

func tick_game(delta: float) -> void:
	if finished:
		return
	elapsed += delta
	time_left -= delta
	deny_t = maxf(0.0, deny_t - delta)
	loaf_pulse = maxf(0.0, loaf_pulse - delta * 5.0)
	for k in flash.keys():
		flash[k] = float(flash[k]) - delta
		if float(flash[k]) <= 0.0:
			flash.erase(k)
	# rush hour cycle
	if elapsed >= rush_next:
		rush_end = elapsed + RUSH_LEN
		rush_next = elapsed + RUSH_EVERY
		_popup_low("RUSH HOUR x3!", Color(1.0, 0.80, 0.30))
		sfx("levelup", 1.10)
		buzz(40)
		burst(_loaf_pos() + Vector2(0, -90), accent(), 26, 330.0)
	# automation earns, tripled during a rush
	if ovens > 0:
		_earn(_rate() * _rush_mult() * delta)
	# aggregated tap feedback under the loaf
	tap_popup_t -= delta
	if tap_accum >= 4.0 and tap_popup_t <= 0.0:
		tap_popup_t = 0.85
		_popup_low("+%s coins" % _fmt(tap_accum),
			Color(1.0, 0.85, 0.40) if _rush_active() else Color(1.0, 0.92, 0.75))
		tap_accum = 0.0
	if milestone < 3 and earned >= target * 0.25 * float(milestone + 1):
		milestone += 1
		_popup_low("%d%% of target!" % (milestone * 25), Color(0.55, 1.0, 0.65))
		sfx("collect", 0.95 + float(milestone) * 0.12)
	var sec: int = int(ceil(time_left))
	if sec != last_sec:
		last_sec = sec
		if sec <= 10 and sec > 0:
			sfx("tap", 1.5)
	score = int(earned)
	_check_end()

func hud_text() -> String:
	if _rush_active():
		return "Lv%d Rush x3!" % level
	return "Lv%d Day %ds" % [level, maxi(0, int(ceil(time_left)))]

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
	return Rect2(28.0, 636.0 + float(i) * 120.0, W() - 56.0, 112.0)

func press(pos: Vector2) -> void:
	if finished:
		return
	var kinds: Array = ["oven", "shop", "cart", "tap"]
	for i in 4:
		if _card_rect(i).has_point(pos):
			_buy(kinds[i])
			return
	if pos.distance_to(_loaf_pos()) <= 165.0:
		_tap_loaf()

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

func _draw_loaf(c: Control, center: Vector2, s: float) -> void:
	# golden loaf: domed top, scored slashes, pale base
	var dome := PackedVector2Array()
	for i in 17:
		var a: float = PI - float(i) * PI / 16.0
		dome.append(center + Vector2(cos(a) * s * 0.95, -sin(a) * s * 0.62))
	dome.append(center + Vector2(s * 0.88, s * 0.42))
	dome.append(center + Vector2(-s * 0.88, s * 0.42))
	c.draw_polygon(dome, PackedColorArray([Color(0.92, 0.62, 0.28)]))
	var dome2 := PackedVector2Array()
	for i in 17:
		var a2: float = PI - float(i) * PI / 16.0
		dome2.append(center + Vector2(cos(a2) * s * 0.80,
			s * 0.10 - sin(a2) * s * 0.52))
	dome2.append(center + Vector2(s * 0.74, s * 0.34))
	dome2.append(center + Vector2(-s * 0.74, s * 0.34))
	c.draw_polygon(dome2, PackedColorArray([Color(0.98, 0.72, 0.36)]))
	for k in 3:
		var sx: float = center.x + (float(k) - 1.0) * s * 0.42
		c.draw_line(Vector2(sx - s * 0.16, center.y - s * 0.34),
			Vector2(sx + s * 0.16, center.y - s * 0.10),
			Color(1.0, 0.88, 0.60), s * 0.10, true)
	c.draw_line(center + Vector2(-s * 0.88, s * 0.42),
		center + Vector2(s * 0.88, s * 0.42), Color(0.72, 0.44, 0.18), s * 0.08, true)

func _draw_oven(c: Control, center: Vector2, s: float) -> void:
	rrect(c, Rect2(center + Vector2(-s * 0.46, -s * 0.40),
		Vector2(s * 0.92, s * 0.86)), int(s * 0.12), Color(0.42, 0.30, 0.24),
		Color(0.26, 0.17, 0.12), 2)
	rrect(c, Rect2(center + Vector2(-s * 0.46, -s * 0.58),
		Vector2(s * 0.92, s * 0.20)), int(s * 0.08), Color(0.55, 0.40, 0.30),
		Color(0.26, 0.17, 0.12), 2)
	# glowing mouth with a loaf inside
	var glow: float = 0.75 + 0.25 * sin(time_alive * 5.0)
	rrect(c, Rect2(center + Vector2(-s * 0.32, -s * 0.18),
		Vector2(s * 0.64, s * 0.48)), int(s * 0.20),
		Color(1.0, 0.55 * glow + 0.18, 0.16), Color(0.20, 0.12, 0.08), 3)
	_draw_loaf(c, center + Vector2(0, s * 0.10), s * 0.34)
	for k in 3:
		c.draw_circle(center + Vector2((float(k) - 1.0) * s * 0.28, -s * 0.48),
			s * 0.055, Color(1.0, 0.82, 0.35))

func _draw_shop(c: Control, center: Vector2, s: float) -> void:
	rrect(c, Rect2(center + Vector2(-s * 0.44, -s * 0.10),
		Vector2(s * 0.88, s * 0.56)), int(s * 0.08), Color(0.98, 0.90, 0.74),
		Color(0.62, 0.44, 0.26), 2)
	# striped awning
	for k in 4:
		var ax: float = center.x - s * 0.50 + float(k) * s * 0.25
		c.draw_polygon(PackedVector2Array([Vector2(ax, center.y - s * 0.42),
			Vector2(ax + s * 0.25, center.y - s * 0.42),
			Vector2(ax + s * 0.30, center.y - s * 0.12),
			Vector2(ax - s * 0.05, center.y - s * 0.12)]),
			PackedColorArray([accent2() if k % 2 == 0 else CREAM]))
		c.draw_circle(Vector2(center.x - s * 0.50 + float(k) * s * 0.25 + s * 0.125,
			center.y - s * 0.12), s * 0.11,
			accent2() if k % 2 == 0 else CREAM)
	rrect(c, Rect2(center + Vector2(-s * 0.54, -s * 0.16),
		Vector2(s * 1.08, s * 0.07)), int(s * 0.03), Color(0.62, 0.44, 0.26))
	rrect(c, Rect2(center + Vector2(-s * 0.30, s * 0.02),
		Vector2(s * 0.26, s * 0.44)), int(s * 0.05), Color(0.62, 0.40, 0.22))
	rrect(c, Rect2(center + Vector2(s * 0.08, s * 0.02),
		Vector2(s * 0.28, s * 0.28)), int(s * 0.05), Color(0.75, 0.88, 0.95),
		Color(0.62, 0.44, 0.26), 2)
	_draw_loaf(c, center + Vector2(s * 0.22, s * 0.18), s * 0.17)

func _draw_cart(c: Control, center: Vector2, s: float) -> void:
	# delivery cart with a loaf load and rolling wheels
	_draw_loaf(c, center + Vector2(-s * 0.12, -s * 0.34), s * 0.42)
	c.draw_polygon(PackedVector2Array([center + Vector2(-s * 0.52, -s * 0.18),
		center + Vector2(s * 0.40, -s * 0.18), center + Vector2(s * 0.30, s * 0.26),
		center + Vector2(-s * 0.42, s * 0.26)]),
		PackedColorArray([Color(0.30, 0.62, 0.72)]))
	c.draw_line(center + Vector2(-s * 0.52, -s * 0.18),
		center + Vector2(s * 0.40, -s * 0.18), Color(0.18, 0.42, 0.52), s * 0.08, true)
	c.draw_line(center + Vector2(s * 0.40, -s * 0.18),
		center + Vector2(s * 0.62, -s * 0.42), Color(0.40, 0.28, 0.16), s * 0.09, true)
	for wx in [-0.30, 0.22]:
		var wp: Vector2 = center + Vector2(s * wx, s * 0.40)
		c.draw_circle(wp, s * 0.17, Color(0.25, 0.18, 0.12))
		c.draw_circle(wp, s * 0.08, Color(0.85, 0.78, 0.66))
		var a: float = time_alive * 6.0
		c.draw_line(wp, wp + Vector2(cos(a), sin(a)) * s * 0.15,
			Color(0.85, 0.78, 0.66), 3.0, true)

func _draw_whisk(c: Control, center: Vector2, s: float) -> void:
	c.draw_line(center + Vector2(s * 0.30, -s * 0.55),
		center + Vector2(s * 0.02, -s * 0.05), Color(0.62, 0.40, 0.22), s * 0.13, true)
	for k in 3:
		var spread: float = (float(k) - 1.0) * s * 0.30
		var pts := PackedVector2Array()
		for i in 13:
			var t: float = float(i) / 12.0
			pts.append(center + Vector2(s * 0.02 + sin(t * PI) * spread,
				-s * 0.05 + t * s * 0.58))
		c.draw_polyline(pts, Color(1.0, 0.79, 0.24), s * 0.07, true)
	c.draw_circle(center + Vector2(s * 0.34, -s * 0.60), s * 0.10, accent())

func draw_game(c: Control) -> void:
	var w: float = W()
	_draw_progress(c)
	_draw_rush_banner(c)
	_draw_scene(c)
	_draw_stats(c)
	var kinds: Array = ["oven", "shop", "cart", "tap"]
	for i in 4:
		_draw_card(c, i, kinds[i])
	dtext(c, "Shops boost ovens, carts boost all!",
		Vector2(w / 2.0, 1148), 27, Color(1.0, 0.92, 0.78, 0.92), false)

func _draw_progress(c: Control) -> void:
	var w: float = W()
	rrect(c, Rect2(28, 100, w - 56, 70), 22, CREAM, Color(0.85, 0.65, 0.35), 2)
	dtext(c, "◎ " + _fmt(target), Vector2(122, 121), 28, INK_DARK)
	dtext(c, _fmt(earned) + " earned", Vector2(w / 2.0, 121), 28,
		Color(0.12, 0.45, 0.22))
	var urgent: bool = time_left <= 10.0
	dtext(c, "◷ %ds" % maxi(0, int(ceil(time_left))), Vector2(w - 106, 121), 28,
		Color(0.88, 0.24, 0.18) if urgent else INK_DARK)
	var bar := Rect2(48, 138, w - 96, 22)
	rrect(c, bar, 11, Color(0.90, 0.84, 0.68))
	var frac: float = clampf(earned / target, 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 11,
			Color(0.98, 0.62, 0.18))
		rrect(c, Rect2(bar.position + Vector2(4, 3),
			Vector2(maxf(0.0, bar.size.x * frac - 8), 8)), 4, Color(1, 1, 1, 0.45))

func _draw_rush_banner(c: Control) -> void:
	var w: float = W()
	var rect := Rect2(w / 2.0 - 252, 182, 504, 48)
	if _rush_active():
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 7.0)
		rrect(c, rect, 24, Color(0.92, 0.42, 0.16),
			Color(1.0, 0.85, 0.35, 0.55 + pulse * 0.45), 3)
		dtext(c, "♨ RUSH HOUR x3 — %ds left!" % int(ceil(rush_end - elapsed)),
			rect.get_center(), 29, Color.WHITE)
		var frac: float = clampf((rush_end - elapsed) / RUSH_LEN, 0.0, 1.0)
		rrect(c, Rect2(rect.position + Vector2(14, 38),
			Vector2((rect.size.x - 28) * frac, 6)), 3, Color(1.0, 0.88, 0.45))
	else:
		rrect(c, rect, 24, Color(0.24, 0.14, 0.09, 0.85),
			Color(1.0, 0.80, 0.45, 0.55), 2)
		dtext(c, "Rush Hour x3 in %ds" % int(ceil(rush_next - elapsed)),
			rect.get_center(), 28, Color(1.0, 0.88, 0.62))

func _draw_scene(c: Control) -> void:
	var w: float = W()
	# bakery facade
	var facade := Rect2(56, 246, w - 112, 322)
	rrect(c, facade, 26, Color(0.98, 0.90, 0.74), Color(0.62, 0.44, 0.26), 3)
	# striped awning across the top
	for k in 8:
		var ax: float = facade.position.x + 8.0 + float(k) * (facade.size.x - 16.0) / 8.0
		var aw: float = (facade.size.x - 16.0) / 8.0
		c.draw_polygon(PackedVector2Array([Vector2(ax, 252),
			Vector2(ax + aw, 252), Vector2(ax + aw + 6, 300), Vector2(ax - 6, 300)]),
			PackedColorArray([accent2() if k % 2 == 0 else CREAM]))
		c.draw_circle(Vector2(ax + aw / 2.0, 300), aw * 0.30,
			accent2() if k % 2 == 0 else CREAM)
	# side windows: oven glow left, shop shelves right
	rrect(c, Rect2(84, 386, 118, 132), 16, Color(0.45, 0.30, 0.20),
		Color(0.62, 0.44, 0.26), 3)
	_draw_oven(c, Vector2(143, 456), 88.0)
	if ovens > 0:
		c.draw_circle(Vector2(196, 392), 27, accent())
		dtext(c, "x%d" % ovens, Vector2(196, 392), 25, INK_DARK)
	rrect(c, Rect2(w - 202, 386, 118, 132), 16, Color(0.80, 0.90, 0.95),
		Color(0.62, 0.44, 0.26), 3)
	for row in 2:
		var sy: float = 436.0 + float(row) * 48.0
		c.draw_line(Vector2(w - 192, sy), Vector2(w - 94, sy),
			Color(0.62, 0.44, 0.26), 6.0, true)
		for k in 2:
			_draw_loaf(c, Vector2(w - 162 + float(k) * 52.0, sy - 16.0), 30.0)
	if shops > 0:
		c.draw_circle(Vector2(w - 196, 392), 27, accent())
		dtext(c, "x%d" % shops, Vector2(w - 196, 392), 25, INK_DARK)
	# the big tappable loaf on its counter, steam curls above
	var loaf: Vector2 = _loaf_pos()
	if _rush_active():
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 7.0)
		c.draw_circle(loaf, 138.0 + pulse * 10.0, Color(1.0, 0.72, 0.25, 0.30))
		c.draw_arc(loaf, 132.0 + pulse * 8.0, 0, TAU, 48,
			Color(1.0, 0.78, 0.30, 0.9), 5.0, true)
	for k in 3:
		var sx: float = loaf.x + (float(k) - 1.0) * 52.0
		var pts := PackedVector2Array()
		for i in 11:
			var t: float = float(i) / 10.0
			pts.append(Vector2(sx + sin(t * PI * 2.0 + time_alive * 3.0
				+ float(k)) * 9.0, loaf.y - 78.0 - t * 44.0))
		c.draw_polyline(pts, Color(1, 1, 1, 0.55), 5.0, true)
	# sign with backing pill, over the steam curls
	rrect(c, Rect2(w / 2.0 - 118, 306, 236, 46), 23, Color(0.42, 0.26, 0.14),
		accent(), 2)
	dtext(c, "BAKERY", Vector2(w / 2.0, 329), 32, Color(1.0, 0.88, 0.58))
	var squash: float = 1.0 - loaf_pulse * 0.10
	_draw_loaf(c, loaf + Vector2(0, loaf_pulse * 8.0), 118.0 * squash)
	# counter + street strip with a rolling cart when carts exist
	rrect(c, Rect2(56, 522, w - 112, 26), 10, Color(0.55, 0.37, 0.20),
		Color(0.38, 0.24, 0.12), 2)
	if carts > 0:
		var cx: float = fmod(time_alive * 90.0, w + 180.0) - 90.0
		_draw_cart(c, Vector2(cx, 540), 52.0)
		c.draw_circle(Vector2(w - 84, 540), 24, accent())
		dtext(c, "x%d" % carts, Vector2(w - 84, 540), 24, INK_DARK)

func _draw_stats(c: Control) -> void:
	var pills: Array = [Rect2(28, 580, 212, 46), Rect2(254, 580, 212, 46),
		Rect2(480, 580, 212, 46)]
	for r in pills:
		rrect(c, r, 23, CREAM, Color(0.85, 0.65, 0.35), 2)
	_draw_coin(c, Vector2(64, 603), 16.0)
	dtext(c, _fmt(coins), Vector2(150, 603), 32, INK_DARK)
	dtext(c, "%s/s auto" % _fmt(_rate() * _rush_mult()), Vector2(360, 603), 28,
		Color(0.72, 0.36, 0.06) if _rush_active() else Color(0.12, 0.45, 0.22))
	dtext(c, "Tap +%s" % _fmt(_tap_value() * _rush_mult()), Vector2(586, 603), 29,
		Color(0.72, 0.36, 0.06) if _rush_active() else INK_DARK)

func _draw_card(c: Control, i: int, kind: String) -> void:
	var rect: Rect2 = _card_rect(i)
	var cost: int = _cost(kind)
	var maxed: bool = kind == "tap" and tap_lv >= TAP_MAX
	var afford: bool = not maxed and coins >= float(cost)
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	rrect(c, rect, 24, CREAM, accent() if afford else Color(0.80, 0.72, 0.58),
		4 if afford and pulse > 0.5 else 2)
	if flash.has(kind):
		rrect(c, rect, 24, Color(1.0, 0.90, 0.45,
			clampf(float(flash[kind]) * 1.6, 0.0, 0.55)))
	var icon_c: Vector2 = rect.position + Vector2(66, 56)
	match kind:
		"oven":
			_draw_oven(c, icon_c, 76.0)
		"shop":
			_draw_shop(c, icon_c, 84.0)
		"cart":
			_draw_cart(c, icon_c, 84.0)
		"tap":
			_draw_whisk(c, icon_c, 84.0)
	var title: String = ""
	var sub: String = ""
	match kind:
		"oven":
			title = "Ovens  x%d" % ovens
			sub = "+1.5 coins/sec each"
		"shop":
			title = "Shops  x%d" % shops
			sub = "Oven output x%s" % str(_shop_mult()).trim_suffix(".0")
		"cart":
			title = "Delivery Carts  x%d" % carts
			sub = "Whole chain x%s" % str(_cart_mult()).trim_suffix(".0")
		"tap":
			title = "Golden Whisk  Lv%d" % tap_lv
			sub = "MAX whisk!" if maxed else "Tap value +2"
	dtext(c, title, rect.position + Vector2(296, 38), 32, INK_DARK)
	dtext(c, sub, rect.position + Vector2(296, 80), 27,
		Color(0.40, 0.28, 0.16), false)
	var pill := Rect2(rect.position.x + rect.size.x - 176, rect.position.y + 26,
		148, 60)
	rrect(c, pill, 30, Color(0.20, 0.58, 0.28) if afford
		else Color(0.78, 0.74, 0.66), Color(1, 1, 1, 0.6), 2)
	if maxed:
		dtext(c, "MAX", pill.get_center(), 32, Color.WHITE)
	else:
		_draw_coin(c, pill.position + Vector2(34, 30), 16.0)
		dtext(c, _fmt(float(cost)), pill.get_center() + Vector2(18, 0), 32,
			Color.WHITE if afford else Color(0.45, 0.40, 0.34))

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Baker bot: buys the best-payback upgrade whenever it pays back well
	# before closing, and taps the loaf every few steps.
	if finished:
		return
	while true:
		var options: Array = [
			["oven", 1.5 * _shop_mult() * _cart_mult()],
			["shop", float(ovens) * 1.5 * 0.7 * _cart_mult()],
			["cart", float(ovens) * 1.5 * _shop_mult() * 0.9
				+ 2.5 * float(2 + 2 * tap_lv) * 0.25],
			["tap", 2.5 * 2.0 * (1.0 + 0.25 * float(carts))]]
		var best_kind: String = ""
		var best_payback: float = 1e18
		for opt in options:
			var kind: String = str(opt[0])
			if kind == "tap" and tap_lv >= TAP_MAX:
				continue
			var cost: int = _cost(kind)
			if coins >= float(cost) and float(opt[1]) > 0.0:
				var payback: float = float(cost) / float(opt[1])
				if payback < best_payback:
					best_payback = payback
					best_kind = kind
		if best_kind == "" or best_payback > time_left * 0.85:
			break
		if not _buy(best_kind):
			break
	if i % 5 == 0:
		_tap_loaf()

# Menu motif (extracted verbatim from core draw_menu_art, "bakeryempire" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# bakery facade: striped awning, big loaf, oven, cart
	var bei_fac := Rect2(center + Vector2(-152, -104), Vector2(304, 216))
	rrect(c, bei_fac, 22, Color(0.98, 0.90, 0.74), Color(0.62, 0.44, 0.26), 3)
	for bei_k in 6:
		var bei_ax: float = center.x - 144.0 + float(bei_k) * 48.0
		c.draw_polygon(PackedVector2Array([Vector2(bei_ax, center.y - 100),
			Vector2(bei_ax + 48, center.y - 100),
			Vector2(bei_ax + 54, center.y - 62),
			Vector2(bei_ax - 6, center.y - 62)]),
			PackedColorArray([accent2() if bei_k % 2 == 0
				else Color(1.0, 0.97, 0.90)]))
		c.draw_circle(Vector2(bei_ax + 24, center.y - 62), 15.0,
			accent2() if bei_k % 2 == 0 else Color(1.0, 0.97, 0.90))
	# glowing oven window (left)
	var bei_ov: Vector2 = center + Vector2(-104, 44)
	rrect(c, Rect2(bei_ov + Vector2(-38, -46), Vector2(76, 92)), 12,
		Color(0.42, 0.30, 0.24), Color(0.26, 0.17, 0.12), 2)
	var bei_glow: float = 0.75 + 0.25 * sin(time_alive * 5.0)
	rrect(c, Rect2(bei_ov + Vector2(-27, -18), Vector2(54, 44)), 16,
		Color(1.0, 0.55 * bei_glow + 0.18, 0.16), Color(0.20, 0.12, 0.08), 3)
	for bei_k2 in 3:
		c.draw_circle(bei_ov + Vector2((float(bei_k2) - 1.0) * 22.0, -34),
			4.5, Color(1.0, 0.82, 0.35))
	# big loaf centre with steam
	var bei_loaf: Vector2 = center + Vector2(6, 40)
	for bei_k3 in 3:
		var bei_sx: float = bei_loaf.x + (float(bei_k3) - 1.0) * 34.0
		var bei_pts := PackedVector2Array()
		for bei_i in 11:
			var bei_t: float = float(bei_i) / 10.0
			bei_pts.append(Vector2(bei_sx + sin(bei_t * PI * 2.0
				+ time_alive * 3.0 + float(bei_k3)) * 6.0,
				bei_loaf.y - 52.0 - bei_t * 30.0))
		c.draw_polyline(bei_pts, Color(1, 1, 1, 0.55), 4.0, true)
	rrect(c, Rect2(center + Vector2(-72, -52), Vector2(144, 38)), 19,
		Color(0.42, 0.26, 0.14), accent(), 2)
	dtext(c, "BAKERY", center + Vector2(0, -33), 27, Color(1.0, 0.88, 0.58))
	var bei_dome := PackedVector2Array()
	for bei_i2 in 17:
		var bei_a: float = PI - float(bei_i2) * PI / 16.0
		bei_dome.append(bei_loaf + Vector2(cos(bei_a) * 74.0,
			-sin(bei_a) * 48.0))
	bei_dome.append(bei_loaf + Vector2(69, 33))
	bei_dome.append(bei_loaf + Vector2(-69, 33))
	c.draw_polygon(bei_dome, PackedColorArray([Color(0.92, 0.62, 0.28)]))
	var bei_dome2 := PackedVector2Array()
	for bei_i3 in 17:
		var bei_a2: float = PI - float(bei_i3) * PI / 16.0
		bei_dome2.append(bei_loaf + Vector2(cos(bei_a2) * 62.0,
			8.0 - sin(bei_a2) * 40.0))
	bei_dome2.append(bei_loaf + Vector2(58, 27))
	bei_dome2.append(bei_loaf + Vector2(-58, 27))
	c.draw_polygon(bei_dome2, PackedColorArray([Color(0.98, 0.72, 0.36)]))
	for bei_k4 in 3:
		var bei_lx: float = bei_loaf.x + (float(bei_k4) - 1.0) * 33.0
		c.draw_line(Vector2(bei_lx - 12, bei_loaf.y - 27),
			Vector2(bei_lx + 12, bei_loaf.y - 8),
			Color(1.0, 0.88, 0.60), 8.0, true)
	# shelf window (right) with mini loaves
	rrect(c, Rect2(center + Vector2(88, -2), Vector2(56, 92)), 10,
		Color(0.80, 0.90, 0.95), Color(0.62, 0.44, 0.26), 2)
	for bei_row in 2:
		var bei_sy: float = center.y + 36.0 + float(bei_row) * 40.0
		c.draw_line(Vector2(center.x + 94, bei_sy),
			Vector2(center.x + 138, bei_sy), Color(0.62, 0.44, 0.26), 5.0, true)
		var bei_mini := PackedVector2Array()
		for bei_i4 in 11:
			var bei_a3: float = PI - float(bei_i4) * PI / 10.0
			bei_mini.append(Vector2(center.x + 116 + cos(bei_a3) * 17.0,
				bei_sy - 4.0 - sin(bei_a3) * 12.0))
		bei_mini.append(Vector2(center.x + 132, bei_sy - 2))
		bei_mini.append(Vector2(center.x + 100, bei_sy - 2))
		c.draw_polygon(bei_mini, PackedColorArray([Color(0.94, 0.66, 0.32)]))
	# counter + delivery cart rolling past
	rrect(c, Rect2(center + Vector2(-152, 92), Vector2(304, 20)), 9,
		Color(0.55, 0.37, 0.20), Color(0.38, 0.24, 0.12), 2)
	var bei_cart: Vector2 = center + Vector2(104, 122)
	c.draw_polygon(PackedVector2Array([bei_cart + Vector2(-40, -14),
		bei_cart + Vector2(31, -14), bei_cart + Vector2(23, 20),
		bei_cart + Vector2(-32, 20)]),
		PackedColorArray([Color(0.30, 0.62, 0.72)]))
	c.draw_line(bei_cart + Vector2(31, -14), bei_cart + Vector2(48, -33),
		Color(0.40, 0.28, 0.16), 7.0, true)
	var bei_load := PackedVector2Array()
	for bei_i5 in 11:
		var bei_a4: float = PI - float(bei_i5) * PI / 10.0
		bei_load.append(bei_cart + Vector2(-6.0 + cos(bei_a4) * 30.0,
			-16.0 - sin(bei_a4) * 20.0))
	bei_load.append(bei_cart + Vector2(22, -14))
	bei_load.append(bei_cart + Vector2(-34, -14))
	c.draw_polygon(bei_load, PackedColorArray([Color(0.94, 0.66, 0.32)]))
	for bei_wx in [-23.0, 17.0]:
		var bei_wp: Vector2 = bei_cart + Vector2(bei_wx, 31)
		c.draw_circle(bei_wp, 13.0, Color(0.25, 0.18, 0.12))
		c.draw_circle(bei_wp, 6.0, Color(0.85, 0.78, 0.66))
	# coins sparkle over the loaf
	for bei_k5 in 3:
		var bei_ca: float = time_alive * 2.6 + float(bei_k5) * TAU / 3.0
		var bei_cp: Vector2 = bei_loaf + Vector2(cos(bei_ca) * 88.0,
			-58.0 + sin(bei_ca) * 20.0)
		c.draw_circle(bei_cp, 10.0, Color(0.92, 0.68, 0.12))
		c.draw_circle(bei_cp, 7.5, Color(1.0, 0.82, 0.28))
