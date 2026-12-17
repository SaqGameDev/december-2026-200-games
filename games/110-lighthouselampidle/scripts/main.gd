# Lighthouse Lamp Idle — polish the lamp, guide the ships home.
# Tapping the lamp earns light points and raises brightness, which
# decays as the glass soots up. Ships sail in on four sea lanes, near
# to horizon; only lanes inside your beam range can be guided, and
# farther ships pay far more. A ship is guided while a beam holds it —
# guidance fills faster the brighter the lamp burns. Keepers polish
# automatically, lenses extend the beam to farther, richer lanes,
# extra lighthouses along the coast hold extra ships at once, and a
# better polishing cloth enriches every tap. Fog banks roll in and
# smother the beam until tapped away. Guide the night's quota of ships
# before dawn; three wrecks on the rocks end the night early.
extends "res://scripts/core.gd"

var lp: float = 15.0
var earned: float = 0.0
var goal: int = 8
var guided: int = 0
var wrecks: int = 0
var night_len: float = 100.0
var time_left: float = 100.0
var elapsed: float = 0.0
var brightness: float = 55.0
var keepers: int = 0
var lens: int = 0          # 0..3, beam range tier = lens + 1 lanes
var houses: int = 0        # extra lighthouses (extra simultaneous beams)
var cloth: int = 0
var ships: Array = []      # {lane, t, prog, teaser}
var spawn_t: float = 2.0
var teaser_t: float = 16.0
var fog_hp: int = 0
var fog_next: float = 24.0
var finished: bool = false
var tap_count: int = 0
var tap_accum: float = 0.0
var tap_popup_t: float = 0.0
var lamp_pulse: float = 0.0
var deny_t: float = 0.0
var popup_n: int = 0
var flash: Dictionary = {}

const PAYOUT: Array = [25, 60, 140, 320]
const LANE_NAMES: Array = ["Near", "Mid", "Far", "Horizon"]
const LENS_COST: Array = [90, 260, 650]
const CLOTH_MAX := 6
const CROSS_TIME := 18.0
const INK_DARK := Color(0.10, 0.12, 0.28)
const CREAM := Color(1.0, 0.97, 0.90)

func game_config() -> Dictionary:
	return {
		"title": "Lighthouse Lamp Idle",
		"subtitle": "Polish the lamp and guide every ship home!",
		"howto": "Tap the lamp to polish it: every tap earns light points and brightens the beam, but brightness fades as the glass soots up. Ships sail in on four sea lanes, near to horizon. Your beam can only hold ships on lanes within its range, and a held ship is guided home faster the brighter you burn. Farther ships pay far more light points.\n\nSpend light points to automate the coast: Keepers polish for you, Lenses stretch the beam to richer lanes, extra Lighthouses hold extra ships at once, and a finer Polishing Cloth enriches each tap. Fog banks smother the beam — tap the fog itself to break it up.\n\nGuide the night's quota of ships before dawn. A ship that reaches the rocks unguided wrecks, and three wrecks end the night. Each new night brings a bigger quota, thicker fog and a head start on your coast.",
		"hint": "Tap the lamp — guide ships home",
		"motif": "lighthouselamp",
		"has_levels": true,
		"bg_top": Color(0.043, 0.078, 0.227), "bg_bot": Color(0.051, 0.227, 0.322),
		"accent": Color(1.0, 0.812, 0.361), "accent2": Color(0.910, 0.310, 0.310),
		"panel": Color(0.06, 0.10, 0.26, 0.94),
	}

func reset_game() -> void:
	keepers = mini((level - 1) / 2, 6)
	lens = mini((level - 1) / 2, 3)
	cloth = mini((level - 1) / 3, 5)
	houses = mini((level - 1) / 4, 3)
	lp = 15.0 + 25.0 * float(mini(level - 1, 10))
	earned = 0.0
	# Patch 10: goal cap 20->16 — ships spawn every 5.6s (floor) in a
	# 130s night = ~23 ships; 20 was >90% of total supply.
	goal = mini(8 + (level - 1), 16)
	guided = 0
	wrecks = 0
	night_len = 100.0 + float(mini(level - 1, 6)) * 5.0
	time_left = night_len
	elapsed = 0.0
	brightness = 55.0
	ships.clear()
	spawn_t = 2.0
	teaser_t = 16.0
	fog_hp = 0
	fog_next = 24.0
	finished = false
	tap_count = 0
	tap_accum = 0.0
	tap_popup_t = 0.0
	lamp_pulse = 0.0
	deny_t = 0.0
	popup_n = 0
	flash.clear()

# ---------------------------------------------------------------- economy
func _range_tier() -> int:
	return lens + 1

func _bright_cap() -> float:
	return 100.0 + float(lens) * 15.0

func _tap_value() -> float:
	return float(2 + 2 * cloth)

func _auto_rate() -> float:
	return float(keepers) * 0.7 + float(houses) * 2.0

func _cost(kind: String) -> int:
	match kind:
		"keeper":
			return int(round(40.0 * pow(1.75, float(keepers))))
		"lens":
			return int(LENS_COST[lens]) if lens < 3 else 0
		"house":
			return int(round(220.0 * pow(2.4, float(houses))))
		"cloth":
			return int(round(50.0 * pow(2.1, float(cloth))))
	return 0

func _lamp_pos() -> Vector2:
	return Vector2(118.0, 300.0)

func _popup_low(text: String, col: Color) -> void:
	popup_n += 1
	var px: float = 720.0 / 2.0 + float((popup_n % 3) - 1) * 150.0
	var py: float = 548.0 if popup_n % 2 == 0 else 484.0
	popup(Vector2(px, py), text, col)

func _earn(amount: float) -> void:
	lp += amount
	earned += amount
	score = int(earned) + guided * 100

func _tap_lamp() -> void:
	if finished:
		return
	var gain: float = _tap_value()
	_earn(gain)
	tap_count += 1
	tap_accum += gain
	brightness = minf(_bright_cap(), brightness + 8.0 + float(cloth))
	lamp_pulse = 1.0
	var pos: Vector2 = _lamp_pos()
	burst(pos + Vector2(rng.randf_range(-36.0, 36.0), rng.randf_range(-30.0, 10.0)),
		Color(1.0, 0.85, 0.40), 6, 200.0)
	sfx("pop", 0.95 + float(tap_count % 5) * 0.06)
	buzz(10)
	_update_hud()

