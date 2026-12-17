# Cargo Crane Stack — pendulum stacker. Containers hang from a crane cable
# and swing like a pendulum; tap to release and the box keeps its swing
# velocity as it falls. Wind gusts (flag + meter) push the swing: light
# 8t boxes sway wide, heavy 24t boxes barely move — but an overhanging
# heavy box costs double stability. Fill the ship's quota before the
# stability meter empties or the tower topples.
extends "res://scripts/core.gd"

var layers: Array = []       # {off, heavy, tone, tilt, squash}
var debris: Array = []       # {cx, y, heavy, tone, vy, vx, rot}
var streaks: Array = []      # wind streak particles {p, life}
var mode: String = "hang"    # hang | fall | wait
var theta: float = 0.5
var omega: float = 0.0
var cable: float = 300.0
var cur_heavy: bool = false
var cur_tone: int = 0
var fall_pos := Vector2.ZERO
var fall_vel := Vector2.ZERO
var fall_rot: float = 0.0
var wait_t: float = 0.0
var hang_t: float = 0.0
var loaded: int = 0
var quota: int = 8
var stability: float = 100.0
var streak: int = 0
var drops: int = 0
var wind: float = 0.0
var wind_target: float = 0.0
var wind_timer: float = 2.0
var lean: float = 0.0
var cam_y: float = 0.0
var game_t: float = 0.0
var warned: bool = false
const CONT_W := 304.0
const CONT_H := 64.0
const CABLE_L := 300.0
const GRAV := 1900.0
var tones: Array[Color] = [Color(0.13, 0.62, 0.62), Color(0.82, 0.36, 0.20),
	Color(0.20, 0.42, 0.78), Color(0.30, 0.62, 0.34), Color(0.88, 0.64, 0.16),
	Color(0.62, 0.30, 0.58)]

func game_config() -> Dictionary:
	return {
		"title": "Cargo Crane Stack",
		"subtitle": "Swing it. Drop it. Stack the ship.",
		"howto": "Tap anywhere to release the container from the crane cable. It keeps its swing speed as it falls, so release early and let momentum carry it onto the stack.\n\nWind gusts push the swing — watch the flag and the wind meter. Light 8t boxes sway wide in the wind. Heavy 24t boxes barely sway, but if a heavy box lands overhanging it costs double stability.\n\nLand a box dead-centre on the stack to restore stability and build a streak. Two boxes are already loaded — load the ship's quota before the stability meter empties — or the whole tower goes into the sea. Higher levels bring stronger gusts and more heavy boxes.",
		"hint": "Tap to release the swinging box",
		"motif": "cargocrane",
		"has_levels": true,
		"bg_top": Color(0.06, 0.23, 0.32), "bg_bot": Color(0.03, 0.13, 0.19),
		"accent": Color(0.96, 0.65, 0.14), "accent2": Color(0.18, 0.77, 0.71),
		"panel": Color(0.04, 0.16, 0.22, 0.94),
	}

func _deck_y() -> float: return H() - 250.0
func _centre_x() -> float: return W() / 2.0
func _pivot() -> Vector2:
	return Vector2(_centre_x() + sin(game_t * 0.35) * 36.0, 268.0)
func _hang_pos() -> Vector2:
	return _pivot() + Vector2(sin(theta), cos(theta)) * cable
func _top_off() -> float:
	if layers.is_empty():
		return 0.0
	return float(layers[layers.size() - 1]["off"])
func _stack_top_y() -> float:
	# screen y of the top face of the stack
	return _deck_y() - float(layers.size()) * CONT_H + cam_y
func _land_cy() -> float:
	return _stack_top_y() - CONT_H / 2.0

func reset_game() -> void:
	quota = mini(7 + level, 15)
	layers.clear()
	for spec in [[-6.0, 0], [5.0, 2]]:
		layers.append({"off": float(spec[0]), "heavy": false,
			"tone": int(spec[1]), "tilt": 0.0, "squash": 0.0})
	loaded = 2
	stability = 100.0
	streak = 0
	drops = 0
	wind = 0.0
	wind_target = 0.0
	wind_timer = 1.6
	lean = 0.0
	cam_y = 0.0
	game_t = 0.0
	warned = false
	debris.clear()
	streaks.clear()
	_spawn_next(true)

