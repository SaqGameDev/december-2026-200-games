# Rocket Stack Assembly — one-tap stacker with a fuel twist. A crane
# slides each rocket stage back and forth over the pad; tap to drop it.
# Only a perfectly centred stage seals cleanly and pumps fuel into the
# tank. Fill the tank and the finished rocket launches for a bonus,
# then assembly of the next rocket begins. Rough landings lean the
# stack, stressed joints leak fuel, overhanging stages fall, and a
# stack that leans too far topples. Ten stages is the pad limit: a
# rocket that reaches it short of a full tank launches at reduced
# bonus if it holds any real fuel, otherwise the launch is scrubbed.
extends "res://scripts/core.gd"

var stages: Array = []       # {off, idx, squash, seed}
var falling: Array = []      # {cx, y, idx, vy, vx, rot}
var sparks: Array = []       # ambient pad sparks {p, v, r, ph}
var cur_off: float = -168.0
var cur_dir: float = 1.0
var speed: float = 270.0
var drop_anim: float = 0.0
var phase: String = "stack"  # stack / launch / recover
var launch_t: float = 0.0
var launch_bonus: int = 0
var launch_paid: bool = false
var recover_t: float = 0.0
var fuel: int = 0
var tank_cap: int = 3
var launches_done: int = 0
var launches_needed: int = 2
var hearts: int = 3
var streak: int = 0
var drops_made: int = 0
var lean: float = 0.0
var game_t: float = 0.0
var perfect_window: float = 20.0
var warned: bool = false
var bot_next_i: int = 4

const STAGE_H := 62.0
const MAX_STAGES := 10
const TOPPLE_LEAN := 118.0
const SLIDE_RANGE := 168.0

var stage_names := ["BOOSTER", "TANK", "TANK", "CREW", "PAYLOAD",
	"TANK", "CREW", "PAYLOAD", "TANK", "CAPSULE"]
var stage_widths := [292.0, 276.0, 260.0, 244.0, 228.0, 214.0,
	200.0, 188.0, 176.0, 164.0]
var stage_cols: Array[Color] = [
	Color(0.92, 0.93, 0.96), Color(0.95, 0.55, 0.22),
	Color(0.30, 0.72, 0.78), Color(0.92, 0.93, 0.96),
	Color(0.55, 0.62, 0.95), Color(0.95, 0.55, 0.22),
	Color(0.40, 0.82, 0.55), Color(0.88, 0.45, 0.62),
	Color(0.30, 0.72, 0.78), Color(0.98, 0.80, 0.30)]
var stage_stripes: Array[Color] = [
	Color(0.88, 0.28, 0.24), Color(0.92, 0.93, 0.96),
	Color(0.12, 0.36, 0.52), Color(0.88, 0.28, 0.24),
	Color(0.92, 0.93, 0.96), Color(0.55, 0.30, 0.12),
	Color(0.12, 0.42, 0.30), Color(0.92, 0.93, 0.96),
	Color(0.12, 0.36, 0.52), Color(0.88, 0.28, 0.24)]

func game_config() -> Dictionary:
	return {
		"title": "Rocket Stack Assembly",
		"subtitle": "Perfect stages pump the fuel.",
		"howto": "The booster is already mounted on the pad. Tap anywhere to drop the sliding stage onto the rocket. A stage that lands perfectly centred — watch the guide lines turn green — seals cleanly and pumps one unit of fuel into the tank. Fill the tank and the rocket launches for a bonus, then you assemble the next one.\n\nRough landings lean the stack. A badly stressed joint leaks fuel back out, a stage dropped with too much overhang falls off the pad, and a stack that leans too far topples. You have three hearts. The pad holds ten stages: reach the limit short of a full tank and the rocket launches at reduced bonus, or is scrubbed if it is nearly dry.\n\nLaunch every rocket on the manifest to clear the level. Higher levels slide faster, shrink the perfect window and ask for more launches.",
		"hint": "Tap to drop — centre it for fuel!",
		"motif": "rocketstack",
		"has_levels": true,
		"bg_top": Color(0.05, 0.08, 0.24), "bg_bot": Color(0.16, 0.10, 0.30),
		"accent": Color(1.0, 0.62, 0.25), "accent2": Color(0.35, 0.85, 0.90),
		"panel": Color(0.07, 0.09, 0.24, 0.94),
	}

func _centre_x() -> float: return W() / 2.0
func _ground_y() -> float: return H() - 236.0
func _cur_idx() -> int: return mini(stages.size(), MAX_STAGES - 1)
func _cur_w() -> float: return float(stage_widths[_cur_idx()])

func _top_off() -> float:
	if stages.is_empty():
		return 0.0
	return float(stages[stages.size() - 1]["off"])

func _top_w() -> float:
	if stages.is_empty():
		return 380.0
	return float(stage_widths[int(stages[stages.size() - 1]["idx"])])

func _landing_y() -> float:
	return _ground_y() - float(stages.size() + 1) * STAGE_H

func _stage_top_y(index: int) -> float:
	return _ground_y() - float(index + 1) * STAGE_H

func _msg_y() -> float:
	return clampf(_landing_y() - 178.0, 296.0, 920.0)

func _compute_lean() -> float:
	var wsum := 0.0
	var osum := 0.0
	for i in stages.size():
		var wt := float(i + 1)
		wsum += wt
		osum += float(stages[i]["off"]) * wt
	return osum / wsum if wsum > 0.0 else 0.0

