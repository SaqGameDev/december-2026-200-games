# Recycling Yard Sorting — glass, metal, paper and plastic ride a moving
# conveyor belt across the yard. Tap an item then tap its bin, or drag it
# straight there. A wrong bin contaminates the load (strike), and anything
# that rides off the end of the belt is lost (strike). The belt speeds up
# every shift — and keeps creeping faster as you sort. Sort the shift
# target before three strikes close the yard.
extends "res://scripts/core.gd"

# item / bin kinds: 0 glass, 1 metal, 2 paper, 3 plastic
const BIN_NAMES := ["GLASS", "METAL", "PAPER", "PLASTIC"]
const BELT_Y := 438.0
const BELT_END := 692.0

var items: Array = []        # {kind, variant, x, phase, warn}
var flying: Array = []       # {kind, variant, p, target, t}
var falling: Array = []      # {kind, variant, p, v, rot, vr}
var sorted_count: int = 0
var goal: int = 18
var strikes: int = 0
var combo: int = 0
var best_combo: int = 0
var base_speed: float = 64.0
var spawn_gap: float = 196.0
var belt_offset: float = 0.0
var bin_count: Array = [0, 0, 0, 0]
var bin_flash: Array = [0.0, 0.0, 0.0, 0.0]
var bin_bad: Array = [0.0, 0.0, 0.0, 0.0]
var selected: Dictionary = {}
var drag_item: Dictionary = {}
var drag_pos := Vector2.ZERO
var drag_moved: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0

var bin_cols: Array[Color] = [Color(0.13, 0.62, 0.38), Color(0.42, 0.50, 0.60),
	Color(0.16, 0.42, 0.85), Color(0.92, 0.52, 0.10)]

func game_config() -> Dictionary:
	return {
		"title": "Recycling Yard Sorting",
		"subtitle": "Sort the belt before it sorts you out.",
		"howto": "Glass, metal, paper and plastic ride the conveyor belt from left to right. Tap an item to pick it up, then tap its matching colour-coded bin — or drag the item straight into the bin.\n\nA wrong bin contaminates the load and costs a strike. Anything that rides off the end of the belt is lost and costs a strike too. Three strikes close the yard.\n\nCorrect sorts in a row build a combo bonus. The belt runs faster every shift, and it keeps speeding up the more you sort — sort the shift target to win!",
		"hint": "Tap an item, then tap its bin",
		"motif": "recyclingyard",
		"has_levels": true,
		"bg_top": Color(0.106, 0.294, 0.227), "bg_bot": Color(0.055, 0.165, 0.125),
		"accent": Color(0.310, 0.878, 0.541), "accent2": Color(1.0, 0.812, 0.302),
		"panel": Color(0.063, 0.188, 0.141, 0.94),
	}

# ---------------------------------------------------------------- layout
func _bin_rect(i: int) -> Rect2:
	var margin := 22.0
	var gap := 14.0
	var bw := (720.0 - margin * 2.0 - gap * 3.0) / 4.0
	return Rect2(margin + float(i) * (bw + gap), 856.0, bw, 228.0)

func _bin_at(pos: Vector2) -> int:
	for i in 4:
		if _bin_rect(i).grow(8.0).has_point(pos):
			return i
	return -1

func _item_pos(f: Dictionary) -> Vector2:
	return Vector2(float(f["x"]), BELT_Y - 52.0 + sin(time_alive * 7.0 + float(f["phase"])) * 2.0)

func _speed() -> float:
	# faster every shift, and it creeps up as the shift target fills
	return base_speed * (1.0 + float(sorted_count) * 0.014)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	items.clear()
	flying.clear()
	falling.clear()
	sorted_count = 0
	strikes = 0
	combo = 0
	best_combo = 0
	goal = mini(16 + level * 2, 36)
	base_speed = minf(58.0 + float(level) * 9.0, 148.0)
	spawn_gap = maxf(158.0 - float(level) * 4.0, 116.0)
	belt_offset = 0.0
	bin_count = [0, 0, 0, 0]
	bin_flash = [0.0, 0.0, 0.0, 0.0]
	bin_bad = [0.0, 0.0, 0.0, 0.0]
	selected = {}
	drag_item = {}
	msg = ""
	msg_t = 0.0
	bot_t = 0
	# a teaching first load, already spread along the belt
	_spawn_item(120.0)
	_spawn_item(320.0)
	_spawn_item(520.0)