func _spawn_next(first: bool = false) -> void:
	var heavy_chance := minf(0.34 + float(level - 1) * 0.04, 0.58)
	cur_heavy = rng.randf() < heavy_chance
	if first:
		cur_heavy = false
	cur_tone = rng.randi_range(0, tones.size() - 1)
	var amp := 0.36 if cur_heavy else 0.52
	amp += minf(float(level - 1) * 0.012, 0.10)
	theta = amp if rng.randf() < 0.5 else -amp
	omega = 0.0
	cable = 130.0
	hang_t = 0.0
	mode = "hang"

func press(_pos: Vector2) -> void:
	if mode != "hang" or cable < CABLE_L - 4.0:
		return
	mode = "fall"
	fall_pos = _hang_pos()
	# tangential velocity of the pendulum at release
	fall_vel = Vector2(cos(theta), -sin(theta)) * (omega * cable)
	fall_rot = theta * 0.85
	sfx("tap", 0.8)
	buzz(12)

func _resolve_land() -> void:
	drops += 1
	var rel := (fall_pos.x - _centre_x()) - _top_off()
	var land_cx := fall_pos.x
	if absf(rel) > 205.0:
		# mostly off the support: it tips into the sea
		debris.append({"cx": land_cx, "y": fall_pos.y, "heavy": cur_heavy,
			"tone": cur_tone, "vy": 60.0, "vx": signf(rel) * 170.0,
			"rot": fall_rot})
		var loss := 30.0 if cur_heavy else 17.0
		stability -= loss
		streak = 0
		do_shake(11.0)
		sfx("fail", 0.8)
		buzz(80)
		popup(Vector2(W() / 2.0, maxf(320.0, _stack_top_y() - 176.0)),
			"Overboard! Stability -%d" % int(loss), Color(1.0, 0.45, 0.4))
		_after_drop()
		return
	layers.append({"off": fall_pos.x - _centre_x(), "heavy": cur_heavy,
		"tone": cur_tone, "tilt": clampf(rel * 0.00055, -0.09, 0.09),
		"squash": 0.7})
	loaded += 1
	_update_lean()
	var overhang := maxf(0.0, absf(rel) - 30.0)
	var loss2 := overhang * 0.085 * (2.0 if cur_heavy else 1.0)
	loss2 += maxf(0.0, absf(lean) - 72.0) * 0.055
	stability -= loss2
	var perfect := absf(rel) <= 18.0
	var gained := 90 if cur_heavy else 50
	gained += maxi(0, 40 - int(absf(rel)))
	if perfect:
		streak += 1
		gained += 50 + streak * 15
		stability = minf(100.0, stability + 5.0)
		burst(Vector2(land_cx, _stack_top_y() + 8.0), accent(), 24, 300.0)
		popup(Vector2(W() / 2.0, maxf(320.0, _stack_top_y() - 176.0)),
			"Perfect set-down! x%d" % streak, accent())
		sfx("merge", 0.95 + float(streak) * 0.05)
		buzz(26)
	else:
		streak = 0
		sfx("hit", 0.75 if cur_heavy else 1.0)
		buzz(34 if cur_heavy else 16)
		if loss2 >= 7.0:
			popup(Vector2(W() / 2.0, maxf(320.0, _stack_top_y() - 176.0)),
				"Overhang! Stability -%d%s" % [int(round(loss2)),
				" (heavy x2)" if cur_heavy else ""], Color(1.0, 0.62, 0.4))
			do_shake(6.0)
	add_score(gained, Vector2(land_cx, _land_cy() - 58.0),
		accent() if perfect else Color.WHITE)
	burst(Vector2(land_cx - CONT_W * 0.42, _stack_top_y() + 4.0),
		Color(0.85, 0.9, 0.95, 0.8), 7, 170.0)
	burst(Vector2(land_cx + CONT_W * 0.42, _stack_top_y() + 4.0),
		Color(0.85, 0.9, 0.95, 0.8), 7, 170.0)
	if loaded >= quota and stability > 0.0:
		add_score(200 + int(stability) * 3, Vector2(W() / 2.0, 420.0), accent())
		game_over(true, "Quota loaded: %d boxes, stability %d%%. The ship sails!" \
			% [loaded, int(stability)])
		return
	_after_drop()

