# Pottery Kiln Idle — shape, glaze and batch-fire your way rich.
# Tap the wheel to shape a pot: a centring needle sweeps back and
# forth, and taps landed near the middle make a finer pot worth
# more. Shaped pots wait on the drying shelf. Tap a kiln to load a
# whole batch and fire it — firing takes time, and the glaze you
# have selected is applied to every pot in the batch, multiplying
# its value at a per-pot cost. Tap a finished kiln to unload and
# sell the batch. Unlock richer glazes, add kilns so batches fire
# side by side, widen kiln capacity, hire an apprentice who shapes
# steady pots, and build a showroom that lifts every price.
# Reach the market-day coin goal before the day ends.
extends "res://scripts/core.gd"

var coins: float = 40.0
var earned: float = 0.0
var goal: int = 1000
var elapsed: float = 0.0
var finished: bool = false
var shelf: Array = []            # quality multipliers of shaped pots
var kilns: Array = []            # 3 dicts: state/t/dur/pots/glaze
var wheel_lv: int = 0
var kiln_lv: int = 0
var appr_lv: int = 0
var show_lv: int = 0
var glaze_unlocked: Array = [true, false, false, false, false]
var glaze_sel: int = 0
var shape_done: int = 0
var quality_sum: int = 0
var pots_shaped: int = 0
var perfects: int = 0
var appr_t: float = 0.0
var wheel_spin: float = 0.0
var tap_pulse: float = 0.0
var deny_t: float = 0.0
var popup_n: int = 0
var flash: Dictionary = {}
var bot_last_tap: int = -99

const DAY_LEN := 90.0
const SHELF_MAX := 14
const POT_BASE := 16.0
const GLAZE_NAMES: Array = ["Clear", "Celadon", "Cobalt", "Tenmoku", "Gold"]
const GLAZE_MULT: Array = [1.0, 1.7, 2.6, 4.0, 6.0]
const GLAZE_COST: Array = [0, 3, 7, 14, 26]
const GLAZE_UNLOCK: Array = [0, 60, 170, 400, 850]
const GLAZE_COLS: Array = [
	Color(0.78, 0.52, 0.34), Color(0.45, 0.78, 0.62),
	Color(0.16, 0.32, 0.85), Color(0.30, 0.20, 0.16),
	Color(1.0, 0.80, 0.25),
]
const WHEEL_MAX := 6
const KILN_MAX := 4
const APPR_MAX := 5
const SHOW_MAX := 5
const INK := Color(0.30, 0.18, 0.10)
const CREAM := Color(1.0, 0.97, 0.90)

func game_config() -> Dictionary:
	return {
		"title": "Pottery Kiln Idle",
		"subtitle": "Shape pots, glaze batches, fire kilns!",
		"howto": "Tap the wheel to shape a pot. A centring needle sweeps across the meter: taps landed in the green middle make a finer pot, and finer pots sell for more. Shaped pots wait on the drying shelf.\n\nTap a kiln to load a whole batch and fire it. Firing takes time, and your selected glaze is applied to every pot in the batch, multiplying its value at a per-pot cost. Tap a finished kiln to unload and sell the batch — then load the next one straight away.\n\nUnlock richer glazes from the glaze row, add kilns so batches fire side by side, widen kiln capacity, hire an apprentice who shapes steady pots, and build a showroom that lifts every price. Reach the market-day coin goal before the day ends. Later days set bigger goals and start with a head start.",
		"hint": "Tap in the green for fine pots",
		"motif": "potterykiln",
		"has_levels": true,
		"bg_top": Color(0.24, 0.12, 0.08), "bg_bot": Color(0.40, 0.20, 0.11),
		"accent": Color(0.95, 0.55, 0.28), "accent2": Color(0.45, 0.78, 0.62),
		"panel": Color(0.28, 0.15, 0.09, 0.94),
	}

func reset_game() -> void:
	wheel_lv = mini((level - 1) / 3, 3)
	kiln_lv = mini((level - 1) / 3, 2)
	appr_lv = mini((level - 1) / 4, 2)
	show_lv = mini((level - 1) / 4, 2)
	coins = 40.0 + 35.0 * float(mini(level - 1, 10))
	earned = 0.0
	# Patch 10: cap goal at L12 value — head start/glazes cap by
	# ~L13 and the day is fixed at 90s; uncapped L25 goal was 10120.
	goal = 1000 + 380 * mini(level - 1, 11)
	elapsed = 0.0
	finished = false
	shelf.clear()
	kilns.clear()
	for i in 3:
		kilns.append({"state": 0, "t": 0.0, "dur": 1.0, "pots": [], "glaze": 0})
	glaze_unlocked = [true, false, false, false, false]
	for g in range(1, mini((level - 1) / 2, 3) + 1):
		glaze_unlocked[g] = true
	glaze_sel = 0
	shape_done = 0
	quality_sum = 0
	pots_shaped = 0
	perfects = 0
	appr_t = 0.0
	wheel_spin = 0.0
	tap_pulse = 0.0
	deny_t = 0.0
	popup_n = 0
	flash.clear()
	bot_last_tap = -99

# ---------------------------------------------------------------- economy
func _kiln_count() -> int:
	return 1 + mini(kiln_lv, 2)

func _capacity() -> int:
	return 4 + kiln_lv

func _fire_dur() -> float:
	return maxf(6.0, 9.5 - 0.7 * float(kiln_lv))

func _taps_needed() -> int:
	return maxi(3, 6 - wheel_lv / 2)

func _perfect_zone() -> float:
	return 0.20 + 0.03 * float(wheel_lv)

func _marker() -> float:
	return sin(elapsed * TAU * 0.85)

func _price_mult() -> float:
	return 1.0 + 0.25 * float(show_lv)

func _time_left() -> float:
	return DAY_LEN - elapsed

func _cost(kind: String) -> int:
	match kind:
		"wheel":
			return int(round(40.0 * pow(1.9, float(wheel_lv))))
		"kiln":
			return int(round(75.0 * pow(2.0, float(kiln_lv))))
		"appr":
			return int(round(60.0 * pow(2.1, float(appr_lv))))
		"show":
			return int(round(110.0 * pow(2.2, float(show_lv))))
	return 0

func _fmt(n: float) -> String:
	if n < 1000.0:
		return str(int(n))
	if n < 1000000.0:
		var v: float = n / 1000.0
		return ("%.1fk" % v).replace(".0k", "k")
	var v2: float = n / 1000000.0
	return ("%.2fM" % v2).replace(".00M", "M")