func reset_game() -> void:
	if level < 4:
		launches_needed = 2
	elif level < 7:
		launches_needed = 3
	elif level < 10:
		launches_needed = 4
	else:
		launches_needed = 5
	tank_cap = 3 if level <= 2 else (4 if level <= 6 else 5)
	perfect_window = maxf(14.0, 21.0 - float(level))
	hearts = 3
	launches_done = 0
	drops_made = 0
	streak = 0
	lean = 0.0
	game_t = 0.0
	warned = false
	bot_next_i = 4
	falling.clear()
	sparks.clear()
	for i in 26:
		sparks.append({"p": Vector2(rng.randf() * W(),
			rng.randf_range(240.0, H() - 260.0)),
			"v": rng.randf_range(8.0, 26.0), "r": rng.randf_range(1.5, 3.2),
			"ph": rng.randf() * TAU})
	_new_rocket()

func _new_rocket() -> void:
	# the booster comes pre-mounted on the pad; you stack on top of it
	stages = [{"off": 0.0, "idx": 0, "squash": 0.0, "seed": 7}]
	fuel = 0
	lean = 0.0
	warned = false
	phase = "stack"
	drop_anim = 0.0
	launch_t = 0.0
	launch_paid = false
	_spawn_next()

func _spawn_next() -> void:
	speed = minf(255.0 + float(stages.size()) * 17.0
		+ float(level - 1) * 23.0, 630.0)
	cur_dir = 1.0 if rng.randf() < 0.5 else -1.0
	cur_off = -SLIDE_RANGE * cur_dir

func press(_pos: Vector2) -> void:
	if phase != "stack" or drop_anim > 0.0:
		return
	drop_anim = 0.0001
	sfx("tap", 0.9)

func _lose_heart(reason: String) -> bool:
	# returns true if the game ended
	hearts -= 1
	streak = 0
	do_shake(11.0)
	buzz(80)
	if hearts <= 0:
		game_over(false, reason)
		return true
	return false

func _resolve_drop() -> void:
	drops_made += 1
	var rel := cur_off - _top_off()
	var land_cx := _centre_x() + cur_off
	var land_y := _landing_y()
	var overhang_limit := (_cur_w() + _top_w()) / 2.0 - 78.0
	if not stages.is_empty() and absf(rel) > overhang_limit:
		falling.append({"cx": land_cx, "y": land_y + STAGE_H / 2.0,
			"idx": _cur_idx(), "vy": 30.0,
			"vx": signf(rel) * 135.0, "rot": 0.0})
		sfx("fail", 0.85)
		var leaked := fuel > 0
		fuel = maxi(0, fuel - 1)
		if _lose_heart("The last stage fell at %d of %d launches."
				% [launches_done, launches_needed]):
			return
		popup(Vector2(W() / 2.0, _msg_y()),
			"Stage lost! Fuel leaked" if leaked else "Stage lost!",
			Color(1.0, 0.55, 0.45))
		_spawn_next()
		return
	var idx := _cur_idx()
	stages.append({"off": cur_off, "idx": idx, "squash": 0.65,
		"seed": rng.randi_range(0, 40)})
	for i in stages.size() - 1:
		var lay: Dictionary = stages[i]
		lay["squash"] = maxf(float(lay["squash"]), 0.28)
	lean = _compute_lean()
	var perfect := absf(rel) <= perfect_window
	if perfect:
		streak += 1
		fuel = mini(tank_cap, fuel + 1)
		add_score(55 + streak * 20, Vector2(land_cx, land_y - 26.0),
			accent())
		popup(Vector2(W() / 2.0, _msg_y()),
			"PERFECT! Fuel %d/%d" % [fuel, tank_cap],
			Color(0.55, 1.0, 0.62))
		burst(Vector2(land_cx, land_y + 14.0), Color(1.0, 0.82, 0.40),
			22, 290.0)
		sfx("merge", 0.95 + float(streak) * 0.06)
		buzz(24)
	elif absf(rel) > 92.0:
		streak = 0
		add_score(15, Vector2(land_cx, land_y - 26.0), Color.WHITE)
		if fuel > 0:
			fuel -= 1
			popup(Vector2(W() / 2.0, _msg_y()),
				"Joint stressed — fuel leaked!", Color(1.0, 0.62, 0.42))
		else:
			popup(Vector2(W() / 2.0, _msg_y()),
				"Rough landing — it leans!", Color(1.0, 0.62, 0.42))
		do_shake(6.0)
		sfx("hit", 0.75)
		buzz(45)
	else:
		streak = 0
		add_score(25 + stages.size() * 5, Vector2(land_cx, land_y - 26.0),
			Color.WHITE)
		sfx("hit", 1.05)
		buzz(14)
	if absf(lean) > TOPPLE_LEAN:
		_topple()
		return
	if fuel >= tank_cap:
		_begin_launch(false)
		return
	if stages.size() >= MAX_STAGES:
		if fuel >= 2:
			popup(Vector2(W() / 2.0, _msg_y()),
				"Pad limit — partial launch!", accent())
			_begin_launch(true)
		else:
			for i in stages.size():
				var lay2: Dictionary = stages[i]
				falling.append({"cx": _centre_x() + float(lay2["off"]),
					"y": _stage_top_y(i) + STAGE_H / 2.0,
					"idx": int(lay2["idx"]), "vy": -20.0 - float(i) * 16.0,
					"vx": (60.0 + float(i) * 30.0)
						* (1.0 if i % 2 == 0 else -1.0), "rot": 0.0})
			stages.clear()
			fuel = 0
			lean = 0.0
			sfx("fail", 0.7)
			if _lose_heart("The last rocket was scrubbed nearly dry."):
				return
			popup(Vector2(W() / 2.0, _msg_y()),
				"Scrubbed — tank nearly dry!", Color(1.0, 0.55, 0.45))
			phase = "recover"
			recover_t = 1.0
		return
	_spawn_next()

