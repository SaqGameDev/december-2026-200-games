# Cliffside Archery Trial — drag-aim archery along a sea cliff where
# thermal updraft columns lift the arrow. A gust meter (with a short
# forecast ribbon) rises and falls while you aim: the stronger the gust,
# the lower you must aim, or time the release for a lull. Targets sit on
# rock ledges at varied heights; riding a strong thermal into the target
# earns a bonus. 10 arrows per trial, score target to advance.
extends "res://scripts/core.gd"

var arrows_left: int = 10
var target_pos := Vector2.ZERO
var target_r: float = 86.0
var arrow: Dictionary = {}      # flying {p, v}
var stuck: Array = []           # {off: Vector2, ang: float} in current target
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var streak: int = 0
var bullseyes: int = 0
var clock: float = 0.0          # own clock so gust timing is simulatable
var phase1: float = 0.0
var phase2: float = 0.0
var bands: Array = []           # {x0, x1, str} thermal columns
var thermal_strong_t: float = 0.0  # time in a band while gust was strong
var resolve_t: float = 0.0      # pause showing the stuck arrow / splash
var msg: String = ""
var msg_t: float = 0.0

const GRAV := 600.0
const SEA_Y := 656.0

func game_config() -> Dictionary:
	return {
		"title": "Cliffside Archery Trial",
		"subtitle": "Ride the updraft. Aim low, loose true.",
		"howto": "Press anywhere and drag back to aim — further drag means more power — then release to loose. The dotted guide only shows the first part of the flight.\n\nThermal columns along the cliff face lift your arrow as it crosses them. The UPDRAFT meter rises and falls while you aim, and the little ribbon forecasts the next gusts: the stronger the gust, the lower you must aim — or wait for a lull and shoot flat.\n\nTargets wait on rock ledges at different heights. Gold centre scores 100, outer rings less; inner-ring streaks multiply your score, and riding a strong thermal pays a bonus. 10 arrows per trial; beat the score target to advance. Later trials add a third thermal and stronger gusts.",
		"hint": "Drag back, release — aim low in gusts",
		"motif": "cliffarchery",
		"has_levels": true,
		"bg_top": Color(0.56, 0.82, 0.91), "bg_bot": Color(0.97, 0.85, 0.63),
		"accent": Color(0.89, 0.34, 0.18), "accent2": Color(0.18, 0.49, 0.42),
		"panel": Color(0.23, 0.30, 0.38, 0.94),
	}

func _bow() -> Vector2:
	return Vector2(228.0, 438.0)

func _max_up() -> float:
	return minf(2050.0 + float(level) * 110.0, 2850.0)

func gust_at(t: float) -> float:
	# 0..1 updraft strength; smooth swells with faster flutter on top
	var g := 0.52 + 0.34 * sin(t * 0.85 + phase1) \
		+ 0.22 * sin(t * 2.17 + phase2) \
		+ 0.10 * sin(t * 4.31 + phase1 * 2.0)
	return clampf(g, 0.0, 1.0)

func _updraft_accel(p: Vector2, t: float) -> float:
	# upward acceleration at a point; bands fade at their edges
	var total := 0.0
	for b in bands:
		var x0 := float(b["x0"])
		var x1 := float(b["x1"])
		if p.x > x0 and p.x < x1 and p.y < SEA_Y:
			var u := (p.x - x0) / (x1 - x0)
			total += _max_up() * gust_at(t) * float(b["str"]) * sin(PI * u)
	return total

func reset_game() -> void:
	arrows_left = 10
	streak = 0
	bullseyes = 0
	clock = 0.0
	msg = ""
	msg_t = 0.0
	resolve_t = 0.0
	arrow.clear()
	stuck.clear()
	phase1 = float(level) * 1.73 + 0.6
	phase2 = float(level) * 2.91 + 2.2
	# thermal columns fixed for the trial so they can be learned;
	# only the gust strength keeps changing
	bands.clear()
	var w := W()
	if level >= 4:
		bands.append({"x0": w * 0.315, "x1": w * 0.445, "str": 0.9})
		bands.append({"x0": w * 0.475, "x1": w * 0.600, "str": 1.0})
		bands.append({"x0": w * 0.625, "x1": w * 0.735, "str": 0.85})
	else:
		bands.append({"x0": w * 0.335, "x1": w * 0.495, "str": 0.95})
		bands.append({"x0": w * 0.545, "x1": w * 0.700, "str": 1.0})
	_new_target()

