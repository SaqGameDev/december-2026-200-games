# Forest Canopy Archery — targets hang from branches and swing like
# pendulums. Drag-back aim with gravity + light wind. Cut a rope and the
# target drops: you earn a free bonus shot at it while it falls / lies
# below for double points. 10 arrows per round, ring scoring, streaks.
extends "res://scripts/core.gd"

var arrows_left: int = 10
var wind: float = 0.0
var targets: Array = []        # dicts, mode: hang / fall / down
var arrow: Dictionary = {}     # flying {p, v, bonus_id}
var trail: Array = []
var aiming: bool = false
var aim_from := Vector2.ZERO
var aim_to := Vector2.ZERO
var streak: int = 0
var severed: int = 0
var bonus_id: int = -1         # target id awaiting a bonus shot
var bonus_t: float = 0.0
var end_t: float = -1.0
var msg: String = ""
var msg_t: float = 0.0
var next_id: int = 1
var leaves: Array = []         # drifting wind leaves {p, s, ph}

const GRAV := 620.0
const FALL_GRAV := 460.0

func game_config() -> Dictionary:
	return {
		"title": "Forest Canopy Archery",
		"subtitle": "Swinging targets. Cut the rope, chase the fall.",
		"howto": "Drag back from the bow to aim — a longer drag means more power — then release to loose. Gravity bends the arrow down and a light forest wind pushes it sideways; watch the wind sign.\n\nTargets hang from branches and swing like pendulums, so lead your shot. Ring hits score up to 100 for the gold centre, and hit streaks add bonus points.\n\nShoot the ROPE itself to sever it! The target drops, and you earn a free bonus shot at it while it falls or lies in the ferns — a bonus hit pays double plus 100. Hurry, the bonus window closes.\n\nYou have 10 arrows. Reach the round target score to climb deeper into the canopy.",
		"hint": "Drag back to aim — cut a rope for a bonus shot!",
		"motif": "canopy",
		"has_levels": true,
		"bg_top": Color(0.07, 0.25, 0.16), "bg_bot": Color(0.18, 0.49, 0.31),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.49, 0.88, 0.54),
		"panel": Color(0.05, 0.20, 0.13, 0.94),
	}

func _bow() -> Vector2:
	return Vector2(205.0, H() - 252.0)

func _floor_y() -> float:
	return H() - 74.0

func _need() -> int:
	return 480 + mini(level, 5) * 80  # cap 880: 2480 at L25 beat even perfect sever+bonus pairs on all 10 arrows (~2375) (Pass 10)

func reset_game() -> void:
	arrows_left = 10
	streak = 0
	severed = 0
	bonus_id = -1
	bonus_t = 0.0
	end_t = -1.0
	msg = ""
	msg_t = 0.0
	arrow.clear()
	trail.clear()
	targets.clear()
	next_id = 1
	aiming = false
	_roll_wind()
	var slots := [0.40, 0.57, 0.73, 0.88]
	for i in slots.size():
		var t := {"id": next_id}
		next_id += 1
		targets.append(t)
		_hang_target(t, W() * float(slots[i]))
	leaves.clear()
	for i in 26:
		leaves.append({"p": Vector2(rng.randf() * W(), 120.0 + rng.randf() * (H() - 220.0)),
			"s": rng.randf_range(5.0, 10.0), "ph": rng.randf() * TAU})

func _roll_wind() -> void:
	var cap := minf(34.0 + level * 7.0, 95.0)
	wind = rng.randf_range(-cap, cap)
	if absf(wind) < 10.0:
		wind = 10.0 * (1.0 if wind >= 0.0 else -1.0)

func _hang_target(t: Dictionary, anchor_x: float) -> void:
	var amp := 0.20 + minf(float(level), 8.0) * 0.025
	t["mode"] = "hang"
	t["anchor"] = Vector2(anchor_x + rng.randf_range(-26.0, 26.0), rng.randf_range(118.0, 150.0))
	t["len"] = rng.randf_range(150.0, 265.0)
	t["theta"] = amp * (1.0 if rng.randf() < 0.5 else -1.0)
	t["omega"] = 0.0
	t["r"] = clampf(62.0 - level * 2.0, 44.0, 62.0)
	t["hits"] = 0
	t["flash"] = 0.0
	t["p"] = Vector2.ZERO
	t["v"] = Vector2.ZERO
	t["rot"] = 0.0
	t["rot_v"] = 0.0
	t["down_t"] = 0.0
	t["stuck"] = []