func _begin_launch(partial: bool) -> void:
	phase = "launch"
	launch_t = 0.0
	launch_paid = false
	var base := 320 + stages.size() * 45 + streak * 25
	launch_bonus = int(float(base) * 0.45) if partial else base
	sfx("select", 0.8)
	buzz(35)

func _topple() -> void:
	for i in stages.size():
		var lay: Dictionary = stages[i]
		falling.append({"cx": _centre_x() + float(lay["off"]),
			"y": _stage_top_y(i) + STAGE_H / 2.0,
			"idx": int(lay["idx"]), "vy": -30.0 - float(i) * 22.0,
			"vx": signf(lean if lean != 0.0 else 1.0)
				* (65.0 + float(i) * 38.0), "rot": 0.0})
	stages.clear()
	fuel = 0
	lean = 0.0
	sfx("fail", 0.65)
	if _lose_heart("The rocket leaned too far and toppled."):
		return
	popup(Vector2(W() / 2.0, _msg_y()), "It toppled! Fuel lost",
		Color(1.0, 0.55, 0.45))
	phase = "recover"
	recover_t = 1.0

func tick_game(delta: float) -> void:
	game_t += delta
	for lay in stages:
		lay["squash"] = move_toward(float(lay["squash"]), 0.0, delta * 3.6)
	if phase == "launch":
		launch_t += delta
		if launch_t >= 0.45 and not launch_paid:
			launch_paid = true
			add_score(launch_bonus, Vector2(W() / 2.0, 408.0), accent())
			popup(Vector2(W() / 2.0, 330.0), "LIFTOFF!",
				Color(0.55, 1.0, 0.62))
			burst(Vector2(_centre_x(), _ground_y() - 10.0),
				Color(1.0, 0.72, 0.35), 34, 380.0)
			do_shake(9.0)
			sfx("levelup", 0.9)
			buzz(70)
		if launch_t > 0.25 and rng.randf() < 0.75:
			burst(Vector2(_centre_x() + rng.randf_range(-120.0, 120.0),
				_ground_y() + rng.randf_range(-6.0, 26.0)),
				Color(0.85, 0.85, 0.92), 5, 150.0)
		if launch_t >= 1.55:
			launches_done += 1
			if launches_done >= launches_needed:
				add_score(hearts * 100)
				game_over(true, "All %d rockets launched. Manifest clear!"
					% launches_needed)
				return
			popup(Vector2(W() / 2.0, 330.0),
				"Rocket %d away — build the next!" % launches_done,
				accent2())
			_new_rocket()
	elif phase == "recover":
		recover_t -= delta
		if recover_t <= 0.0:
			_new_rocket()
	elif drop_anim > 0.0:
		drop_anim += delta / 0.16
		if drop_anim >= 1.0:
			drop_anim = 0.0
			_resolve_drop()
			if state != ST_PLAYING:
				return
	else:
		cur_off += speed * cur_dir * delta
		if cur_off < -SLIDE_RANGE:
			cur_off = -SLIDE_RANGE
			cur_dir = 1.0
		if cur_off > SLIDE_RANGE:
			cur_off = SLIDE_RANGE
			cur_dir = -1.0
	lean = _compute_lean()
	if phase == "stack" and absf(lean) > 84.0 and not warned:
		warned = true
		popup(Vector2(W() / 2.0, _msg_y()),
			"It's leaning — drop against it!", Color(1.0, 0.55, 0.45))
		sfx("pop", 0.7)
		buzz(45)
	elif absf(lean) < 52.0:
		warned = false
	for m in sparks:
		var p: Vector2 = m["p"]
		p.y -= float(m["v"]) * delta
		p.x += sin(game_t * 1.1 + float(m["ph"])) * 16.0 * delta
		if p.y < 210.0:
			p.y = H() - 270.0
			p.x = rng.randf() * W()
		m["p"] = p
	var fi := falling.size() - 1
	while fi >= 0:
		var f: Dictionary = falling[fi]
		f["vy"] = float(f["vy"]) + 1500.0 * delta
		f["y"] = float(f["y"]) + float(f["vy"]) * delta
		f["cx"] = float(f["cx"]) + float(f["vx"]) * delta
		f["rot"] = float(f["rot"]) + signf(float(f["vx"])) * delta * 1.7
		if float(f["y"]) > H() + 90.0:
			falling.remove_at(fi)
		fi -= 1