func _recalc_score() -> void:
	score = int(earned) + pots_shaped * 10 + perfects * 2
	_update_hud()

func _popup_low(text: String, col: Color) -> void:
	# Alternating anchors 64px apart over the studio floor, clear of
	# the kiln row and glaze chips below the scene.
	popup_n += 1
	var px: float = base_w() / 2.0 + float((popup_n % 3) - 1) * 150.0
	var py: float = 462.0 if popup_n % 2 == 0 else 398.0
	popup(Vector2(px, py), text, col.darkened(0.62))

func _deny(text: String) -> void:
	if deny_t <= 0.0:
		deny_t = 0.8
		_popup_low(text, Color(1.0, 0.62, 0.52))
		sfx("fail", 0.85)

func _tap_wheel() -> void:
	if finished:
		return
	if shelf.size() >= SHELF_MAX:
		_deny("Shelf full — fire a batch!")
		return
	var a: float = absf(_marker())
	var pts: int = 1
	if a < _perfect_zone():
		pts = 3
		perfects += 1
	elif a < 0.62:
		pts = 2
	quality_sum += pts
	shape_done += 1
	tap_pulse = 1.0
	var wc := Vector2(206.0, 352.0)
	burst(wc + Vector2(rng.randf_range(-50.0, 50.0), -70.0),
		Color(0.85, 0.62, 0.42), 5, 150.0)
	if pts == 3:
		popup(Vector2(206.0, 292.0), "Centred!", Color(0.10, 0.48, 0.22))
		sfx("pop", 1.35)
	elif pts == 2:
		sfx("pop", 1.1)
	else:
		sfx("pop", 0.85)
	buzz(10)
	if shape_done >= _taps_needed():
		var quality: float = 0.5 + 0.5 * float(quality_sum) / float(shape_done)
		shelf.append(quality)
		pots_shaped += 1
		shape_done = 0
		quality_sum = 0
		_popup_low("Pot shaped! Shelf %d" % shelf.size(),
			Color(1.0, 0.88, 0.62))
		burst(Vector2(540.0, 330.0), accent2(), 12, 220.0)
		sfx("collect", 1.0 + quality * 0.15)
	_recalc_score()

func _tap_kiln(i: int) -> void:
	if finished or i >= _kiln_count():
		return
	var k: Dictionary = kilns[i]
	var st: int = int(k["state"])
	if st == 1:
		_deny("Firing… %ds left" % int(ceil(float(k["dur"]) - float(k["t"]))))
		return
	if st == 2:
		# unload and sell the batch
		var pots: Array = k["pots"]
		var total: float = 0.0
		for q in pots:
			total += POT_BASE * float(q)
		total *= float(GLAZE_MULT[int(k["glaze"])]) * _price_mult()
		coins += total
		earned += total
		k["state"] = 0
		k["pots"] = []
		kilns[i] = k
		popup_n += 1
		popup(Vector2(clampf(_kiln_rect(i).get_center().x, 170.0, base_w() - 170.0),
			462.0 if popup_n % 2 == 0 else 398.0),
			"Batch sold +%dc" % int(total), Color(1.0, 0.86, 0.45))
		burst(_kiln_rect(i).get_center(), Color(1.0, 0.72, 0.30), 22, 300.0)
		sfx("collect", 1.25)
		buzz(24)
		_recalc_score()
		_check_end()
		return
	# load a batch with the selected glaze
	if shelf.is_empty():
		_deny("No pots on the shelf!")
		return
	var per_pot: int = int(GLAZE_COST[glaze_sel])
	var n: int = mini(_capacity(), shelf.size())
	if per_pot > 0:
		n = mini(n, int(coins) / per_pot)
	if n <= 0:
		_deny("Glaze too dear — pick Clear")
		return
	coins -= float(per_pot * n)
	var batch: Array = shelf.slice(0, n)
	shelf = shelf.slice(n)
	k["state"] = 1
	k["t"] = 0.0
	k["dur"] = _fire_dur()
	k["pots"] = batch
	k["glaze"] = glaze_sel
	kilns[i] = k
	_popup_low("%s batch firing x%d" % [str(GLAZE_NAMES[glaze_sel]), n],
		Color(1.0, 0.80, 0.55))
	burst(_kiln_rect(i).get_center(), Color(1.0, 0.55, 0.25), 16, 260.0)
	sfx("shoot", 0.7)
	buzz(20)
	_recalc_score()

func _tap_glaze(g: int) -> void:
	if finished:
		return
	if bool(glaze_unlocked[g]):
		glaze_sel = g
		sfx("select", 1.1)
		buzz(12)
		return
	var cost: int = int(GLAZE_UNLOCK[g])
	if coins < float(cost):
		_deny("%s glaze needs %dc" % [str(GLAZE_NAMES[g]), cost])
		return
	coins -= float(cost)
	glaze_unlocked[g] = true
	glaze_sel = g
	_popup_low("%s glaze unlocked!" % str(GLAZE_NAMES[g]),
		Color(0.62, 1.0, 0.68))
	burst(_glaze_rect(g).get_center(), GLAZE_COLS[g], 18, 280.0)
	sfx("success", 1.15)
	buzz(24)
	_recalc_score()

func _buy(kind: String) -> bool:
	if finished:
		return false
	if kind == "wheel" and wheel_lv >= WHEEL_MAX:
		return false
	if kind == "kiln" and kiln_lv >= KILN_MAX:
		return false
	if kind == "appr" and appr_lv >= APPR_MAX:
		return false
	if kind == "show" and show_lv >= SHOW_MAX:
		return false
	var cost: int = _cost(kind)
	if coins < float(cost):
		_deny("Need %d more coins" % (cost - int(coins)))
		return false
	coins -= float(cost)
	match kind:
		"wheel":
			wheel_lv += 1
		"kiln":
			kiln_lv += 1
		"appr":
			appr_lv += 1
		"show":
			show_lv += 1
	flash[kind] = 0.35
	burst(_card_rect(_card_index(kind)).get_center(), accent2(), 18, 280.0)
	var names: Dictionary = {"wheel": "Finer wheel!",
		"kiln": "Kilns upgraded!", "appr": "Apprentice hired!",
		"show": "Showroom upgraded!"}
	_popup_low(str(names[kind]), Color(0.62, 1.0, 0.68))
	sfx("success", 1.05)
	buzz(22)
	_recalc_score()
	return true

func _card_index(kind: String) -> int:
	return 0 if kind == "wheel" else (1 if kind == "kiln"
		else (2 if kind == "appr" else 3))