func _tpos(t: Dictionary) -> Vector2:
	if str(t["mode"]) == "hang":
		var anchor: Vector2 = t["anchor"]
		var theta := float(t["theta"])
		return anchor + Vector2(sin(theta), cos(theta)) * float(t["len"])
	return t["p"]

func press(pos: Vector2) -> void:
	if not arrow.is_empty() or end_t >= 0.0:
		return
	if arrows_left <= 0 and bonus_id < 0:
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
	var power := clampf(pull.length() * 5.2, 300.0, 1450.0)
	var dirv := pull.normalized()
	if dirv.x < 0.12:
		dirv.x = 0.12
		dirv = dirv.normalized()
	var bonus_for := -1
	if bonus_id >= 0:
		bonus_for = bonus_id
		bonus_id = -1
		bonus_t = 0.0
		popup(_bow() + Vector2(60, -70), "BONUS SHOT!", accent())
	else:
		arrows_left -= 1
	arrow = {"p": _bow() + dirv * 38.0, "v": dirv * power, "bonus_id": bonus_for}
	trail.clear()
	sfx("shoot", 0.9)
	buzz(14)

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	# drifting leaves show the wind
	for lf in leaves:
		var p: Vector2 = lf["p"]
		p.x += (wind * 1.6 + 14.0) * delta
		p.y += sin(time_alive * 2.0 + float(lf["ph"])) * 22.0 * delta + 9.0 * delta
		if p.x > W() + 16.0:
			p.x = -16.0
		if p.x < -16.0:
			p.x = W() + 16.0
		if p.y > H() - 90.0:
			p.y = 116.0
		lf["p"] = p
	# targets: pendulum / falling / down
	for t in targets:
		t["flash"] = maxf(0.0, float(t["flash"]) - delta)
		var mode := str(t["mode"])
		if mode == "hang":
			var theta := float(t["theta"])
			var omega := float(t["omega"])
			var alpha := -(900.0 / float(t["len"])) * sin(theta) + wind * 0.00035
			omega += alpha * delta
			omega *= (1.0 - 0.006 * delta)
			theta += omega * delta
			t["theta"] = theta
			t["omega"] = omega
		elif mode == "fall":
			var p: Vector2 = t["p"]
			var v: Vector2 = t["v"]
			v.y += FALL_GRAV * delta
			p += v * delta
			t["rot"] = float(t["rot"]) + float(t["rot_v"]) * delta
			var rest_y := _floor_y() - float(t["r"]) * 0.55
			if p.y >= rest_y:
				p.y = rest_y
				if v.y > 300.0:
					v.y = -v.y * 0.26
					v.x *= 0.55
					t["rot_v"] = float(t["rot_v"]) * 0.4
					burst(p + Vector2(0, float(t["r"]) * 0.5), accent2(), 16, 220.0)
					sfx("bounce", 0.8)
				else:
					t["mode"] = "down"
					t["down_t"] = 3.4
					v = Vector2.ZERO
					burst(p + Vector2(0, float(t["r"]) * 0.5), accent2(), 20, 240.0)
					sfx("hit", 0.7)
					_msg("Down in the ferns — bonus shot, quick!")
			t["p"] = p
			t["v"] = v
		else: # down
			t["down_t"] = float(t["down_t"]) - delta
			if float(t["down_t"]) <= 0.0:
				if int(t["id"]) == bonus_id:
					_expire_bonus()
				_respawn(t)
	# bonus window
	if bonus_id >= 0:
		bonus_t -= delta * (0.35 if aiming else 1.0)
		if bonus_t <= 0.0:
			_expire_bonus()
	# arrow flight, substepped so ropes are never tunnelled through
	if not arrow.is_empty():
		var steps := 4
		for s in steps:
			if arrow.is_empty():
				break
			_step_arrow(delta / float(steps))
	# round end
	if end_t >= 0.0:
		end_t -= delta
		if end_t < 0.0 and state == ST_PLAYING:
			if score >= _need():
				game_over(true, "Canopy round %d cleared: %d points, %d ropes cut." % [level, score, severed])
			else:
				game_over(false, "Scored %d — the round needed %d. Ropes cut: %d." % [score, _need(), severed])

func _msg(text: String) -> void:
	msg = text
	msg_t = 2.0

func _expire_bonus() -> void:
	bonus_id = -1
	bonus_t = 0.0
	if aiming and arrows_left <= 0:
		aiming = false
	_msg("Bonus window closed!")
	sfx("fail", 1.2)
	_maybe_end()