func _new_target() -> void:
	stuck.clear()
	target_r = maxf(58.0, 92.0 - float(level) * 3.0)
	target_pos = Vector2(W() * rng.randf_range(0.63, 0.755),
		rng.randf_range(225.0, 468.0))

func _need() -> int:
	# Patch9 fresh-eyes: cap the need (was unbounded; L25 needed 1445,
	# avg 144/arrow, while target size/gusts already cap by L8).
	return 320 + mini(level, 12) * 45

func press(pos: Vector2) -> void:
	if not arrow.is_empty() or arrows_left <= 0 or resolve_t > 0.0:
		return
	aiming = true
	aim_from = pos
	aim_to = pos
func drag(pos: Vector2, _rel: Vector2) -> void:
	if aiming:
		aim_to = pos
func release(_pos: Vector2) -> void:
	if not aiming:
		return
	aiming = false
	var pull := aim_from - aim_to
	if pull.length() < 26.0:
		return
	var power := clampf(pull.length() * 5.2, 300.0, 1550.0)
	var dirv := pull.normalized()
	if dirv.x < 0.20:
		dirv.x = 0.20
		dirv = dirv.normalized()
	arrow = {"p": _bow() + dirv * 42.0, "v": dirv * power,
		"best_d": 1e9, "best_p": Vector2.ZERO, "best_v": Vector2.ZERO}
	arrows_left -= 1
	thermal_strong_t = 0.0
	_update_hud()
	sfx("shoot", 0.8)
	buzz(14)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	if resolve_t > 0.0:
		resolve_t -= delta
		clock += delta
		if resolve_t <= 0.0:
			_after_shot()
		return
	if arrow.is_empty():
		clock += delta
		return
	# fixed substeps so flight matches the bot's simulation
	var rem := delta
	while rem > 0.0 and not arrow.is_empty():
		var dt := minf(rem, 1.0 / 240.0)
		rem -= dt
		clock += dt
		var p: Vector2 = arrow["p"]
		var v: Vector2 = arrow["v"]
		var up := _updraft_accel(p, clock)
		if up > 0.0 and gust_at(clock) > 0.62:
			thermal_strong_t += dt
		v.y += (GRAV - up) * dt
		p += v * dt
		arrow["p"] = p
		arrow["v"] = v
		# score by closest approach to the centre, so the ring the
		# arrow actually passes through is the ring it scores
		var d_now := p.distance_to(target_pos)
		if d_now < float(arrow["best_d"]):
			arrow["best_d"] = d_now
			arrow["best_p"] = p
			arrow["best_v"] = v
		elif float(arrow["best_d"]) <= target_r and d_now > float(arrow["best_d"]) + 3.0:
			_score_hit(arrow["best_p"], arrow["best_v"])
			arrow.clear()
			resolve_t = 0.95
			return
		# cliff face on the right
		if p.x > _cliff_x(p.y):
			_miss("Thud — into the cliff face!")
			burst(p, Color(0.62, 0.55, 0.48), 14, 200.0)
			sfx("hit", 0.6)
			arrow.clear()
			resolve_t = 0.8
			return
		# ledge shelf under the target
		if p.y > target_pos.y + target_r * 0.82 and p.y < target_pos.y + target_r * 0.82 + 40.0 \
				and p.x > target_pos.x - 96.0 and v.y > 0.0:
			_miss("Clattered onto the ledge!")
			burst(p, Color(0.66, 0.58, 0.50), 12, 190.0)
			sfx("hit", 0.7)
			arrow.clear()
			resolve_t = 0.8
			return
		if p.y >= SEA_Y:
			_miss("Splash — lost to the sea…")
			burst(Vector2(p.x, SEA_Y), Color(0.75, 0.92, 1.0), 20, 260.0)
			sfx("pop", 0.7)
			arrow.clear()
			resolve_t = 0.8
			return
		if p.x > W() + 60.0 or p.y < -160.0:
			_miss("Sailed clean over the cliff!")
			arrow.clear()
			resolve_t = 0.8
			return