func hud_text() -> String:
	return "Rockets %d/%d" % [launches_done, launches_needed]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float,
		colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_stage(c: Control, cx: float, cy: float, idx: int,
		squash: float, seed_v: int, is_top: bool) -> void:
	var w := float(stage_widths[idx]) * (1.0 + squash * 0.045)
	var h := STAGE_H * (1.0 - squash * 0.18)
	var body: Color = stage_cols[idx]
	var stripe: Color = stage_stripes[idx]
	# fins and engine nozzle on the booster
	if idx == 0:
		for side in [-1.0, 1.0]:
			c.draw_polygon(PackedVector2Array([
				Vector2(cx + side * (w / 2.0 - 34.0), cy - h / 2.0 + 8.0),
				Vector2(cx + side * (w / 2.0 + 30.0), cy + h / 2.0 + 16.0),
				Vector2(cx + side * (w / 2.0 - 6.0), cy + h / 2.0 + 16.0)]),
				PackedColorArray([stripe.darkened(0.12)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(cx - 34.0, cy + h / 2.0), Vector2(cx + 34.0, cy + h / 2.0),
			Vector2(cx + 48.0, cy + h / 2.0 + 26.0),
			Vector2(cx - 48.0, cy + h / 2.0 + 26.0)]),
			PackedColorArray([Color(0.32, 0.34, 0.42)]))
	# nose cone is fitted for launch, once the tank is full
	if is_top and phase == "launch":
		var cone_w := w * 0.66
		c.draw_polygon(PackedVector2Array([
			Vector2(cx - cone_w / 2.0, cy - h / 2.0 + 2.0),
			Vector2(cx, cy - h / 2.0 - 52.0),
			Vector2(cx + cone_w / 2.0, cy - h / 2.0 + 2.0)]),
			PackedColorArray([Color(0.88, 0.28, 0.24)]))
		c.draw_circle(Vector2(cx, cy - h / 2.0 - 52.0), 7.0, accent())
		c.draw_line(Vector2(cx - cone_w * 0.28, cy - h / 2.0 - 24.0),
			Vector2(cx + cone_w * 0.28, cy - h / 2.0 - 24.0),
			Color(1, 1, 1, 0.75), 5.0, true)
	rrect(c, Rect2(cx - w / 2.0, cy - h / 2.0, w, h), 13, body,
		body.darkened(0.38), 3)
	rrect(c, Rect2(cx - w / 2.0 + 6.0, cy - h / 2.0 + 5.0, w - 12.0,
		h * 0.32), 9, Color(1, 1, 1, 0.30))
	# painted stripe + joint band
	c.draw_rect(Rect2(cx - w / 2.0 + 4.0, cy + h * 0.16, w - 8.0, 11.0),
		stripe)
	c.draw_line(Vector2(cx - w / 2.0 + 4.0, cy - h / 2.0 + 7.0),
		Vector2(cx + w / 2.0 - 4.0, cy - h / 2.0 + 7.0),
		Color(0.20, 0.22, 0.34, 0.55), 4.0, true)
	# portholes
	var ports := 3 if idx == 3 or idx == 6 or idx == 9 else 2
	for k in ports:
		var px := cx - w * 0.36 + float(k) * 30.0
		c.draw_circle(Vector2(px, cy - 4.0), 11.0, Color(0.14, 0.30, 0.48))
		c.draw_arc(Vector2(px, cy - 4.0), 11.0, 0, TAU, 20,
			Color(0.85, 0.88, 0.94), 3.0, true)
		c.draw_circle(Vector2(px - 3.5, cy - 7.5), 3.5,
			Color(0.85, 0.95, 1.0, 0.9))
	# stage name + rivets, seed shifts the rivet row
	dtext(c, stage_names[idx], Vector2(cx + w * 0.15, cy - 5.0),
		mini(25, int(w * 0.125)),
		Color(0.16, 0.18, 0.32))
	for k in 6:
		var rx := cx - w / 2.0 + 18.0 + float(k) * (w - 36.0) / 5.0
		var ry := cy + h / 2.0 - 7.0 + float((seed_v + k) % 2) * 2.0
		c.draw_circle(Vector2(rx, ry), 2.8, Color(0.25, 0.27, 0.40, 0.7))

