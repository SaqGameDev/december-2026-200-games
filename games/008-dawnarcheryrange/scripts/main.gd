# Dawn Archery Range — drag-aim archery with wind, moving targets and
# bullseye streaks. 10 arrows per round, rounds push the target further.
extends "res://scripts/core.gd"

var arrows_left: int = 10
var wind: float = 0.0          # px/s^2 sideways accel
var target_pos := Vector2.ZERO
var target_r: float = 92.0
var target_base_y: float = 0.0
var arrow: Dictionary = {}     # flying {p, v, rot}
var stuck: Array = []          # {offset from target center, points}
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var streak: int = 0
var bullseyes: int = 0
var shot_no: int = 0
var msg: String = ""
var msg_t: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Dawn Archery Range",
		"subtitle": "Read the wind. Split the gold.",
		"howto": "Drag back from the bow to aim — further drag means more power — then release to loose the arrow.\n\nWatch the wind flag: gusts push your arrow sideways, and gravity pulls it down over distance.\n\n10 arrows per round. Gold centre scores 100, outer rings less. Bullseye streaks multiply.\n\nLater rounds move the target further away and set it swaying.",
		"hint": "Drag back to aim, release to shoot",
		"motif": "target",
		"has_levels": true,
		"bg_top": Color(0.98, 0.62, 0.42), "bg_bot": Color(0.55, 0.78, 0.92),
		"accent": Color(0.85, 0.30, 0.28), "accent2": Color(0.30, 0.62, 0.38),
		"panel": Color(0.42, 0.30, 0.34, 0.94),
	}

func _bow() -> Vector2:
	return Vector2(190.0, H() - 190.0)

func reset_game() -> void:
	arrows_left = 10
	shot_no = 0
	streak = 0
	bullseyes = 0
	stuck.clear()
	arrow.clear()
	msg = ""
	_new_shot_setup()

func _new_shot_setup() -> void:
	var dist := 0.62 + minf(level, 12) * 0.022
	target_pos = Vector2(W() * dist, H() * 0.46)
	target_base_y = target_pos.y
	target_r = maxf(64.0, 100.0 - level * 2.6)
	wind = rng.randf_range(-1.0, 1.0) * (60.0 + mini(level, 12) * 16.0)  # cap wind growth at L12 (Pass 10)
	if absf(wind) < 18.0:
		wind = 18.0 * signf(wind if wind != 0.0 else 1.0)

func press(pos: Vector2) -> void:
	if not arrow.is_empty() or arrows_left <= 0:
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
	var power := clampf(pull.length() * 5.4, 260.0, 1500.0)
	var dirv := pull.normalized()
	if dirv.x < 0.15:
		dirv.x = 0.15
		dirv = dirv.normalized()
	arrow = {"p": _bow() + dirv * 40.0, "v": dirv * power}
	arrows_left -= 1
	shot_no += 1
	sfx("shoot", 0.85)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	# target sway from level 3
	if level >= 3:
		target_pos.y = target_base_y + sin(time_alive * (0.7 + mini(level, 12) * 0.06)) * (16.0 + mini(level, 12) * 2.0)  # cap sway at L12 (Pass 10)
	if arrow.is_empty():
		return
	var p: Vector2 = arrow["p"]
	var v: Vector2 = arrow["v"]
	v.y += 620.0 * delta
	v.x += wind * delta
	p += v * delta
	arrow["p"] = p
	arrow["v"] = v
	# hit target plane
	if p.x >= target_pos.x - 6.0 and v.x > 0:
		var dy := p.y - target_pos.y
		var d := absf(dy)
		if d <= target_r:
			_score_hit(d, dy)
		else:
			_miss("Missed the target!")
		arrow.clear()
		_after_shot()
		return
	if p.y > H() - 60.0 or p.x > W() + 60.0:
		_miss("Into the grass…")
		arrow.clear()
		_after_shot()

func _score_hit(d: float, dy: float) -> void:
	var frac := d / target_r
	var pts := 10
	var label := "Outer ring"
	if frac <= 0.18:
		pts = 100; label = "◎ BULLSEYE!"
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
	stuck.append({"dy": dy, "pts": gained})
	add_score(gained, target_pos + Vector2(0, dy - 54), Color(1, 0.88, 0.4))
	msg = "%s +%d%s" % [label, gained, " (streak x%d)" % mult if mult > 1 else ""]
	msg_t = 1.8
	burst(target_pos + Vector2(0, dy), Color(1, 0.85, 0.4), 18, 260.0)
	sfx("hit", 1.0)
	if frac <= 0.18:
		sfx("success", 1.1)
		buzz(35)