func _cliff_x(y: float) -> float:
	return W() * 0.845 + sin(y * 0.011 + float(level) * 1.3) * 26.0

func _score_hit(p: Vector2, v: Vector2) -> void:
	var d := p.distance_to(target_pos)
	var frac := d / target_r
	var pts := 10
	var label := "Outer ring"
	if frac <= 0.18:
		pts = 100; label = "BULLSEYE!"
		bullseyes += 1
		streak += 1
	elif frac <= 0.38:
		pts = 60; label = "Inner gold"
		streak += 1
	elif frac <= 0.58:
		pts = 40; label = "Red ring"
	elif frac <= 0.78:
		pts = 25; label = "Blue ring"
	if frac > 0.38:
		streak = 0
	var mult := 1 + mini(streak, 4)
	var gained := pts * mult
	stuck.append({"off": p - target_pos, "ang": v.angle()})
	add_score(gained, target_pos + Vector2(0, -target_r - 34), Color(1, 0.88, 0.4))
	msg = "%s +%d%s" % [label, gained, " (streak x%d)" % mult if mult > 1 else ""]
	msg_t = 1.9
	burst(p, Color(1, 0.85, 0.4), 18, 260.0)
	sfx("hit", 1.0)
	if frac <= 0.18:
		sfx("success", 1.1)
		buzz(35)
	# riding a strong thermal into the target pays half again
	if thermal_strong_t > 0.07:
		var bonus := int(round(float(gained) * 0.5))
		add_score(bonus, target_pos + Vector2(0, target_r + 62), accent2().lightened(0.35))
		msg = "Thermal ride! +%d bonus" % bonus
		burst(target_pos, accent2().lightened(0.4), 16, 300.0)
		sfx("collect", 1.15)

func _miss(text: String) -> void:
	streak = 0
	msg = text
	msg_t = 1.7
	sfx("fail", 1.15)

func _after_shot() -> void:
	if arrows_left <= 0:
		if score >= _need():
			game_over(true, "Trial %d complete: %d points, %d bullseyes." % [level, score, bullseyes])
		else:
			game_over(false, "Scored %d — the trial needed %d. Bullseyes: %d." % [score, _need(), bullseyes])
	else:
		_new_target()

func hud_text() -> String:
	return "Trial %d  ➹%d" % [level, arrows_left]

# ---------------------------------------------------------------- drawing
func _draw_arrow(c: Control, p: Vector2, angle: float, colr: Color) -> void:
	var d := Vector2(cos(angle), sin(angle))
	var n := d.rotated(PI / 2.0)
	c.draw_line(p - d * 44, p + d * 30, Color(0.45, 0.30, 0.16), 5.0, true)
	c.draw_polygon(PackedVector2Array([p + d * 44, p + d * 26 + n * 7, p + d * 26 - n * 7]),
		PackedColorArray([Color(0.85, 0.88, 0.92)]))
	c.draw_polygon(PackedVector2Array([p - d * 44, p - d * 28 + n * 13, p - d * 20]),
		PackedColorArray([colr]))
	c.draw_polygon(PackedVector2Array([p - d * 44, p - d * 28 - n * 13, p - d * 20]),
		PackedColorArray([colr.lightened(0.25)]))

func _draw_pine(c: Control, base: Vector2, s: float) -> void:
	c.draw_line(base, base + Vector2(0, -26 * s), Color(0.40, 0.27, 0.16), 7.0 * s, true)
	for i in 3:
		var y := base.y - (18.0 + float(i) * 24.0) * s
		var half := (34.0 - float(i) * 8.0) * s
		c.draw_polygon(PackedVector2Array([Vector2(base.x - half, y),
			Vector2(base.x + half, y), Vector2(base.x, y - 38.0 * s)]),
			PackedColorArray([accent2().darkened(0.08 * float(i))]))