func _draw_scene(c: Control) -> void:
	var w := W()
	var h := H()
	var gy := _ground_y()
	# moon + distant hills
	c.draw_circle(Vector2(w - 88.0, 268.0), 52.0, Color(0.95, 0.94, 0.85, 0.16))
	c.draw_circle(Vector2(w - 88.0, 268.0), 36.0, Color(0.96, 0.95, 0.88))
	c.draw_circle(Vector2(w - 100.0, 258.0), 8.0, Color(0.84, 0.83, 0.76))
	c.draw_circle(Vector2(w - 76.0, 280.0), 6.0, Color(0.84, 0.83, 0.76))
	var hill := PackedVector2Array()
	for i in 25:
		var t := float(i) / 24.0
		hill.append(Vector2(t * w, gy + 66.0 - sin(t * PI * 2.3) * 34.0
			- sin(t * PI) * 26.0))
	hill.append(Vector2(w, h))
	hill.append(Vector2(0, h))
	c.draw_polygon(hill, PackedColorArray([Color(0.10, 0.16, 0.30)]))
	# ground apron
	c.draw_rect(Rect2(0, gy + 58.0, w, h - gy - 58.0),
		Color(0.16, 0.18, 0.30))
	for k in 9:
		var lx := 30.0 + float(k) * 82.0
		c.draw_line(Vector2(lx, gy + 96.0), Vector2(lx + 44.0, gy + 96.0),
			Color(1.0, 0.80, 0.35, 0.5), 6.0, true)
	# launch pad platform + flame trench
	rrect(c, Rect2(104, gy, w - 208.0, 34), 9, Color(0.42, 0.45, 0.56),
		Color(0.62, 0.65, 0.76), 3)
	for k in 7:
		var px := 140.0 + float(k) * 74.0
		c.draw_line(Vector2(px, gy + 4.0), Vector2(px, gy + 30.0),
			Color(0.30, 0.32, 0.42), 4.0, true)
	rrect(c, Rect2(_centre_x() - 86.0, gy + 34.0, 172, 30), 8,
		Color(0.08, 0.08, 0.16))
	dtext(c, "PAD 145", Vector2(_centre_x(), gy + 50.0), 25,
		Color(1.0, 0.80, 0.35, 0.95))
	# pad edge lights, blinking
	for k in 6:
		var lx2 := 124.0 + float(k) * 95.0
		var on := sin(time_alive * 3.2 + float(k) * 1.1) > 0.0
		c.draw_circle(Vector2(lx2, gy - 6.0), 6.0,
			Color(1.0, 0.45, 0.35) if on else Color(0.45, 0.25, 0.28))
	# gantry tower, left, with a service arm to the stack
	var gx := 62.0
	var gtop := 332.0
	for side in [0.0, 44.0]:
		c.draw_line(Vector2(gx + side, gy), Vector2(gx + side, gtop),
			Color(0.55, 0.42, 0.30), 9.0, true)
	var seg := 0
	while gtop + float(seg) * 74.0 < gy - 40.0:
		var y0 := gtop + float(seg) * 74.0
		c.draw_line(Vector2(gx, y0), Vector2(gx + 44.0, y0),
			Color(0.55, 0.42, 0.30), 6.0, true)
		c.draw_line(Vector2(gx, y0), Vector2(gx + 44.0, y0 + 74.0),
			Color(0.48, 0.36, 0.26), 5.0, true)
		c.draw_line(Vector2(gx + 44.0, y0), Vector2(gx, y0 + 74.0),
			Color(0.48, 0.36, 0.26), 5.0, true)
		seg += 1
	rrect(c, Rect2(gx - 8.0, gtop - 34.0, 62, 36), 8,
		Color(0.88, 0.50, 0.24), Color(0.60, 0.32, 0.14), 3)
	var blink := sin(time_alive * 4.0) > 0.2
	c.draw_circle(Vector2(gx + 23.0, gtop - 44.0), 8.0,
		Color(1.0, 0.35, 0.30) if blink else Color(0.5, 0.25, 0.25))
	var arm_y := clampf(_landing_y() + STAGE_H + 30.0, 430.0, gy - 90.0)
	var arm_end := _centre_x() - _top_w() / 2.0 - 14.0
	if phase == "launch":
		arm_end = gx + 70.0
	c.draw_line(Vector2(gx + 44.0, arm_y), Vector2(arm_end, arm_y),
		Color(0.62, 0.48, 0.34), 10.0, true)
	c.draw_line(Vector2(gx + 44.0, arm_y - 34.0), Vector2(arm_end, arm_y),
		Color(0.52, 0.40, 0.28), 5.0, true)
	c.draw_circle(Vector2(arm_end, arm_y), 9.0, accent2())
	# fuel farm: storage sphere + pipe to the pad, right
	var tank := Vector2(w - 92.0, gy - 58.0)
	c.draw_line(tank + Vector2(-26, 34), tank + Vector2(-34, 92),
		Color(0.40, 0.44, 0.56), 9.0, true)
	c.draw_line(tank + Vector2(26, 34), tank + Vector2(34, 92),
		Color(0.40, 0.44, 0.56), 9.0, true)
	c.draw_circle(tank, 52.0, Color(0.88, 0.90, 0.95))
	c.draw_arc(tank, 52.0, 0, TAU, 36, Color(0.55, 0.58, 0.70), 4.0, true)
	var fill_frac := float(fuel) / float(maxi(tank_cap, 1))
	if fill_frac > 0.01:
		c.draw_circle(tank + Vector2(0, 26.0 - fill_frac * 30.0),
			30.0 * fill_frac + 8.0, Color(1.0, 0.62, 0.25, 0.85))
	c.draw_line(tank + Vector2(-40, 6), tank + Vector2(40, 6),
		Color(0.88, 0.28, 0.24), 9.0, true)
	dtext(c, "FUEL", tank + Vector2(0, -14), 24, Color(0.20, 0.22, 0.38))
	c.draw_line(Vector2(tank.x - 30.0, gy + 16.0),
		Vector2(_centre_x() + 150.0, gy + 16.0), Color(0.50, 0.54, 0.66), 8.0, true)
	# windsock + flag
	var sock := Vector2(150.0, gy + 58.0)
	c.draw_line(sock, sock + Vector2(0, -86), Color(0.75, 0.78, 0.86), 6.0, true)
	var wave := sin(time_alive * 5.0) * 7.0
	c.draw_polygon(PackedVector2Array([
		sock + Vector2(0, -86), sock + Vector2(56, -78 + wave),
		sock + Vector2(56, -62 + wave), sock + Vector2(0, -66)]),
		PackedColorArray([Color(0.95, 0.55, 0.22)]))
	# drifting sparks / stars low over the pad
	for m in sparks:
		c.draw_circle(m["p"], float(m["r"]), Color(1.0, 0.88, 0.62, 0.5))