func _tap_fog() -> void:
	if finished or fog_hp <= 0:
		return
	fog_hp -= 1
	burst(Vector2(rng.randf_range(720.0 * 0.45, 720.0 - 70.0),
		rng.randf_range(300.0, 470.0)), Color(0.85, 0.90, 0.98), 10, 170.0)
	sfx("tap", 0.7 + rng.randf() * 0.2)
	buzz(12)
	if fog_hp <= 0:
		_earn(10.0)
		_popup_low("Fog cleared! +10 LP", Color(0.65, 1.0, 0.75))
		sfx("success", 1.05)
	_update_hud()

func _buy(kind: String) -> bool:
	if finished:
		return false
	if kind == "lens" and lens >= 3:
		return false
	if kind == "cloth" and cloth >= CLOTH_MAX:
		return false
	var cost: int = _cost(kind)
	if lp < float(cost):
		if deny_t <= 0.0:
			deny_t = 0.8
			_popup_low("Need %s more LP" % _fmt(float(cost) - lp),
				Color(1.0, 0.60, 0.52))
			sfx("fail", 0.85)
		return false
	lp -= float(cost)
	match kind:
		"keeper":
			keepers += 1
		"lens":
			lens += 1
			brightness = minf(_bright_cap(), brightness + 20.0)
		"house":
			houses += 1
		"cloth":
			cloth += 1
	flash[kind] = 0.35
	var rect: Rect2 = _card_rect(_card_index(kind))
	burst(rect.get_center(), accent(), 18, 280.0)
	var names: Dictionary = {"keeper": "Keeper hired!",
		"lens": "Beam reaches %s!" % str(LANE_NAMES[_range_tier() - 1]),
		"house": "New lighthouse!", "cloth": "Finer cloth!"}
	_popup_low(str(names[kind]), Color(0.55, 1.0, 0.65))
	sfx("success", 1.05)
	buzz(22)
	_update_hud()
	return true

func _card_index(kind: String) -> int:
	return 0 if kind == "keeper" else (1 if kind == "lens"
		else (2 if kind == "house" else 3))

func _spawn_ship(teaser: bool) -> void:
	var lane: int = 1
	if teaser:
		lane = mini(_range_tier() + 1, 4)
	else:
		var r: float = rng.randf()
		if lens >= 3:
			lane = 4 if r < 0.12 else (3 if r < 0.34 else (2 if r < 0.62 else 1))
		elif lens == 2:
			lane = 3 if r < 0.22 else (2 if r < 0.55 else 1)
		elif lens == 1:
			lane = 2 if r < 0.45 else 1
	ships.append({"lane": lane, "t": 0.0, "prog": 0.0, "teaser": teaser})

func _ship_pos(ship: Dictionary) -> Vector2:
	var lane: int = int(ship["lane"])
	var t: float = float(ship["t"])
	var lane_y: Array = [492.0, 436.0, 384.0, 338.0]
	return Vector2(lerpf(720.0 - 36.0, 208.0, t), float(lane_y[lane - 1]))

func _targets() -> Array:
	# Ships inside beam range, closest to the rocks first; one beam per
	# lighthouse (the main lamp plus each extra lighthouse).
	var in_range: Array = []
	for ship in ships:
		if not bool(ship["teaser"]) and int(ship["lane"]) <= _range_tier():
			in_range.append(ship)
	in_range.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["t"]) > float(b["t"]))
	return in_range.slice(0, 1 + houses)

func _check_end() -> void:
	if finished:
		return
	if guided >= goal:
		finished = true
		var bonus: int = int(time_left) * 5 + (3 - wrecks) * 100
		score = int(earned) + guided * 100 + bonus
		for i in 4:
			burst(Vector2(720.0 * (0.2 + 0.2 * float(i)), 330.0),
				[accent(), accent2(), Color(1.0, 0.85, 0.35),
				Color(0.55, 1.0, 0.65)][i], 28, 350.0)
		game_over(true, "All %d ships guided home!\nDawn bonus +%d  •  Earned %s LP" % [
			goal, bonus, _fmt(earned)])
	elif wrecks >= 3:
		finished = true
		score = int(earned) + guided * 100
		game_over(false, "Three wrecks on the rocks.\nYou guided %d of %d ships." % [
			guided, goal])
	elif time_left <= 0.0:
		finished = true
		score = int(earned) + guided * 100
		game_over(false, "Dawn broke at %d of %d ships.\nPolish earlier and stretch the beam!" % [
			guided, goal])

func tick_game(delta: float) -> void:
	if finished:
		return
	elapsed += delta
	time_left -= delta
	deny_t = maxf(0.0, deny_t - delta)
	lamp_pulse = maxf(0.0, lamp_pulse - delta * 5.0)
	for k in flash.keys():
		flash[k] = float(flash[k]) - delta
		if float(flash[k]) <= 0.0:
			flash.erase(k)
	# fog banks
	if fog_hp <= 0 and elapsed >= fog_next:
		fog_hp = 7 + mini(level, 10)  # Patch 10: cap fog taps (was 32 at L25)
		fog_next = elapsed + rng.randf_range(34.0, 44.0) - float(mini(level, 8))
		_popup_low("Fog bank! Tap the fog!", Color(0.85, 0.92, 1.0))
		sfx("fail", 0.7)
		buzz(40)
	var foggy: bool = fog_hp > 0
	# brightness: soot decay vs keeper polishing
	brightness = clampf(brightness
		- (13.0 if foggy else 8.0) * delta
		+ float(keepers) * 2.2 * delta, 0.0, _bright_cap())
	if _auto_rate() > 0.0:
		_earn(_auto_rate() * delta)
	# ship traffic
	spawn_t -= delta
	if spawn_t <= 0.0:
		_spawn_ship(false)
		spawn_t = maxf(5.6, 9.0 - 0.45 * float(level - 1))
	teaser_t -= delta
	if teaser_t <= 0.0:
		teaser_t = rng.randf_range(22.0, 30.0)
		if lens < 3:
			_spawn_ship(true)
	var targets: Array = _targets()
	var guide_rate: float = 0.22 * (brightness / 100.0) * (0.35 if foggy else 1.0)
	var done: Array = []
	for ship in ships:
		ship["t"] = float(ship["t"]) + delta / CROSS_TIME
		if targets.has(ship):
			ship["prog"] = float(ship["prog"]) + guide_rate * delta
		if bool(ship["teaser"]) and float(ship["t"]) >= 0.55:
			done.append(ship)
			_popup_low("Too far — needs a stronger lens", Color(0.85, 0.92, 1.0))
		elif float(ship["prog"]) >= 1.0:
			done.append(ship)
			guided += 1
			var pay: int = int(PAYOUT[int(ship["lane"]) - 1])
			_earn(float(pay))
			var pos: Vector2 = _ship_pos(ship)
			popup(Vector2(clampf(pos.x, 140.0, 720.0 - 140.0), pos.y - 58), "Safe! +%d LP" % pay,
				Color(0.60, 1.0, 0.70))
			burst(pos, Color(1.0, 0.85, 0.40), 20, 280.0)
			sfx("collect", 1.0 + float(int(ship["lane"])) * 0.08)
			buzz(24)
		elif float(ship["t"]) >= 1.0:
			done.append(ship)
			wrecks += 1
			lp = maxf(0.0, lp - 15.0)
			var pos2: Vector2 = _ship_pos(ship)
			popup(Vector2(clampf(pos2.x, 140.0, 720.0 - 140.0), pos2.y - 58), "Wreck! -15 LP", Color(1.0, 0.55, 0.48))
			burst(pos2, Color(0.95, 0.45, 0.35), 26, 320.0)
			do_shake(10.0)
			sfx("hit", 0.8)
			buzz(80)
	for ship in done:
		ships.erase(ship)
	# aggregated tap feedback under the scene
	tap_popup_t -= delta
	if tap_accum >= 4.0 and tap_popup_t <= 0.0:
		tap_popup_t = 0.85
		_popup_low("+%s LP" % _fmt(tap_accum), Color(1.0, 0.90, 0.60))
		tap_accum = 0.0
	score = int(earned) + guided * 100
	_update_hud()
	_check_end()