func _after_drop() -> void:
	if stability <= 0.0:
		_topple()
		return
	if stability < 34.0 and not warned:
		warned = true
		popup(Vector2(W() / 2.0, maxf(320.0, _stack_top_y() - 176.0)), "Stability critical!", Color(1.0, 0.45, 0.4))
		sfx("pop", 0.65)
		buzz(50)
	elif stability > 55.0:
		warned = false
	mode = "wait"
	wait_t = 0.32

func _topple() -> void:
	for i in layers.size():
		var lay: Dictionary = layers[i]
		debris.append({"cx": _centre_x() + float(lay["off"]),
			"y": _deck_y() - (float(i) + 0.5) * CONT_H + cam_y,
			"heavy": bool(lay["heavy"]), "tone": int(lay["tone"]),
			"vy": -40.0 - float(i) * 26.0,
			"vx": signf(lean if lean != 0.0 else 1.0) * (70.0 + float(i) * 42.0),
			"rot": float(lay["tilt"])})
	layers.clear()
	do_shake(15.0)
	sfx("fail", 0.65)
	buzz(120)
	game_over(false, "The tower toppled at %d of %d boxes. Stability gone." \
		% [loaded, quota])

func _update_lean() -> void:
	var wsum := 0.0
	var osum := 0.0
	for i in layers.size():
		var wt := float(i + 1) * (1.7 if bool(layers[i]["heavy"]) else 1.0)
		wsum += wt
		osum += float(layers[i]["off"]) * wt
	lean = osum / wsum if wsum > 0.0 else 0.0

func tick_game(delta: float) -> void:
	game_t += delta
	# wind gusts
	wind_timer -= delta
	if wind_timer <= 0.0:
		wind_timer = rng.randf_range(2.2, 3.6)
		var mag := rng.randf() * minf(0.55 + float(level) * 0.16, 1.55)
		wind_target = mag if rng.randf() < 0.5 else -mag
	wind = move_toward(wind, wind_target, delta * 0.6)
	if absf(wind) > 0.35 and rng.randf() < delta * 7.0:
		streaks.append({"p": Vector2(rng.randf() * W(),
			rng.randf_range(300.0, 900.0)), "life": rng.randf_range(0.5, 0.9)})
	var si := streaks.size() - 1
	while si >= 0:
		var st: Dictionary = streaks[si]
		st["p"] = (st["p"] as Vector2) + Vector2(wind * 340.0, 12.0) * delta
		st["life"] = float(st["life"]) - delta
		if float(st["life"]) <= 0.0:
			streaks.remove_at(si)
		si -= 1
	match mode:
		"hang":
			hang_t += delta
			cable = move_toward(cable, CABLE_L, delta * 520.0)
			var torque := wind * (0.20 if cur_heavy else 0.52)
			omega += (-(2600.0 / CABLE_L) * sin(theta) + torque) * delta
			omega *= exp(-0.055 * delta)
			theta += omega * delta
		"fall":
			fall_vel.y += GRAV * delta
			fall_vel.x += wind * (18.0 if cur_heavy else 48.0) * delta
			fall_pos += fall_vel * delta
			fall_rot = move_toward(fall_rot, 0.0, delta * 1.7)
			if fall_pos.y >= _land_cy() and fall_vel.y > 0.0:
				fall_pos.y = _land_cy()
				_resolve_land()
				if state != ST_PLAYING:
					return
		"wait":
			wait_t -= delta
			if wait_t <= 0.0:
				_spawn_next()
	for lay in layers:
		lay["squash"] = move_toward(float(lay["squash"]), 0.0, delta * 3.4)
	# camera keeps the landing zone in view as the tower grows
	var top_no_cam := _deck_y() - float(layers.size()) * CONT_H
	var target_cam := maxf(0.0, 806.0 - top_no_cam)
	cam_y = lerpf(cam_y, target_cam, minf(1.0, delta * 4.0))
	var di := debris.size() - 1
	while di >= 0:
		var d: Dictionary = debris[di]
		d["vy"] = float(d["vy"]) + 1500.0 * delta
		d["y"] = float(d["y"]) + float(d["vy"]) * delta
		d["cx"] = float(d["cx"]) + float(d["vx"]) * delta
		d["rot"] = float(d["rot"]) + signf(float(d["vx"])) * delta * 1.3
		if float(d["y"]) > H() + 110.0:
			debris.remove_at(di)
		di -= 1