func _draw_panel(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 98, w - 56, 92), 24, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	dtext(c, "FUEL", Vector2(84, 128), 26, ink())
	for i in tank_cap:
		var seg := Rect2(138.0 + float(i) * 50.0, 114, 42, 28)
		var full := i < fuel
		rrect(c, seg, 9,
			Color(1.0, 0.62, 0.25) if full else Color(0, 0, 0, 0.45),
			Color(1.0, 0.85, 0.55) if full else Color(1, 1, 1, 0.35), 2)
		if full:
			c.draw_polygon(star_points(seg.get_center(), 10, 5),
				PackedColorArray([Color(1.0, 0.95, 0.75)]))
	for i in 3:
		var hp := Vector2(502.0 + float(i) * 52.0, 128.0)
		var hcol := Color(0.95, 0.36, 0.42) if i < hearts \
			else Color(1, 1, 1, 0.22)
		c.draw_polygon(heart_points(hp, 18.0), PackedColorArray([hcol]))
	dtext(c, "Rockets", Vector2(96, 166), 26, ink())
	for i in launches_needed:
		var pp := Vector2(172.0 + float(i) * 38.0, 166.0)
		if i < launches_done:
			c.draw_polygon(PackedVector2Array([
				pp + Vector2(-9, 12), pp + Vector2(0, -16),
				pp + Vector2(9, 12)]),
				PackedColorArray([accent2()]))
			c.draw_circle(pp + Vector2(0, 2), 4.5, Color(0.10, 0.20, 0.30))
		else:
			c.draw_arc(pp, 13.0, 0, TAU, 22, Color(1, 1, 1, 0.45), 3.0, true)
	dtext(c, "Stage %d" % (stages.size() + (1 if phase == "stack" else 0)),
		Vector2(432, 166), 25, ink())
	if streak >= 2:
		dtext(c, "Streak x%d" % streak, Vector2(588, 166), 26, accent())
	else:
		dtext(c, "Perfect = fuel", Vector2(588, 166), 23,
			Color(1, 1, 1, 0.92), false)