func hud_text() -> String:
	if fog_hp > 0:
		return "Lv%d FOG! Tap it" % level
	return "Lv%d Ships %d/%d" % [level, guided, goal]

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
	return Rect2(28.0, 652.0 + float(i) * 120.0, 720.0 - 56.0, 112.0)

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if finished:
		return
	var kinds: Array = ["keeper", "lens", "house", "cloth"]
	for i in 4:
		if _card_rect(i).has_point(pos):
			_buy(kinds[i])
			return
	if pos.distance_to(_lamp_pos()) <= 150.0:
		_tap_lamp()
		return
	if fog_hp > 0 and pos.y > 182.0 and pos.y < 560.0 and pos.x > 220.0:
		_tap_fog()

# ---------------------------------------------------------------- drawing
func _draw_lighthouse(c: Control, base: Vector2, s: float, glow: float) -> void:
	# striped tower on rocks, lamp room with rotating glow
	var lamp: Vector2 = base + Vector2(0, -s * 2.55)
	if glow > 0.01:
		c.draw_circle(lamp, s * (0.55 + glow * 0.85), Color(1.0, 0.82, 0.38, 0.16 + glow * 0.20))
		c.draw_circle(lamp, s * (0.34 + glow * 0.42), Color(1.0, 0.86, 0.45, 0.28 + glow * 0.30))
	var tower := PackedVector2Array([base + Vector2(-s * 0.42, 0),
		base + Vector2(-s * 0.30, -s * 2.15), base + Vector2(s * 0.30, -s * 2.15),
		base + Vector2(s * 0.42, 0)])
	c.draw_polygon(tower, PackedColorArray([Color(0.96, 0.94, 0.90)]))
	for k in 3:
		var y0: float = -s * (0.35 + float(k) * 0.62)
		var w0: float = s * (0.40 - float(k) * 0.035)
		c.draw_polygon(PackedVector2Array([base + Vector2(-w0, y0),
			base + Vector2(w0, y0), base + Vector2(w0 - s * 0.03, y0 - s * 0.34),
			base + Vector2(-w0 + s * 0.03, y0 - s * 0.34)]),
			PackedColorArray([accent2()]))
	c.draw_line(base + Vector2(-s * 0.42, 0), base + Vector2(-s * 0.30, -s * 2.15),
		Color(0.55, 0.52, 0.55), 3.0, true)
	c.draw_line(base + Vector2(s * 0.42, 0), base + Vector2(s * 0.30, -s * 2.15),
		Color(0.55, 0.52, 0.55), 3.0, true)
	# door + window
	rrect(c, Rect2(base + Vector2(-s * 0.13, -s * 0.52), Vector2(s * 0.26, s * 0.52)),
		int(s * 0.10), Color(0.25, 0.18, 0.30))
	c.draw_circle(base + Vector2(0, -s * 1.55), s * 0.11, Color(1.0, 0.85, 0.45))
	c.draw_arc(base + Vector2(0, -s * 1.55), s * 0.11, 0, TAU, 20,
		Color(0.35, 0.30, 0.38), 2.5, true)
	# gallery + lamp room + roof
	rrect(c, Rect2(base + Vector2(-s * 0.44, -s * 2.28), Vector2(s * 0.88, s * 0.14)),
		int(s * 0.05), Color(0.22, 0.24, 0.38))
	rrect(c, Rect2(lamp + Vector2(-s * 0.30, -s * 0.34), Vector2(s * 0.60, s * 0.62)),
		int(s * 0.08), Color(1.0, 0.84, 0.42), Color(0.22, 0.24, 0.38), 3)
	c.draw_circle(lamp, s * (0.16 + glow * 0.10), Color(1.0, 0.96, 0.78))
	for k in 3:
		var lx: float = lamp.x + (float(k) - 1.0) * s * 0.20
		c.draw_line(Vector2(lx, lamp.y - s * 0.34), Vector2(lx, lamp.y + s * 0.28),
			Color(0.22, 0.24, 0.38, 0.65), 3.0, true)
	c.draw_polygon(PackedVector2Array([lamp + Vector2(-s * 0.42, -s * 0.34),
		lamp + Vector2(s * 0.42, -s * 0.34), lamp + Vector2(0, -s * 0.78)]),
		PackedColorArray([accent2().darkened(0.15)]))
	c.draw_circle(lamp + Vector2(0, -s * 0.80), s * 0.07, accent())