func _spawn_item(x: float) -> void:
	items.append({
		"kind": rng.randi_range(0, 3),
		"variant": rng.randi_range(0, 1),
		"x": x,
		"phase": rng.randf() * TAU,
		"warn": false,
	})

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	var bin_i := _bin_at(pos)
	if bin_i >= 0 and not selected.is_empty() and items.has(selected):
		var f: Dictionary = selected
		selected = {}
		_sort_into(f, bin_i, pos)
		return
	var best: Dictionary = {}
	var best_d := 96.0
	for f in items:
		var d := pos.distance_to(_item_pos(f))
		if d < best_d:
			best_d = d
			best = f
	if not best.is_empty():
		drag_item = best
		drag_pos = pos
		drag_moved = 0.0
		selected = {}
		sfx("tap", 1.25)
	else:
		selected = {}

func drag(pos: Vector2, rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not drag_item.is_empty():
		drag_pos = pos
		drag_moved += rel.length()

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if drag_item.is_empty():
		return
	var f: Dictionary = drag_item
	drag_item = {}
	if not items.has(f):
		return
	if drag_moved < 26.0:
		selected = f
		sfx("select", 1.2)
		_say("Picked up — tap its bin.")
		return
	var bin_i := _bin_at(pos)
	if bin_i >= 0:
		_sort_into(f, bin_i, pos)
	else:
		selected = {}

func _sort_into(f: Dictionary, bin_i: int, _pos: Vector2) -> void:
	if not items.has(f):
		return
	var kind := int(f["kind"])
	var start := _item_pos(f)
	items.erase(f)
	if selected == f:
		selected = {}
	var rect := _bin_rect(bin_i)
	var target := Vector2(rect.get_center().x, rect.position.y + 54.0)
	flying.append({"kind": kind, "variant": int(f["variant"]),
		"p": start, "target": target, "t": 0.0})
	if kind == bin_i:
		combo += 1
		best_combo = maxi(best_combo, combo)
		sorted_count += 1
		bin_count[bin_i] = int(bin_count[bin_i]) + 1
		bin_flash[bin_i] = 0.5
		var pts := 50 + mini(combo - 1, 10) * 5
		add_score(pts, Vector2(target.x, rect.position.y - 26.0), accent())
		if combo > 0 and combo % 6 == 0:
			popup(Vector2(720.0 / 2.0, 764.0), "Combo x%d!" % combo, accent2())
			sfx("success", 1.15)
		else:
			sfx("collect", 0.95 + mini(combo, 10) * 0.04)
		buzz(16)
		if sorted_count >= goal and state == ST_PLAYING:
			var bonus := (3 - strikes) * 150 + best_combo * 10
			add_score(bonus, Vector2(720.0 / 2.0, 764.0), accent2())
			game_over(true, "Shift target sorted: %d items, best combo x%d. Bonus +%d." % [
				sorted_count, best_combo, bonus])
	else:
		bin_bad[bin_i] = 0.7
		add_score(-25, Vector2(target.x, rect.position.y - 26.0), Color(1.0, 0.45, 0.40))
		_strike("Contaminated %s bin!" % BIN_NAMES[bin_i].to_lower())

func _strike(text: String) -> void:
	strikes += 1
	combo = 0
	do_shake(9.0)
	buzz(70)
	popup(Vector2(720.0 / 2.0, 764.0), "✕ " + text, Color(1.0, 0.50, 0.44))
	sfx("fail", 1.0)
	if strikes >= 3 and state == ST_PLAYING:
		game_over(false, "Three strikes — the yard closes. Sorted %d of %d." % [sorted_count, goal])

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	for i in 4:
		bin_flash[i] = maxf(0.0, float(bin_flash[i]) - delta)
		bin_bad[i] = maxf(0.0, float(bin_bad[i]) - delta)
	var spd := _speed()
	belt_offset = fmod(belt_offset + spd * delta, 64.0)
	# keep the belt fed, with a fair gap between items
	var leftmost := 9999.0
	for f in items:
		leftmost = minf(leftmost, float(f["x"]))
	if items.is_empty() or leftmost > spawn_gap - 60.0:
		_spawn_item(-60.0)
	var i := items.size() - 1
	while i >= 0:
		var f: Dictionary = items[i]
		if f != drag_item:
			f["x"] = float(f["x"]) + spd * delta
		if float(f["x"]) > BELT_END - 150.0 and not bool(f["warn"]):
			f["warn"] = true
			sfx("bounce", 1.5)
		if float(f["x"]) >= BELT_END + 26.0 and state == ST_PLAYING:
			if selected == f:
				selected = {}
			if drag_item == f:
				drag_item = {}
			items.remove_at(i)
			falling.append({"kind": int(f["kind"]), "variant": int(f["variant"]),
				"p": Vector2(BELT_END + 26.0, BELT_Y - 52.0),
				"v": Vector2(spd * 0.55, -40.0), "rot": 0.0,
				"vr": rng.randf_range(2.4, 4.2)})
			_strike("Lost off the belt end!")
		i -= 1
	i = flying.size() - 1
	while i >= 0:
		var fl: Dictionary = flying[i]
		fl["t"] = float(fl["t"]) + delta * 3.2
		if float(fl["t"]) >= 1.0:
			burst(fl["target"], accent(), 12, 220.0)
			flying.remove_at(i)
		i -= 1
	i = falling.size() - 1
	while i >= 0:
		var fa: Dictionary = falling[i]
		fa["v"] = (fa["v"] as Vector2) + Vector2(0, 900.0) * delta
		fa["p"] = (fa["p"] as Vector2) + (fa["v"] as Vector2) * delta
		fa["rot"] = float(fa["rot"]) + float(fa["vr"]) * delta
		if (fa["p"] as Vector2).y > 820.0:
			burst(fa["p"], Color(0.75, 0.72, 0.65), 10, 180.0)
			falling.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Lv%d %d/%d ✕%d/3" % [level, sorted_count, goal, strikes]

# ---------------------------------------------------------------- drawing
func _draw_item(c: Control, kind: int, variant: int, center: Vector2, sc: float, rot: float = 0.0) -> void:
	# shadow
	c.draw_circle(center + Vector2(3, 46.0 * sc), 30.0 * sc, Color(0, 0, 0, 0.22))
	var cs := cos(rot)
	var sn := sin(rot)
	var xf := func(p: Vector2) -> Vector2:
		return center + Vector2(p.x * cs - p.y * sn, p.x * sn + p.y * cs) * sc
	match kind:
		0:  # glass: bottle or jar
			var colr := Color(0.20, 0.72, 0.45)
			var lite := Color(0.55, 0.92, 0.68)
			if variant == 0:
				var pts := PackedVector2Array()
				for p in [Vector2(-11, -52), Vector2(11, -52), Vector2(11, -34),
						Vector2(24, -14), Vector2(24, 44), Vector2(-24, 44),
						Vector2(-24, -14), Vector2(-11, -34)]:
					pts.append(xf.call(p))
				c.draw_polygon(pts, PackedColorArray([colr]))
				c.draw_rect(Rect2(xf.call(Vector2(-13, -60)), Vector2(26, 10) * sc), Color(0.85, 0.68, 0.25))
				rrect(c, Rect2(xf.call(Vector2(-17, -2)), Vector2(34, 30) * sc), 5, Color(0.97, 0.99, 0.94))
				c.draw_line(xf.call(Vector2(-15, -30)), xf.call(Vector2(-15, 36)), lite, 6.0 * sc, true)
			else:
				rrect(c, Rect2(xf.call(Vector2(-27, -34)), Vector2(54, 78) * sc), 12, colr, Color(0.10, 0.45, 0.27), 3)
				c.draw_rect(Rect2(xf.call(Vector2(-29, -46)), Vector2(58, 14) * sc), Color(0.85, 0.68, 0.25))
				c.draw_line(xf.call(Vector2(-16, -22)), xf.call(Vector2(-16, 32)), lite, 7.0 * sc, true)
				c.draw_circle(xf.call(Vector2(8, 16)), 9.0 * sc, Color(0.90, 0.35, 0.30))
		1:  # metal: drinks can or tin
			var colr2 := Color(0.62, 0.70, 0.79)
			var dark := Color(0.38, 0.46, 0.56)
			if variant == 0:
				rrect(c, Rect2(xf.call(Vector2(-24, -46)), Vector2(48, 90) * sc), 9, colr2, dark, 3)
				c.draw_rect(Rect2(xf.call(Vector2(-24, -14)), Vector2(48, 34) * sc), Color(0.85, 0.30, 0.26))
				c.draw_circle(xf.call(Vector2(0, 3)), 11.0 * sc, Color(1, 1, 1, 0.9))
				c.draw_line(xf.call(Vector2(-24, -46)), xf.call(Vector2(24, -46)), dark, 5.0 * sc, true)
				c.draw_line(xf.call(Vector2(-14, -40)), xf.call(Vector2(-14, 38)), Color(1, 1, 1, 0.55), 6.0 * sc, true)
			else:
				rrect(c, Rect2(xf.call(Vector2(-30, -36)), Vector2(60, 80) * sc), 8, colr2, dark, 3)
				for k in 3:
					var ly := -18.0 + float(k) * 22.0
					c.draw_line(xf.call(Vector2(-30, ly)), xf.call(Vector2(30, ly)), dark, 4.0 * sc, true)
				rrect(c, Rect2(xf.call(Vector2(-30, -6)), Vector2(60, 26) * sc), 4, Color(0.98, 0.80, 0.30))
				c.draw_line(xf.call(Vector2(-18, -30)), xf.call(Vector2(-18, 38)), Color(1, 1, 1, 0.5), 6.0 * sc, true)
		2:  # paper: newspaper bundle or cardboard box
			if variant == 0:
				rrect(c, Rect2(xf.call(Vector2(-34, -30)), Vector2(68, 74) * sc), 6,
					Color(0.96, 0.95, 0.90), Color(0.62, 0.62, 0.66), 3)
				c.draw_rect(Rect2(xf.call(Vector2(-34, -30)), Vector2(68, 18) * sc), Color(0.16, 0.42, 0.85))
				for k in 4:
					var ly2 := 2.0 + float(k) * 11.0
					c.draw_line(xf.call(Vector2(-26, ly2)), xf.call(Vector2(26 - float(k % 2) * 12.0, ly2)),
						Color(0.55, 0.57, 0.62), 4.5 * sc, true)
				c.draw_line(xf.call(Vector2(0, -30)), xf.call(Vector2(0, 44)), Color(0.80, 0.30, 0.26), 5.0 * sc, true)
			else:
				rrect(c, Rect2(xf.call(Vector2(-36, -26)), Vector2(72, 70) * sc), 7,
					Color(0.78, 0.59, 0.37), Color(0.54, 0.39, 0.22), 3)
				c.draw_line(xf.call(Vector2(-36, -26)), xf.call(Vector2(0, -6)), Color(0.54, 0.39, 0.22), 4.0 * sc, true)
				c.draw_line(xf.call(Vector2(36, -26)), xf.call(Vector2(0, -6)), Color(0.54, 0.39, 0.22), 4.0 * sc, true)
				c.draw_rect(Rect2(xf.call(Vector2(-7, -26)), Vector2(14, 70) * sc), Color(0.92, 0.80, 0.55, 0.9))
				# up arrows
				for sx in [-20.0, 20.0]:
					c.draw_line(xf.call(Vector2(sx, 30)), xf.call(Vector2(sx, 8)), Color(0.45, 0.32, 0.18), 5.0 * sc, true)
					c.draw_polyline(PackedVector2Array([xf.call(Vector2(sx - 7, 16)),
						xf.call(Vector2(sx, 5)), xf.call(Vector2(sx + 7, 16))]),
						Color(0.45, 0.32, 0.18), 5.0 * sc, true)
		3:  # plastic: bottle or tub
			var colr3 := Color(0.98, 0.62, 0.16)
			var lite3 := Color(1.0, 0.82, 0.45)
			if variant == 0:
				var pts3 := PackedVector2Array()
				for p in [Vector2(-9, -46), Vector2(9, -46), Vector2(9, -32),
						Vector2(23, -12), Vector2(23, 44), Vector2(-23, 44),
						Vector2(-23, -12), Vector2(-9, -32)]:
					pts3.append(xf.call(p))
				c.draw_polygon(pts3, PackedColorArray([colr3]))
				c.draw_rect(Rect2(xf.call(Vector2(-11, -56)), Vector2(22, 11) * sc), Color(0.16, 0.42, 0.85))
				for k in 3:
					var ly3 := -2.0 + float(k) * 15.0
					c.draw_line(xf.call(Vector2(-23, ly3)), xf.call(Vector2(23, ly3)), lite3, 5.0 * sc, true)
				c.draw_line(xf.call(Vector2(-14, -26)), xf.call(Vector2(-14, 38)), Color(1, 1, 1, 0.6), 6.0 * sc, true)
			else:
				var pts4 := PackedVector2Array()
				for p in [Vector2(-32, -28), Vector2(32, -28), Vector2(25, 44), Vector2(-25, 44)]:
					pts4.append(xf.call(p))
				c.draw_polygon(pts4, PackedColorArray([colr3]))
				c.draw_rect(Rect2(xf.call(Vector2(-35, -40)), Vector2(70, 14) * sc), Color(0.85, 0.48, 0.10))
				rrect(c, Rect2(xf.call(Vector2(-19, -8)), Vector2(38, 30) * sc), 6, Color(0.99, 0.97, 0.92))
				c.draw_circle(xf.call(Vector2(0, 7)), 8.0 * sc, Color(0.85, 0.30, 0.26))
	# colour band under every item, matching its bin
	var band := Rect2(center + Vector2(-26, 50) * sc, Vector2(52, 10) * sc)
	rrect(c, band, 5, bin_cols[kind], Color(1, 1, 1, 0.8), 2)

func _draw_bin_icon(c: Control, kind: int, center: Vector2) -> void:
	# small white glyph above the label: bottle / can / sheet / jug
	match kind:
		0:
			var pts := PackedVector2Array([center + Vector2(-7, -34), center + Vector2(7, -34),
				center + Vector2(7, -20), center + Vector2(17, -4), center + Vector2(17, 30),
				center + Vector2(-17, 30), center + Vector2(-17, -4), center + Vector2(-7, -20)])
			c.draw_polyline(pts + PackedVector2Array([pts[0]]), Color.WHITE, 5.0, true)
		1:
			rrect(c, Rect2(center + Vector2(-16, -32), Vector2(32, 62)), 7,
				Color(1, 1, 1, 0.18), Color.WHITE, 5)
			c.draw_line(center + Vector2(-16, -12), center + Vector2(16, -12), Color.WHITE, 4.0, true)
			c.draw_line(center + Vector2(-16, 12), center + Vector2(16, 12), Color.WHITE, 4.0, true)
		2:
			rrect(c, Rect2(center + Vector2(-22, -30), Vector2(44, 60)), 5,
				Color(1, 1, 1, 0.18), Color.WHITE, 5)
			for k in 3:
				var ly := -12.0 + float(k) * 15.0
				c.draw_line(center + Vector2(-14, ly), center + Vector2(14, ly), Color.WHITE, 4.5, true)
		3:
			var pts2 := PackedVector2Array([center + Vector2(-20, -24), center + Vector2(14, -24),
				center + Vector2(20, 30), center + Vector2(-14, 30)])
			c.draw_polyline(pts2 + PackedVector2Array([pts2[0]]), Color.WHITE, 5.0, true)
			c.draw_line(center + Vector2(14, -24), center + Vector2(24, -34), Color.WHITE, 6.0, true)
			c.draw_circle(center + Vector2(26, -36), 6.0, Color.WHITE)

func _draw_bin(c: Control, i: int) -> void:
	var rect := _bin_rect(i)
	var colr: Color = bin_cols[i]
	# trapezoid body
	var body := PackedVector2Array([
		rect.position + Vector2(4, 34), rect.position + Vector2(rect.size.x - 4, 34),
		rect.position + Vector2(rect.size.x - 16, rect.size.y),
		rect.position + Vector2(16, rect.size.y)])
	c.draw_polygon(body, PackedColorArray([colr.darkened(0.12)]))
	c.draw_polyline(body + PackedVector2Array([body[0]]), colr.darkened(0.38), 4.0, true)
	# rim + dark mouth
	rrect(c, Rect2(rect.position + Vector2(-4, 8), Vector2(rect.size.x + 8, 34)), 12,
		colr, colr.darkened(0.38), 3)
	rrect(c, Rect2(rect.position + Vector2(12, 15), Vector2(rect.size.x - 24, 20)), 9,
		Color(0.05, 0.08, 0.07))
	# ribs
	for k in 3:
		var rx := rect.position.x + rect.size.x * (0.28 + 0.22 * float(k))
		c.draw_line(Vector2(rx, rect.position.y + 52), Vector2(rx - 4, rect.position.y + rect.size.y - 16),
			Color(0, 0, 0, 0.16), 6.0, true)
	_draw_bin_icon(c, i, rect.get_center() + Vector2(0, -34))
	dtext(c, BIN_NAMES[i], rect.get_center() + Vector2(0, 34), 30, Color.WHITE)
	# count pill
	var pill := Rect2(rect.get_center() + Vector2(-34, 58), Vector2(68, 34))
	rrect(c, pill, 17, Color(0, 0, 0, 0.38))
	dtext(c, "×%d" % int(bin_count[i]), pill.get_center(), 26, Color.WHITE)
	var flash := float(bin_flash[i])
	if flash > 0.0:
		rrect(c, rect, 18, Color(0.45, 1.0, 0.55, flash * 0.55))
	var bad := float(bin_bad[i])
	if bad > 0.0:
		rrect(c, rect, 18, Color(0.95, 0.25, 0.20, bad * 0.55))
		dtext(c, "✕", rect.get_center() + Vector2(0, -34), 64, Color.WHITE)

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
	if ox() > 0.0 or oy() > 0.0:
		# stretch background band to the screen edges
		c.draw_line(Vector2(0, 262 + oy()), Vector2(W(), 262 + oy()), Color(1, 1, 1, 0.14), 6.0, true)
		c.draw_line(Vector2(0, 298 + oy()), Vector2(W(), 298 + oy()), Color(1, 1, 1, 0.14), 6.0, true)
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 720.0
	# yard backdrop: fence + sorted piles
	for k in 9:
		var fx := 30.0 + float(k) * 82.0
		c.draw_line(Vector2(fx, 238), Vector2(fx, 318), Color(1, 1, 1, 0.14), 7.0, true)
	c.draw_line(Vector2(0, 262), Vector2(w, 262), Color(1, 1, 1, 0.14), 6.0, true)
	c.draw_line(Vector2(0, 298), Vector2(w, 298), Color(1, 1, 1, 0.14), 6.0, true)
	for pile in [[90.0, Color(0.20, 0.72, 0.45)], [630.0, Color(0.98, 0.62, 0.16)]]:
		var px: float = pile[0]
		var pcol: Color = pile[1]
		for k in 5:
			c.draw_circle(Vector2(px + float(k % 3 - 1) * 26.0, 322.0 - float(k / 3) * 24.0),
				17.0, pcol.darkened(0.15 + 0.08 * float(k)))
	# shift progress + strikes
	var bar := Rect2(40, 112, w - 80, 32)
	rrect(c, bar, 16, Color(0, 0, 0, 0.30))
	var frac := clampf(float(sorted_count) / float(maxi(goal, 1)), 0.0, 1.0)
	if frac > 0.0:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 16, accent())
	dtext(c, "Shift sorted %d / %d" % [sorted_count, goal], bar.get_center(), 27, Color.WHITE)
	for i in 3:
		var sp := Vector2(w / 2.0 + (i - 1) * 56.0, 176)
		dtext(c, "✕" if i < strikes else "○", sp, 34,
			Color(1.0, 0.45, 0.40) if i < strikes else Color(1, 1, 1, 0.55))
	var spd_x := _speed() / 58.0
	dtext(c, "Belt speed ×%.1f" % spd_x, Vector2(w / 2.0, 216), 26,
		Color(1, 0.55, 0.45) if spd_x > 1.9 else Color(1, 1, 1, 0.85), false)
	# conveyor: frame, belt, rollers, chevrons, danger end
	var belt := Rect2(6, BELT_Y - 6, w - 12, 64)
	rrect(c, Rect2(belt.position + Vector2(0, 12), belt.size), 18, Color(0, 0, 0, 0.30))
	rrect(c, belt, 18, Color(0.16, 0.18, 0.20), Color(0.45, 0.52, 0.58), 4)
	var danger := Rect2(BELT_END - 130, belt.position.y + 5, 130, belt.size.y - 10)
	c.draw_rect(danger, Color(0.85, 0.25, 0.20, 0.35))
	var cx := -64.0 + belt_offset
	while cx < w + 40.0:
		c.draw_polyline(PackedVector2Array([Vector2(cx, belt.position.y + 14),
			Vector2(cx + 26, belt.get_center().y), Vector2(cx, belt.position.y + belt.size.y - 14)]),
			Color(1, 1, 1, 0.20), 8.0, true)
		cx += 64.0
	for k in 8:
		var rx2 := 52.0 + float(k) * 88.0
		c.draw_circle(Vector2(rx2, BELT_Y + 74), 17.0, Color(0.35, 0.40, 0.46))
		c.draw_circle(Vector2(rx2, BELT_Y + 74), 7.0, Color(0.62, 0.68, 0.74))
		var ra := belt_offset * 0.06 + float(k)
		c.draw_line(Vector2(rx2, BELT_Y + 74),
			Vector2(rx2, BELT_Y + 74) + Vector2(cos(ra), sin(ra)) * 14.0,
			Color(0.62, 0.68, 0.74), 4.0, true)
	c.draw_line(Vector2(20, BELT_Y + 96), Vector2(w - 20, BELT_Y + 96), Color(0.28, 0.33, 0.38), 12.0, true)
	for lx in [70.0, 360.0, 650.0]:
		c.draw_line(Vector2(lx, BELT_Y + 96), Vector2(lx - 16, BELT_Y + 150), Color(0.28, 0.33, 0.38), 12.0, true)
		c.draw_line(Vector2(lx, BELT_Y + 96), Vector2(lx + 16, BELT_Y + 150), Color(0.28, 0.33, 0.38), 12.0, true)
	# drop chute at the end
	rrect(c, Rect2(604, BELT_Y + 100, 110, 80), 14, Color(0.30, 0.16, 0.14),
		Color(0.85, 0.35, 0.28), 3)
	dtext(c, "LOST", Vector2(659, BELT_Y + 130), 27, Color(1.0, 0.62, 0.55))
	dtext(c, "▼", Vector2(659, BELT_Y + 158), 30, Color(1.0, 0.62, 0.55))
	dtext(c, "IN →", Vector2(58, BELT_Y - 118), 26, Color(1, 1, 1, 0.8))
	# items on the belt
	for f in items:
		if f == drag_item:
			continue
		var p := _item_pos(f)
		if f == selected:
			c.draw_arc(p, 68.0, 0, TAU, 44, Color(1, 1, 1, 0.95), 5.0, true)
		elif float(f["x"]) > BELT_END - 150.0:
			var pulse := 62.0 + sin(time_alive * 10.0) * 6.0
			c.draw_arc(p, pulse, 0, TAU, 40, Color(1.0, 0.40, 0.34, 0.9), 5.0, true)
		_draw_item(c, int(f["kind"]), int(f["variant"]), p, 1.0)
	if not drag_item.is_empty() and items.has(drag_item):
		_draw_item(c, int(drag_item["kind"]), int(drag_item["variant"]),
			drag_pos + Vector2(0, -40), 1.14)
	for fl in flying:
		var t := float(fl["t"])
		var p2: Vector2 = (fl["p"] as Vector2).lerp(fl["target"], t)
		p2.y -= sin(t * PI) * 90.0
		_draw_item(c, int(fl["kind"]), int(fl["variant"]), p2, 1.0 - t * 0.35)
	for fa in falling:
		_draw_item(c, int(fa["kind"]), int(fa["variant"]), fa["p"], 0.95, float(fa["rot"]))
	# message pill, clear of belt and bins
	var line := msg if msg_t > 0.0 else ("Combo x%d — keep going!" % combo \
		if combo >= 3 else "Tap an item, then tap its bin")
	var pill_w := 480.0
	rrect(c, Rect2(w / 2.0 - pill_w / 2.0, 614, pill_w, 52), 26, Color(0, 0, 0, 0.42))
	dtext(c, line, Vector2(w / 2.0, 640), 27,
		Color(1.0, 0.62, 0.55) if msg_t > 0.0 else Color.WHITE, msg_t > 0.0)
	# bins
	for i in 4:
		_draw_bin(c, i)
	dtext(c, "Wrong bin or belt end = strike", Vector2(w / 2.0, 1128), 26,
		Color(1, 1, 1, 0.85), false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	if bot_t % 14 != 0 or items.is_empty():
		return
	# Competent sorter: always rescue the item nearest the belt end first,
	# using the same tap-item-then-tap-bin path a player uses.
	var best: Dictionary = {}
	var best_x := -9999.0
	for f in items:
		if float(f["x"]) > best_x:
			best_x = float(f["x"])
			best = f
	if best.is_empty():
		return
	var p := _item_pos(best)
	press(_scene_off() + (p))
	release(_scene_off() + (p))
	press(_scene_off() + (_bin_rect(int(best["kind"])).get_center()))

# Menu motif (extracted verbatim from core draw_menu_art, "recyclingyard" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
	# conveyor with bottle, can and paper over four colour bins,
	# recycle arrows turning above the belt
	var rys_spin: float = time_alive * 0.9
	for rys_k in 3:
		var rys_a0: float = rys_spin + float(rys_k) * TAU / 3.0
		var rys_arc_c := center + Vector2(0, -104)
		c.draw_arc(rys_arc_c, 40.0, rys_a0, rys_a0 + 1.55, 24,
			Color(0.31, 0.88, 0.54), 11.0, true)
		var rys_tip := rys_arc_c + Vector2(cos(rys_a0 + 1.55),
			sin(rys_a0 + 1.55)) * 40.0
		var rys_tan := Vector2(-sin(rys_a0 + 1.55), cos(rys_a0 + 1.55))
		var rys_rad := Vector2(cos(rys_a0 + 1.55), sin(rys_a0 + 1.55))
		c.draw_polygon(PackedVector2Array([
			rys_tip + rys_tan * 17.0,
			rys_tip + rys_rad * 13.0 - rys_tan * 6.0,
			rys_tip - rys_rad * 13.0 - rys_tan * 6.0]),
			PackedColorArray([Color(0.31, 0.88, 0.54)]))
	# belt
	var rys_belt := Rect2(center + Vector2(-172, -6), Vector2(344, 42))
	rrect(c, Rect2(rys_belt.position + Vector2(0, 8), rys_belt.size), 16,
		Color(0, 0, 0, 0.30))
	rrect(c, rys_belt, 16, Color(0.16, 0.18, 0.20), Color(0.45, 0.52, 0.58), 4)
	var rys_off: float = fmod(time_alive * 90.0, 56.0)
	var rys_cx: float = center.x - 196.0 + rys_off
	while rys_cx < center.x + 180.0:
		c.draw_polyline(PackedVector2Array([
			Vector2(rys_cx, rys_belt.position.y + 9),
			Vector2(rys_cx + 20, rys_belt.get_center().y),
			Vector2(rys_cx, rys_belt.position.y + 33)]),
			Color(1, 1, 1, 0.22), 7.0, true)
		rys_cx += 56.0
	for rys_k in 5:
		var rys_rx: float = center.x - 132.0 + float(rys_k) * 66.0
		c.draw_circle(Vector2(rys_rx, center.y + 52), 13.0,
			Color(0.35, 0.40, 0.46))
		c.draw_circle(Vector2(rys_rx, center.y + 52), 5.5,
			Color(0.62, 0.68, 0.74))
	# glass bottle (left)
	var rys_b1 := center + Vector2(-108, -8 + bob * 0.4)
	c.draw_polygon(PackedVector2Array([
		rys_b1 + Vector2(-9, -58), rys_b1 + Vector2(9, -58),
		rys_b1 + Vector2(9, -40), rys_b1 + Vector2(22, -18),
		rys_b1 + Vector2(22, 0), rys_b1 + Vector2(-22, 0),
		rys_b1 + Vector2(-22, -18), rys_b1 + Vector2(-9, -40)]),
		PackedColorArray([Color(0.20, 0.72, 0.45)]))
	c.draw_rect(Rect2(rys_b1 + Vector2(-11, -66), Vector2(22, 9)),
		Color(0.85, 0.68, 0.25))
	rrect(c, Rect2(rys_b1 + Vector2(-15, -26), Vector2(30, 20)), 4,
		Color(0.97, 0.99, 0.94))
	# metal can (centre)
	var rys_b2 := center + Vector2(0, -8 - bob * 0.3)
	rrect(c, Rect2(rys_b2 + Vector2(-23, -52), Vector2(46, 52)), 8,
		Color(0.62, 0.70, 0.79), Color(0.38, 0.46, 0.56), 3)
	c.draw_rect(Rect2(rys_b2 + Vector2(-23, -36), Vector2(46, 22)),
		Color(0.85, 0.30, 0.26))
	c.draw_circle(rys_b2 + Vector2(0, -25), 8.0, Color(1, 1, 1, 0.9))
	c.draw_line(rys_b2 + Vector2(-13, -46), rys_b2 + Vector2(-13, -6),
		Color(1, 1, 1, 0.55), 6.0, true)
	# paper sheet (right)
	var rys_b3 := center + Vector2(108, -8 + bob * 0.4)
	rrect(c, Rect2(rys_b3 + Vector2(-30, -50), Vector2(60, 50)), 5,
		Color(0.96, 0.95, 0.90), Color(0.62, 0.62, 0.66), 3)
	c.draw_rect(Rect2(rys_b3 + Vector2(-30, -50), Vector2(60, 15)),
		Color(0.16, 0.42, 0.85))
	for rys_k in 3:
		var rys_ly: float = -24.0 + float(rys_k) * 11.0
		c.draw_line(rys_b3 + Vector2(-21, rys_ly),
			rys_b3 + Vector2(21 - float(rys_k % 2) * 10.0, rys_ly),
			Color(0.55, 0.57, 0.62), 4.5, true)
	# four bins under the belt
	var rys_bin_cols: Array = [Color(0.13, 0.62, 0.38),
		Color(0.42, 0.50, 0.60), Color(0.16, 0.42, 0.85),
		Color(0.92, 0.52, 0.10)]
	for rys_i in 4:
		var rys_bc := center + Vector2(-126.0 + float(rys_i) * 84.0, 104)
		var rys_col: Color = rys_bin_cols[rys_i]
		c.draw_polygon(PackedVector2Array([
			rys_bc + Vector2(-34, -26), rys_bc + Vector2(34, -26),
			rys_bc + Vector2(27, 34), rys_bc + Vector2(-27, 34)]),
			PackedColorArray([rys_col.darkened(0.10)]))
		rrect(c, Rect2(rys_bc + Vector2(-38, -38), Vector2(76, 18)), 8,
			rys_col, rys_col.darkened(0.38), 3)
		rrect(c, Rect2(rys_bc + Vector2(-26, -34), Vector2(52, 10)), 5,
			Color(0.05, 0.08, 0.07))
		c.draw_circle(rys_bc + Vector2(0, 4), 11.0, Color(1, 1, 1, 0.9))
		c.draw_circle(rys_bc + Vector2(0, 4), 5.5, rys_col)