func draw_game(c: Control) -> void:
	_draw_scene(c)
	_draw_panel(c)
	var rise := 0.0
	if phase == "launch" and launch_t > 0.45:
		var rt := launch_t - 0.45
		rise = rt * rt * 880.0
	# exhaust flame under the booster while launching
	if phase == "launch" and launch_t > 0.28 and not stages.is_empty():
		var fx := _centre_x() + float(stages[0]["off"])
		var fy := _ground_y() + 22.0 - rise
		var flick := 1.0 + sin(time_alive * 42.0) * 0.16
		var fl := (120.0 + rise * 0.22) * flick
		c.draw_polygon(PackedVector2Array([
			Vector2(fx - 44, fy), Vector2(fx + 44, fy),
			Vector2(fx, fy + fl)]),
			PackedColorArray([Color(1.0, 0.55, 0.18, 0.92)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(fx - 27, fy), Vector2(fx + 27, fy),
			Vector2(fx, fy + fl * 0.72)]),
			PackedColorArray([Color(1.0, 0.82, 0.32, 0.95)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(fx - 13, fy), Vector2(fx + 13, fy),
			Vector2(fx, fy + fl * 0.45)]),
			PackedColorArray([Color(1.0, 0.97, 0.85)]))
		_ellipse(c, Vector2(fx, _ground_y() + 44.0), 150.0, 26.0,
			Color(0.88, 0.88, 0.94, 0.35))
	# the stacked rocket, tilted by its lean
	var n := stages.size()
	for i in n:
		var lay: Dictionary = stages[i]
		var top_y := _stage_top_y(i) - rise
		if top_y > H() + 80.0 or top_y < -140.0:
			continue
		var cx := _centre_x() + float(lay["off"])
		var tilt := lean * 0.00042 * float(i + 1) / float(maxi(n, 1)) \
			+ sin(game_t * 2.4 + float(i) * 0.45) * 0.010 \
			* clampf(absf(lean) / TOPPLE_LEAN, 0.0, 1.0)
		if phase == "launch":
			tilt = sin(launch_t * 9.0) * 0.006
		c.draw_set_transform(Vector2(cx, top_y + STAGE_H / 2.0), tilt,
			Vector2.ONE)
		_draw_stage(c, 0.0, 0.0, int(lay["idx"]), float(lay["squash"]),
			int(lay["seed"]), i == n - 1)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# sliding / dropping stage + alignment guides
	if state == ST_PLAYING and phase == "stack":
		var land_y := _landing_y()
		var piece_y := land_y - 108.0 + sin(time_alive * 5.0) * 3.0
		if drop_anim > 0.0:
			piece_y = lerpf(land_y - 108.0, land_y,
				clampf(drop_anim, 0.0, 1.0))
		var pcx := _centre_x() + cur_off
		var top_cx := _centre_x() + _top_off()
		var rel := absf(cur_off - _top_off())
		var guide_col := Color(1, 1, 1, 0.36)
		if rel <= perfect_window:
			guide_col = Color(0.45, 1.0, 0.55, 0.9)
		elif rel > 92.0:
			guide_col = Color(1.0, 0.55, 0.40, 0.75)
		var guide_top := piece_y - 6.0
		var guide_bot := land_y + STAGE_H + 4.0
		if stages.is_empty():
			guide_bot = _ground_y() - 2.0
		c.draw_line(Vector2(top_cx - _top_w() / 2.0, guide_bot),
			Vector2(top_cx - _top_w() / 2.0, guide_top), guide_col, 2.5, true)
		c.draw_line(Vector2(top_cx + _top_w() / 2.0, guide_bot),
			Vector2(top_cx + _top_w() / 2.0, guide_top), guide_col, 2.5, true)
		# centre target marker on the stack top / pad
		c.draw_polygon(PackedVector2Array([
			Vector2(top_cx - 13, guide_bot - 2.0),
			Vector2(top_cx + 13, guide_bot - 2.0),
			Vector2(top_cx, guide_bot - 20.0)]),
			PackedColorArray([guide_col]))
		_ellipse(c, Vector2(pcx, guide_bot + 6.0), _cur_w() * 0.42, 11,
			Color(0, 0, 0, 0.22))
		# crane cable holding the stage
		c.draw_line(Vector2(pcx, piece_y - STAGE_H / 2.0 - 4.0),
			Vector2(pcx, 196.0), Color(0.85, 0.88, 0.95, 0.55), 4.0, true)
		c.draw_circle(Vector2(pcx, piece_y - STAGE_H / 2.0 - 8.0), 8.0,
			accent())
		_draw_stage(c, pcx, piece_y + STAGE_H / 2.0, _cur_idx(), 0.0,
			drops_made * 3, false)
		if rel <= perfect_window and drop_anim <= 0.0:
			rrect(c, Rect2(pcx - 86.0, piece_y - 56.0, 172, 40), 18,
				Color(0, 0, 0, 0.55), Color(0.45, 1.0, 0.55, 0.7), 2)
			dtext(c, "CENTRED!", Vector2(pcx, piece_y - 36.0), 27,
				Color(0.55, 1.0, 0.62))
	# countdown / liftoff banner
	if phase == "launch":
		var banner := ""
		if launch_t < 0.15:
			banner = "3"
		elif launch_t < 0.30:
			banner = "2"
		elif launch_t < 0.45:
			banner = "1"
		elif launch_t < 0.95:
			banner = "LIFTOFF!"
		if banner != "":
			rrect(c, Rect2(W() / 2.0 - 150.0, 262, 300, 76), 24,
				Color(0, 0, 0, 0.52), Color(1, 1, 1, 0.35), 2)
			dtext(c, banner, Vector2(W() / 2.0, 300.0), 46, accent())
	# falling stages (rotation resets the shake transform)
	for f in falling:
		c.draw_set_transform(Vector2(float(f["cx"]), float(f["y"])),
			float(f["rot"]), Vector2.ONE)
		_draw_stage(c, 0.0, 0.0, int(f["idx"]), 0.0, 5, false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	if phase != "stack" or drop_anim > 0.0:
		return
	# mostly dead-centre drops so fuel flows and rockets launch, with
	# one deliberate rough landing early to show the lean
	var offsets := [0.0, 0.0, 36.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var target := clampf(_top_off()
		+ float(offsets[drops_made % offsets.size()]),
		-SLIDE_RANGE, SLIDE_RANGE)
	if i >= bot_next_i and absf(cur_off - target) <= 11.0:
		bot_next_i = i + 15
		press(Vector2(W() / 2.0, H() / 2.0))

# Menu motif (extracted verbatim from core draw_menu_art, "rocketstack" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# launch pad at night: gantry, stacked stages with a
	# nose cone, exhaust smoke and the fuel gauge filling
	var rks_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, rks_panel, 30, Color(0.07, 0.10, 0.30))
	for rks_k in 14:
		var rks_sx: float = -178.0 + float((rks_k * 53) % 356)
		var rks_sy: float = -138.0 + float((rks_k * 37) % 150)
		c.draw_circle(center + Vector2(rks_sx, rks_sy),
			2.6 if rks_k % 3 == 0 else 1.7,
			Color(1, 1, 1, 0.75))
	c.draw_circle(center + Vector2(150, -112), 26.0,
		Color(0.96, 0.95, 0.88))
	c.draw_circle(center + Vector2(141, -119), 6.0,
		Color(0.84, 0.83, 0.76))
	# ground + pad
	c.draw_rect(Rect2(center + Vector2(-196, 108),
		Vector2(392, 44)), Color(0.16, 0.18, 0.32))
	rrect(c, Rect2(center + Vector2(-128, 92), Vector2(216, 20)),
		7, Color(0.42, 0.45, 0.56), Color(0.62, 0.65, 0.76), 3)
	for rks_k in 5:
		var rks_lx: float = -112.0 + float(rks_k) * 48.0
		var rks_on: bool = sin(time_alive * 3.2
			+ float(rks_k) * 1.1) > 0.0
		c.draw_circle(center + Vector2(rks_lx, 86), 5.0,
			Color(1.0, 0.45, 0.35) if rks_on
			else Color(0.45, 0.25, 0.28))
	# gantry tower with service arm
	for rks_side in [0.0, 34.0]:
		c.draw_line(center + Vector2(-158.0 + rks_side, 108),
			center + Vector2(-158.0 + rks_side, -96),
			Color(0.62, 0.47, 0.32), 8.0, true)
	for rks_k in 4:
		var rks_gy: float = -96.0 + float(rks_k) * 51.0
		c.draw_line(center + Vector2(-158, rks_gy),
			center + Vector2(-124, rks_gy),
			Color(0.62, 0.47, 0.32), 5.0, true)
		c.draw_line(center + Vector2(-158, rks_gy),
			center + Vector2(-124, rks_gy + 51),
			Color(0.52, 0.39, 0.27), 4.0, true)
	rrect(c, Rect2(center + Vector2(-166, -126), Vector2(50, 30)),
		7, Color(0.88, 0.50, 0.24), Color(0.60, 0.32, 0.14), 3)
	c.draw_circle(center + Vector2(-141, -134), 7.0,
		Color(1.0, 0.35, 0.30)
		if sin(time_alive * 4.0) > 0.2
		else Color(0.5, 0.25, 0.25))
	c.draw_line(center + Vector2(-124, -18),
		center + Vector2(-86, -18), Color(0.68, 0.52, 0.36), 9.0, true)
	c.draw_circle(center + Vector2(-86, -18), 8.0, accent2())
	# stacked stages, tapering, with fins and nose cone
	var rks_stages: Array = [
		[172.0, 58.0, Color(0.92, 0.93, 0.96),
			Color(0.88, 0.28, 0.24)],
		[156.0, 12.0, Color(0.95, 0.55, 0.22),
			Color(0.92, 0.93, 0.96)],
		[140.0, -34.0, Color(0.30, 0.72, 0.78),
			Color(0.12, 0.36, 0.52)],
		[124.0, -80.0, Color(0.92, 0.93, 0.96),
			Color(0.88, 0.28, 0.24)]]
	var rks_cx: float = center.x - 14.0
	for rks_side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			Vector2(rks_cx + rks_side * 66.0, center.y + 34.0),
			Vector2(rks_cx + rks_side * 116.0, center.y + 92.0),
			Vector2(rks_cx + rks_side * 88.0, center.y + 92.0)]),
			PackedColorArray([Color(0.76, 0.24, 0.20)]))
	for rks_st in rks_stages:
		var rks_w: float = float(rks_st[0])
		var rks_y: float = center.y + float(rks_st[1])
		var rks_body: Color = rks_st[2] as Color
		var rks_stripe: Color = rks_st[3] as Color
		rrect(c, Rect2(rks_cx - rks_w / 2.0, rks_y - 23.0,
			rks_w, 46), 11, rks_body, rks_body.darkened(0.38), 3)
		c.draw_rect(Rect2(rks_cx - rks_w / 2.0 + 4.0, rks_y + 7.0,
			rks_w - 8.0, 9), rks_stripe)
		for rks_k in 2:
			var rks_px: float = rks_cx - rks_w * 0.30 \
				+ float(rks_k) * 30.0
			c.draw_circle(Vector2(rks_px, rks_y - 3.0), 9.0,
				Color(0.14, 0.30, 0.48))
			c.draw_arc(Vector2(rks_px, rks_y - 3.0), 9.0, 0, TAU,
				18, Color(0.85, 0.88, 0.94), 3.0, true)
	c.draw_polygon(PackedVector2Array([
		Vector2(rks_cx - 40.0, center.y - 101.0),
		Vector2(rks_cx, center.y - 138.0),
		Vector2(rks_cx + 40.0, center.y - 101.0)]),
		PackedColorArray([Color(0.88, 0.28, 0.24)]))
	c.draw_circle(Vector2(rks_cx, center.y - 138.0), 6.0, accent())
	# exhaust smoke curling from the pad
	for rks_k in 5:
		var rks_puff: float = fmod(time_alive * 0.55
			+ float(rks_k) * 0.2, 1.0)
		var rks_dir: float = -1.0 if rks_k % 2 == 0 else 1.0
		c.draw_circle(Vector2(
			rks_cx + rks_dir * (34.0 + rks_puff * 74.0),
			center.y + 96.0 - rks_puff * 16.0),
			8.0 + rks_puff * 12.0,
			Color(0.88, 0.88, 0.94, 0.42 - rks_puff * 0.30))
	# fuel gauge: two of three segments pumped full
	dtext(c, "FUEL", center + Vector2(148, -52), 22,
		Color(1, 1, 1, 0.9))
	for rks_k in 3:
		var rks_seg := Rect2(center + Vector2(118,
			-38.0 + float(rks_k) * 42.0), Vector2(60, 32))
		var rks_full: bool = rks_k < 2
		rrect(c, rks_seg, 9,
			Color(1.0, 0.62, 0.25) if rks_full
			else Color(0, 0, 0, 0.45),
			Color(1.0, 0.85, 0.55) if rks_full
			else Color(1, 1, 1, 0.40), 2)
		if rks_full:
			c.draw_polygon(star_points(rks_seg.get_center(), 10, 5),
				PackedColorArray([Color(1.0, 0.95, 0.75)]))
	c.draw_polygon(star_points(center + Vector2(148, 104), 17, 8),
		PackedColorArray([accent()]))
	rrect(c, rks_panel, 30, Color(0, 0, 0, 0),
		Color(0.30, 0.38, 0.72), 8)