func _respawn(t: Dictionary) -> void:
	var best_x := W() * 0.6
	for attempt in 8:
		var x := W() * rng.randf_range(0.38, 0.90)
		var ok := true
		for o in targets:
			if o != t and str(o["mode"]) == "hang":
				var oa: Vector2 = o["anchor"]
				if absf(oa.x - x) < 140.0:
					ok = false
		if ok:
			best_x = x
			break
	_hang_target(t, best_x)
	burst(_tpos(t), accent2(), 14, 200.0)
	sfx("pop", 1.1)

func _seg_point_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var tt := 0.0
	if ab.length_squared() > 0.001:
		tt = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * tt)

func _ring_points(frac: float) -> int:
	if frac <= 0.20:
		return 100
	if frac <= 0.42:
		return 70
	if frac <= 0.64:
		return 45
	if frac <= 0.84:
		return 25
	return 10

func _step_arrow(dt: float) -> void:
	var prev: Vector2 = arrow["p"]
	var v: Vector2 = arrow["v"]
	v.y += GRAV * dt
	v.x += wind * dt
	var p := prev + v * dt
	arrow["p"] = p
	arrow["v"] = v
	trail.append(p)
	if trail.size() > 14:
		trail.pop_front()
	# target hits first, then ropes
	for t in targets:
		var mode := str(t["mode"])
		var center := _tpos(t)
		var r := float(t["r"])
		if _seg_point_dist(center, prev, p) <= r:
			_hit_target(t, center, p)
			return
		if mode == "hang":
			var anchor: Vector2 = t["anchor"]
			var top := center + (anchor - center).normalized() * r * 0.92
			var crossed := Geometry2D.segment_intersects_segment(prev, p, anchor, top) != null
			if crossed or _seg_point_dist(p, anchor, top) <= 11.0:
				_sever(t, p)
				return
	if p.y > _floor_y() + 6.0:
		_miss("Into the ferns…")
	elif p.x > W() + 50.0 or p.y < 60.0:
		_miss("Lost in the canopy…")

func _hit_target(t: Dictionary, center: Vector2, at: Vector2) -> void:
	var mode := str(t["mode"])
	var r := float(t["r"])
	var frac := clampf(at.distance_to(center) / r, 0.0, 1.0)
	var pts := _ring_points(frac)
	var bonus_for := int(arrow["bonus_id"])
	var is_bonus := bonus_for == int(t["id"]) and mode != "hang"
	streak += 1
	var streak_bonus := mini(streak - 1, 5) * 10
	var gained := pts
	var label := "Ring hit"
	if frac <= 0.20:
		label = "◎ GOLD CENTRE!"
	elif frac <= 0.42:
		label = "Inner ring"
	if mode == "hang":
		var hits := int(t["hits"])
		if hits > 0:
			gained = int(float(pts) * pow(0.6, float(hits)))
			label += " (again)"
		t["hits"] = hits + 1
		t["omega"] = clampf(float(t["omega"]) + 0.55, -1.6, 1.6)
		t["flash"] = 0.35
		var stuck: Array = t["stuck"]
		stuck.append((at - center).rotated(-float(t["theta"])))
		if stuck.size() > 3:
			stuck.pop_front()
		t["stuck"] = stuck
	elif is_bonus:
		gained = pts * 2 + 100
		label = "★ BONUS HIT!"
		# claimed: target vanishes into leaves, a fresh one will hang
		t["mode"] = "down"
		t["down_t"] = 0.55
		t["v"] = Vector2.ZERO
	else:
		gained = pts + 40
		label = "Falling target hit!"
		t["mode"] = "down"
		t["down_t"] = 0.55
		t["v"] = Vector2.ZERO
	gained += streak_bonus
	add_score(gained, center + Vector2(0, -r - 26.0), accent())
	_msg("%s +%d%s" % [label, gained, "  streak x%d" % streak if streak >= 2 else ""])
	burst(at, accent(), 22, 300.0)
	burst(at, accent2(), 12, 200.0)
	sfx("hit", 1.05)
	if frac <= 0.20 or is_bonus:
		sfx("success", 1.1)
		buzz(38)
		do_shake(4.0)
	arrow.clear()
	trail.clear()
	_after_shot()