func draw_game(c: Control) -> void:
	var w := W(); var h := H()
	var gust := gust_at(clock)
	# sun + distant headland + sea
	c.draw_circle(Vector2(w * 0.30, 128), 46, Color(1.0, 0.90, 0.60, 0.95))
	c.draw_circle(Vector2(w * 0.30, 128), 70, Color(1.0, 0.90, 0.60, 0.28))
	c.draw_polygon(PackedVector2Array([Vector2(0, SEA_Y - 46), Vector2(w * 0.22, SEA_Y - 96),
		Vector2(w * 0.44, SEA_Y - 40), Vector2(w * 0.44, SEA_Y), Vector2(0, SEA_Y)]),
		PackedColorArray([Color(0.45, 0.62, 0.66, 0.55)]))
	c.draw_rect(Rect2(0, SEA_Y, w, h - SEA_Y), Color(0.16, 0.52, 0.66))
	for i in 9:
		var wy := SEA_Y + 12.0 + float(i % 3) * 16.0
		var wx := fmod(float(i) * 173.0 + clock * 26.0, w + 120.0) - 60.0
		c.draw_arc(Vector2(wx, wy), 26, 0.15, PI - 0.15, 14, Color(1, 1, 1, 0.5), 3.5, true)
	# thermal columns: translucent bands, rising chevrons, swirling leaves
	for bi in bands.size():
		var b: Dictionary = bands[bi]
		var x0 := float(b["x0"]); var x1 := float(b["x1"])
		var a := 0.07 + gust * 0.15
		c.draw_rect(Rect2(x0, 118, x1 - x0, SEA_Y - 118), Color(1, 1, 1, a))
		c.draw_line(Vector2(x0, 118), Vector2(x0, SEA_Y), Color(1, 1, 1, 0.35 + gust * 0.3), 3.0, true)
		c.draw_line(Vector2(x1, 118), Vector2(x1, SEA_Y), Color(1, 1, 1, 0.35 + gust * 0.3), 3.0, true)
		var speed := 90.0 + gust * 260.0
		for k in 6:
			var span := SEA_Y - 150.0
			var yy := SEA_Y - 24.0 - fmod(float(k) * span / 6.0 + clock * speed + float(bi) * 57.0, span)
			var cxm := (x0 + x1) / 2.0
			var cw := 26.0 + gust * 16.0
			var ca := 0.25 + gust * 0.55
			c.draw_polyline(PackedVector2Array([Vector2(cxm - cw, yy + 16),
				Vector2(cxm, yy - 14), Vector2(cxm + cw, yy + 16)]),
				Color(1, 1, 1, ca), 7.0, true)
		for k in 5:
			var lt := clock * (0.7 + gust * 1.3) + float(k) * 1.31 + float(bi) * 2.4
			var lx := (x0 + x1) / 2.0 + sin(lt * 2.2) * (x1 - x0) * 0.34
			var ly := SEA_Y - 30.0 - fmod(float(k) * 113.0 + clock * speed * 0.82, SEA_Y - 180.0)
			c.draw_circle(Vector2(lx, ly), 6.0, Color(0.45, 0.72, 0.36, 0.85))
			c.draw_circle(Vector2(lx + 5, ly - 3), 4.0, Color(0.60, 0.82, 0.42, 0.85))
	# right cliff face with strata
	var cliff := PackedVector2Array()
	for k in 15:
		var y := float(k) * h / 14.0
		cliff.append(Vector2(_cliff_x(y), y))
	cliff.append(Vector2(w, h))
	cliff.append(Vector2(w, 0))
	c.draw_polygon(cliff, PackedColorArray([Color(0.58, 0.47, 0.40)]))
	for k in 6:
		var y := 70.0 + float(k) * 108.0
		c.draw_line(Vector2(_cliff_x(y) + 6, y), Vector2(w, y + 22),
			Color(0.48, 0.38, 0.32, 0.8), 9.0, true)
	_draw_pine(c, Vector2(w - 66, 150), 1.15)
	_draw_pine(c, Vector2(w - 130, 196), 0.85)
	# ledge shelf + target
	var tp := target_pos
	var ledge_y := tp.y + target_r * 0.82
	c.draw_polygon(PackedVector2Array([Vector2(tp.x - 100, ledge_y + 6),
		Vector2(_cliff_x(ledge_y) + 30, ledge_y - 4),
		Vector2(_cliff_x(ledge_y + 44) + 30, ledge_y + 44),
		Vector2(tp.x - 76, ledge_y + 40)]),
		PackedColorArray([Color(0.52, 0.42, 0.36)]))
	c.draw_line(Vector2(tp.x - 100, ledge_y + 6), Vector2(_cliff_x(ledge_y) + 30, ledge_y - 4),
		Color(0.42, 0.66, 0.40), 8.0, true)
	c.draw_line(tp + Vector2(-30, target_r * 0.62), Vector2(tp.x - 46, ledge_y + 4),
		Color(0.45, 0.32, 0.20), 9.0, true)
	c.draw_line(tp + Vector2(30, target_r * 0.62), Vector2(tp.x + 46, ledge_y + 4),
		Color(0.45, 0.32, 0.20), 9.0, true)
	var rings: Array = [[1.0, Color(0.97, 0.96, 0.93)], [0.78, Color(0.25, 0.25, 0.30)],
		[0.58, Color(0.30, 0.55, 0.95)], [0.38, Color(0.92, 0.32, 0.34)], [0.18, Color(1.0, 0.82, 0.30)]]
	for ring in rings:
		c.draw_circle(tp, target_r * float(ring[0]), ring[1])
		c.draw_arc(tp, target_r * float(ring[0]), 0, TAU, 44, Color(0, 0, 0, 0.18), 2.0, true)
	for s in stuck:
		var off: Vector2 = s["off"]
		_draw_arrow(c, tp + off + Vector2(-18, 0), float(s["ang"]), accent2())
	# left promontory + archer
	c.draw_polygon(PackedVector2Array([Vector2(0, 512), Vector2(150, 500), Vector2(268, 522),
		Vector2(300, SEA_Y + 8), Vector2(240, h), Vector2(0, h)]),
		PackedColorArray([Color(0.56, 0.45, 0.38)]))
	c.draw_polyline(PackedVector2Array([Vector2(0, 512), Vector2(150, 500), Vector2(268, 522)]),
		Color(0.42, 0.66, 0.40), 12.0, true)
	_draw_pine(c, Vector2(58, 512), 1.0)
	var bow := _bow()
	c.draw_circle(bow + Vector2(-36, -64), 26, Color(0.98, 0.80, 0.64))
	c.draw_arc(bow + Vector2(-36, -72), 27, PI, TAU, 20, Color(0.30, 0.20, 0.14), 12.0, true)
	c.draw_line(bow + Vector2(-36, -40), bow + Vector2(-32, 44), accent2(), 26.0, true)
	c.draw_line(bow + Vector2(-32, 44), bow + Vector2(-56, 82), Color(0.32, 0.28, 0.42), 17.0, true)
	c.draw_line(bow + Vector2(-32, 44), bow + Vector2(-6, 82), Color(0.32, 0.28, 0.42), 17.0, true)
	c.draw_line(bow + Vector2(-36, -28), bow + Vector2(4, -4), Color(0.98, 0.80, 0.64), 15.0, true)
	var bow_pts := PackedVector2Array()
	for i in 17:
		var t := float(i) / 16.0
		var ang := lerpf(-1.25, 1.25, t)
		bow_pts.append(bow + Vector2(cos(ang) * 30.0, sin(ang) * 92.0))
	c.draw_polyline(bow_pts, Color(0.45, 0.28, 0.14), 8.0, true)
	var pull_back := Vector2.ZERO
	if aiming:
		pull_back = (aim_to - aim_from).limit_length(90.0)
	c.draw_line(bow_pts[0], bow + Vector2(-8, 0) + pull_back * 0.55, Color(1, 1, 1, 0.85), 2.5, true)
	c.draw_line(bow_pts[16], bow + Vector2(-8, 0) + pull_back * 0.55, Color(1, 1, 1, 0.85), 2.5, true)
	if arrow.is_empty() and arrows_left > 0 and resolve_t <= 0.0:
		var ang := 0.0
		if aiming:
			var pull := aim_from - aim_to
			if pull.length() > 8.0:
				ang = pull.angle()
		_draw_arrow(c, bow + Vector2(8, 0) + pull_back * 0.4, ang, accent())
	if aiming:
		var pull := aim_from - aim_to
		var power := clampf(pull.length() * 5.2, 300.0, 1550.0)
		var dirv := pull.normalized()
		# honest guide for the first half-second only — the thermal
		# does the rest, so read the meter before you loose
		var p := bow + dirv * 42.0
		var v := dirv * power
		for i in 11:
			var dt := 0.05
			v.y += (GRAV - _updraft_accel(p, clock + float(i) * dt)) * dt
			p += v * dt
			c.draw_circle(p, 6.0 - float(i) * 0.35, Color(1, 1, 1, 0.8 - float(i) * 0.055))
		rrect(c, Rect2(bow.x - 96, bow.y + 108, 210, 22), 11, Color(0, 0, 0, 0.42))
		rrect(c, Rect2(bow.x - 92, bow.y + 112, 202.0 * power / 1550.0, 14), 7, accent())
	if not arrow.is_empty():
		var v: Vector2 = arrow["v"]
		_draw_arrow(c, arrow["p"], v.angle(), accent())
	# gust meter with forecast ribbon, top centre
	var mx := w / 2.0 - 238.0
	rrect(c, Rect2(mx, 78, 476, 52), 26, Color(0.10, 0.18, 0.26, 0.72))
	dtext(c, "UPDRAFT", Vector2(mx + 74, 104), 26, Color(1, 1, 1))
	rrect(c, Rect2(mx + 146, 92, 188, 24), 12, Color(1, 1, 1, 0.22))
	var gcol := Color(0.35, 0.85, 0.55).lerp(Color(0.98, 0.82, 0.30), gust * 2.0) \
		if gust < 0.5 else Color(0.98, 0.82, 0.30).lerp(Color(0.95, 0.40, 0.25), gust * 2.0 - 1.0)
	rrect(c, Rect2(mx + 148, 94, 184.0 * gust, 20), 10, gcol)
	for i in 10:
		var fg := gust_at(clock + 0.28 * float(i + 1))
		var bx := mx + 348.0 + float(i) * 11.5
		rrect(c, Rect2(bx, 116.0 - fg * 26.0, 8, 6.0 + fg * 20.0), 3,
			Color(1, 1, 1, 0.45 + fg * 0.5))
	if gust > 0.70 and arrow.is_empty() and resolve_t <= 0.0:
		rrect(c, Rect2(w / 2 - 92, 138, 184, 42), 21, accent().darkened(0.30))
		dtext(c, "Aim low!", Vector2(w / 2, 159), 27, Color.WHITE)
	elif gust < 0.30 and arrow.is_empty() and resolve_t <= 0.0:
		rrect(c, Rect2(w / 2 - 144, 138, 288, 42), 21, accent2())
		dtext(c, "Calm — shoot flat", Vector2(w / 2, 159), 26, Color.WHITE)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(w / 2 - 310, h - 196, 620, 54), 27, Color(0, 0, 0, 0.5))
		dtext(c, msg, Vector2(w / 2, h - 169), 33, Color(1, 0.96, 0.86))
	# arrows remaining + score target, bottom left over the rock
	for i in arrows_left:
		_draw_arrow(c, Vector2(44.0 + float(i) * 30.0, h - 86.0), -0.5, accent2())
	rrect(c, Rect2(28, h - 152, 196, 40), 20, Color(0, 0, 0, 0.58))
	dtext(c, "Target %d" % _need(), Vector2(126, h - 132), 26, Color(1, 0.95, 0.82))