func _check_end() -> void:
	if finished:
		return
	if earned >= float(goal):
		finished = true
		var bonus: int = int(_time_left()) * 5
		score = int(earned) + pots_shaped * 10 + perfects * 2 + bonus
		for i in 4:
			burst(Vector2(base_w() * (0.2 + 0.2 * float(i)), 330.0),
				[accent(), accent2(), Color(0.55, 1.0, 0.65),
				Color(1.0, 0.85, 0.45)][i], 28, 350.0)
		game_over(true,
			"Market goal reached with %ds to spare!\nEarly bonus +%d  •  Earned %dc" % [
			int(_time_left()), bonus, int(earned)])
	elif elapsed >= DAY_LEN:
		finished = true
		_recalc_score()
		game_over(false,
			"The market day ended at %dc of %dc.\nFire full batches in richer glazes!" % [
			int(earned), goal])

func tick_game(delta: float) -> void:
	if finished:
		return
	elapsed += delta
	deny_t = maxf(0.0, deny_t - delta)
	tap_pulse = maxf(0.0, tap_pulse - delta * 5.0)
	wheel_spin += delta * (2.2 + tap_pulse * 6.0)
	for k in flash.keys():
		flash[k] = float(flash[k]) - delta
		if float(flash[k]) <= 0.0:
			flash.erase(k)
	for i in _kiln_count():
		var k: Dictionary = kilns[i]
		if int(k["state"]) == 1:
			k["t"] = float(k["t"]) + delta
			if float(k["t"]) >= float(k["dur"]):
				k["state"] = 2
				sfx("levelup", 1.1)
				buzz(30)
				_popup_low("Kiln %d ready — tap to sell!" % (i + 1),
					Color(1.0, 0.90, 0.55))
			kilns[i] = k
	if appr_lv > 0:
		appr_t += delta
		if appr_t >= maxf(3.5, 7.0 - 0.7 * float(appr_lv)):
			appr_t = 0.0
			if shelf.size() < SHELF_MAX:
				shelf.append(1.25)
				pots_shaped += 1
				burst(Vector2(540.0, 330.0), accent2(), 8, 180.0)
	_recalc_score()
	_check_end()

func hud_text() -> String:
	return "Lv%d %ds left" % [level, maxi(0, int(ceil(_time_left())))]

# ---------------------------------------------------------------- input
func _scene_rect() -> Rect2:
	return Rect2(28.0, 182.0, base_w() - 56.0, 318.0)

func _wheel_rect() -> Rect2:
	return Rect2(28.0, 182.0, 356.0, 318.0)

func _kiln_rect(i: int) -> Rect2:
	var bw: float = (base_w() - 56.0 - 24.0) / 3.0
	return Rect2(28.0 + float(i) * (bw + 12.0), 512.0, bw, 118.0)

func _glaze_rect(g: int) -> Rect2:
	var bw: float = (base_w() - 56.0 - 40.0) / 5.0
	return Rect2(28.0 + float(g) * (bw + 10.0), 644.0, bw, 62.0)

func _card_rect(i: int) -> Rect2:
	return Rect2(28.0, 718.0 + float(i) * 100.0, base_w() - 56.0, 92.0)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if finished:
		return
	for i in 3:
		if _kiln_rect(i).has_point(pos):
			_tap_kiln(i)
			return
	for g in 5:
		if _glaze_rect(g).has_point(pos):
			_tap_glaze(g)
			return
	var kinds: Array = ["wheel", "kiln", "appr", "show"]
	for i in 4:
		if _card_rect(i).has_point(pos):
			_buy(kinds[i])
			return
	if _wheel_rect().has_point(pos):
		_tap_wheel()

# ---------------------------------------------------------------- drawing
func _hash(v: float) -> float:
	var x: float = sin(v * 127.1) * 43758.5453
	return x - floor(x)

func _draw_pot(c: Control, base: Vector2, s: float, col: Color,
		quality: float) -> void:
	# Vase profile: foot, belly, neck, rim; gold band on fine pots.
	var pts := PackedVector2Array()
	var prof: Array = [[0.30, 0.0], [0.44, 0.16], [0.50, 0.42],
		[0.40, 0.68], [0.26, 0.84], [0.30, 0.96], [0.34, 1.0]]
	for pr in prof:
		pts.append(base + Vector2(-float(pr[0]) * s, -float(pr[1]) * s))
	for i in range(prof.size() - 1, -1, -1):
		pts.append(base + Vector2(float(prof[i][0]) * s,
			-float(prof[i][1]) * s))
	c.draw_circle(base + Vector2(0, 3), s * 0.42, Color(0, 0, 0, 0.18))
	c.draw_polygon(pts, PackedColorArray([col]))
	c.draw_polygon(PackedVector2Array([
		base + Vector2(-s * 0.34, -s * 0.06), base + Vector2(-s * 0.46, -s * 0.40),
		base + Vector2(-s * 0.30, -s * 0.72), base + Vector2(-s * 0.18, -s * 0.70),
		base + Vector2(-s * 0.28, -s * 0.38), base + Vector2(-s * 0.18, -s * 0.08)]),
		PackedColorArray([col.lightened(0.28)]))
	# rim opening + decorative bands
	c.draw_circle(base + Vector2(0, -s * 0.99), s * 0.23, col.darkened(0.25))
	c.draw_circle(base + Vector2(0, -s * 0.99), s * 0.14, Color(0.16, 0.10, 0.07))
	c.draw_line(base + Vector2(-s * 0.47, -s * 0.52),
		base + Vector2(s * 0.47, -s * 0.52),
		Color(1.0, 0.82, 0.35) if quality >= 1.6 else col.darkened(0.22),
		maxf(2.5, s * 0.045), true)
	c.draw_line(base + Vector2(-s * 0.44, -s * 0.30),
		base + Vector2(s * 0.44, -s * 0.30), col.darkened(0.18),
		maxf(2.0, s * 0.035), true)