func _sever(t: Dictionary, at: Vector2) -> void:
	var center := _tpos(t)
	var theta := float(t["theta"])
	var omega := float(t["omega"])
	var tangent := Vector2(cos(theta), -sin(theta)) * float(t["len"]) * omega
	var arrow_v: Vector2 = arrow["v"]
	t["mode"] = "fall"
	t["p"] = center
	t["v"] = tangent + arrow_v * 0.10
	t["rot"] = theta
	t["rot_v"] = omega * 1.5 + 0.6
	severed += 1
	streak += 1
	var gained := 75 + mini(streak - 1, 5) * 10
	add_score(gained, at + Vector2(0, -34), accent2())
	_msg("✂ ROPE CUT! +%d — bonus shot, hit it falling!" % gained)
	burst(at, Color(0.85, 0.70, 0.45), 20, 260.0)
	burst(center, accent2(), 16, 220.0)
	sfx("pop", 0.8)
	sfx("collect", 1.1)
	buzz(30)
	do_shake(3.0)
	bonus_id = int(t["id"])
	bonus_t = 7.0
	arrow.clear()
	trail.clear()
	_roll_wind()

func _miss(text: String) -> void:
	var was_bonus := int(arrow["bonus_id"]) >= 0
	streak = 0
	_msg("Bonus shot missed!" if was_bonus else text)
	sfx("fail", 1.15)
	arrow.clear()
	trail.clear()
	_after_shot()

func _after_shot() -> void:
	_roll_wind()
	_maybe_end()

func _maybe_end() -> void:
	if arrows_left <= 0 and arrow.is_empty() and bonus_id < 0 and end_t < 0.0 and state == ST_PLAYING:
		end_t = 1.0

func hud_text() -> String:
	var s := "Round %d  •  ➹ %d  •  Goal %d" % [level, arrows_left, _need()]
	if bonus_id >= 0:
		s += "  •  ★ BONUS!"
	elif streak >= 2:
		s += "  •  Streak x%d" % streak
	return s

# ---------------------------------------------------------------- drawing
func _draw_arrow(c: Control, p: Vector2, angle: float, colr: Color) -> void:
	var d := Vector2(cos(angle), sin(angle))
	var n := d.rotated(PI / 2.0)
	c.draw_line(p - d * 42.0, p + d * 28.0, Color(0.45, 0.30, 0.16), 5.0, true)
	c.draw_polygon(PackedVector2Array([p + d * 42.0, p + d * 24.0 + n * 7.0, p + d * 24.0 - n * 7.0]),
		PackedColorArray([Color(0.88, 0.90, 0.94)]))
	c.draw_polygon(PackedVector2Array([p - d * 42.0, p - d * 26.0 + n * 13.0, p - d * 18.0]),
		PackedColorArray([colr]))
	c.draw_polygon(PackedVector2Array([p - d * 42.0, p - d * 26.0 - n * 13.0, p - d * 18.0]),
		PackedColorArray([colr.lightened(0.3)]))

func _leaf_cluster(c: Control, center: Vector2, rad: float, base: Color, seed_i: int) -> void:
	for i in 7:
		var a := float(i) * 2.399 + float(seed_i) * 1.7
		var off := Vector2(cos(a), sin(a) * 0.62) * rad * 0.55
		var sway := sin(time_alive * 1.3 + float(seed_i) + float(i)) * 3.0
		c.draw_circle(center + off + Vector2(sway, 0), rad * (0.52 - float(i % 3) * 0.07),
			base.lightened(0.05 * float(i % 4)))
	c.draw_circle(center, rad * 0.58, base.lightened(0.10))