func hud_text() -> String:
	return "Load %d/%d" % [loaded, quota]

# ---------------------------------------------------------------- drawing
func _draw_container(c: Control, cx: float, cy: float, heavy: bool,
		tone: int, squash: float) -> void:
	var h := CONT_H * (1.0 - squash * 0.16)
	var w := CONT_W * (1.0 + squash * 0.05)
	var base: Color = Color(0.16, 0.19, 0.24) if heavy else tones[tone % tones.size()]
	var rect := Rect2(cx - w / 2.0, cy - h / 2.0, w, h)
	rrect(c, rect, 9, base, base.darkened(0.45), 3)
	# corrugated ribs
	for i in 9:
		var rx := cx - w / 2.0 + 26.0 + float(i) * (w - 52.0) / 8.0
		c.draw_line(Vector2(rx, cy - h / 2.0 + 7.0), Vector2(rx, cy + h / 2.0 - 7.0),
			Color(0, 0, 0, 0.20), 7.0, true)
		c.draw_line(Vector2(rx + 5.0, cy - h / 2.0 + 7.0),
			Vector2(rx + 5.0, cy + h / 2.0 - 7.0), Color(1, 1, 1, 0.13), 3.0, true)
	# top + bottom rails and corner castings
	c.draw_rect(Rect2(cx - w / 2.0, cy - h / 2.0, w, 9), base.lightened(0.22))
	c.draw_rect(Rect2(cx - w / 2.0, cy + h / 2.0 - 9.0, w, 9), base.darkened(0.28))
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			rrect(c, Rect2(cx + sx * (w / 2.0 - 11.0) - 8.0,
				cy + sy * (h / 2.0 - 8.0) - 7.0, 16, 14), 3, base.darkened(0.4))
	if heavy:
		# hazard chevrons + weight plate
		for i in 6:
			var hx := cx - w / 2.0 + 18.0 + float(i) * 26.0
			c.draw_polygon(PackedVector2Array([
				Vector2(hx, cy + h / 2.0 - 12.0), Vector2(hx + 13.0, cy + h / 2.0 - 24.0),
				Vector2(hx + 26.0, cy + h / 2.0 - 12.0)]),
				PackedColorArray([accent()]))
		rrect(c, Rect2(cx + 62.0, cy - 21.0, 74.0, 42.0), 7,
			Color(0.96, 0.94, 0.88), Color(0, 0, 0, 0.4), 2)
		dtext(c, "24t", Vector2(cx + 99.0, cy), 31, Color(0.12, 0.12, 0.14))
		dtext(c, "HEAVY", Vector2(cx - 86.0, cy - 2.0), 27, accent())
	else:
		rrect(c, Rect2(cx + 70.0, cy - 19.0, 58.0, 38.0), 7,
			Color(0.96, 0.94, 0.88, 0.92), Color(0, 0, 0, 0.35), 2)
		dtext(c, "8t", Vector2(cx + 99.0, cy), 29, Color(0.12, 0.12, 0.14))
		rrect(c, Rect2(cx - 138.0, cy - 21.0, 104.0, 38.0), 19,
			Color(0, 0, 0, 0.55))
		dtext(c, "LIGHT", Vector2(cx - 86.0, cy - 2.0), 26, Color.WHITE)