func _draw_coin(c: Control, ctr: Vector2, s: float) -> void:
	c.draw_circle(ctr, s, Color(1.0, 0.82, 0.30))
	c.draw_arc(ctr, s, 0, TAU, 28, Color(0.82, 0.58, 0.12), 3.0, true)
	c.draw_arc(ctr, s * 0.68, 0, TAU, 24, Color(0.92, 0.68, 0.18), 2.5, true)
	dtext(c, "c", ctr, int(s * 1.3), Color(0.45, 0.30, 0.03))

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release subtract
# it, burst/popup positions (scene coords) gain it here, and scene
# layout width is pinned to base_w(). Strict no-op at base size, where
# ox() == oy() == 0 and base_w() == W(). Core gradient/deco already
# fills the screen edges behind the centred scene.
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
	var w: float = base_w()
	_draw_progress(c)
	_draw_scene(c)
	for i in 3:
		_draw_kiln(c, i)
	for g in 5:
		_draw_glaze(c, g)
	var kinds: Array = ["wheel", "kiln", "appr", "show"]
	for i in 4:
		_draw_card(c, i, kinds[i])
	dtext(c, "Rich glaze pays on full batches.",
		Vector2(w / 2.0, 1138.0), 27, Color(1.0, 0.92, 0.80, 0.95), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_progress(c: Control) -> void:
	var w: float = base_w()
	rrect(c, Rect2(28, 100, w - 56, 70), 22, CREAM, Color(0.80, 0.62, 0.45), 2)
	_draw_coin(c, Vector2(66, 121), 17.0)
	dtext(c, "%s / %s" % [_fmt(earned), _fmt(float(goal))],
		Vector2(172, 121), 29, INK)
	_draw_coin(c, Vector2(w / 2.0 + 6, 121), 15.0)
	dtext(c, _fmt(coins), Vector2(w / 2.0 + 78, 121), 30, INK)
	var urgent: bool = _time_left() <= 12.0
	dtext(c, "%ds left" % maxi(0, int(ceil(_time_left()))),
		Vector2(w - 104, 121), 28,
		Color(0.88, 0.24, 0.18) if urgent else INK)
	var bar := Rect2(48, 138, w - 96, 22)
	rrect(c, bar, 11, Color(0.90, 0.84, 0.74))
	var frac: float = clampf(earned / float(goal), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)),
			11, Color(0.92, 0.52, 0.22))
		rrect(c, Rect2(bar.position + Vector2(4, 3),
			Vector2(maxf(0.0, bar.size.x * frac - 8), 8)), 4,
			Color(1, 1, 1, 0.45))

func _draw_scene(c: Control) -> void:
	var w: float = base_w()
	var scene := _scene_rect()
	rrect(c, scene, 26, Color(0.96, 0.86, 0.70), Color(1, 1, 1, 0.45), 2)
	# wall bricks hint + window with daylight
	for row in 5:
		var ly: float = 214.0 + float(row) * 34.0
		c.draw_line(Vector2(40, ly), Vector2(w - 40, ly),
			Color(0.88, 0.74, 0.56, 0.6), 2.5, true)
	var win := Rect2(306.0, 198.0, 100.0, 92.0)
	rrect(c, win, 14, Color(0.72, 0.88, 0.98), Color(0.55, 0.38, 0.24), 5)
	c.draw_line(win.get_center() + Vector2(0, -46), win.get_center() + Vector2(0, 46),
		Color(0.55, 0.38, 0.24), 5.0, true)
	c.draw_line(win.get_center() + Vector2(-50, 0), win.get_center() + Vector2(50, 0),
		Color(0.55, 0.38, 0.24), 5.0, true)
	c.draw_circle(win.position + Vector2(30, 30), 16.0, Color(1.0, 0.90, 0.50))
	# floor
	rrect(c, Rect2(28, 440, w - 56, 60), 20, Color(0.72, 0.50, 0.34))
	c.draw_line(Vector2(40, 462), Vector2(w - 40, 462),
		Color(0.60, 0.40, 0.26), 3.0, true)
	_draw_wheel(c)
	_draw_shelf(c)
	# scene pills: shelf count (right), current quality (left)
	var spill := Rect2(w - 292, 194, 248, 46)
	rrect(c, spill, 23, Color(0.28, 0.15, 0.09, 0.90),
		Color(1, 1, 1, 0.40), 2)
	dtext(c, "Shelf %d/%d pots" % [shelf.size(), SHELF_MAX],
		spill.get_center(), 25, Color(1.0, 0.94, 0.82))

func _draw_wheel(c: Control) -> void:
	var ctr := Vector2(206.0, 392.0)
	# wheel stand + spinning disc
	c.draw_polygon(PackedVector2Array([ctr + Vector2(-58, 58),
		ctr + Vector2(-30, 6), ctr + Vector2(30, 6), ctr + Vector2(58, 58)]),
		PackedColorArray([Color(0.42, 0.42, 0.48)]))
	rrect(c, Rect2(ctr + Vector2(-72, 52), Vector2(144, 18)), 8,
		Color(0.34, 0.34, 0.40))
	var squash: float = 1.0 + tap_pulse * 0.05
	c.draw_circle(ctr + Vector2(0, 4), 96.0 * squash, Color(0, 0, 0, 0.16))
	c.draw_circle(ctr, 94.0 * squash, Color(0.55, 0.55, 0.62))
	c.draw_circle(ctr, 80.0 * squash, Color(0.66, 0.66, 0.72))
	for k in 6:
		var a: float = wheel_spin + float(k) * TAU / 6.0
		c.draw_circle(ctr + Vector2(cos(a), sin(a) * 0.32) * 66.0, 7.0,
			Color(0.48, 0.48, 0.55))
	# clay taking shape: blob grows into a vase with each tap
	var t: float = float(shape_done) / float(_taps_needed())
	var clay := Color(0.72, 0.46, 0.32)
	if shape_done == 0:
		c.draw_circle(ctr + Vector2(0, -34), 44.0, clay)
		c.draw_circle(ctr + Vector2(-14, -52), 26.0, clay.lightened(0.16))
		dtext(c, "TAP!", ctr + Vector2(0, -118), 34, INK)
	else:
		var s: float = lerpf(86.0, 148.0, t)
		_draw_pot(c, ctr + Vector2(0, -6), s, clay,
			0.5 + 0.5 * float(quality_sum) / float(maxi(shape_done, 1)))
	# hands steadying the clay
	var press_in: float = tap_pulse * 10.0
	for side in [-1.0, 1.0]:
		var hx: float = ctr.x + side * (86.0 - press_in)
		c.draw_circle(Vector2(hx, ctr.y - 52.0), 24.0, Color(0.98, 0.80, 0.64))
		c.draw_circle(Vector2(hx - side * 8.0, ctr.y - 66.0), 13.0,
			Color(0.98, 0.84, 0.70))
	# centring meter: rough / good / perfect zones + needle
	var meter := Rect2(56.0, 462.0, 300.0, 26.0)
	rrect(c, meter, 13, Color(0.88, 0.42, 0.34), Color(0.45, 0.28, 0.16), 2)
	var good_w: float = meter.size.x * 0.62
	rrect(c, Rect2(meter.get_center().x - good_w / 2.0, 462.0, good_w, 26.0),
		13, Color(0.98, 0.80, 0.35))
	var perf_w: float = meter.size.x * _perfect_zone()
	rrect(c, Rect2(meter.get_center().x - perf_w / 2.0, 462.0, perf_w, 26.0),
		13, Color(0.30, 0.78, 0.40))
	var nx: float = meter.get_center().x + _marker() * meter.size.x * 0.5
	c.draw_line(Vector2(nx, 454.0), Vector2(nx, 496.0), INK, 6.0, true)
	c.draw_circle(Vector2(nx, 454.0), 9.0, INK)
	# shaping progress pips
	for k in _taps_needed():
		var px: float = 206.0 + (float(k) - float(_taps_needed() - 1) / 2.0) * 30.0
		c.draw_circle(Vector2(px, 218.0), 10.0,
			accent() if k < shape_done else Color(0.80, 0.70, 0.58))