func _draw_target(c: Control, t: Dictionary) -> void:
	var center := _tpos(t)
	var r := float(t["r"])
	var mode := str(t["mode"])
	var rot := float(t["theta"]) if mode == "hang" else float(t["rot"])
	# soft shadow on the ferns
	var sh_y := _floor_y() + 16.0
	var sh_s := clampf(1.0 - (sh_y - center.y) / 620.0, 0.35, 1.0)
	c.draw_circle(Vector2(center.x, sh_y), r * 0.85 * sh_s, Color(0, 0, 0, 0.20 * sh_s))
	# leaf wreath behind the rings
	for i in 10:
		var a := rot + float(i) * TAU / 10.0
		var lp := center + Vector2(cos(a), sin(a)) * r * 1.02
		c.draw_circle(lp, r * 0.24, Color(0.16, 0.45, 0.24) if i % 2 == 0 else Color(0.22, 0.58, 0.30))
	var flash := float(t["flash"])
	var rings: Array = [[1.0, Color(0.96, 0.93, 0.85)], [0.84, Color(0.30, 0.55, 0.38)],
		[0.64, Color(0.96, 0.93, 0.85)], [0.42, Color(0.88, 0.36, 0.30)], [0.20, Color(1.0, 0.72, 0.30)]]
	for ring in rings:
		var colr: Color = ring[1]
		if flash > 0.0:
			colr = colr.lerp(Color.WHITE, flash * 1.6)
		c.draw_circle(center, r * float(ring[0]), colr)
		c.draw_arc(center, r * float(ring[0]), 0, TAU, 40, Color(0.10, 0.20, 0.12, 0.35), 2.0, true)
	# wood grain spokes, rotate with the target
	for i in 4:
		var a := rot + float(i) * PI / 2.0 + 0.4
		c.draw_line(center + Vector2(cos(a), sin(a)) * r * 0.24,
			center + Vector2(cos(a), sin(a)) * r * 0.96, Color(0.45, 0.32, 0.18, 0.35), 3.0, true)
	var stuck: Array = t["stuck"]
	for off in stuck:
		var o: Vector2 = off
		_draw_arrow(c, center + o.rotated(rot) + Vector2(-14, 0), 0.05, accent2())
	# bonus marker
	if int(t["id"]) == bonus_id and mode != "hang":
		var pulse := 1.0 + sin(time_alive * 8.0) * 0.08
		c.draw_arc(center, r * 1.28 * pulse, 0, TAU, 44, accent(), 5.0, true)
		dtext(c, "BONUS!", center + Vector2(0, -r - 34.0), 34, accent())
		var frac := clampf(bonus_t / 7.0, 0.0, 1.0)
		rrect(c, Rect2(center.x - 52, center.y - r - 22.0, 104, 12), 6, Color(0, 0, 0, 0.45))
		rrect(c, Rect2(center.x - 49, center.y - r - 19.0, 98.0 * frac, 6), 3, accent())

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# light shafts through the canopy
	for i in 4:
		var x0 := w * (0.18 + 0.22 * float(i)) + sin(time_alive * 0.4 + float(i)) * 12.0
		c.draw_polygon(PackedVector2Array([Vector2(x0, 108), Vector2(x0 + 70, 108),
			Vector2(x0 + 190, h - 80), Vector2(x0 + 60, h - 80)]),
			PackedColorArray([Color(1.0, 0.95, 0.70, 0.07)]))
	# distant tree trunks + canopy silhouettes
	for i in 7:
		var x := 60.0 + float(i) * (w - 80.0) / 6.0 + sin(float(i) * 7.3) * 26.0
		c.draw_rect(Rect2(x - 13, 190, 26, h - 190), Color(0.05, 0.20, 0.13, 0.55))
		_leaf_cluster(c, Vector2(x, 196), 86.0, Color(0.08, 0.32, 0.20, 0.75), i * 3 + 1)
	# mid branches the targets hang from
	for t in targets:
		var anchor: Vector2 = t["anchor"]
		c.draw_line(Vector2(anchor.x - 150, anchor.y - 26), Vector2(anchor.x + 130, anchor.y - 8),
			Color(0.32, 0.22, 0.13), 17.0, true)
		c.draw_line(Vector2(anchor.x - 150, anchor.y - 30), Vector2(anchor.x + 130, anchor.y - 12),
			Color(0.42, 0.30, 0.18), 7.0, true)
		_leaf_cluster(c, Vector2(anchor.x - 128, anchor.y - 34), 52.0, Color(0.13, 0.44, 0.24), int(t["id"]) * 5)
		_leaf_cluster(c, Vector2(anchor.x + 116, anchor.y - 26), 46.0, Color(0.16, 0.50, 0.27), int(t["id"]) * 7 + 2)
	# ropes (golden knot marks the cut point)
	for t in targets:
		if str(t["mode"]) != "hang":
			continue
		var anchor: Vector2 = t["anchor"]
		var center := _tpos(t)
		var top := center + (anchor - center).normalized() * float(t["r"]) * 0.92
		var glow := 0.55 + 0.35 * sin(time_alive * 4.0 + float(int(t["id"])))
		c.draw_line(anchor, top, Color(0.55, 0.42, 0.26), 6.0, true)
		c.draw_line(anchor, top, Color(0.78, 0.64, 0.42), 2.5, true)
		for k in range(1, 6):
			var kp := anchor.lerp(top, float(k) / 6.0)
			c.draw_circle(kp, 4.0, Color(0.45, 0.34, 0.20))
		var knot := anchor.lerp(top, 0.5)
		c.draw_circle(knot, 9.0, Color(accent(), glow))
		c.draw_arc(knot, 13.0, 0, TAU, 20, Color(accent(), glow * 0.8), 3.0, true)
		c.draw_circle(anchor, 8.0, Color(0.40, 0.28, 0.16))
	for t in targets:
		_draw_target(c, t)
	# forest floor + ferns
	c.draw_rect(Rect2(0, _floor_y() + 18, w, h - _floor_y()), Color(0.09, 0.34, 0.20))
	c.draw_rect(Rect2(0, _floor_y() + 18, w, 10), Color(0.20, 0.55, 0.30))
	for i in 34:
		var x := 18.0 + float(i) * (w - 30.0) / 33.0
		var sway := sin(time_alive * 1.8 + float(i) * 1.3) * 4.0
		var fh := 30.0 + fmod(float(i) * 37.0, 26.0)
		for b in 3:
			var lean := (float(b) - 1.0) * 13.0 + sway
			c.draw_line(Vector2(x, _floor_y() + 26), Vector2(x + lean, _floor_y() + 26 - fh),
				Color(0.18, 0.52, 0.28) if b == 1 else Color(0.13, 0.42, 0.23), 5.0, true)
		if i % 5 == 2:
			c.draw_circle(Vector2(x + 8, _floor_y() + 8), 6.0, Color(1.0, 0.62, 0.72))
	# drifting leaves
	for lf in leaves:
		var p: Vector2 = lf["p"]
		var s := float(lf["s"])
		var a := time_alive * 2.4 + float(lf["ph"])
		c.draw_polygon(PackedVector2Array([p + Vector2(cos(a), sin(a)) * s,
			p + Vector2(cos(a + 2.4), sin(a + 2.4)) * s * 0.6,
			p + Vector2(cos(a + 4.2), sin(a + 4.2)) * s]),
			PackedColorArray([Color(accent2(), 0.55)]))
	# wind sign
	rrect(c, Rect2(44, 106, 232, 50), 25, Color(0, 0, 0, 0.42))
	dtext(c, "≋ Wind %s %d" % ["→" if wind > 0.0 else "←", int(absf(wind) / 12.0) + 1],
		Vector2(160, 131), 30, Color(1, 0.98, 0.88))
	# archer's branch platform
	var bow := _bow()
	var feet := Vector2(150.0, h - 156.0)
	c.draw_line(Vector2(-20, feet.y + 16), Vector2(330, feet.y - 6), Color(0.34, 0.23, 0.14), 34.0, true)
	c.draw_line(Vector2(-20, feet.y + 6), Vector2(330, feet.y - 14), Color(0.46, 0.33, 0.20), 12.0, true)
	_leaf_cluster(c, Vector2(300, feet.y - 22), 54.0, Color(0.15, 0.48, 0.26), 21)
	_leaf_cluster(c, Vector2(36, feet.y - 30), 62.0, Color(0.12, 0.42, 0.23), 23)
	# archer (hooded, quiver on back)
	var hip := feet + Vector2(0, -74)
	var shoulder := feet + Vector2(2, -138)
	c.draw_line(hip, feet + Vector2(-30, 0), Color(0.30, 0.24, 0.18), 17.0, true)
	c.draw_line(hip, feet + Vector2(34, 0), Color(0.30, 0.24, 0.18), 17.0, true)
	c.draw_line(hip + Vector2(0, 6), shoulder, Color(0.18, 0.48, 0.30), 30.0, true)
	c.draw_line(hip + Vector2(-16, -2), hip + Vector2(16, -2), Color(0.45, 0.30, 0.16), 9.0, true)
	# quiver + spare arrows
	c.draw_line(shoulder + Vector2(-16, -6), hip + Vector2(-30, 8), Color(0.50, 0.34, 0.20), 16.0, true)
	for i in 3:
		_draw_arrow(c, shoulder + Vector2(-22 - i * 7, -26), -1.25, accent())
	c.draw_circle(shoulder + Vector2(4, -30), 25, Color(0.98, 0.80, 0.64))
	c.draw_arc(shoulder + Vector2(2, -34), 27, PI * 0.85, TAU * 1.02, 20, Color(0.14, 0.40, 0.24), 15.0, true)
	c.draw_circle(shoulder + Vector2(14, -28), 3.5, Color(0.16, 0.12, 0.10))
	# aim angle / bow
	var aim_ang := -0.18
	var pull_back := Vector2.ZERO
	if aiming:
		var pull := aim_from - aim_to
		if pull.length() > 8.0:
			aim_ang = pull.angle()
		pull_back = (aim_to - aim_from).limit_length(86.0)
	var bow_dir := Vector2(cos(aim_ang), sin(aim_ang))
	var bow_n := bow_dir.rotated(PI / 2.0)
	c.draw_line(shoulder + Vector2(4, -16), bow - bow_dir * 6.0, Color(0.98, 0.80, 0.64), 15.0, true)
	var bow_pts := PackedVector2Array()
	for i in 17:
		var tt := float(i) / 16.0
		var a := lerpf(-1.22, 1.22, tt)
		bow_pts.append(bow + bow_dir * (cos(a) * 30.0) + bow_n * (sin(a) * 94.0))
	c.draw_polyline(bow_pts, Color(0.45, 0.28, 0.14), 8.0, true)
	var grip := bow - bow_dir * 8.0 + pull_back * 0.5
	c.draw_line(bow_pts[0], grip, Color(1, 1, 1, 0.85), 2.5, true)
	c.draw_line(bow_pts[16], grip, Color(1, 1, 1, 0.85), 2.5, true)
	if arrow.is_empty() and (arrows_left > 0 or bonus_id >= 0):
		_draw_arrow(c, bow + bow_dir * 10.0 + pull_back * 0.42, aim_ang,
			accent() if bonus_id >= 0 else accent2())
	# aim trajectory preview + power
	if aiming:
		var pull := aim_from - aim_to
		if pull.length() > 16.0:
			var power := clampf(pull.length() * 5.2, 300.0, 1450.0)
			var dirv := pull.normalized()
			var p := bow + dirv * 38.0
			var v := dirv * power
			for i in 24:
				var dt := 0.05
				v.y += GRAV * dt
				v.x += wind * dt
				p += v * dt
				if p.y > _floor_y() or p.x > w:
					break
				c.draw_circle(p, 5.5 - float(i) * 0.15, Color(1, 1, 1, 0.78 - float(i) * 0.028))
			rrect(c, Rect2(bow.x - 100, feet.y + 44, 210, 22), 11, Color(0, 0, 0, 0.45))
			rrect(c, Rect2(bow.x - 96, feet.y + 48, 202.0 * power / 1450.0, 14), 7, accent())
	# flying arrow + trail
	for i in trail.size():
		var tp: Vector2 = trail[i]
		c.draw_circle(tp, 3.5, Color(1, 1, 1, 0.10 + 0.03 * float(i)))
	if not arrow.is_empty():
		var av: Vector2 = arrow["v"]
		_draw_arrow(c, arrow["p"], av.angle(), accent() if int(arrow["bonus_id"]) >= 0 else accent2())
	# arrows remaining, down the left edge clear of the hint pill
	for i in arrows_left:
		_draw_arrow(c, Vector2(52.0, 196.0 + float(i) * 37.0), -0.55, accent2())
	if bonus_id >= 0:
		_draw_arrow(c, Vector2(52.0, 196.0 + float(arrows_left) * 37.0), -0.55, accent())
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(w / 2.0 - 390, h - 182, 780, 58), 29, Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(w / 2.0, h - 153), 32, Color(1, 0.96, 0.82))