# ---------------------------------------------------------------- bot
func _simulate(dirv: Vector2, power: float) -> float:
	# replica of the flight physics incl. the gust curve; lower is better
	var p := _bow() + dirv * 42.0
	var v := dirv * power
	var best := p.distance_to(target_pos)
	var dt := 1.0 / 120.0
	for step in 200:
		var t := clock + float(step) * dt
		v.y += (GRAV - _updraft_accel(p, t)) * dt
		p += v * dt
		var d := p.distance_to(target_pos)
		best = minf(best, d)
		if p.x > _cliff_x(p.y) or p.y >= SEA_Y or p.x > W() + 60.0:
			break
	# closest approach decides the ring; a hit beats any miss
	return best - 300.0 if best <= target_r else best

func selftest_step(_i: int) -> void:
	if not arrow.is_empty() or aiming or resolve_t > 0.0:
		return
	# search angle/power, simulating the updraft lift exactly, so the
	# bot aims lower the stronger the gust is blowing
	var best_dir := Vector2.RIGHT
	var best_power := 1000.0
	var best_cost := 1e12
	for ang_i in range(-24, 13):
		var dirv := Vector2.from_angle(float(ang_i) * 0.025)
		for pow_i in range(0, 21):
			var power := 520.0 + float(pow_i) * 50.0
			var cost := _simulate(dirv, power)
			if cost < best_cost:
				best_cost = cost
				best_dir = dirv
				best_power = power
	var pull := best_dir * (best_power / 5.2)
	press(_bow())
	drag(_bow() - pull, Vector2.ZERO)
	release(_bow() - pull)