func _draw_shelf(c: Control) -> void:
	# two drying shelves of shaped pots, tinted by quality
	var x0: float = 412.0
	for row in 2:
		var sy: float = 356.0 + float(row) * 104.0
		rrect(c, Rect2(x0 - 14.0, sy, 268.0, 16.0), 7,
			Color(0.55, 0.38, 0.24), Color(0.40, 0.26, 0.16), 2)
		for side in [0.0, 1.0]:
			rrect(c, Rect2(x0 - 6.0 + side * 236.0, sy + 14.0, 14.0, 26.0), 5,
				Color(0.45, 0.30, 0.19))
	for i in shelf.size():
		var row: int = i / 7
		var col_i: int = i % 7
		var base := Vector2(x0 + 18.0 + float(col_i) * 37.0,
			356.0 + float(row) * 104.0)
		var q: float = float(shelf[i])
		var col: Color = Color(0.62, 0.52, 0.46).lerp(
			Color(0.88, 0.50, 0.26), clampf((q - 0.9) / 1.1, 0.0, 1.0))
		_draw_pot(c, base, 62.0, col, q)
	if shelf.is_empty():
		dtext(c, "shelf empty", Vector2(540.0, 322.0), 27,
			Color(0.42, 0.30, 0.20), false)

func _draw_kiln(c: Control, i: int) -> void:
	var rect: Rect2 = _kiln_rect(i)
	var ctr: Vector2 = rect.get_center()
	if i >= _kiln_count():
		# locked kiln slot: ghost kiln left, price pill right, both
		# fully inside the card (a centred icon was clipped by the
		# card edges and covered by the pill)
		rrect(c, rect, 24, Color(0.30, 0.18, 0.12, 0.55),
			Color(1, 1, 1, 0.30), 2)
		_draw_kiln_body(c, ctr + Vector2(-62.0, 20.0), 0.55, false, true)
		dtext(c, "LOCKED", ctr + Vector2(41.0, -32.0), 22,
			Color(1.0, 0.94, 0.82, 0.92))
		var pill := Rect2(ctr.x - 18.0, ctr.y - 4.0, 118.0, 40.0)
		rrect(c, pill, 20, Color(0.20, 0.10, 0.06, 0.92),
			Color(1, 1, 1, 0.40), 2)
		dtext(c, "kiln: %dc" % _cost("kiln"), pill.get_center(), 21,
			Color(1.0, 0.94, 0.82))
		return
	var k: Dictionary = kilns[i]
	var st: int = int(k["state"])
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	var base: Color = Color(0.96, 0.88, 0.76)
	if st == 2:
		base = Color(0.62, 0.94, 0.66).lightened(pulse * 0.10)
	elif st == 1:
		base = Color(0.98, 0.80, 0.62)
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.70), 3 if st == 2 else 2)
	_draw_kiln_body(c, ctr + Vector2(-56.0, 18.0), 0.66, st == 1, false)
	var tx: float = ctr.x + 50.0
	if st == 0:
		dtext(c, "LOAD", Vector2(tx, ctr.y - 26.0), 30, INK)
		dtext(c, "cap %d pots" % _capacity(), Vector2(tx, ctr.y + 8.0), 21,
			Color(0.40, 0.29, 0.19), false)
		dtext(c, str(GLAZE_NAMES[glaze_sel]), Vector2(tx, ctr.y + 38.0), 23,
			GLAZE_COLS[glaze_sel].darkened(0.50))
	elif st == 1:
		var frac: float = clampf(float(k["t"]) / float(k["dur"]), 0.0, 1.0)
		dtext(c, "FIRING", Vector2(tx, ctr.y - 30.0), 27,
			Color(0.80, 0.36, 0.10))
		dtext(c, "%s x%d" % [str(GLAZE_NAMES[int(k["glaze"])]),
			(k["pots"] as Array).size()], Vector2(tx, ctr.y - 2.0), 22,
			Color(0.40, 0.29, 0.19), false)
		var bar := Rect2(tx - 52.0, ctr.y + 22.0, 104.0, 18.0)
		rrect(c, bar, 9, Color(0.88, 0.80, 0.68))
		if frac > 0.02:
			rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, 18.0)), 9,
				Color(0.95, 0.48, 0.16))
	else:
		dtext(c, "SELL!", Vector2(tx, ctr.y - 26.0), 32,
			Color(0.12, 0.48, 0.20))
		var total: float = 0.0
		for q in (k["pots"] as Array):
			total += POT_BASE * float(q)
		total *= float(GLAZE_MULT[int(k["glaze"])]) * _price_mult()
		dtext(c, "+%dc" % int(total), Vector2(tx, ctr.y + 12.0), 28,
			Color(0.12, 0.48, 0.20))
		dtext(c, str(GLAZE_NAMES[int(k["glaze"])]), Vector2(tx, ctr.y + 42.0),
			23, Color(0.30, 0.35, 0.26), false)