# ---------------------------------------------------------------- self-test
func _sim_value(pull: Vector2) -> float:
	# simulate one shot against predicted pendulum / falling motion
	var power := clampf(pull.length() * 5.2, 300.0, 1450.0)
	var dirv := pull.normalized()
	if dirv.x < 0.12:
		dirv.x = 0.12
		dirv = dirv.normalized()
	var p := _bow() + dirv * 38.0
	var v := dirv * power
	var sim: Array = []
	for t in targets:
		sim.append({"id": int(t["id"]), "mode": str(t["mode"]), "anchor": t["anchor"],
			"len": float(t["len"]), "theta": float(t["theta"]), "omega": float(t["omega"]),
			"r": float(t["r"]), "p": _tpos(t), "v": t["v"]})
	var min_dist := 1e9
	var dt := 1.0 / 60.0
	for step in 190:
		for s in sim:
			if str(s["mode"]) == "hang":
				var theta := float(s["theta"])
				var omega := float(s["omega"])
				omega += (-(900.0 / float(s["len"])) * sin(theta) + wind * 0.00035) * dt
				theta += omega * dt
				s["theta"] = theta
				s["omega"] = omega
				var anchor: Vector2 = s["anchor"]
				s["p"] = anchor + Vector2(sin(theta), cos(theta)) * float(s["len"])
			elif str(s["mode"]) == "fall":
				var sv: Vector2 = s["v"]
				sv.y += FALL_GRAV * dt
				var sp: Vector2 = s["p"]
				sp += sv * dt
				var rest_y := _floor_y() - float(s["r"]) * 0.55
				if sp.y >= rest_y:
					sp.y = rest_y
					sv = Vector2.ZERO
					s["mode"] = "down"
				s["p"] = sp
				s["v"] = sv
		var prev := p
		v.y += GRAV * dt
		v.x += wind * dt
		p += v * dt
		for s in sim:
			var center: Vector2 = s["p"]
			var r := float(s["r"])
			min_dist = minf(min_dist, p.distance_to(center))
			if _seg_point_dist(center, prev, p) <= r:
				var frac := clampf(p.distance_to(center) / r, 0.0, 1.0)
				var val := float(_ring_points(frac))
				if int(s["id"]) == bonus_id and str(s["mode"]) != "hang":
					val = val * 2.0 + 260.0
				elif str(s["mode"]) != "hang":
					val += 120.0
				return val - frac * 12.0
			if str(s["mode"]) == "hang":
				var anchor2: Vector2 = s["anchor"]
				var top := center + (anchor2 - center).normalized() * r * 0.92
				var hit = Geometry2D.segment_intersects_segment(prev, p, anchor2, top)
				if hit != null:
					# prefer cutting mid-rope: endpoint crossings are fragile
					var along := anchor2.distance_to(hit) / maxf(anchor2.distance_to(top), 1.0)
					return 315.0 - absf(along - 0.5) * 190.0
		if p.y > _floor_y() + 6.0 or p.x > W() + 50.0:
			break
	return -min_dist * 0.5