# Menu motif (extracted verbatim from core draw_menu_art, "cliffarchery" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# sea, thermal column with rising chevrons, cliff + ledge
	# target, archer loosing a dotted-arc arrow
	c.draw_rect(Rect2(center + Vector2(-128, 80), Vector2(256, 34)),
		Color(0.16, 0.52, 0.66))
	for cla_w in 4:
		c.draw_arc(center + Vector2(-96 + cla_w * 58, 96), 20,
			0.15, PI - 0.15, 12, Color(1, 1, 1, 0.55), 3.5, true)
	c.draw_rect(Rect2(center + Vector2(-30, -106), Vector2(58, 186)),
		Color(1, 1, 1, 0.20))
	c.draw_line(center + Vector2(-30, -106), center + Vector2(-30, 80),
		Color(1, 1, 1, 0.5), 3.0, true)
	c.draw_line(center + Vector2(28, -106), center + Vector2(28, 80),
		Color(1, 1, 1, 0.5), 3.0, true)
	for cla_k in 4:
		var cla_yy: float = 62.0 - fmod(float(cla_k) * 46.0 \
			+ time_alive * 52.0, 168.0)
		c.draw_polyline(PackedVector2Array([
			center + Vector2(-24, cla_yy + 13),
			center + Vector2(-1, cla_yy - 12),
			center + Vector2(22, cla_yy + 13)]),
			Color(1, 1, 1, 0.85), 6.5, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(64, -108),
		center + Vector2(128, -108), center + Vector2(128, 112),
		center + Vector2(80, 112), center + Vector2(68, 34),
		center + Vector2(76, -38)]),
		PackedColorArray([Color(0.58, 0.47, 0.40)]))
	for cla_s in 3:
		var cla_sy: float = -58.0 + float(cla_s) * 52.0
		c.draw_line(center + Vector2(76, cla_sy),
			center + Vector2(128, cla_sy + 14),
			Color(0.48, 0.38, 0.32, 0.85), 7.0, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(96, -108),
		center + Vector2(116, -108), center + Vector2(106, -140)]),
		PackedColorArray([accent2()]))
	c.draw_polygon(PackedVector2Array([center + Vector2(100, -124),
		center + Vector2(112, -124), center + Vector2(106, -140)]),
		PackedColorArray([Color(1, 1, 1, 0.9)]))
	# ledge shelf + ringed target
	var cla_tp: Vector2 = center + Vector2(34, -16)
	c.draw_polygon(PackedVector2Array([center + Vector2(-14, 24),
		center + Vector2(88, 16), center + Vector2(88, 44),
		center + Vector2(-2, 46)]),
		PackedColorArray([Color(0.52, 0.42, 0.36)]))
	c.draw_line(center + Vector2(-14, 24), center + Vector2(88, 16),
		Color(0.42, 0.66, 0.40), 7.0, true)
	var cla_rings: Array = [[44.0, Color(0.97, 0.96, 0.93)],
		[34.0, Color(0.25, 0.25, 0.30)], [25.0, Color(0.30, 0.55, 0.95)],
		[16.0, Color(0.92, 0.32, 0.34)], [8.0, Color(1.0, 0.82, 0.30)]]
	for cla_ring in cla_rings:
		c.draw_circle(cla_tp, float(cla_ring[0]), cla_ring[1])
	# dotted arrow arc from the bow, lifted through the thermal
	for cla_i in 9:
		var cla_t: float = float(cla_i) / 8.0
		var cla_q: Vector2 = center + Vector2(-84.0 + cla_t * 112.0,
			6.0 - sin(cla_t * PI) * 44.0 - cla_t * 16.0)
		c.draw_circle(cla_q, 4.6 - cla_t * 1.6, Color(1, 1, 1, 0.85))
	c.draw_line(cla_tp + Vector2(-40, 4), cla_tp + Vector2(-4, -2),
		Color(0.45, 0.30, 0.16), 5.0, true)
	c.draw_polygon(PackedVector2Array([cla_tp + Vector2(-40, 4),
		cla_tp + Vector2(-28, -8), cla_tp + Vector2(-26, 6)]),
		PackedColorArray([accent()]))
	# archer on the left promontory
	c.draw_polygon(PackedVector2Array([center + Vector2(-128, 62),
		center + Vector2(-66, 54), center + Vector2(-52, 112),
		center + Vector2(-128, 112)]),
		PackedColorArray([Color(0.56, 0.45, 0.38)]))
	c.draw_line(center + Vector2(-128, 62), center + Vector2(-66, 54),
		Color(0.42, 0.66, 0.40), 9.0, true)
	c.draw_circle(center + Vector2(-98, -6), 15, Color(0.98, 0.80, 0.64))
	c.draw_arc(center + Vector2(-98, -11), 16, PI, TAU, 16,
		Color(0.30, 0.20, 0.14), 8.0, true)
	c.draw_line(center + Vector2(-98, 8), center + Vector2(-96, 40),
		accent2(), 17.0, true)
	c.draw_line(center + Vector2(-96, 40), center + Vector2(-108, 58),
		Color(0.32, 0.28, 0.42), 11.0, true)
	c.draw_line(center + Vector2(-96, 40), center + Vector2(-84, 58),
		Color(0.32, 0.28, 0.42), 11.0, true)
	c.draw_line(center + Vector2(-98, 14), center + Vector2(-78, 4),
		Color(0.98, 0.80, 0.64), 10.0, true)
	var cla_bow := PackedVector2Array()
	for cla_b in 13:
		var cla_bt: float = float(cla_b) / 12.0
		var cla_ba: float = lerpf(-1.25, 1.25, cla_bt)
		cla_bow.append(center + Vector2(-78.0 + cos(cla_ba) * 17.0,
			2.0 + sin(cla_ba) * 50.0))
	c.draw_polyline(cla_bow, Color(0.45, 0.28, 0.14), 6.0, true)
	c.draw_line(cla_bow[0], center + Vector2(-92, 2),
		Color(1, 1, 1, 0.85), 2.0, true)
	c.draw_line(cla_bow[12], center + Vector2(-92, 2),
		Color(1, 1, 1, 0.85), 2.0, true)
	c.draw_polygon(star_points(center + Vector2(-104, -92), 15, 7),
		PackedColorArray([accent()]))