func _draw_ship(c: Control, ship: Dictionary) -> void:
	var lane: int = int(ship["lane"])
	var pos: Vector2 = _ship_pos(ship)
	pos.y += sin(time_alive * 2.0 + float(lane) * 1.7 + float(ship["t"]) * 9.0) * 3.0
	var s: float = [58.0, 50.0, 43.0, 37.0][lane - 1]
	var teaser: bool = bool(ship["teaser"])
	var hull_col: Color = Color(0.42, 0.44, 0.52) if teaser else Color(0.45, 0.28, 0.16)
	var sail_col: Color = Color(0.75, 0.78, 0.85) if teaser else Color(0.98, 0.95, 0.88)
	# wake
	c.draw_line(pos + Vector2(s * 0.55, s * 0.34), pos + Vector2(s * 1.35, s * 0.42),
		Color(1, 1, 1, 0.35), 4.0, true)
	c.draw_line(pos + Vector2(s * 0.55, s * 0.42), pos + Vector2(s * 1.15, s * 0.55),
		Color(1, 1, 1, 0.22), 3.0, true)
	# hull, bow pointing left toward the coast
	c.draw_polygon(PackedVector2Array([pos + Vector2(-s * 0.72, -s * 0.05),
		pos + Vector2(s * 0.62, -s * 0.05), pos + Vector2(s * 0.44, s * 0.38),
		pos + Vector2(-s * 0.42, s * 0.38)]), PackedColorArray([hull_col]))
	c.draw_line(pos + Vector2(-s * 0.72, -s * 0.05), pos + Vector2(s * 0.62, -s * 0.05),
		Color(1.0, 0.82, 0.42) if not teaser else Color(0.60, 0.62, 0.70), 4.0, true)
	# mast + sails
	c.draw_line(pos + Vector2(0, -s * 0.05), pos + Vector2(0, -s * 1.25),
		Color(0.35, 0.24, 0.15), 5.0, true)
	c.draw_polygon(PackedVector2Array([pos + Vector2(-s * 0.06, -s * 1.22),
		pos + Vector2(-s * 0.06, -s * 0.18), pos + Vector2(-s * 0.58, -s * 0.18)]),
		PackedColorArray([sail_col]))
	c.draw_polygon(PackedVector2Array([pos + Vector2(s * 0.08, -s * 1.10),
		pos + Vector2(s * 0.08, -s * 0.18), pos + Vector2(s * 0.52, -s * 0.18)]),
		PackedColorArray([sail_col.darkened(0.10)]))
	c.draw_polygon(PackedVector2Array([pos + Vector2(0, -s * 1.25),
		pos + Vector2(s * 0.34, -s * 1.16), pos + Vector2(0, -s * 1.05)]),
		PackedColorArray([accent2() if not teaser else Color(0.55, 0.58, 0.68)]))
	# stern lantern
	c.draw_circle(pos + Vector2(s * 0.52, -s * 0.22), s * 0.10,
		Color(1.0, 0.82, 0.40))
	c.draw_circle(pos + Vector2(s * 0.52, -s * 0.22), s * 0.05, Color.WHITE)
	if teaser:
		var pill := Rect2(pos + Vector2(-52, -s * 1.25 - 44), Vector2(104, 34))
		rrect(c, pill, 17, Color(0.05, 0.08, 0.22, 0.88), Color(1, 1, 1, 0.45), 2)
		dtext(c, "too far", pill.get_center(), 24, Color(0.88, 0.93, 1.0))
	elif lane <= _range_tier():
		# guidance bar above the sail
		var bar := Rect2(pos + Vector2(-42, -s * 1.25 - 30), Vector2(84, 13))
		rrect(c, bar, 6, Color(0.05, 0.08, 0.22, 0.85), Color(1, 1, 1, 0.40), 1)
		var frac: float = clampf(float(ship["prog"]), 0.0, 1.0)
		if frac > 0.02:
			rrect(c, Rect2(bar.position + Vector2(2, 2),
				Vector2((bar.size.x - 4) * frac, bar.size.y - 4)), 5,
				Color(0.40, 0.95, 0.55))

func _draw_keeper(c: Control, ctr: Vector2, s: float) -> void:
	# keeper with cap, coat and a hand lantern
	c.draw_circle(ctr + Vector2(0, -s * 0.42), s * 0.20, Color(0.98, 0.80, 0.64))
	c.draw_polygon(PackedVector2Array([ctr + Vector2(-s * 0.24, -s * 0.52),
		ctr + Vector2(s * 0.24, -s * 0.52), ctr + Vector2(s * 0.16, -s * 0.72),
		ctr + Vector2(-s * 0.16, -s * 0.72)]), PackedColorArray([Color(0.16, 0.28, 0.55)]))
	rrect(c, Rect2(ctr + Vector2(-s * 0.30, -s * 0.56), Vector2(s * 0.60, s * 0.09)),
		int(s * 0.04), Color(0.12, 0.20, 0.42))
	c.draw_circle(ctr + Vector2(-s * 0.07, -s * 0.42), s * 0.035, Color(0.15, 0.12, 0.16))
	c.draw_circle(ctr + Vector2(s * 0.07, -s * 0.42), s * 0.035, Color(0.15, 0.12, 0.16))
	c.draw_polygon(PackedVector2Array([ctr + Vector2(-s * 0.26, -s * 0.20),
		ctr + Vector2(s * 0.26, -s * 0.20), ctr + Vector2(s * 0.34, s * 0.48),
		ctr + Vector2(-s * 0.34, s * 0.48)]), PackedColorArray([Color(0.20, 0.36, 0.68)]))
	c.draw_line(ctr + Vector2(0, -s * 0.20), ctr + Vector2(0, s * 0.48),
		Color(1.0, 0.82, 0.40), 4.0, true)
	for k in 2:
		c.draw_circle(ctr + Vector2(0, s * (0.02 + float(k) * 0.20)), s * 0.045,
			Color(1.0, 0.82, 0.40))
	# arm holding lantern out
	c.draw_line(ctr + Vector2(s * 0.22, -s * 0.08), ctr + Vector2(s * 0.52, s * 0.10),
		Color(0.20, 0.36, 0.68), s * 0.13, true)
	var lp_pos: Vector2 = ctr + Vector2(s * 0.58, s * 0.26)
	c.draw_circle(lp_pos, s * 0.24, Color(1.0, 0.82, 0.40, 0.35))
	rrect(c, Rect2(lp_pos + Vector2(-s * 0.13, -s * 0.16), Vector2(s * 0.26, s * 0.32)),
		int(s * 0.05), Color(1.0, 0.84, 0.42), Color(0.30, 0.24, 0.16), 2)