func _draw_kiln_body(c: Control, base: Vector2, s: float, firing: bool,
		ghost: bool) -> void:
	# Brick kiln: domed body, arched mouth with fire, chimney.
	var brick: Color = Color(0.72, 0.42, 0.30, 0.55) if ghost \
		else Color(0.76, 0.44, 0.30)
	var dark: Color = Color(0.52, 0.28, 0.20, 0.55) if ghost \
		else Color(0.54, 0.30, 0.20)
	c.draw_circle(base + Vector2(0, 4), 52.0 * s, Color(0, 0, 0, 0.16))
	rrect(c, Rect2(base + Vector2(-16.0 * s, -96.0 * s),
		Vector2(32.0 * s, 34.0 * s)), 6, dark)
	if firing:
		for k in 3:
			var t: float = fmod(time_alive * 0.7 + float(k) * 0.33, 1.0)
			c.draw_circle(base + Vector2(sin(t * 9.0 + float(k)) * 8.0,
				-100.0 * s - t * 34.0), (7.0 + t * 9.0) * s,
				Color(0.92, 0.90, 0.88, 0.55 * (1.0 - t)))
	var body := PackedVector2Array()
	for k in 17:
		var a: float = PI + float(k) / 16.0 * PI
		body.append(base + Vector2(cos(a) * 56.0 * s, -18.0 * s + sin(a) * 52.0 * s))
	body.append(base + Vector2(56.0 * s, 0))
	body.append(base + Vector2(-56.0 * s, 0))
	c.draw_polygon(body, PackedColorArray([brick]))
	for row in 3:
		var ly: float = base.y - (26.0 + float(row) * 20.0) * s
		var half: float = (50.0 - float(row) * 9.0) * s
		c.draw_line(Vector2(base.x - half, ly), Vector2(base.x + half, ly),
			dark, 3.0, true)
	# arched mouth
	var mouth := PackedVector2Array()
	for k in 13:
		var a2: float = PI + float(k) / 12.0 * PI
		mouth.append(base + Vector2(cos(a2) * 27.0 * s,
			-4.0 * s + sin(a2) * 34.0 * s))
	mouth.append(base + Vector2(27.0 * s, 0))
	mouth.append(base + Vector2(-27.0 * s, 0))
	c.draw_polygon(mouth, PackedColorArray(
		[Color(0.98, 0.55, 0.16) if firing else Color(0.20, 0.12, 0.09)]))
	if firing:
		var fl: float = 0.8 + 0.2 * sin(time_alive * 11.0 + base.x)
		c.draw_polygon(PackedVector2Array([
			base + Vector2(-16.0 * s, 0), base + Vector2(0, -30.0 * s * fl),
			base + Vector2(16.0 * s, 0)]),
			PackedColorArray([Color(1.0, 0.78, 0.28)]))
		_draw_pot(c, base + Vector2(0, -2.0 * s), 30.0 * s,
			Color(0.45, 0.26, 0.16), 1.0)

func _draw_glaze(c: Control, g: int) -> void:
	var rect: Rect2 = _glaze_rect(g)
	var ctr: Vector2 = rect.get_center()
	var unlocked: bool = bool(glaze_unlocked[g])
	var selected: bool = unlocked and glaze_sel == g
	var base: Color = CREAM if unlocked else Color(0.42, 0.36, 0.31)
	if selected:
		base = GLAZE_COLS[g].lightened(0.45)
	rrect(c, rect, 20, base, GLAZE_COLS[g] if unlocked
		else Color(1, 1, 1, 0.30), 4 if selected else 2)
	_draw_pot(c, ctr + Vector2(-42.0, 20.0), 38.0,
		GLAZE_COLS[g] if unlocked else Color(0.45, 0.42, 0.40), 1.8)
	if unlocked:
		dtext(c, str(GLAZE_NAMES[g]), ctr + Vector2(18.0, -14.0), 19, INK)
		dtext(c, "x%s" % str(GLAZE_MULT[g]), ctr + Vector2(18.0, 14.0), 21,
			GLAZE_COLS[g].darkened(0.50))
	else:
		dtext(c, str(GLAZE_NAMES[g]), ctr + Vector2(18.0, -14.0), 19,
			Color(1, 1, 1, 1.0))
		dtext(c, "%dc" % int(GLAZE_UNLOCK[g]), ctr + Vector2(18.0, 14.0), 21,
			Color(1.0, 0.88, 0.55))