func _miss(text: String) -> void:
	streak = 0
	msg = text
	msg_t = 1.6
	sfx("fail", 1.15)

func _after_shot() -> void:
	if arrows_left <= 0:
		var need := 260 + mini(level, 10) * 55  # cap: 1635 at L25 needed inner-gold-or-better on ~all 10 arrows vs wind/sway (Pass 10)
		if score >= need:
			game_over(true, "Round %d complete: %d points, %d bullseyes." % [level, score, bullseyes])
		else:
			game_over(false, "Scored %d — the round needed %d. Bullseyes: %d." % [score, need, bullseyes])
	else:
		_new_shot_setup()

func hud_text() -> String:
	return "Round %d  •  ➹ %d" % [level, arrows_left]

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

func draw_game(c: Control) -> void:
	# dawn sky sun + hills + field
	c.draw_circle(Vector2(W() * 0.78, 150), 64, Color(1.0, 0.86, 0.52, 0.95))
	c.draw_circle(Vector2(W() * 0.78, 150), 92, Color(1.0, 0.86, 0.52, 0.30))
	var hill := PackedVector2Array()
	for x in range(0, int(W()) + 60, 60):
		hill.append(Vector2(x, H() - 210.0 + sin(x * 0.006 + 2.0) * 36.0))
	hill.append(Vector2(W(), H()))
	hill.append(Vector2(0, H()))
	c.draw_polygon(hill, PackedColorArray([Color(0.42, 0.72, 0.46)]))
	c.draw_rect(Rect2(0, H() - 120, W(), 120), Color(0.34, 0.64, 0.38))
	# distance markers
	for i in range(1, 6):
		var x := 240.0 + i * (W() - 420.0) / 5.0
		c.draw_line(Vector2(x, H() - 118), Vector2(x, H() - 92), Color(1, 1, 1, 0.65), 4.0, true)
	# wind flag
	var flag_x := W() / 2.0
	c.draw_line(Vector2(flag_x, 118), Vector2(flag_x, 196), Color(0.35, 0.25, 0.18), 6.0, true)
	var fw := clampf(wind * 0.55, -92.0, 92.0)
	var wave := sin(time_alive * 7.0) * 6.0
	c.draw_polygon(PackedVector2Array([Vector2(flag_x, 120), Vector2(flag_x + fw, 132 + wave),
		Vector2(flag_x, 152)]), PackedColorArray([accent()]))
	dtext(c, "Wind %s %d" % ["→" if wind > 0 else "←", int(absf(wind) / 14.0)],
		Vector2(flag_x, 96), 30, Color(0.25, 0.16, 0.14))
	# target stand + rings
	var tp := target_pos
	c.draw_line(tp + Vector2(-34, target_r * 0.7), Vector2(tp.x - 58, H() - 116), Color(0.45, 0.32, 0.20), 10.0, true)
	c.draw_line(tp + Vector2(34, target_r * 0.7), Vector2(tp.x + 58, H() - 116), Color(0.45, 0.32, 0.20), 10.0, true)
	var rings: Array = [[1.0, Color(0.97, 0.96, 0.93)], [0.78, Color(0.25, 0.25, 0.30)],
		[0.58, Color(0.30, 0.55, 0.95)], [0.38, Color(0.92, 0.32, 0.34)], [0.18, Color(1.0, 0.82, 0.30)]]
	for ring in rings:
		c.draw_circle(tp, target_r * float(ring[0]), ring[1])
		c.draw_arc(tp, target_r * float(ring[0]), 0, TAU, 44, Color(0, 0, 0, 0.18), 2.0, true)
	for s in stuck:
		_draw_arrow(c, tp + Vector2(-16, float(s["dy"])), 0.06, accent2())
	# archer + bow
	var bow := _bow()
	c.draw_circle(bow + Vector2(-34, -118), 27, Color(0.98, 0.80, 0.64))          # head
	c.draw_arc(bow + Vector2(-34, -126), 28, PI, TAU, 20, Color(0.30, 0.20, 0.14), 12.0, true)  # hair
	c.draw_line(bow + Vector2(-34, -92), bow + Vector2(-30, 6), Color(0.30, 0.62, 0.38), 26.0, true)  # torso
	c.draw_line(bow + Vector2(-30, 6), bow + Vector2(-52, 74), Color(0.32, 0.28, 0.42), 17.0, true)   # legs
	c.draw_line(bow + Vector2(-30, 6), bow + Vector2(-4, 74), Color(0.32, 0.28, 0.42), 17.0, true)
	c.draw_line(bow + Vector2(-34, -80), bow + Vector2(6, -52), Color(0.98, 0.80, 0.64), 15.0, true)  # bow arm
	# bow curve
	var bow_pts := PackedVector2Array()
	for i in 17:
		var t := float(i) / 16.0
		var a := lerpf(-1.25, 1.25, t)
		bow_pts.append(bow + Vector2(cos(a) * 30.0, sin(a) * 96.0) + Vector2(0, -52))
	c.draw_polyline(bow_pts, Color(0.45, 0.28, 0.14), 8.0, true)
	var pull_back := Vector2.ZERO
	if aiming:
		pull_back = (aim_to - aim_from).limit_length(90.0)
	c.draw_line(bow_pts[0], bow + Vector2(-6, -52) + pull_back * 0.55, Color(1, 1, 1, 0.85), 2.5, true)
	c.draw_line(bow_pts[16], bow + Vector2(-6, -52) + pull_back * 0.55, Color(1, 1, 1, 0.85), 2.5, true)
	if arrow.is_empty() and arrows_left > 0:
		var ang := 0.0
		if aiming:
			var pull := aim_from - aim_to
			if pull.length() > 8.0:
				ang = pull.angle()
		_draw_arrow(c, bow + Vector2(6, -52) + pull_back * 0.4, ang, accent())
	if aiming:
		var pull := aim_from - aim_to
		var power := clampf(pull.length() * 5.4, 260.0, 1500.0)
		var dirv := pull.normalized()
		var p := bow + dirv * 40.0
		var v := dirv * power
		for i in 22:
			var dt := 0.055
			v.y += 620.0 * dt
			v.x += wind * dt
			p += v * dt
			if p.x > tp.x:
				break
			c.draw_circle(p, 5.5 - i * 0.16, Color(1, 1, 1, 0.75 - i * 0.03))
		rrect(c, Rect2(bow.x - 90, bow.y + 92, 200, 22), 11, Color(0, 0, 0, 0.4))
		rrect(c, Rect2(bow.x - 86, bow.y + 96, 192.0 * power / 1500.0, 14), 7, accent())
	if not arrow.is_empty():
		var v: Vector2 = arrow["v"]
		_draw_arrow(c, arrow["p"], v.angle(), accent())
	if msg_t > 0.0 and msg != "":
		dtext(c, msg, Vector2(W() / 2, 196), 42, Color(0.30, 0.16, 0.12))
	# arrows remaining icons
	for i in arrows_left:
		_draw_arrow(c, Vector2(70.0 + i * 40.0, H() - 52.0), -0.5, accent2())