func selftest_step(_i: int) -> void:
	if not arrow.is_empty() or aiming or end_t >= 0.0:
		return
	if arrows_left <= 0 and bonus_id < 0:
		return
	var best_pull := Vector2(190, -70)
	var best_val := -1e12
	for px in range(84, 321, 14):
		for py in range(-196, 81, 14):
			var pull := Vector2(float(px), float(py))
			var val := _sim_value(pull)
			if val > best_val:
				best_val = val
				best_pull = pull
	# local refinement
	for dx in range(-12, 13, 4):
		for dy in range(-12, 13, 4):
			var pull := best_pull + Vector2(float(dx), float(dy))
			if pull.x < 40.0:
				continue
			var val := _sim_value(pull)
			if val > best_val:
				best_val = val
				best_pull = pull
	press(_bow())
	drag(_bow() - best_pull, Vector2.ZERO)
	release(_bow() - best_pull)

# Menu motif (extracted verbatim from core draw_menu_art, "canopy" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	c.draw_line(center + Vector2(-112, -78), center + Vector2(104, -92), Color(0.40, 0.26, 0.15), 15.0, true)
	for p in [Vector2(-84, -84), Vector2(-28, -96), Vector2(36, -90), Vector2(88, -82), Vector2(-104, -46), Vector2(102, -42)]:
		c.draw_circle(center + p, 34.0, Color(0.24, 0.66, 0.35))
		c.draw_circle(center + p + Vector2(-8, -8), 22.0, Color(0.35, 0.78, 0.42))
	var sway := sin(time_alive * 1.6) * 0.16
	var tp := center + Vector2(sin(sway) * 92.0, 6.0 + cos(sway) * 22.0)
	c.draw_line(center + Vector2(-4, -86), tp + Vector2(0, -52), Color(0.84, 0.72, 0.51), 5.0, true)
	var rings: Array = [[56.0, Color(0.97, 0.96, 0.93)], [43.0, Color(0.90, 0.24, 0.27)],
		[31.0, Color(0.97, 0.96, 0.93)], [20.0, Color(0.90, 0.24, 0.27)], [10.0, Color(1, 0.80, 0.30)]]
	for ring in rings:
		c.draw_circle(tp, float(ring[0]), ring[1])
	c.draw_line(tp, center + Vector2(-96, 88), Color(0.47, 0.31, 0.16), 6.0, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(-96, 88), center + Vector2(-66, 84),
		center + Vector2(-88, 60)]), PackedColorArray([accent()]))
	c.draw_polygon(star_points(center + Vector2(84, 72), 24, 11), PackedColorArray([accent()]))