func _draw_lens(c: Control, ctr: Vector2, s: float) -> void:
	# Fresnel lens: concentric rings around a bright core
	for k in range(3, 0, -1):
		var r: float = s * 0.16 * float(k)
		c.draw_circle(ctr, r, Color(0.55, 0.85, 1.0, 0.30 + 0.16 * float(3 - k)))
		c.draw_arc(ctr, r, 0, TAU, 36, Color(0.75, 0.92, 1.0), 3.5, true)
	c.draw_circle(ctr, s * 0.17, Color(1.0, 0.90, 0.55))
	c.draw_circle(ctr, s * 0.09, Color.WHITE)
	for k in 4:
		var a: float = float(k) * PI / 2.0 + 0.4
		var p1: Vector2 = ctr + Vector2(cos(a), sin(a)) * s * 0.56
		var p2: Vector2 = ctr + Vector2(cos(a), sin(a)) * s * 0.72
		c.draw_line(p1, p2, accent(), 5.0, true)

func _draw_cloth(c: Control, ctr: Vector2, s: float) -> void:
	# folded polishing cloth with sparkles
	var pts := PackedVector2Array([ctr + Vector2(-s * 0.48, s * 0.30),
		ctr + Vector2(-s * 0.30, -s * 0.34), ctr + Vector2(s * 0.42, -s * 0.42),
		ctr + Vector2(s * 0.50, s * 0.22), ctr + Vector2(s * 0.10, s * 0.44)])
	c.draw_polygon(pts, PackedColorArray([Color(0.45, 0.85, 0.80)]))
	c.draw_polygon(PackedVector2Array([ctr + Vector2(-s * 0.30, -s * 0.34),
		ctr + Vector2(s * 0.42, -s * 0.42), ctr + Vector2(s * 0.20, -s * 0.02),
		ctr + Vector2(-s * 0.12, s * 0.06)]),
		PackedColorArray([Color(0.62, 0.93, 0.88)]))
	c.draw_line(ctr + Vector2(-s * 0.12, s * 0.06), ctr + Vector2(s * 0.20, -s * 0.02),
		Color(0.25, 0.62, 0.58), 3.5, true)
	for k in 3:
		var sp: Vector2 = ctr + Vector2(-s * 0.30 + float(k) * s * 0.34,
			-s * 0.58 + float(k % 2) * s * 0.22)
		c.draw_polygon(star_points(sp, s * 0.13, s * 0.055),
			PackedColorArray([accent()]))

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
	var kinds: Array = ["keeper", "lens", "house", "cloth"]
	for i in 4:
		_draw_card(c, i, kinds[i])
	dtext(c, "Lenses reach richer lanes — far ships pay more!",
		Vector2(w / 2.0, 1148), 27, Color(1.0, 0.94, 0.82, 0.95), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _draw_progress(c: Control) -> void:
	var w: float = 720.0
	rrect(c, Rect2(28, 100, w - 56, 70), 22, CREAM, Color(0.70, 0.72, 0.85), 2)
	dtext(c, "Ships %d/%d" % [guided, goal], Vector2(128, 121), 28, INK_DARK)
	dtext(c, "Wrecks %d/3" % wrecks, Vector2(w / 2.0, 121), 28,
		Color(0.88, 0.24, 0.18) if wrecks >= 2 else INK_DARK)
	var urgent: bool = time_left <= 12.0
	dtext(c, "Dawn %ds" % maxi(0, int(ceil(time_left))), Vector2(w - 112, 121), 28,
		Color(0.88, 0.24, 0.18) if urgent else INK_DARK)
	var bar := Rect2(48, 138, w - 96, 22)
	rrect(c, bar, 11, Color(0.86, 0.88, 0.94))
	var frac: float = clampf(float(guided) / float(goal), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 11,
			Color(0.30, 0.78, 0.45))
		rrect(c, Rect2(bar.position + Vector2(4, 3),
			Vector2(maxf(0.0, bar.size.x * frac - 8), 8)), 4, Color(1, 1, 1, 0.45))

func _draw_scene(c: Control) -> void:
	var w: float = 720.0
	var scene := Rect2(28, 182, w - 56, 378)
	rrect(c, scene, 26, Color(0.05, 0.10, 0.30), Color(0.45, 0.60, 0.95, 0.55), 2)
	# stars + moon
	for i in 26:
		var sx: float = 48.0 + _hash(float(i) * 1.37) * (w - 96.0)
		var sy: float = 196.0 + _hash(float(i) * 2.91) * 110.0
		var tw: float = 0.45 + 0.45 * sin(time_alive * 2.4 + float(i) * 1.9)
		c.draw_circle(Vector2(sx, sy), 2.2, Color(1, 1, 1, tw))
	var moon := Vector2(w / 2.0 + 60.0, 228.0)
	c.draw_circle(moon, 30.0, Color(0.96, 0.94, 0.84))
	c.draw_circle(moon + Vector2(13, -7), 25.0, Color(0.05, 0.10, 0.30))
	# sea lanes: locked lanes darker, with a needs-lens tag
	var lane_y: Array = [492.0, 436.0, 384.0, 338.0]
	rrect(c, Rect2(28, 318, w - 56, 242), 20, Color(0.05, 0.26, 0.42))
	for lane in range(1, 5):
		var ly: float = float(lane_y[lane - 1])
		if lane > _range_tier():
			c.draw_rect(Rect2(196, ly - 27, w - 224, 54), Color(0.02, 0.05, 0.14, 0.55))
			var pill := Rect2(w - 196, ly - 17, 148, 34)
			rrect(c, pill, 17, Color(0.05, 0.08, 0.22, 0.90), Color(1, 1, 1, 0.40), 2)
			dtext(c, "%s: lens" % str(LANE_NAMES[lane - 1]), pill.get_center(),
				19 if lane == 4 else 24,
				Color(0.85, 0.90, 1.0))
		# wave dashes
		for k in 7:
			var wx: float = 230.0 + float(k) * 66.0 + fmod(time_alive * 14.0, 66.0)
			if wx < w - 44.0:
				c.draw_arc(Vector2(wx, ly + 24.0), 13.0, PI * 1.08, PI * 1.92, 12,
					Color(1, 1, 1, 0.28), 3.0, true)
	# beams to held ships (under the ships, over the sea)
	var lamp: Vector2 = _lamp_pos()
	var glow: float = clampf(brightness / 100.0, 0.0, 1.3)
	var targets: Array = _targets()
	if targets.is_empty():
		var sweep: float = 0.35 + sin(time_alive * 0.55) * 0.30
		var dir := Vector2(cos(sweep), sin(sweep))
		var end: Vector2 = lamp + dir * 430.0
		var perp := Vector2(-dir.y, dir.x) * 34.0
		c.draw_polygon(PackedVector2Array([lamp, end + perp, end - perp]),
			PackedColorArray([Color(1.0, 0.85, 0.45, 0.10 + glow * 0.10)]))
	else:
		for ship in targets:
			var sp: Vector2 = _ship_pos(ship) + Vector2(0, -26)
			var dir2: Vector2 = (sp - lamp).normalized()
			var perp2 := Vector2(-dir2.y, dir2.x) * 30.0
			var alpha: float = (0.10 + glow * 0.16) * (0.40 if fog_hp > 0 else 1.0)
			c.draw_polygon(PackedVector2Array([lamp, sp + perp2, sp - perp2]),
				PackedColorArray([Color(1.0, 0.85, 0.45, alpha)]))
			c.draw_circle(sp, 40.0, Color(1.0, 0.86, 0.48, alpha * 0.8))
	# coast rocks + main lighthouse + extra lighthouses
	var rock := PackedVector2Array([Vector2(28, 560), Vector2(28, 500),
		Vector2(70, 472), Vector2(128, 458), Vector2(186, 486), Vector2(216, 560)])
	c.draw_polygon(rock, PackedColorArray([Color(0.16, 0.18, 0.28)]))
	c.draw_polygon(PackedVector2Array([Vector2(70, 472), Vector2(128, 458),
		Vector2(160, 500), Vector2(96, 516)]),
		PackedColorArray([Color(0.24, 0.27, 0.40)]))
	for i in houses:
		var bx: float = 238.0 + float(i) * 62.0
		c.draw_polygon(PackedVector2Array([Vector2(bx - 30, 560),
			Vector2(bx - 12, 522), Vector2(bx + 16, 522), Vector2(bx + 32, 560)]),
			PackedColorArray([Color(0.16, 0.18, 0.28)]))
		_draw_lighthouse(c, Vector2(bx, 528), 26.0, glow * 0.8)
	var squash: float = 1.0 + lamp_pulse * 0.05
	_draw_lighthouse(c, Vector2(118, 462), 64.0 * squash, glow)
	# keeper dots on the gallery
	for i in mini(keepers, 6):
		var kp := Vector2(52.0 + float(i) * 16.0, 438.0)
		c.draw_circle(kp, 5.5, Color(0.98, 0.80, 0.64))
		c.draw_rect(Rect2(kp + Vector2(-5, 4), Vector2(10, 11)),
			Color(0.20, 0.36, 0.68))
	# ships
	for ship in ships:
		_draw_ship(c, ship)
	# fog bank over the sea
	if fog_hp > 0:
		for k in 9:
			var fx: float = 300.0 + float(k % 3) * 150.0 + sin(time_alive * 0.7 + float(k)) * 14.0
			var fy: float = 330.0 + float(k / 3) * 78.0 + cos(time_alive * 0.5 + float(k) * 1.3) * 8.0
			c.draw_circle(Vector2(fx, fy), 62.0, Color(0.82, 0.88, 0.96, 0.34))
			c.draw_circle(Vector2(fx + 38, fy + 12), 44.0, Color(0.86, 0.91, 0.98, 0.30))
	# scene pills: brightness (left), range / fog (right)
	var bpill := Rect2(44, 194, 196, 46)
	rrect(c, bpill, 23, Color(0.05, 0.08, 0.22, 0.90), Color(1, 1, 1, 0.40), 2)
	dtext(c, "Glow", bpill.position + Vector2(42, 23), 25, Color(1.0, 0.90, 0.60))
	var bbar := Rect2(bpill.position + Vector2(82, 14), Vector2(100, 18))
	rrect(c, bbar, 9, Color(0.20, 0.24, 0.42))
	var bfrac: float = clampf(brightness / _bright_cap(), 0.0, 1.0)
	if bfrac > 0.02:
		rrect(c, Rect2(bbar.position, Vector2(bbar.size.x * bfrac, bbar.size.y)), 9,
			Color(1.0, 0.72, 0.25) if brightness >= 35.0 else Color(1.0, 0.45, 0.35))
	var rpill := Rect2(w - 272, 194, 228, 46)
	if fog_hp > 0:
		rrect(c, rpill, 23, Color(0.55, 0.62, 0.78, 0.95), Color(1, 1, 1, 0.75), 2)
		dtext(c, "FOG! Tap it (%d)" % fog_hp, rpill.get_center(), 25, Color.WHITE)
	else:
		rrect(c, rpill, 23, Color(0.05, 0.08, 0.22, 0.90), Color(1, 1, 1, 0.40), 2)
		dtext(c, "Beam: %s lane" % str(LANE_NAMES[_range_tier() - 1]),
			rpill.get_center(), 20 if _range_tier() == 4 else 24,
			Color(0.88, 0.93, 1.0))

func _hash(v: float) -> float:
	var x: float = sin(v * 127.1) * 43758.5453
	return x - floor(x)

func _draw_stats(c: Control) -> void:
	var pills: Array = [Rect2(28, 572, 212, 46), Rect2(254, 572, 212, 46),
		Rect2(480, 572, 212, 46)]
	for r in pills:
		rrect(c, r, 23, CREAM, Color(0.70, 0.72, 0.85), 2)
	c.draw_circle(Vector2(64, 595), 16.0, Color(1.0, 0.84, 0.42))
	c.draw_arc(Vector2(64, 595), 16.0, 0, TAU, 24, Color(0.85, 0.62, 0.15), 2.5, true)
	dtext(c, "LP", Vector2(64, 595), 19, Color(0.48, 0.30, 0.03))
	dtext(c, _fmt(lp), Vector2(152, 595), 32, INK_DARK)
	dtext(c, "%s/s auto" % _fmt(_auto_rate()), Vector2(360, 595), 28,
		Color(0.16, 0.55, 0.28))
	dtext(c, "Tap +%s" % _fmt(_tap_value()), Vector2(586, 595), 29, INK_DARK)

func _draw_card(c: Control, i: int, kind: String) -> void:
	var rect: Rect2 = _card_rect(i)
	var cost: int = _cost(kind)
	var maxed: bool = (kind == "lens" and lens >= 3) \
		or (kind == "cloth" and cloth >= CLOTH_MAX)
	var afford: bool = not maxed and lp >= float(cost)
	var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2)
	rrect(c, rect, 24, CREAM, accent() if afford else Color(0.72, 0.74, 0.84),
		4 if afford and pulse > 0.5 else 2)
	if flash.has(kind):
		rrect(c, rect, 24, Color(1.0, 0.90, 0.45,
			clampf(float(flash[kind]) * 1.6, 0.0, 0.55)))
	var icon_c: Vector2 = rect.position + Vector2(66, 56)
	match kind:
		"keeper":
			_draw_keeper(c, icon_c, 84.0)
		"lens":
			_draw_lens(c, icon_c, 84.0)
		"house":
			_draw_lighthouse(c, icon_c + Vector2(0, 44), 34.0, 0.7)
		"cloth":
			_draw_cloth(c, icon_c, 84.0)
	var title: String = ""
	var sub: String = ""
	match kind:
		"keeper":
			title = "Keepers  x%d" % keepers
			sub = "Polish for you, +0.7 LP/s"
		"lens":
			title = "Lens  %s" % str(LANE_NAMES[_range_tier() - 1])
			sub = "Beam at full horizon!" if maxed else \
				"Reach %s ships (%d LP)" % [str(LANE_NAMES[_range_tier()]),
				int(PAYOUT[_range_tier()])]
		"house":
			title = "Lighthouses  x%d" % (1 + houses)
			sub = "Hold +1 ship, +2 LP/s"
		"cloth":
			title = "Polish Cloth  Lv%d" % cloth
			sub = "Finest cloth!" if maxed else "Tap +2 LP, brighter polish"
	dtext(c, title, rect.position + Vector2(296, 38), 32, INK_DARK)
	dtext(c, sub, rect.position + Vector2(296, 80), 26,
		Color(0.30, 0.34, 0.52), false)
	var pill := Rect2(rect.position.x + rect.size.x - 176, rect.position.y + 26,
		148, 60)
	rrect(c, pill, 30, Color(0.30, 0.72, 0.38) if afford
		else Color(0.78, 0.79, 0.85), Color(1, 1, 1, 0.6), 2)
	if maxed:
		dtext(c, "MAX", pill.get_center(), 32, Color.WHITE)
	else:
		c.draw_circle(pill.position + Vector2(34, 30), 16.0, Color(1.0, 0.84, 0.42))
		c.draw_arc(pill.position + Vector2(34, 30), 16.0, 0, TAU, 24,
			Color(0.85, 0.62, 0.15), 2.5, true)
		dtext(c, _fmt(float(cost)), pill.get_center() + Vector2(18, 0), 32,
			Color.WHITE if afford else Color(0.42, 0.44, 0.55))

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Keeper bot: breaks up fog, buys the sensible upgrade (keeper
	# first, then lens, cloth, lighthouse) and polishes the lamp.
	if finished:
		return
	if fog_hp > 0:
		if i % 3 == 0:
			_tap_fog()
		return
	var order: Array = ["keeper", "lens", "cloth", "house"] if keepers == 0 \
		else ["lens", "keeper", "cloth", "house"]
	for kind in order:
		var k: String = str(kind)
		if k == "lens" and lens >= 3:
			continue
		if k == "cloth" and cloth >= CLOTH_MAX:
			continue
		if lp >= float(_cost(k)) and time_left > 18.0:
			_buy(k)
			break
	if i % 6 == 0:
		_tap_lamp()

# Menu motif (extracted verbatim from core draw_menu_art, "lighthouselamp" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# lighthouse on rocks, beam holding a ship on the sea,
	# moon, fog bank and wave dashes
	var lhl_moon: Vector2 = center + Vector2(122, -102)
	c.draw_circle(lhl_moon, 27.0, Color(0.96, 0.94, 0.84))
	c.draw_circle(lhl_moon + Vector2(12, -7), 22.0, Color(0.10, 0.14, 0.36, 0.92))
	for lhl_k in 16:
		var lhl_sx: float = sin(float(lhl_k * 53) * 1.93) * 158.0
		var lhl_sy: float = -118.0 + cos(float(lhl_k * 29) * 2.41) * 34.0
		var lhl_tw: float = 0.45 + 0.45 * sin(time_alive * 2.4 + float(lhl_k))
		c.draw_circle(center + Vector2(lhl_sx, lhl_sy), 2.6,
			Color(1, 1, 1, lhl_tw))
	# sea
	rrect(c, Rect2(center + Vector2(-178, 52), Vector2(356, 92)), 24,
		Color(0.05, 0.30, 0.48), Color(0.45, 0.70, 0.95, 0.50), 2)
	for lhl_k in 6:
		var lhl_wx: float = -120.0 + float(lhl_k) * 52.0 \
			+ fmod(time_alive * 16.0, 52.0)
		if lhl_wx < 160.0:
			c.draw_arc(center + Vector2(lhl_wx, 118), 14.0,
				PI * 1.08, PI * 1.92, 12, Color(1, 1, 1, 0.32), 3.5, true)
	# fog bank drifting over the far lane
	for lhl_k in 4:
		var lhl_fx: float = 34.0 + float(lhl_k) * 42.0 \
			+ sin(time_alive * 0.7 + float(lhl_k)) * 8.0
		var lhl_fy: float = -46.0 + float(lhl_k % 2) * 20.0
		c.draw_circle(center + Vector2(lhl_fx, lhl_fy), 34.0,
			Color(0.82, 0.88, 0.96, 0.30))
		c.draw_circle(center + Vector2(lhl_fx + 22, lhl_fy + 8), 24.0,
			Color(0.86, 0.91, 0.98, 0.26))
	# beam from the lamp to the ship
	var lhl_lamp: Vector2 = center + Vector2(-96, -72)
	var lhl_ship: Vector2 = center + Vector2(112, 44)
	var lhl_dir: Vector2 = (lhl_ship - lhl_lamp).normalized()
	var lhl_perp := Vector2(-lhl_dir.y, lhl_dir.x) * 34.0
	var lhl_glow: float = 0.75 + 0.25 * sin(time_alive * 2.2)
	c.draw_polygon(PackedVector2Array([lhl_lamp,
		lhl_ship + lhl_perp, lhl_ship - lhl_perp]),
		PackedColorArray([Color(1.0, 0.85, 0.45, 0.20 + lhl_glow * 0.10)]))
	c.draw_circle(lhl_ship, 44.0, Color(1.0, 0.86, 0.48, 0.20))
	# rocks + striped tower
	c.draw_polygon(PackedVector2Array([center + Vector2(-178, 144),
		center + Vector2(-178, 96), center + Vector2(-140, 74),
		center + Vector2(-88, 66), center + Vector2(-42, 92),
		center + Vector2(-22, 144)]),
		PackedColorArray([Color(0.16, 0.18, 0.30)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(-140, 74),
		center + Vector2(-88, 66), center + Vector2(-62, 104),
		center + Vector2(-116, 116)]),
		PackedColorArray([Color(0.25, 0.28, 0.42)]))
	var lhl_base: Vector2 = center + Vector2(-96, 84)
	c.draw_polygon(PackedVector2Array([lhl_base + Vector2(-27, 0),
		lhl_base + Vector2(-19, -122), lhl_base + Vector2(19, -122),
		lhl_base + Vector2(27, 0)]),
		PackedColorArray([Color(0.96, 0.94, 0.90)]))
	for lhl_k in 3:
		var lhl_y0: float = -22.0 - float(lhl_k) * 36.0
		var lhl_w0: float = 25.0 - float(lhl_k) * 2.2
		c.draw_polygon(PackedVector2Array([lhl_base + Vector2(-lhl_w0, lhl_y0),
			lhl_base + Vector2(lhl_w0, lhl_y0),
			lhl_base + Vector2(lhl_w0 - 2, lhl_y0 - 20),
			lhl_base + Vector2(-lhl_w0 + 2, lhl_y0 - 20)]),
			PackedColorArray([accent2()]))
	rrect(c, Rect2(lhl_base + Vector2(-8, -30), Vector2(16, 30)), 7,
		Color(0.25, 0.18, 0.32))
	c.draw_circle(lhl_base + Vector2(0, -92), 7.0, Color(1.0, 0.85, 0.45))
	c.draw_arc(lhl_base + Vector2(0, -92), 7.0, 0, TAU, 18,
		Color(0.35, 0.30, 0.40), 2.5, true)
	# gallery, lamp room, roof
	rrect(c, Rect2(lhl_base + Vector2(-28, -130), Vector2(56, 9)), 4,
		Color(0.20, 0.22, 0.38))
	c.draw_circle(lhl_lamp, 40.0 + lhl_glow * 12.0,
		Color(1.0, 0.84, 0.42, 0.30))
	rrect(c, Rect2(lhl_lamp + Vector2(-19, -22), Vector2(38, 40)), 6,
		Color(1.0, 0.84, 0.42), Color(0.20, 0.22, 0.38), 3)
	c.draw_circle(lhl_lamp, 11.0 + lhl_glow * 3.0, Color(1.0, 0.96, 0.78))
	for lhl_k in 3:
		var lhl_lx: float = lhl_lamp.x + (float(lhl_k) - 1.0) * 13.0
		c.draw_line(Vector2(lhl_lx, lhl_lamp.y - 22),
			Vector2(lhl_lx, lhl_lamp.y + 18),
			Color(0.20, 0.22, 0.38, 0.65), 3.0, true)
	c.draw_polygon(PackedVector2Array([lhl_lamp + Vector2(-27, -22),
		lhl_lamp + Vector2(27, -22), lhl_lamp + Vector2(0, -50)]),
		PackedColorArray([accent2().darkened(0.15)]))
	c.draw_circle(lhl_lamp + Vector2(0, -52), 5.0, accent())
	# keeper with a lantern on the rocks
	var lhl_kp: Vector2 = center + Vector2(-34, 96)
	c.draw_circle(lhl_kp + Vector2(0, -24), 9.0, Color(0.98, 0.80, 0.64))
	rrect(c, Rect2(lhl_kp + Vector2(-11, -36), Vector2(22, 7)), 3,
		Color(0.14, 0.24, 0.50))
	c.draw_polygon(PackedVector2Array([lhl_kp + Vector2(-10, -14),
		lhl_kp + Vector2(10, -14), lhl_kp + Vector2(13, 16),
		lhl_kp + Vector2(-13, 16)]),
		PackedColorArray([Color(0.20, 0.36, 0.68)]))
	c.draw_circle(lhl_kp + Vector2(22, 2), 13.0, Color(1.0, 0.82, 0.40, 0.40))
	rrect(c, Rect2(lhl_kp + Vector2(16, -6), Vector2(12, 16)), 3,
		Color(1.0, 0.84, 0.42), Color(0.30, 0.24, 0.16), 2)
	# ship sailing home through the beam
	var lhl_bob: float = sin(time_alive * 2.0) * 3.0
	var lhl_sp: Vector2 = lhl_ship + Vector2(0, 26 + lhl_bob)
	c.draw_line(lhl_sp + Vector2(34, 20), lhl_sp + Vector2(78, 27),
		Color(1, 1, 1, 0.35), 4.0, true)
	c.draw_polygon(PackedVector2Array([lhl_sp + Vector2(-42, -3),
		lhl_sp + Vector2(36, -3), lhl_sp + Vector2(26, 22),
		lhl_sp + Vector2(-25, 22)]),
		PackedColorArray([Color(0.45, 0.28, 0.16)]))
	c.draw_line(lhl_sp + Vector2(-42, -3), lhl_sp + Vector2(36, -3),
		Color(1.0, 0.82, 0.42), 4.0, true)
	c.draw_line(lhl_sp, lhl_sp + Vector2(0, -72),
		Color(0.35, 0.24, 0.15), 5.0, true)
	c.draw_polygon(PackedVector2Array([lhl_sp + Vector2(-4, -70),
		lhl_sp + Vector2(-4, -10), lhl_sp + Vector2(-34, -10)]),
		PackedColorArray([Color(0.98, 0.95, 0.88)]))
	c.draw_polygon(PackedVector2Array([lhl_sp + Vector2(5, -63),
		lhl_sp + Vector2(5, -10), lhl_sp + Vector2(30, -10)]),
		PackedColorArray([Color(0.88, 0.85, 0.78)]))
	c.draw_polygon(PackedVector2Array([lhl_sp + Vector2(0, -72),
		lhl_sp + Vector2(20, -67), lhl_sp + Vector2(0, -60)]),
		PackedColorArray([accent2()]))
	c.draw_circle(lhl_sp + Vector2(30, -13), 6.0, Color(1.0, 0.82, 0.40))
	c.draw_circle(lhl_sp + Vector2(30, -13), 3.0, Color.WHITE)
	# guidance bar above the sail
	var lhl_bar := Rect2(lhl_sp + Vector2(-42, -98), Vector2(84, 13))
	rrect(c, lhl_bar, 6, Color(0.05, 0.08, 0.22, 0.88),
		Color(1, 1, 1, 0.45), 1)
	var lhl_frac: float = 0.35 + 0.30 * (0.5 + 0.5 * sin(time_alive * 0.9))
	rrect(c, Rect2(lhl_bar.position + Vector2(2, 2),
		Vector2((lhl_bar.size.x - 4) * lhl_frac, lhl_bar.size.y - 4)), 5,
		Color(0.40, 0.95, 0.55))