func selftest_step(_i: int) -> void:
	if not arrow.is_empty() or aiming:
		return
	# solve roughly: try pulls, simulate, pick the one landing nearest centre
	var bow := _bow()
	var best_pull := Vector2(180, -40)
	var best_err := 1e12
	for px in range(70, 321, 14):
		for py in range(-40, 181, 11):
			var pull := Vector2(px, -py)
			var power := clampf(pull.length() * 5.4, 260.0, 1500.0)
			var dirv := pull.normalized()
			var p := bow + dirv * 40.0
			var v := dirv * power
			for step in 240:
				var dt := 1.0 / 60.0
				v.y += 620.0 * dt
				v.x += wind * dt
				p += v * dt
				if p.x >= target_pos.x - 6.0:
					var err := absf(p.y - target_pos.y)
					if err < best_err:
						best_err = err
						best_pull = pull
					break
				if p.y > H():
					break
	press(bow)
	drag(bow - best_pull, Vector2.ZERO)
	release(bow - best_pull)

# Menu motif (extracted verbatim from core draw_menu_art, "target" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	var rings: Array = [[86.0, Color(0.97, 0.96, 0.93)], [66.0, Color(0.25, 0.25, 0.3)],
		[48.0, Color(0.3, 0.55, 0.95)], [31.0, Color(0.92, 0.32, 0.34)], [15.0, Color(1, 0.82, 0.3)]]
	for ring in rings:
		c.draw_circle(center, float(ring[0]), ring[1])
	c.draw_line(center, center + Vector2(96, -78), Color(0.45, 0.3, 0.16), 7.0, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(96, -78), center + Vector2(66, -76),
		center + Vector2(92, -50)]), PackedColorArray([accent2()]))