func _draw_card(c: Control, i: int, kind: String) -> void:
	var rect: Rect2 = _card_rect(i)
	var cost: int = _cost(kind)
	var maxed: bool = (kind == "wheel" and wheel_lv >= WHEEL_MAX) \
		or (kind == "kiln" and kiln_lv >= KILN_MAX) \
		or (kind == "appr" and appr_lv >= APPR_MAX) \
		or (kind == "show" and show_lv >= SHOW_MAX)
	var afford: bool = not maxed and coins >= float(cost)
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	rrect(c, rect, 24, CREAM, accent2() if afford
		else Color(0.78, 0.68, 0.55), 4 if afford and pulse > 0.5 else 2)
	if flash.has(kind):
		rrect(c, rect, 24, Color(1.0, 0.90, 0.45,
			clampf(float(flash[kind]) * 1.6, 0.0, 0.55)))
	var icon_c: Vector2 = rect.position + Vector2(62, 48)
	match kind:
		"wheel":
			c.draw_circle(icon_c + Vector2(0, 14), 28.0, Color(0.62, 0.62, 0.68))
			c.draw_circle(icon_c + Vector2(0, 14), 20.0, Color(0.74, 0.74, 0.80))
			_draw_pot(c, icon_c + Vector2(0, 12), 46.0,
				Color(0.72, 0.46, 0.32), 1.2)
		"kiln":
			_draw_kiln_body(c, icon_c + Vector2(0, 40), 0.68, true, false)
		"appr":
			c.draw_circle(icon_c + Vector2(0, -20), 19.0, Color(0.98, 0.80, 0.64))
			c.draw_arc(icon_c + Vector2(0, -24), 19.0, PI, TAU, 20,
				Color(0.36, 0.24, 0.16), 9.0, true)
			c.draw_polygon(PackedVector2Array([
				icon_c + Vector2(-24, 40), icon_c + Vector2(-20, 2),
				icon_c + Vector2(20, 2), icon_c + Vector2(24, 40)]),
				PackedColorArray([accent2()]))
			_draw_pot(c, icon_c + Vector2(26, 40), 40.0,
				Color(0.78, 0.52, 0.34), 1.25)
		"show":
			for k in 5:
				var ax: float = icon_c.x - 46.0 + float(k) * 18.4
				c.draw_polygon(PackedVector2Array([Vector2(ax, icon_c.y - 16),
					Vector2(ax + 18.4, icon_c.y - 16),
					Vector2(ax + 14, icon_c.y - 42),
					Vector2(ax + 4, icon_c.y - 42)]),
					PackedColorArray([accent() if k % 2 == 0 else CREAM]))
			for side in [-40.0, 40.0]:
				c.draw_line(icon_c + Vector2(side, -18), icon_c + Vector2(side, 40),
					Color(0.50, 0.35, 0.20), 7.0, true)
			rrect(c, Rect2(icon_c + Vector2(-46, 10), Vector2(92, 30)), 6,
				Color(0.66, 0.47, 0.28), Color(0.46, 0.32, 0.18), 3)
			_draw_pot(c, icon_c + Vector2(-22, 10), 36.0, GLAZE_COLS[2], 1.8)
			_draw_pot(c, icon_c + Vector2(14, 10), 36.0, GLAZE_COLS[1], 1.8)
	var title: String = ""
	var sub: String = ""
	match kind:
		"wheel":
			title = "Potter's Wheel  Lv%d" % wheel_lv
			sub = "Finest wheel!" if maxed else "Fewer taps, wider green"
		"kiln":
			title = "Kilns  x%d  cap %d" % [_kiln_count(), _capacity()]
			sub = "Grand kilns!" if maxed else "+1 capacity, faster firing"
		"appr":
			title = "Apprentice  Lv%d" % appr_lv
			sub = "Master's hands!" if maxed else "Shapes steady pots alone"
		"show":
			title = "Showroom  Lv%d" % show_lv
			sub = "Famous studio!" if maxed else "All batch prices +25%"
	dtext(c, title, rect.position + Vector2(288, 32), 31, INK)
	dtext(c, sub, rect.position + Vector2(288, 68), 27,
		Color(0.42, 0.31, 0.22), false)
	var pill := Rect2(rect.position.x + rect.size.x - 170,
		rect.position.y + 18, 142, 56)
	rrect(c, pill, 28, Color(0.30, 0.70, 0.34) if afford
		else Color(0.80, 0.76, 0.70), Color(1, 1, 1, 0.6), 2)
	if maxed:
		dtext(c, "MAX", pill.get_center(), 31, Color.WHITE)
	else:
		_draw_coin(c, pill.position + Vector2(32, 28), 15.0)
		dtext(c, _fmt(float(cost)), pill.get_center() + Vector2(17, 0), 31,
			Color.WHITE if afford else Color(0.48, 0.42, 0.36))

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Potter bot: unloads finished kilns, unlocks glazes with a coin
	# buffer, buys the sensible upgrade ladder, loads full batches in
	# the richest affordable glaze, and taps the wheel only while the
	# centring needle is in the good zone.
	if finished:
		return
	for k in _kiln_count():
		if int(kilns[k]["state"]) == 2:
			_tap_kiln(k)
	for g in range(1, 5):
		if not bool(glaze_unlocked[g]) \
				and coins > float(GLAZE_UNLOCK[g]) + 40.0:
			_tap_glaze(g)
	if _time_left() > 18.0:
		var order: Array = ["kiln", "wheel", "appr", "kiln", "show",
			"wheel", "appr", "kiln"]
		for kind in order:
			var kd: String = str(kind)
			if kd == "wheel" and wheel_lv >= WHEEL_MAX:
				continue
			if kd == "kiln" and kiln_lv >= KILN_MAX:
				continue
			if kd == "appr" and appr_lv >= APPR_MAX:
				continue
			if kd == "show" and show_lv >= SHOW_MAX:
				continue
			if coins >= float(_cost(kd)):
				_buy(kd)
				break
	for k in _kiln_count():
		if int(kilns[k]["state"]) != 0 or shelf.is_empty():
			continue
		var others_busy: bool = true
		for j in _kiln_count():
			if j != k and int(kilns[j]["state"]) == 0:
				others_busy = false
		if shelf.size() >= _capacity() or _time_left() < 12.0 \
				or (shelf.size() >= 2 and others_busy and _time_left() < 30.0):
			# richest unlocked glaze the batch can afford
			var n: int = mini(_capacity(), shelf.size())
			var best_g: int = 0
			for g in 5:
				if bool(glaze_unlocked[g]) \
						and coins >= float(int(GLAZE_COST[g]) * n):
					best_g = g
			glaze_sel = best_g
			_tap_kiln(k)
	if shelf.size() < SHELF_MAX and i - bot_last_tap >= 4 \
			and absf(_marker()) < 0.55:
		bot_last_tap = i
		_tap_wheel()