func _draw_port(c: Control) -> void:
	var w := W()
	var h := H()
	# low sun + clouds
	c.draw_circle(Vector2(w - 108.0, 330.0), 58.0, Color(1.0, 0.72, 0.32, 0.28))
	c.draw_circle(Vector2(w - 108.0, 330.0), 40.0, Color(1.0, 0.78, 0.40, 0.9))
	for i in 4:
		var cx := fmod(float(i) * 211.0 + time_alive * (6.0 + wind * 26.0), w + 220.0) - 110.0
		var cy := 318.0 + float(i % 2) * 66.0
		c.draw_circle(Vector2(cx, cy), 30.0, Color(1, 1, 1, 0.16))
		c.draw_circle(Vector2(cx + 36.0, cy + 6.0), 22.0, Color(1, 1, 1, 0.13))
		c.draw_circle(Vector2(cx - 36.0, cy + 8.0), 20.0, Color(1, 1, 1, 0.12))
	# distant port cranes (parallax)
	var far_y := 1010.0 + cam_y * 0.30
	for fx in [86.0, w - 96.0]:
		var sil := Color(0.03, 0.11, 0.16, 0.75)
		c.draw_line(Vector2(fx, far_y), Vector2(fx, far_y - 300.0), sil, 13.0, true)
		c.draw_line(Vector2(fx - 74.0, far_y - 300.0), Vector2(fx + 96.0, far_y - 300.0), sil, 11.0, true)
		c.draw_line(Vector2(fx + 58.0, far_y - 300.0), Vector2(fx + 58.0, far_y - 208.0), sil, 4.0, true)
		rrect(c, Rect2(fx + 24.0, far_y - 208.0, 68.0, 30.0), 4, sil)
	# side container stacks (parallax)
	var side_y := _deck_y() + cam_y * 0.55
	for spec in [[16.0, 0, 0], [16.0, 3, 1], [w - 150.0, 1, 0], [w - 150.0, 4, 1], [w - 150.0, 2, 2]]:
		var idx := int(spec[1])
		var bx := float(spec[0])
		var by := side_y - float(int(spec[2]) + 1) * 52.0
		rrect(c, Rect2(bx, by, 134.0, 50.0), 6,
			tones[idx % tones.size()].darkened(0.25), Color(0, 0, 0, 0.35), 2)
		for i in 4:
			var rx := bx + 18.0 + float(i) * 32.0
			c.draw_line(Vector2(rx, by + 6.0), Vector2(rx, by + 44.0),
				Color(0, 0, 0, 0.22), 5.0, true)
	# sea
	var sea_y := 1124.0 + cam_y * 0.70
	if sea_y < h:
		c.draw_rect(Rect2(0, sea_y, w, h - sea_y), Color(0.05, 0.34, 0.44))
		for i in 7:
			var wy := sea_y + 18.0 + float(i) * 20.0
			var pts := PackedVector2Array()
			for s in 25:
				var t := float(s) / 24.0
				pts.append(Vector2(t * w, wy + sin(t * 22.0 + time_alive * 2.2 \
					+ float(i) * 1.4) * 4.0))
			c.draw_polyline(pts, Color(0.55, 0.85, 0.92, 0.35), 3.0, true)
	# ship hull under the deck
	var dy := _deck_y() + cam_y
	if dy < h + 60.0:
		c.draw_polygon(PackedVector2Array([
			Vector2(70, dy), Vector2(w - 70.0, dy), Vector2(w - 128.0, dy + 128.0),
			Vector2(128, dy + 128.0)]), PackedColorArray([Color(0.13, 0.20, 0.28)]))
		c.draw_rect(Rect2(70, dy, w - 140.0, 16), Color(0.72, 0.30, 0.18))
		for i in 6:
			c.draw_circle(Vector2(150.0 + float(i) * 84.0, dy + 58.0), 13.0,
				Color(0.95, 0.85, 0.55, 0.9))
			c.draw_arc(Vector2(150.0 + float(i) * 84.0, dy + 58.0), 13.0, 0, TAU, 20,
				Color(0, 0, 0, 0.45), 3.0, true)
		dtext(c, "SS QUOTA", Vector2(w / 2.0, dy + 100.0), 30,
			Color(1, 1, 1, 0.75))
	# gulls
	for i in 3:
		var gx := fmod(90.0 + float(i) * 240.0 + time_alive * (16.0 + wind * 30.0), w + 80.0) - 40.0
		var gy := 392.0 + float(i) * 44.0 + sin(time_alive * 1.7 + float(i) * 2.0) * 8.0
		var flap := sin(time_alive * 7.0 + float(i) * 1.9) * 7.0
		c.draw_line(Vector2(gx - 17.0, gy + flap), Vector2(gx, gy), Color(1, 1, 1, 0.8), 4.0, true)
		c.draw_line(Vector2(gx, gy), Vector2(gx + 17.0, gy + flap), Color(1, 1, 1, 0.8), 4.0, true)