# Menu motif (extracted verbatim from core draw_menu_art, "potterykiln" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# studio panel: wheel with a fresh pot and centring
	# meter, brick kiln firing, glazed pots on a shelf
	var pki_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, pki_panel, 30, Color(0.96, 0.86, 0.70))
	for pki_row in 4:
		var pki_ly: float = -112.0 + float(pki_row) * 40.0
		c.draw_line(center + Vector2(-184, pki_ly),
			center + Vector2(184, pki_ly),
			Color(0.88, 0.74, 0.56, 0.7), 2.5, true)
	rrect(c, Rect2(center + Vector2(-196, 96), Vector2(392, 56)),
		20, Color(0.72, 0.50, 0.34))
	# shelf of glazed pots, top right
	rrect(c, Rect2(center + Vector2(38, -88), Vector2(146, 12)), 6,
		Color(0.55, 0.38, 0.24), Color(0.40, 0.26, 0.16), 2)
	var pki_glazes: Array = [Color(0.45, 0.78, 0.62),
		Color(0.16, 0.32, 0.85), Color(1.0, 0.80, 0.25)]
	for pki_g in 3:
		var pki_gp: Vector2 = center + Vector2(
			66.0 + float(pki_g) * 48.0, -88.0)
		var pki_gc: Color = pki_glazes[pki_g]
		c.draw_polygon(PackedVector2Array([
			pki_gp + Vector2(-13, 0), pki_gp + Vector2(-19, -18),
			pki_gp + Vector2(-11, -36), pki_gp + Vector2(11, -36),
			pki_gp + Vector2(19, -18), pki_gp + Vector2(13, 0)]),
			PackedColorArray([pki_gc]))
		c.draw_circle(pki_gp + Vector2(0, -38), 10.0,
			pki_gc.darkened(0.25))
		c.draw_line(pki_gp + Vector2(-16, -20),
			pki_gp + Vector2(16, -20),
			Color(1.0, 0.82, 0.35), 3.5, true)
	# potter's wheel, left: stand, spinning disc, fresh pot
	var pki_w: Vector2 = center + Vector2(-104, 62)
	c.draw_polygon(PackedVector2Array([
		pki_w + Vector2(-44, 44), pki_w + Vector2(-22, 4),
		pki_w + Vector2(22, 4), pki_w + Vector2(44, 44)]),
		PackedColorArray([Color(0.42, 0.42, 0.48)]))
	rrect(c, Rect2(pki_w + Vector2(-54, 40), Vector2(108, 14)), 7,
		Color(0.34, 0.34, 0.40))
	c.draw_circle(pki_w + Vector2(0, 3), 72.0, Color(0, 0, 0, 0.16))
	c.draw_circle(pki_w, 70.0, Color(0.55, 0.55, 0.62))
	c.draw_circle(pki_w, 58.0, Color(0.66, 0.66, 0.72))
	for pki_k in 6:
		var pki_a: float = time_alive * 2.6 + float(pki_k) * TAU / 6.0
		c.draw_circle(pki_w + Vector2(cos(pki_a),
			sin(pki_a) * 0.32) * 48.0, 5.5, Color(0.48, 0.48, 0.55))
	var pki_clay := Color(0.72, 0.46, 0.32)
	c.draw_polygon(PackedVector2Array([
		pki_w + Vector2(-26, -4), pki_w + Vector2(-40, -38),
		pki_w + Vector2(-30, -74), pki_w + Vector2(-16, -92),
		pki_w + Vector2(16, -92), pki_w + Vector2(30, -74),
		pki_w + Vector2(40, -38), pki_w + Vector2(26, -4)]),
		PackedColorArray([pki_clay]))
	c.draw_polygon(PackedVector2Array([
		pki_w + Vector2(-30, -10), pki_w + Vector2(-38, -40),
		pki_w + Vector2(-26, -70), pki_w + Vector2(-14, -68),
		pki_w + Vector2(-22, -38), pki_w + Vector2(-14, -12)]),
		PackedColorArray([pki_clay.lightened(0.28)]))
	c.draw_circle(pki_w + Vector2(0, -94), 17.0,
		pki_clay.darkened(0.25))
	c.draw_circle(pki_w + Vector2(0, -94), 11.0,
		Color(0.16, 0.10, 0.07))
	for pki_side in [-1.0, 1.0]:
		c.draw_circle(pki_w + Vector2(pki_side * 62.0, -40.0), 18.0,
			Color(0.98, 0.80, 0.64))
	# centring meter under the wheel, needle sweeping
	var pki_meter := Rect2(center + Vector2(-176, 118),
		Vector2(150, 20))
	rrect(c, pki_meter, 10, Color(0.88, 0.42, 0.34),
		Color(0.45, 0.28, 0.16), 2)
	rrect(c, Rect2(pki_meter.get_center().x - 46.0,
		pki_meter.position.y, 92.0, 20.0), 10,
		Color(0.98, 0.80, 0.35))
	rrect(c, Rect2(pki_meter.get_center().x - 15.0,
		pki_meter.position.y, 30.0, 20.0), 10,
		Color(0.30, 0.78, 0.40))
	var pki_nx: float = pki_meter.get_center().x \
		+ sin(time_alive * TAU * 0.85) * 70.0
	c.draw_line(Vector2(pki_nx, pki_meter.position.y - 7.0),
		Vector2(pki_nx, pki_meter.position.y + 27.0),
		Color(0.30, 0.18, 0.10), 5.0, true)
	c.draw_circle(Vector2(pki_nx, pki_meter.position.y - 7.0), 7.0,
		Color(0.30, 0.18, 0.10))
	# brick kiln, right: dome, chimney smoke, fire mouth
	var pki_kiln: Vector2 = center + Vector2(104, 96)
	for pki_sk in 3:
		var pki_t: float = fmod(time_alive * 0.55
			+ float(pki_sk) * 0.33, 1.0)
		c.draw_circle(pki_kiln + Vector2(sin(pki_t * 8.0) * 7.0,
			-118.0 - pki_t * 30.0), 7.0 + pki_t * 9.0,
			Color(0.92, 0.90, 0.88, 0.55 * (1.0 - pki_t)))
	rrect(c, Rect2(pki_kiln + Vector2(-14, -116), Vector2(28, 32)),
		6, Color(0.54, 0.30, 0.20))
	var pki_body := PackedVector2Array()
	for pki_bk in 17:
		var pki_ba: float = PI + float(pki_bk) / 16.0 * PI
		pki_body.append(pki_kiln + Vector2(cos(pki_ba) * 74.0,
			-22.0 + sin(pki_ba) * 68.0))
	pki_body.append(pki_kiln + Vector2(74, 0))
	pki_body.append(pki_kiln + Vector2(-74, 0))
	c.draw_polygon(pki_body, PackedColorArray([Color(0.76, 0.44, 0.30)]))
	for pki_br in 3:
		var pki_by: float = pki_kiln.y - 34.0 - float(pki_br) * 24.0
		var pki_half: float = 66.0 - float(pki_br) * 13.0
		c.draw_line(Vector2(pki_kiln.x - pki_half, pki_by),
			Vector2(pki_kiln.x + pki_half, pki_by),
			Color(0.54, 0.30, 0.20), 3.5, true)
	var pki_mouth := PackedVector2Array()
	for pki_mk in 13:
		var pki_ma: float = PI + float(pki_mk) / 12.0 * PI
		pki_mouth.append(pki_kiln + Vector2(cos(pki_ma) * 34.0,
			-4.0 + sin(pki_ma) * 42.0))
	pki_mouth.append(pki_kiln + Vector2(34, 0))
	pki_mouth.append(pki_kiln + Vector2(-34, 0))
	c.draw_polygon(pki_mouth,
		PackedColorArray([Color(0.98, 0.55, 0.16)]))
	var pki_fl: float = 0.85 + 0.15 * sin(time_alive * 11.0)
	c.draw_polygon(PackedVector2Array([
		pki_kiln + Vector2(-20, 0),
		pki_kiln + Vector2(0, -38.0 * pki_fl),
		pki_kiln + Vector2(20, 0)]),
		PackedColorArray([Color(1.0, 0.78, 0.28)]))
	# batch label pill over the kiln
	var pki_pill := Rect2(center + Vector2(28, 108), Vector2(152, 38))
	rrect(c, pki_pill, 19, Color(0.28, 0.15, 0.09, 0.92),
		Color(1, 1, 1, 0.40), 2)
	dtext(c, "BATCH x6", pki_pill.get_center(), 26,
		Color(1.0, 0.94, 0.82))
	# sparkle stars
	for pki_stk in 3:
		var pki_sp: Vector2 = center + Vector2(
			-160.0 + float(pki_stk) * 52.0, -122.0)
		c.draw_polygon(star_points(pki_sp, 11.0, 5.0),
			PackedColorArray([accent()]))
	rrect(c, pki_panel, 30, Color(0, 0, 0, 0),
		Color(0.62, 0.38, 0.22), 8)