func _draw_crane(c: Control) -> void:
	var w := W()
	var steel := Color(0.95, 0.62, 0.13)
	var dark := Color(0.55, 0.34, 0.07)
	# legs with lattice
	for lx in [52.0, w - 52.0]:
		c.draw_line(Vector2(lx - 17.0, 252.0), Vector2(lx - 17.0, H() - 150.0), steel, 11.0, true)
		c.draw_line(Vector2(lx + 17.0, 252.0), Vector2(lx + 17.0, H() - 150.0), steel, 11.0, true)
		for i in 9:
			var y0 := 286.0 + float(i) * 92.0
			c.draw_line(Vector2(lx - 17.0, y0), Vector2(lx + 17.0, y0 + 62.0), dark, 6.0, true)
			c.draw_line(Vector2(lx + 17.0, y0), Vector2(lx - 17.0, y0 + 62.0), dark, 6.0, true)
		rrect(c, Rect2(lx - 34.0, H() - 168.0, 68.0, 26.0), 7, dark)
	# top beam with hazard ends
	rrect(c, Rect2(24.0, 238.0, w - 48.0, 30.0), 9, steel, dark, 3)
	for i in 12:
		var bx := 44.0 + float(i) * 56.0
		c.draw_line(Vector2(bx, 264.0), Vector2(bx + 22.0, 242.0),
			Color(0, 0, 0, 0.18), 7.0, true)
	# operator cab
	rrect(c, Rect2(w - 168.0, 268.0, 74.0, 62.0), 10, Color(0.16, 0.24, 0.32), dark, 3)
	rrect(c, Rect2(w - 158.0, 278.0, 54.0, 34.0), 6, Color(0.62, 0.85, 0.95, 0.9))
	c.draw_circle(Vector2(w - 131.0, 300.0), 9.0, Color(0.98, 0.80, 0.58))
	# wind flag on the beam
	var flag_base := Vector2(86.0, 238.0)
	c.draw_line(flag_base, flag_base + Vector2(0, -52.0), Color(0.9, 0.9, 0.92), 5.0, true)
	var fl := clampf(wind, -1.6, 1.6)
	var flag_len := 26.0 + absf(fl) * 38.0
	var dir := 1.0 if fl >= 0.0 else -1.0
	var flutter := sin(time_alive * (6.0 + absf(fl) * 7.0)) * (3.0 + absf(fl) * 5.0)
	c.draw_polygon(PackedVector2Array([
		flag_base + Vector2(0, -52.0),
		flag_base + Vector2(dir * flag_len, -46.0 + flutter),
		flag_base + Vector2(0, -34.0)]),
		PackedColorArray([Color(0.92, 0.30, 0.24)]))
	# trolley
	var piv := _pivot()
	rrect(c, Rect2(piv.x - 42.0, 240.0, 84.0, 34.0), 9,
		Color(0.20, 0.26, 0.34), dark, 3)
	c.draw_circle(piv + Vector2(-24.0, -2.0), 9.0, accent2())
	c.draw_circle(piv + Vector2(24.0, -2.0), 9.0, accent2())

func _draw_panel(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 98, w - 56, 84), 24, panel_col(), Color(1, 1, 1, 0.22), 2)
	dtext(c, "STABILITY", Vector2(138, 126), 26, ink())
	var frac := clampf(stability / 100.0, 0.0, 1.0)
	rrect(c, Rect2(52, 142, 238, 20), 10, Color(0, 0, 0, 0.5))
	var bar_col := Color(0.35, 0.85, 0.45)
	if stability < 34.0:
		bar_col = Color(0.95, 0.35, 0.30)
	elif stability < 60.0:
		bar_col = Color(0.98, 0.72, 0.25)
	if frac > 0.01:
		rrect(c, Rect2(52, 142, 238.0 * frac, 20), 10, bar_col)
	dtext(c, "%d%%" % int(round(stability)), Vector2(338, 152), 27, bar_col)
	# wind meter: arrows pointing with the wind
	dtext(c, "WIND", Vector2(452, 126), 26, ink())
	var strength := int(round(absf(wind) / 1.55 * 3.0))
	var dir := 1.0 if wind >= 0.0 else -1.0
	for i in 3:
		var ax := 520.0 + float(i) * 44.0
		var acol := accent2() if i < strength else Color(1, 1, 1, 0.20)
		c.draw_polygon(PackedVector2Array([
			Vector2(ax - dir * 14.0, 140.0), Vector2(ax + dir * 16.0, 152.0),
			Vector2(ax - dir * 14.0, 164.0)]), PackedColorArray([acol]))
	if absf(wind_target - wind) > 0.65:
		dtext(c, "gust!", Vector2(452, 158), 26, Color(1.0, 0.62, 0.4))
	# current box chip under the panel
	var chip := "HEAVY 24t · sways less, overhang x2" if cur_heavy \
		else "LIGHT 8t · wind pushes it wide"
	var chip_w := 560.0 if cur_heavy else 480.0
	rrect(c, Rect2(w / 2.0 - chip_w / 2.0, 190, chip_w, 38), 19,
		Color(0, 0, 0, 0.45), accent() if cur_heavy else accent2(), 2)
	dtext(c, chip, Vector2(w / 2.0, 209), 26,
		accent() if cur_heavy else Color(1, 1, 1, 0.92))

func draw_game(c: Control) -> void:
	_draw_port(c)
	_draw_crane(c)
	# wind streaks
	for st in streaks:
		var p: Vector2 = st["p"]
		c.draw_line(p, p + Vector2(wind * 74.0, 3.0),
			Color(1, 1, 1, 0.38), 4.0, true)
	# stack
	for i in layers.size():
		var lay: Dictionary = layers[i]
		var cy := _deck_y() - (float(i) + 0.5) * CONT_H + cam_y
		if cy > H() + 70.0 or cy < -70.0:
			continue
		var cx := _centre_x() + float(lay["off"])
		if absf(float(lay["tilt"])) > 0.004:
			c.draw_set_transform(Vector2(cx, cy), float(lay["tilt"]), Vector2.ONE)
			_draw_container(c, 0.0, 0.0, bool(lay["heavy"]), int(lay["tone"]),
				float(lay["squash"]))
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			_draw_container(c, cx, cy, bool(lay["heavy"]), int(lay["tone"]),
				float(lay["squash"]))
	# landing shadow + support guides
	if mode == "hang" or mode == "fall":
		var box_pos := _hang_pos() if mode == "hang" else fall_pos
		var top_cx := _centre_x() + _top_off()
		var guide := Color(0.45, 1.0, 0.55, 0.8) \
			if absf(box_pos.x - top_cx) <= 20.0 else Color(1, 1, 1, 0.32)
		c.draw_line(Vector2(top_cx - CONT_W / 2.0, _stack_top_y() + 6.0),
			Vector2(top_cx - CONT_W / 2.0, box_pos.y + CONT_H / 2.0), guide, 2.5, true)
		c.draw_line(Vector2(top_cx + CONT_W / 2.0, _stack_top_y() + 6.0),
			Vector2(top_cx + CONT_W / 2.0, box_pos.y + CONT_H / 2.0), guide, 2.5, true)
		var sh := PackedVector2Array()
		for i in 24:
			var a := TAU * float(i) / 24.0
			sh.append(Vector2(box_pos.x + cos(a) * CONT_W * 0.44,
				_stack_top_y() + 8.0 + sin(a) * 10.0))
		c.draw_polygon(sh, PackedColorArray([Color(0, 0, 0, 0.28)]))
	# hanging / falling box with cable + spreader
	if mode == "hang":
		var pos := _hang_pos()
		var piv := _pivot()
		var spread_y := pos.y - CONT_H / 2.0 - 16.0
		c.draw_line(piv, Vector2(pos.x - 96.0, spread_y), Color(0.12, 0.14, 0.18), 5.0, true)
		c.draw_line(piv, Vector2(pos.x + 96.0, spread_y), Color(0.12, 0.14, 0.18), 5.0, true)
		c.draw_line(piv, Vector2(pos.x, spread_y), Color(0.12, 0.14, 0.18), 3.5, true)
		rrect(c, Rect2(pos.x - 118.0, spread_y - 8.0, 236.0, 16.0), 6,
			Color(0.20, 0.26, 0.34), Color(0, 0, 0, 0.4), 2)
		for sx in [-96.0, 96.0]:
			c.draw_line(Vector2(pos.x + sx, spread_y + 8.0),
				Vector2(pos.x + sx, pos.y - CONT_H / 2.0 + 4.0),
				Color(0.12, 0.14, 0.18), 5.0, true)
		c.draw_set_transform(pos, theta * 0.85, Vector2.ONE)
		_draw_container(c, 0.0, 0.0, cur_heavy, cur_tone, 0.0)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	elif mode == "fall":
		c.draw_set_transform(fall_pos, fall_rot, Vector2.ONE)
		_draw_container(c, 0.0, 0.0, cur_heavy, cur_tone, 0.0)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# debris
	for d in debris:
		c.draw_set_transform(Vector2(float(d["cx"]), float(d["y"])),
			float(d["rot"]), Vector2.ONE)
		_draw_container(c, 0.0, 0.0, bool(d["heavy"]), int(d["tone"]), 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	_draw_panel(c)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	var bob := sin(time_alive * 1.6) * 5.0
	c.draw_circle(center + Vector2(0, 10), 156.0, Color(accent2(), 0.14))
	c.draw_circle(center + Vector2(0, 10), 124.0, Color(accent(), 0.12))
	# crane beam + legs
	var steel := Color(0.95, 0.62, 0.13)
	for lx in [-138.0, 138.0]:
		c.draw_line(center + Vector2(lx, -118 + bob), center + Vector2(lx, 128 + bob), steel, 12.0, true)
	rrect(c, Rect2(center + Vector2(-162, -140 + bob), Vector2(324, 26)), 9, steel)
	# swinging heavy box on cables
	var swing := sin(time_alive * 1.9) * 0.30
	var piv := center + Vector2(0, -114 + bob)
	var pos := piv + Vector2(sin(swing), cos(swing)) * 150.0
	c.draw_line(piv, pos + Vector2(-70, -46), Color(0.10, 0.12, 0.16), 5.0, true)
	c.draw_line(piv, pos + Vector2(70, -46), Color(0.10, 0.12, 0.16), 5.0, true)
	c.draw_set_transform(pos, swing * 0.85, Vector2.ONE)
	_draw_container(c, 0.0, 0.0, true, 0, 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# stack below + flag
	_draw_container(c, center.x - 8.0, center.y + 96.0 + bob, false, 0, 0.0)
	_draw_container(c, center.x + 10.0, center.y + 138.0 + bob, false, 1, 0.0)
	c.draw_line(center + Vector2(-138, -114 + bob), center + Vector2(-138, -66 + bob),
		Color(0.9, 0.9, 0.92), 5.0, true)
	c.draw_polygon(PackedVector2Array([center + Vector2(-138, -108 + bob),
		center + Vector2(-86, -96 + bob + sin(time_alive * 8.0) * 4.0),
		center + Vector2(-138, -82 + bob)]),
		PackedColorArray([Color(0.92, 0.30, 0.24)]))
	c.draw_polygon(star_points(center + Vector2(158, -96 + bob), 19, 9),
		PackedColorArray([accent()]))

func _predicted_land_x() -> float:
	# simulate the fall from the current swing state
	var pos := _hang_pos()
	var vel := Vector2(cos(theta), -sin(theta)) * (omega * cable)
	var dt := 1.0 / 60.0
	for i in 140:
		vel.y += GRAV * dt
		vel.x += wind * (18.0 if cur_heavy else 48.0) * dt
		pos += vel * dt
		if pos.y >= _land_cy():
			break
	return pos.x

func selftest_step(_i: int) -> void:
	if mode != "hang" or cable < CABLE_L - 4.0:
		return
	# aim near the support centre, nudged against the lean, with a little
	# deliberate variety so overhangs show in screenshots
	var offsets := [0.0, 22.0, 0.0, -20.0, 0.0, 16.0]
	var target := clampf(_top_off() * 0.55 - lean * 0.45, -64.0, 64.0)
	if stability > 45.0:
		target += float(offsets[drops % offsets.size()])
	var land_x := _predicted_land_x()
	if absf(land_x - (_centre_x() + target)) <= 13.0 or hang_t > 6.0:
		press(Vector2(W() / 2.0, H() / 2.0))
