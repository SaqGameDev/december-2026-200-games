# Clock Tower Platformer — climb inside the tower to ring the bell.
# Twist: the platforms ARE the clockwork. Tooth-pads ride around
# rotating gears and carry you with them, pendulum platforms swing
# on the tick, the gears lurch forward on every tick, and a jump
# launched exactly on the tick gets a boosted "ON THE TICK!" leap.
# Falling just loses height — unless you fall past your last
# lantern landing, which costs a heart.
extends "res://scripts/core.gd"

const GRAV := 1850.0
const RUN_SPEED := 345.0
const JUMP_VY := -962.0
const WALL_L := 52.0
const WALL_R := 668.0

# Platform kinds: 0 stone ledge, 1 gear tooth-pad (orbits its gear
# centre), 2 pendulum pad (swings from a pivot above), 3 lantern
# landing (checkpoint), 4 bell platform.
var plats: Array = []  # {x,y,w,kind,cx,cy,r,phase,dir,px,py,dx,dy}
var cogs: Array = []   # {x,y,taken,phase}
var px: float = 360.0
var py: float = 0.0
var vx: float = 0.0
var vy: float = 0.0
var grounded: bool = true
var ground_idx: int = 0
var respawn_idx: int = 0
var highest_idx: int = 0
var bell_idx: int = 0
var bell_y: float = -3000.0
var run_left: bool = false
var run_right: bool = false
var jump_held: bool = false
var coyote: float = 0.0
var jump_buffer: float = 0.0
var face_dir: int = 1
var hearts: int = 3
var cogs_got: int = 0
var cam_y: float = -760.0
var game_t: float = 0.0
var tick_count: int = 0
var tick_flash: float = 0.0
var finished: bool = false
var invuln_t: float = 0.0
var run_phase: float = 0.0
var popup_side: int = 1
var tick_scored: Dictionary = {}  # ledge idx -> true (ON THE TICK paid)
var bot_target: int = 1
var bell_swing: float = 0.0

func game_config() -> Dictionary:
	return {
		"title": "Clock Tower Platformer", "subtitle": "Ride the gears. Ring the bell.",
		"howto": "Climb inside the clock tower and ring the great bell at the top.\n\nHold the arrow buttons to run, tap JUMP to leap (hold JUMP for a higher leap). You can also tap the upper screen to jump.\n\nThe platforms are the clockwork itself. Tooth-pads ride around turning gears and carry you with them, and pendulum platforms swing on the tick — ride the swing, then jump as it carries you toward the next ledge. The whole tower lurches on every tick: launch a jump exactly on the tick for a boosted ON THE TICK leap and bonus points. Lantern landings are checkpoints; a long fall far below your last lantern costs a heart, and you have three. Grab brass cogs on the way up. Higher towers tick faster and their gears turn quicker.",
		"hint": "Jump on the tick for a boost!", "motif": "clocktowerclimb", "has_levels": true,
		"bg_top": Color(0.10, 0.09, 0.22), "bg_bot": Color(0.20, 0.13, 0.24),
		"accent": Color(0.98, 0.74, 0.28), "accent2": Color(0.42, 0.86, 0.82),
		"ink": Color(0.97, 0.93, 0.84),
		"panel": Color(0.13, 0.11, 0.30, 0.94), }

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func left_rect() -> Rect2:
	return Rect2(22.0, H() - 128.0, 118.0, 104.0)

func right_rect() -> Rect2:
	return Rect2(156.0, H() - 128.0, 118.0, 104.0)

func jump_rect() -> Rect2:
	return Rect2(W() - 196.0, H() - 140.0, 174.0, 116.0)

func tick_interval() -> float:
	return maxf(0.70, 0.95 - float(mini(level, 10)) * 0.028)

func tick_phase() -> float:
	return game_t / tick_interval()

func gear_speed() -> float:
	# radians of gear travel per tick; faster in higher towers
	return 0.52 + float(mini(level, 10)) * 0.045

func plat_count() -> int:
	return mini(17 + level * 2, 31)

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	plats.clear()
	cogs.clear()
	hearts = 3
	cogs_got = 0
	game_t = 0.0
	tick_count = 0
	tick_flash = 0.0
	finished = false
	invuln_t = 0.0
	run_left = false
	run_right = false
	jump_held = false
	vx = 0.0
	vy = 0.0
	face_dir = 1
	popup_side = 1
	tick_scored.clear()
	bot_target = 1
	highest_idx = 0
	respawn_idx = 0
	bell_swing = 0.0
	# seeded layout: the same tower every attempt at this level
	var lr := RandomNumberGenerator.new()
	lr.seed = 137000 + level * 7919
	var n: int = plat_count()
	bell_idx = n
	var x: float = 360.0
	var y: float = 0.0
	plats.append(make_plat(x, y, 360.0, 0, lr))
	for i in range(1, n):
		y -= 146.0 + lr.randf() * 30.0 + float(mini(level, 8)) * 1.5
		var step_x: float = lr.randf_range(-235.0, 235.0)
		if absf(step_x) < 70.0:
			step_x = 70.0 * (1.0 if step_x >= 0.0 else -1.0)
		x = clampf(x + step_x, 150.0, 570.0)
		var kind: int = 0
		var w: float = 152.0
		if i % 6 == 0:
			kind = 3
			w = 216.0
		elif i >= 3 and i % 5 == 2:
			kind = 1
			w = 122.0
		elif i >= 3 and i % 5 == 4:
			kind = 2
			w = 142.0
		plats.append(make_plat(x, y, w, kind, lr))
		# a brass cog hovering over most ledges, offset to one side
		if i % 2 == 0:
			cogs.append({"x": clampf(x + lr.randf_range(-95.0, 95.0), 92.0, 628.0),
				"y": y - 108.0, "taken": false, "phase": lr.randf() * TAU})
	y -= 168.0
	bell_y = y
	plats.append(make_plat(360.0, y, 400.0, 4, lr))
	update_plats(0.0)
	px = 360.0
	py = 0.0
	grounded = true
	ground_idx = 0
	cam_y = py - H() * 0.60
	run_phase = 0.0

func make_plat(x: float, y: float, w: float, kind: int,
		lr: RandomNumberGenerator) -> Dictionary:
	return {"x": x, "y": y, "w": w, "kind": kind, "cx": x, "cy": y,
		"r": 58.0, "phase": lr.randf() * TAU,
		"dir": 1.0 if lr.randf() < 0.5 else -1.0,
		"px": x, "py": y, "dx": 0.0, "dy": 0.0}

func plat_pos(p: Dictionary) -> Vector2:
	var kind: int = int(p["kind"])
	if kind == 1:
		# tooth-pad orbiting the gear centre; the gear lurches
		# forward on each tick (smoothstep within the tick)
		var ph: float = tick_phase()
		var frac: float = ph - floor(ph)
		var stepped: float = floor(ph) + frac * frac * (3.0 - 2.0 * frac)
		var a: float = float(p["phase"]) \
			+ float(p["dir"]) * gear_speed() * stepped
		return Vector2(float(p["cx"]) + cos(a) * float(p["r"]),
			float(p["cy"]) + sin(a) * float(p["r"]))
	if kind == 2:
		# pendulum pad: extremes land exactly on the tick
		var len_p: float = 270.0
		# Patch 12: swing eased 0.52 -> 0.42 — at cap tick speed the pad
		# crossed at ~600px/s and the bot won only 13/25 seeded towers
		# (22/25 after); extremes still swing +/-110px.
		var theta: float = 0.42 * sin(PI * tick_phase() + float(p["phase"]))
		return Vector2(float(p["cx"]) + sin(theta) * len_p,
			float(p["cy"]) - len_p + cos(theta) * len_p)
	return Vector2(float(p["x"]), float(p["y"]))

func update_plats(_delta: float) -> void:
	for p in plats:
		var pd: Dictionary = p
		var pos: Vector2 = plat_pos(pd)
		pd["dx"] = pos.x - float(pd["px"])
		pd["dy"] = pos.y - float(pd["py"])
		pd["px"] = pos.x
		pd["py"] = pos.y

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
	if finished:
		return
	if jump_rect().has_point(pos):
		jump_held = true
		jump_buffer = 0.14
	elif left_rect().has_point(pos):
		run_left = true
		face_dir = -1
	elif right_rect().has_point(pos):
		run_right = true
		face_dir = 1
	elif pos.y < H() * 0.55:
		jump_held = true
		jump_buffer = 0.14
	elif pos.x < W() * 0.5:
		run_left = true
		face_dir = -1
	else:
		run_right = true
		face_dir = 1

func release(pos: Vector2) -> void:
	if jump_rect().has_point(pos) or pos.y < H() * 0.55:
		jump_held = false
	if left_rect().has_point(pos) or (pos.y >= H() * 0.55 and pos.x < W() * 0.5):
		run_left = false
	if right_rect().has_point(pos) or (pos.y >= H() * 0.55 and pos.x >= W() * 0.5):
		run_right = false

func drag(pos: Vector2, _rel: Vector2) -> void:
	if finished:
		return
	if pos.y >= H() * 0.55 and not jump_rect().has_point(pos):
		run_left = pos.x < W() * 0.5
		run_right = pos.x >= W() * 0.5
		face_dir = -1 if run_left else 1

func on_tick_now() -> bool:
	var frac: float = tick_phase() - floor(tick_phase())
	return frac < 0.14 or frac > 0.86

func do_jump() -> void:
	var boost: bool = on_tick_now()
	vy = JUMP_VY * (1.13 if boost else 1.0)
	grounded = false
	coyote = 0.0
	jump_buffer = 0.0
	bot_target = mini(ground_idx + 1, bell_idx)
	if boost:
		popup_side = -popup_side
		popup(Vector2(px + float(popup_side) * 86.0, py - cam_y - 196.0),
			"ON THE TICK!", accent())
		# Patch 12: bonus pays once per ledge — bouncing in place on
		# the tick farmed +25 forever (no timer in this game). The
		# boosted leap itself still applies every time.
		if not tick_scored.has(ground_idx):
			tick_scored[ground_idx] = true
			add_score(25, Vector2(px - float(popup_side) * 86.0,
				py - cam_y - 132.0), accent())
		burst(Vector2(px, py - cam_y - 6.0), accent(), 16, 240.0)
		sfx("success", 1.35)
		buzz(18)
	else:
		sfx("bounce", 1.05)
		burst(Vector2(px, py - cam_y - 2.0), Color(0.85, 0.80, 0.65, 0.7), 7, 120.0)

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if finished:
		bell_swing += delta
		return
	game_t += delta
	invuln_t = maxf(0.0, invuln_t - delta)
	coyote = maxf(0.0, coyote - delta)
	jump_buffer = maxf(0.0, jump_buffer - delta)
	tick_flash = maxf(0.0, tick_flash - delta * 3.2)
	var now_tick: int = int(floor(tick_phase()))
	if now_tick > tick_count:
		tick_count = now_tick
		tick_flash = 1.0
		sfx("tap", 1.55 if tick_count % 2 == 0 else 1.25)
	var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
	var dt: float = delta / float(steps)
	for s in steps:
		update_plats(dt)
		if grounded:
			# the gear or pendulum carries you with it
			var gp: Dictionary = plats[ground_idx]
			px += float(gp["dx"])
			py += float(gp["dy"])
		step_physics(dt)
		if finished:
			return
	var target_cam: float = clampf(py - H() * 0.60, bell_y - H() * 0.52,
		-H() * 0.60 + 60.0)
	cam_y = lerpf(cam_y, target_cam, minf(1.0, delta * 5.5))
	check_cogs()

func step_physics(dt: float) -> void:
	var dir: int = (1 if run_right else 0) - (1 if run_left else 0)
	if dir != 0 and grounded:
		face_dir = dir
	if grounded:
		coyote = 0.12
		vx = move_toward(vx, float(dir) * RUN_SPEED, 2700.0 * dt)
		if jump_buffer > 0.0:
			do_jump()
	else:
		if dir != 0:
			vx = move_toward(vx, float(dir) * RUN_SPEED, 1550.0 * dt)
		var grav: float = GRAV
		if vy < 0.0 and not jump_held:
			grav = GRAV * 1.9
		vy += grav * dt
		if jump_buffer > 0.0 and coyote > 0.0:
			do_jump()
	var prev_py: float = py
	px += vx * dt
	py += vy * dt
	px = clampf(px, WALL_L + 18.0, WALL_R - 18.0)
	if absf(vx) > 30.0 and grounded:
		run_phase += dt * absf(vx) * 0.045
	if grounded:
		var gp: Dictionary = plats[ground_idx]
		py = float(gp["py"])
		vy = 0.0
		if px < float(gp["px"]) - float(gp["w"]) * 0.5 + 12.0 \
				or px > float(gp["px"]) + float(gp["w"]) * 0.5 - 12.0:
			var caught: int = plat_at(px, py)
			if caught >= 0:
				land_on(caught, false)
			else:
				grounded = false
				vy = 0.0
	else:
		if vy >= 0.0:
			var best: int = -1
			var best_y: float = 1e9
			for i in plats.size():
				var p: Dictionary = plats[i]
				var top: float = float(p["py"])
				if px >= float(p["px"]) - float(p["w"]) * 0.5 - 6.0 \
						and px <= float(p["px"]) + float(p["w"]) * 0.5 + 6.0 \
						and prev_py <= top + 18.0 and py >= top \
						and top < best_y:
					best = i
					best_y = top
			if best >= 0:
				land_on(best, true)
		if not grounded and not finished:
			var rp: Dictionary = plats[respawn_idx]
			if py > float(rp["py"]) + 580.0:
				fall_strike()
				return
	check_bell()

func plat_at(x: float, y: float) -> int:
	for i in plats.size():
		var p: Dictionary = plats[i]
		if absf(float(p["py"]) - y) < 10.0 \
				and x >= float(p["px"]) - float(p["w"]) * 0.5 - 6.0 \
				and x <= float(p["px"]) + float(p["w"]) * 0.5 + 6.0:
			return i
	return -1

func land_on(i: int, from_air: bool) -> void:
	var p: Dictionary = plats[i]
	grounded = true
	ground_idx = i
	vy = 0.0
	py = float(p["py"])
	if from_air:
		burst(Vector2(px, py - cam_y - 2.0), Color(0.85, 0.80, 0.65, 0.65), 8, 130.0)
		sfx("pop", 0.95)
		if i > highest_idx:
			highest_idx = i
			popup_side = -popup_side
			add_score(25, Vector2(px + float(popup_side) * 72.0,
				py - cam_y - 138.0), accent2())
	if int(p["kind"]) == 3 and i > respawn_idx:
		respawn_idx = i
		popup(Vector2(px, py - cam_y - 204.0), "LANTERN LIT", accent2())
		add_score(100, Vector2(px, py - cam_y - 140.0), accent2())
		burst(Vector2(px, py - cam_y - 60.0), accent2(), 20, 260.0)
		sfx("success", 1.1)
		buzz(24)

func check_bell() -> void:
	if finished or not grounded or ground_idx != bell_idx:
		return
	if absf(px - 360.0) < 86.0:
		finished = true
		bell_swing = 0.0
		var par: float = float(bell_idx) * 2.6
		var bonus: int = 300 + hearts * 100 + cogs_got * 15 \
			+ maxi(0, int((par - game_t) * 5.0))
		add_score(bonus, Vector2(px, py - cam_y - 216.0), accent())
		burst(Vector2(360.0, bell_y - cam_y - 150.0), accent(), 40, 360.0)
		burst(Vector2(280.0, bell_y - cam_y - 110.0), accent2(), 24, 300.0)
		burst(Vector2(440.0, bell_y - cam_y - 110.0), accent2(), 24, 300.0)
		sfx("levelup", 1.0)
		buzz(70)
		game_over(true, "The bell rings over the town! Cogs %d of %d, hearts %d, time %ds." \
			% [cogs_got, cogs.size(), hearts, int(game_t)])

func fall_strike() -> void:
	if finished or invuln_t > 0.0:
		return
	hearts -= 1
	do_shake(11.0)
	buzz(75)
	sfx("hit", 0.8)
	burst(Vector2(px, H() - 170.0), Color(0.92, 0.45, 0.35), 26, 300.0)
	if hearts <= 0:
		finished = true
		game_over(false, "The tower keeps its bell. You reached ledge %d of %d." \
			% [highest_idx, bell_idx])
		return
	popup(Vector2(W() * 0.5, 214.0), "A LONG FALL! %d hearts" % hearts,
		Color(0.95, 0.52, 0.42))
	var rp: Dictionary = plats[respawn_idx]
	px = float(rp["px"])
	py = float(rp["py"])
	vx = 0.0
	vy = 0.0
	grounded = true
	ground_idx = respawn_idx
	run_left = false
	run_right = false
	jump_held = false
	invuln_t = 1.2
	bot_target = mini(respawn_idx + 1, bell_idx)
	cam_y = py - H() * 0.60

func check_cogs() -> void:
	var centre := Vector2(px, py - 52.0)
	for cg in cogs:
		var cog: Dictionary = cg
		if bool(cog["taken"]):
			continue
		var p := Vector2(float(cog["x"]),
			float(cog["y"]) + sin(game_t * 3.0 + float(cog["phase"])) * 7.0)
		if centre.distance_to(p) < 78.0:
			cog["taken"] = true
			cogs_got += 1
			popup_side = -popup_side
			add_score(40, Vector2(p.x + float(popup_side) * 62.0,
				p.y - cam_y - 56.0), accent())
			burst(Vector2(p.x, p.y - cam_y), accent(), 14, 220.0)
			sfx("collect", 1.0 + float(cogs_got % 8) * 0.05)

func hud_text() -> String:
	var hearts_s: String = ""
	for i in 3:
		hearts_s += ("♥" if i < hearts else "♡")
	return "%s  Cogs %d" % [hearts_s, cogs_got]

func climb_frac() -> float:
	return clampf(py / bell_y, 0.0, 1.0) if bell_y < -10.0 else 0.0

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 26:
		var a: float = float(i) / 26.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func sy(world_y: float) -> float:
	return world_y - cam_y

func draw_game(c: Control) -> void:
	draw_tower_back(c)
	for i in plats.size():
		draw_plat(c, i)
	for cg in cogs:
		var cog: Dictionary = cg
		if bool(cog["taken"]):
			continue
		var p := Vector2(float(cog["x"]),
			sy(float(cog["y"]) + sin(game_t * 3.0 + float(cog["phase"])) * 7.0))
		if p.y > -60.0 and p.y < H() + 60.0:
			draw_cog(c, p, 21.0, game_t * 1.6 + float(cog["phase"]), accent())
	draw_keeper(c)
	draw_controls(c)
	# dark strip so the HUD stays readable over the tower art
	c.draw_rect(Rect2(0, 0, W(), 94.0), Color(0.05, 0.04, 0.13, 0.88))
	# climb progress + tick meter pill under the HUD
	var pill := Rect2(22.0, 104.0, 308.0, 52.0)
	rrect(c, pill, 26, Color(0.08, 0.07, 0.22, 0.88), Color(1, 1, 1, 0.5), 2)
	var bar := Rect2(40.0, 133.0, 196.0, 13.0)
	rrect(c, bar, 7, Color(0, 0, 0, 0.55))
	var frac: float = climb_frac()
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(2, 2),
			Vector2((bar.size.x - 4.0) * frac, 10.0)), 5, accent())
	draw_cog(c, Vector2(40.0 + 196.0 * frac, 139.5), 10.0, game_t * 2.0, accent2())
	dtext(c, "BELL %d%%" % int(frac * 100.0), Vector2(138.0, 117.0), 26, Color.WHITE)
	# tick lamp: flashes on the beat — jump when it lights
	var lamp := Vector2(282.0, 130.0)
	c.draw_circle(lamp, 27.0, Color(accent(), 0.25 + tick_flash * 0.55))
	c.draw_circle(lamp, 22.0, accent() if tick_flash > 0.45 else Color(0.45, 0.38, 0.30))
	dtext(c, "TICK", lamp + Vector2(0, -2.0), 17, Color(0.16, 0.12, 0.05))
	# next-ledge arrow when the way up is off-screen
	if highest_idx < bell_idx:
		var np: Dictionary = plats[mini(highest_idx + 1, bell_idx)]
		if sy(float(np["py"])) < 170.0:
			var ap := Vector2(clampf(float(np["px"]), 90.0, W() - 90.0),
				196.0 + sin(game_t * 5.0) * 6.0)
			c.draw_circle(ap, 30.0, Color(accent2(), 0.30))
			c.draw_polygon(PackedVector2Array([ap + Vector2(-20, 14),
				ap + Vector2(20, 14), ap + Vector2(0, -20)]),
				PackedColorArray([accent2()]))

func draw_tower_back(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# brick side walls
	for side in [0.0, 1.0]:
		var wx: float = 0.0 if side < 0.5 else WALL_R
		var ww: float = WALL_L if side < 0.5 else w - WALL_R
		c.draw_rect(Rect2(wx, 0, ww, h), Color(0.23, 0.16, 0.20))
		var spacing: float = 64.0
		var off: float = fmod(-cam_y, spacing)
		for i in range(-1, 22):
			var by: float = float(i) * spacing + off
			c.draw_line(Vector2(wx, by), Vector2(wx + ww, by),
				Color(0.14, 0.09, 0.12), 4.0, true)
			var joint: float = wx + ww * (0.35 if i % 2 == 0 else 0.68)
			c.draw_line(Vector2(joint, by), Vector2(joint, by + spacing),
				Color(0.14, 0.09, 0.12), 4.0, true)
		c.draw_rect(Rect2(wx + (ww - 7.0 if side < 0.5 else 0.0), 0, 7.0, h),
			Color(0.38, 0.27, 0.24))
	# arched moonlit windows drifting past (kept below the HUD strip
	# by drawing them dim and letting the strip cover the top)
	var win_spacing: float = 620.0
	var first: int = int(floor(cam_y / win_spacing))
	for i in range(-1, 4):
		var idx: int = first + i
		var wy: float = float(idx) * win_spacing - cam_y + 240.0
		if wy < -260.0 or wy > h + 80.0:
			continue
		var wcx: float = 180.0 if idx % 2 == 0 else w - 180.0
		var glow: float = 0.55 + hash01(float(idx) * 7.0) * 0.3
		var pts := PackedVector2Array()
		for k in 15:
			var a: float = PI + float(k) / 14.0 * PI
			pts.append(Vector2(wcx + cos(a) * 62.0, wy + sin(a) * 78.0))
		pts.append(Vector2(wcx + 62.0, wy + 130.0))
		pts.append(Vector2(wcx - 62.0, wy + 130.0))
		c.draw_polygon(pts, PackedColorArray([Color(0.55, 0.72, 0.95, glow)]))
		c.draw_polyline(pts, Color(0.30, 0.22, 0.20), 8.0, true)
		c.draw_line(Vector2(wcx, wy - 74.0), Vector2(wcx, wy + 130.0),
			Color(0.30, 0.22, 0.20), 7.0, true)
		c.draw_line(Vector2(wcx - 62.0, wy + 34.0), Vector2(wcx + 62.0, wy + 34.0),
			Color(0.30, 0.22, 0.20), 7.0, true)
		c.draw_circle(Vector2(wcx - 26.0, wy - 26.0), 15.0, Color(0.95, 0.96, 0.90, glow))
	# great clock face far behind, slow parallax
	var face_c := Vector2(w * 0.5, h * 0.42 - fmod(cam_y * 0.22, 900.0) + 450.0)
	if face_c.y > -340.0 and face_c.y < h + 340.0:
		c.draw_circle(face_c, 252.0, Color(0.92, 0.86, 0.70, 0.13))
		c.draw_arc(face_c, 252.0, 0, TAU, 64, Color(0.92, 0.86, 0.70, 0.30), 10.0, true)
		for k in 12:
			var a2: float = float(k) / 12.0 * TAU
			var p0: Vector2 = face_c + Vector2(cos(a2), sin(a2)) * 216.0
			var p1: Vector2 = face_c + Vector2(cos(a2), sin(a2)) * 242.0
			c.draw_line(p0, p1, Color(0.92, 0.86, 0.70, 0.38), 9.0, true)
		var min_a: float = -PI / 2.0 + tick_phase() * TAU / 60.0
		var hr_a: float = -PI / 2.0 + tick_phase() * TAU / 720.0 + 2.2
		c.draw_line(face_c, face_c + Vector2(cos(hr_a), sin(hr_a)) * 128.0,
			Color(0.92, 0.86, 0.70, 0.42), 16.0, true)
		c.draw_line(face_c, face_c + Vector2(cos(min_a), sin(min_a)) * 196.0,
			Color(0.92, 0.86, 0.70, 0.42), 11.0, true)
		c.draw_circle(face_c, 17.0, Color(0.92, 0.86, 0.70, 0.45))
	# background gears turning in the gloom
	for i in 4:
		var gx: float = 128.0 + float(i % 2) * (w - 256.0)
		var gy: float = fmod(float(i) * 430.0 - cam_y * 0.55, h + 360.0) - 180.0
		draw_gear(c, Vector2(gx, gy), 86.0 + float(i) * 13.0,
			game_t * (0.22 if i % 2 == 0 else -0.18) + float(i),
			Color(0.42, 0.33, 0.30, 0.55), Color(0.30, 0.23, 0.22, 0.55))
	# wooden beams spanning the shaft
	var beam_spacing: float = 470.0
	var bfirst: int = int(floor(cam_y / beam_spacing))
	for i in range(-1, 4):
		var by2: float = float(bfirst + i) * beam_spacing - cam_y + 90.0
		if by2 < 96.0 or by2 > h + 40.0:
			continue
		c.draw_rect(Rect2(WALL_L, by2, WALL_R - WALL_L, 26.0), Color(0.36, 0.24, 0.15))
		c.draw_rect(Rect2(WALL_L, by2, WALL_R - WALL_L, 7.0), Color(0.48, 0.33, 0.20))
		for k in 5:
			c.draw_circle(Vector2(120.0 + float(k) * 120.0, by2 + 13.0), 5.0,
				Color(0.20, 0.14, 0.09))

func draw_gear(c: Control, centre: Vector2, radius: float, angle: float,
		body: Color, dark: Color) -> void:
	var teeth: int = 10
	for k in teeth:
		var a: float = angle + float(k) / float(teeth) * TAU
		var dirv := Vector2(cos(a), sin(a))
		var perp := Vector2(-sin(a), cos(a))
		var base: Vector2 = centre + dirv * radius * 0.86
		var tip: Vector2 = centre + dirv * radius * 1.14
		c.draw_polygon(PackedVector2Array([
			base + perp * radius * 0.17, tip + perp * radius * 0.11,
			tip - perp * radius * 0.11, base - perp * radius * 0.17]),
			PackedColorArray([body]))
	c.draw_circle(centre, radius * 0.92, body)
	c.draw_arc(centre, radius * 0.92, 0, TAU, 40, dark, 5.0, true)
	c.draw_circle(centre, radius * 0.62, dark)
	for k in 5:
		var a2: float = angle + float(k) / 5.0 * TAU
		c.draw_line(centre, centre + Vector2(cos(a2), sin(a2)) * radius * 0.86,
			body, radius * 0.20, true)
	c.draw_circle(centre, radius * 0.24, body)
	c.draw_arc(centre, radius * 0.24, 0, TAU, 24, dark, 4.0, true)
	c.draw_circle(centre, radius * 0.09, dark)

func draw_cog(c: Control, centre: Vector2, radius: float, angle: float,
		col: Color) -> void:
	c.draw_circle(centre, radius * 1.45, Color(col, 0.22))
	draw_gear(c, centre, radius, angle, col, col.darkened(0.35))

func draw_plat(c: Control, idx: int) -> void:
	var p: Dictionary = plats[idx]
	var kind: int = int(p["kind"])
	var top: float = sy(float(p["py"]))
	var cx2: float = float(p["px"])
	var w: float = float(p["w"])
	if top < -340.0 or top > H() + 160.0:
		return
	if kind == 1:
		# the gear itself, with the tooth-pad riding its rim
		var centre := Vector2(float(p["cx"]), sy(float(p["cy"])))
		var ph: float = tick_phase()
		var frac: float = ph - floor(ph)
		var stepped: float = floor(ph) + frac * frac * (3.0 - 2.0 * frac)
		var ang: float = float(p["phase"]) \
			+ float(p["dir"]) * gear_speed() * stepped
		# support strut to the wall
		var wall_x: float = WALL_L if centre.x < W() * 0.5 else WALL_R
		c.draw_line(Vector2(wall_x, centre.y), centre, Color(0.30, 0.22, 0.18), 13.0, true)
		draw_gear(c, centre, float(p["r"]) + 16.0, ang,
			Color(0.72, 0.52, 0.26), Color(0.45, 0.32, 0.16))
		c.draw_line(centre, Vector2(cx2, top + 8.0), Color(0.55, 0.40, 0.20), 10.0, true)
		# tooth-pad
		rrect(c, Rect2(cx2 - w * 0.5, top, w, 24.0), 9,
			Color(0.82, 0.60, 0.30), Color(0.50, 0.36, 0.17), 3)
		rrect(c, Rect2(cx2 - w * 0.5 + 5.0, top + 3.0, w - 10.0, 8.0), 4,
			Color(0.96, 0.76, 0.42))
		for k in 4:
			c.draw_circle(Vector2(cx2 - w * 0.36 + float(k) * w * 0.24, top + 17.0),
				4.0, Color(0.45, 0.32, 0.16))
		return
	if kind == 2:
		# pendulum: pivot beam, rod, bob weight under the pad
		var pivot := Vector2(float(p["cx"]), sy(float(p["cy"]) - 270.0))
		c.draw_rect(Rect2(pivot.x - 74.0, pivot.y - 15.0, 148.0, 24.0),
			Color(0.36, 0.24, 0.15))
		c.draw_circle(pivot, 13.0, Color(0.72, 0.52, 0.26))
		c.draw_arc(pivot, 13.0, 0, TAU, 20, Color(0.45, 0.32, 0.16), 4.0, true)
		c.draw_line(pivot, Vector2(cx2, top + 16.0), Color(0.78, 0.62, 0.36), 9.0, true)
		# swing arc guide
		for k in 9:
			var th: float = -0.52 + float(k) / 8.0 * 1.04
			var gp: Vector2 = pivot + Vector2(sin(th) * 270.0, cos(th) * 270.0)
			c.draw_circle(gp, 4.0, Color(1, 1, 1, 0.28))
		# brass bob
		c.draw_polygon(ellipse_pts(Vector2(cx2, top + 52.0), 42.0, 34.0),
			PackedColorArray([Color(0.78, 0.58, 0.28)]))
		c.draw_polygon(ellipse_pts(Vector2(cx2 - 12.0, top + 40.0), 16.0, 11.0),
			PackedColorArray([Color(0.95, 0.78, 0.44)]))
		rrect(c, Rect2(cx2 - w * 0.5, top, w, 24.0), 9,
			Color(0.50, 0.36, 0.22), Color(0.32, 0.22, 0.13), 3)
		rrect(c, Rect2(cx2 - w * 0.5 + 5.0, top + 3.0, w - 10.0, 8.0), 4,
			Color(0.68, 0.50, 0.30))
		return
	if kind == 4:
		draw_bell_platform(c, top)
		return
	# stone ledge / lantern landing on corbels
	var stone := Color(0.52, 0.47, 0.52) if kind == 0 else Color(0.58, 0.52, 0.50)
	rrect(c, Rect2(cx2 - w * 0.5, top, w, 30.0), 10, stone,
		stone.darkened(0.35), 3)
	rrect(c, Rect2(cx2 - w * 0.5 + 5.0, top + 3.0, w - 10.0, 10.0), 5,
		stone.lightened(0.22))
	for k in 3:
		var jx: float = cx2 - w * 0.5 + w * (0.28 + float(k) * 0.22)
		c.draw_line(Vector2(jx, top + 5.0), Vector2(jx, top + 26.0),
			stone.darkened(0.30), 4.0, true)
	# corbel brackets underneath
	for side in [-1.0, 1.0]:
		var bx: float = cx2 + side * w * 0.34
		c.draw_polygon(PackedVector2Array([Vector2(bx - 17.0, top + 28.0),
			Vector2(bx + 17.0, top + 28.0), Vector2(bx, top + 64.0)]),
			PackedColorArray([stone.darkened(0.22)]))
	if kind == 3:
		# lantern post marking the checkpoint
		var lx: float = cx2 - w * 0.5 + 30.0
		var lit: bool = idx <= respawn_idx
		c.draw_line(Vector2(lx, top), Vector2(lx, top - 96.0),
			Color(0.26, 0.20, 0.16), 8.0, true)
		c.draw_line(Vector2(lx, top - 96.0), Vector2(lx + 30.0, top - 96.0),
			Color(0.26, 0.20, 0.16), 7.0, true)
		var lamp := Vector2(lx + 30.0, top - 70.0)
		if lit:
			c.draw_circle(lamp, 44.0 + sin(game_t * 4.0) * 4.0,
				Color(accent2(), 0.26))
		rrect(c, Rect2(lamp - Vector2(17, 23), Vector2(34, 46)), 8,
			Color(0.16, 0.14, 0.20), Color(0.72, 0.52, 0.26), 4)
		c.draw_circle(lamp, 12.0, accent2() if lit else Color(0.42, 0.44, 0.48))
		c.draw_polygon(PackedVector2Array([lamp + Vector2(-22, -23),
			lamp + Vector2(22, -23), lamp + Vector2(0, -40)]),
			PackedColorArray([Color(0.30, 0.24, 0.20)]))

func draw_bell_platform(c: Control, top: float) -> void:
	var cx2: float = 360.0
	# wide stone gallery
	rrect(c, Rect2(cx2 - 200.0, top, 400.0, 34.0), 11,
		Color(0.58, 0.52, 0.50), Color(0.38, 0.34, 0.32), 3)
	rrect(c, Rect2(cx2 - 194.0, top + 4.0, 388.0, 11.0), 5,
		Color(0.74, 0.68, 0.64))
	for side in [-1.0, 1.0]:
		var bx: float = cx2 + side * 140.0
		c.draw_polygon(PackedVector2Array([Vector2(bx - 24.0, top + 32.0),
			Vector2(bx + 24.0, top + 32.0), Vector2(bx, top + 84.0)]),
			PackedColorArray([Color(0.44, 0.40, 0.38)]))
	# timber A-frame + great bell (swings once rung)
	for side in [-1.0, 1.0]:
		c.draw_line(Vector2(cx2 + side * 132.0, top),
			Vector2(cx2 + side * 44.0, top - 238.0), Color(0.40, 0.27, 0.16), 17.0, true)
	c.draw_line(Vector2(cx2 - 96.0, top - 196.0), Vector2(cx2 + 96.0, top - 196.0),
		Color(0.48, 0.33, 0.20), 15.0, true)
	var swing: float = 0.0
	if finished:
		swing = sin(bell_swing * 5.2) * 0.30 * exp(-bell_swing * 0.35)
	else:
		swing = sin(game_t * 1.1) * 0.03
	var pivot := Vector2(cx2, top - 196.0)
	var bell_c: Vector2 = pivot + Vector2(sin(swing) * 92.0, cos(swing) * 92.0)
	c.draw_line(pivot, bell_c + Vector2(0, -34), Color(0.30, 0.22, 0.16), 10.0, true)
	c.draw_circle(bell_c + Vector2(0, -38), 13.0, Color(0.55, 0.40, 0.20))
	var bell_pts := PackedVector2Array()
	for k in 13:
		var t: float = float(k) / 12.0
		var bx2: float = lerpf(30.0, 66.0, pow(t, 1.7))
		bell_pts.append(bell_c + Vector2(-bx2, -36.0 + t * 88.0).rotated(swing))
	for k in range(12, -1, -1):
		var t2: float = float(k) / 12.0
		var bx3: float = lerpf(30.0, 66.0, pow(t2, 1.7))
		bell_pts.append(bell_c + Vector2(bx3, -36.0 + t2 * 88.0).rotated(swing))
	c.draw_circle(bell_c, 86.0, Color(accent(), 0.16 + tick_flash * 0.10))
	c.draw_polygon(bell_pts, PackedColorArray([Color(0.88, 0.64, 0.26)]))
	c.draw_polyline(bell_pts, Color(0.58, 0.40, 0.15), 5.0, true)
	var hi_pts := PackedVector2Array()
	for k in 9:
		var t3: float = float(k) / 8.0
		hi_pts.append(bell_c + Vector2(-lerpf(16.0, 40.0, t3),
			-30.0 + t3 * 76.0).rotated(swing))
	c.draw_polyline(hi_pts, Color(0.99, 0.84, 0.48), 11.0, true)
	var lip: Vector2 = bell_c + Vector2(0, 54).rotated(swing)
	c.draw_polygon(ellipse_pts(lip, 66.0, 13.0),
		PackedColorArray([Color(0.70, 0.48, 0.19)]))
	c.draw_circle(bell_c + Vector2(sin(swing) * 26.0, 66.0), 14.0,
		Color(0.45, 0.32, 0.16))
	# RING label with backing pill, clear of the frame
	rrect(c, Rect2(cx2 - 78.0, top - 312.0, 156.0, 50.0), 25,
		Color(0.10, 0.09, 0.26, 0.92), Color(accent(), 0.9), 3)
	dtext(c, "RING IT!", Vector2(cx2, top - 287.0), 32, accent())

func draw_keeper(c: Control) -> void:
	if invuln_t > 0.0 and int(game_t * 12.0) % 2 == 0:
		return
	var feet := Vector2(px, sy(py))
	if grounded:
		c.draw_polygon(ellipse_pts(feet + Vector2(0, 5), 32.0, 8.0),
			PackedColorArray([Color(0, 0, 0, 0.32)]))
	var f: float = float(face_dir)
	var skin := Color(0.96, 0.76, 0.58)
	var coat := Color(0.24, 0.42, 0.66)
	var trousers := Color(0.30, 0.26, 0.34)
	# legs with brown boots
	for i in 2:
		var hip := feet + Vector2(f * (float(i) * 15.0 - 7.5), -38.0)
		var paw: Vector2
		if grounded and absf(vx) > 30.0:
			var stride: float = sin(run_phase + float(i) * PI) * 22.0
			paw = feet + Vector2(f * stride,
				-maxf(0.0, cos(run_phase + float(i) * PI)) * 13.0)
		elif grounded:
			paw = feet + Vector2(f * (float(i) * 19.0 - 9.5), 0.0)
		else:
			paw = feet + Vector2(f * (15.0 if i == 0 else -14.0), -13.0)
		c.draw_line(hip, paw + Vector2(0, -10), trousers, 14.0, true)
		c.draw_line(paw + Vector2(0, -13), paw, Color(0.42, 0.28, 0.16), 15.0, true)
		c.draw_circle(paw + Vector2(f * 6.0, -2.0), 9.0, Color(0.42, 0.28, 0.16))
	# long coat body + brass buttons + belt
	var body_pts := PackedVector2Array()
	for i in 22:
		var a: float = float(i) / 22.0 * TAU
		body_pts.append(feet + Vector2(cos(a) * 24.0, -66.0 + sin(a) * 28.0))
	c.draw_polygon(body_pts, PackedColorArray([coat]))
	c.draw_polygon(PackedVector2Array([feet + Vector2(-22, -52),
		feet + Vector2(22, -52), feet + Vector2(26, -30),
		feet + Vector2(-26, -30)]), PackedColorArray([coat.darkened(0.14)]))
	c.draw_line(feet + Vector2(-23, -54), feet + Vector2(23, -54),
		Color(0.42, 0.28, 0.16), 9.0, true)
	rrect(c, Rect2(feet + Vector2(-8, -60), Vector2(16, 12)), 3, accent())
	for k in 3:
		c.draw_circle(feet + Vector2(f * 7.0, -84.0 + float(k) * 13.0), 3.6, accent())
	# cog backpack
	draw_cog(c, feet + Vector2(-f * 24.0, -72.0), 17.0, game_t * 1.8, accent())
	# arms swing against the legs; both up on a tick-boosted leap
	for i in 2:
		var shoulder := feet + Vector2(f * (float(i) * 26.0 - 13.0), -82.0)
		var hand: Vector2
		if not grounded and vy < -760.0:
			hand = feet + Vector2(f * (float(i) * 40.0 - 20.0), -120.0)
		elif grounded and absf(vx) > 30.0:
			var swing2: float = sin(run_phase + float(i) * PI) * 19.0
			hand = feet + Vector2(-f * swing2, -48.0)
		else:
			hand = feet + Vector2(f * (float(i) * 36.0 - 18.0), -50.0)
		c.draw_line(shoulder, hand, coat.darkened(0.08), 13.0, true)
		c.draw_circle(hand, 8.5, skin)
	# scarf streaming behind
	var scarf_wave: float = sin(game_t * 7.0) * 6.0
	c.draw_polygon(PackedVector2Array([feet + Vector2(-f * 8.0, -92.0),
		feet + Vector2(-f * 44.0, -84.0 + scarf_wave),
		feet + Vector2(-f * 48.0, -68.0 + scarf_wave),
		feet + Vector2(-f * 10.0, -78.0)]),
		PackedColorArray([Color(0.88, 0.34, 0.30)]))
	# head + flat cap + goggles pushed up
	var head := feet + Vector2(f * 4.0, -108.0)
	c.draw_circle(head, 21.0, skin)
	c.draw_circle(head + Vector2(f * 12.0, -2.0), 4.2, Color(0.12, 0.10, 0.12))
	c.draw_arc(head + Vector2(f * 9.0, 5.0), 7.0, 0.3, PI - 0.7, 10,
		Color(0.55, 0.32, 0.20), 3.0, true)
	c.draw_circle(head + Vector2(f * 1.0, 7.0), 6.0, Color(0.96, 0.62, 0.52, 0.7))
	c.draw_arc(head + Vector2(0, -7), 21.0, PI * 0.92, PI * 2.08, 20,
		Color(0.34, 0.30, 0.42), 16.0, true)
	c.draw_polygon(ellipse_pts(head + Vector2(f * 24.0, -14), 16.0, 6.0),
		PackedColorArray([Color(0.28, 0.25, 0.36)]))
	for side in [-1.0, 1.0]:
		var eye_g := head + Vector2(side * 10.0, -17.0)
		c.draw_arc(eye_g, 8.5, 0, TAU, 16, accent(), 4.0, true)
		c.draw_circle(eye_g, 5.5, Color(0.62, 0.85, 0.95, 0.85))

func draw_controls(c: Control) -> void:
	var lr: Rect2 = left_rect()
	var rr: Rect2 = right_rect()
	var jr: Rect2 = jump_rect()
	rrect(c, lr, 24, accent().darkened(0.12) if run_left else panel_col(),
		Color(1, 1, 1, 0.65), 3)
	rrect(c, rr, 24, accent().darkened(0.12) if run_right else panel_col(),
		Color(1, 1, 1, 0.65), 3)
	rrect(c, jr, 28, accent2().darkened(0.25) if jump_held else panel_col(),
		Color(1, 1, 1, 0.75), 3)
	dtext(c, "◀", lr.get_center(), 52, Color(0.16, 0.12, 0.05) if run_left else Color.WHITE)
	dtext(c, "▶", rr.get_center(), 52, Color(0.16, 0.12, 0.05) if run_right else Color.WHITE)
	dtext(c, "JUMP", jr.get_center(), 42, Color(0.16, 0.12, 0.05) if jump_held else Color.WHITE)

# ---------------------------------------------------------------- bot
# Climbs ledge by ledge: waits on a gear or pendulum until the next
# ledge is inside jump reach, runs at it, leaps, and air-steers
# onto its centre. The tower is tall enough that it is still
# climbing when the screenshot sequence ends.
func selftest_step(_i: int) -> void:
	if finished or plats.is_empty():
		return
	jump_held = true
	if grounded:
		bot_target = mini(ground_idx + 1, bell_idx)
	var target: Dictionary = plats[bot_target]
	var tx: float = float(target["px"])
	var ty: float = float(target["py"])
	if grounded and ground_idx == bell_idx:
		tx = 360.0
	var dx: float = tx - px
	if not grounded:
		# air-steer onto the target centre, braking an overshoot
		if dx > 26.0:
			run_right = true
			run_left = false
		elif dx < -26.0:
			run_right = false
			run_left = true
		else:
			run_right = vx < -90.0
			run_left = vx > 90.0
		return
	if ground_idx == bell_idx:
		run_right = dx > 18.0
		run_left = dx < -18.0
		return
	var cur: Dictionary = plats[ground_idx]
	var rise: float = py - ty
	var reachable: bool = rise > 62.0 and rise < 212.0 and absf(dx) < 272.0
	if not reachable:
		# ride the gear / pendulum near its centre and wait for
		# the swing or orbit to bring the next ledge into reach
		var cx2: float = float(cur["px"])
		run_right = px < cx2 - 16.0
		run_left = px > cx2 + 16.0
		return
	run_right = dx > 14.0
	run_left = dx < -14.0
	var edge_r: float = float(cur["px"]) + float(cur["w"]) * 0.5
	var edge_l: float = float(cur["px"]) - float(cur["w"]) * 0.5
	if absf(dx) < 168.0:
		jump_buffer = 0.14
	elif run_right and edge_r - px < 52.0:
		jump_buffer = 0.14
	elif run_left and px - edge_l < 52.0:
		jump_buffer = 0.14

# Menu motif (extracted verbatim from core draw_menu_art, "clocktowerclimb" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# tower shaft at night: clock face, turning gear with a
	# tooth-pad, swinging pendulum, bell under the spire
	center.y += 30.0
	var ctp_panel := Rect2(center + Vector2(-196, -158), Vector2(392, 316))
	rrect(c, ctp_panel, 34, Color(0.09, 0.08, 0.20),
		Color(0.98, 0.74, 0.28, 0.55), 3)
	# moon + stars
	c.draw_circle(center + Vector2(138, -116), 24.0, Color(0.94, 0.95, 0.88))
	c.draw_circle(center + Vector2(148, -123), 20.0, Color(0.09, 0.08, 0.20))
	for ctp_k in 9:
		var ctp_sx: float = -168.0 + fmod(float(ctp_k) * 83.0, 330.0)
		var ctp_sy: float = -138.0 + fmod(float(ctp_k) * 47.0, 120.0)
		var ctp_tw: float = 0.45 + 0.55 * absf(sin(time_alive * 2.2 + float(ctp_k) * 1.7))
		c.draw_circle(center + Vector2(ctp_sx, ctp_sy), 3.2,
			Color(1, 1, 1, ctp_tw))
	# tower body + brick courses
	var ctp_tower := PackedVector2Array([
		center + Vector2(-92, 148), center + Vector2(-76, -58),
		center + Vector2(76, -58), center + Vector2(92, 148)])
	c.draw_polygon(ctp_tower, PackedColorArray([Color(0.30, 0.22, 0.34)]))
	c.draw_polyline(ctp_tower, Color(0.18, 0.13, 0.22), 5.0, true)
	for ctp_row in 6:
		var ctp_ry: float = -28.0 + float(ctp_row) * 30.0
		var ctp_rw: float = 79.0 + float(ctp_row) * 2.4
		c.draw_line(center + Vector2(-ctp_rw, ctp_ry),
			center + Vector2(ctp_rw, ctp_ry), Color(0.20, 0.15, 0.25), 4.0, true)
	# spire + bell
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-88, -58), center + Vector2(88, -58),
		center + Vector2(0, -152)]),
		PackedColorArray([Color(0.16, 0.36, 0.44)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-88, -58), center + Vector2(0, -152),
		center + Vector2(0, -58)]),
		PackedColorArray([Color(0.21, 0.46, 0.54)]))
	c.draw_circle(center + Vector2(0, -158), 9.0, accent())
	var ctp_swing: float = sin(time_alive * 1.6) * 0.16
	var ctp_bell: Vector2 = center + Vector2(sin(ctp_swing) * 34.0, -96.0)
	c.draw_circle(ctp_bell, 40.0, Color(accent(), 0.20))
	var ctp_bell_pts := PackedVector2Array()
	for ctp_bk in 11:
		var ctp_bt: float = float(ctp_bk) / 10.0
		ctp_bell_pts.append(ctp_bell + Vector2(
			-lerpf(13.0, 30.0, pow(ctp_bt, 1.6)), -20.0 + ctp_bt * 42.0))
	for ctp_bk2 in range(10, -1, -1):
		var ctp_bt2: float = float(ctp_bk2) / 10.0
		ctp_bell_pts.append(ctp_bell + Vector2(
			lerpf(13.0, 30.0, pow(ctp_bt2, 1.6)), -20.0 + ctp_bt2 * 42.0))
	c.draw_polygon(ctp_bell_pts, PackedColorArray([Color(0.90, 0.66, 0.27)]))
	c.draw_circle(ctp_bell + Vector2(0, 28), 7.0, Color(0.48, 0.34, 0.16))
	# clock face with ticking hands
	var ctp_face: Vector2 = center + Vector2(0, 6)
	c.draw_circle(ctp_face, 56.0, Color(0.95, 0.90, 0.76))
	c.draw_arc(ctp_face, 56.0, 0, TAU, 44, Color(0.72, 0.52, 0.26), 8.0, true)
	for ctp_hk in 12:
		var ctp_ha: float = float(ctp_hk) / 12.0 * TAU
		c.draw_line(ctp_face + Vector2(cos(ctp_ha), sin(ctp_ha)) * 44.0,
			ctp_face + Vector2(cos(ctp_ha), sin(ctp_ha)) * 52.0,
			Color(0.30, 0.24, 0.30), 5.0, true)
	var ctp_min_a: float = -PI / 2.0 + floor(time_alive) * TAU / 60.0
	var ctp_hr_a: float = -PI / 2.0 + 2.1 + time_alive * TAU / 720.0
	c.draw_line(ctp_face, ctp_face + Vector2(cos(ctp_hr_a), sin(ctp_hr_a)) * 29.0,
		Color(0.24, 0.20, 0.30), 9.0, true)
	c.draw_line(ctp_face, ctp_face + Vector2(cos(ctp_min_a), sin(ctp_min_a)) * 43.0,
		Color(0.24, 0.20, 0.30), 6.0, true)
	c.draw_circle(ctp_face, 7.0, accent())
	# turning gear bottom-left with a tooth-pad on its rim
	var ctp_gear: Vector2 = center + Vector2(-118, 96)
	var ctp_ga: float = time_alive * 0.55
	for ctp_tk in 10:
		var ctp_ta: float = ctp_ga + float(ctp_tk) / 10.0 * TAU
		var ctp_dir := Vector2(cos(ctp_ta), sin(ctp_ta))
		var ctp_perp := Vector2(-sin(ctp_ta), cos(ctp_ta))
		c.draw_polygon(PackedVector2Array([
			ctp_gear + ctp_dir * 40.0 + ctp_perp * 9.0,
			ctp_gear + ctp_dir * 55.0 + ctp_perp * 6.0,
			ctp_gear + ctp_dir * 55.0 - ctp_perp * 6.0,
			ctp_gear + ctp_dir * 40.0 - ctp_perp * 9.0]),
			PackedColorArray([Color(0.76, 0.55, 0.28)]))
	c.draw_circle(ctp_gear, 44.0, Color(0.76, 0.55, 0.28))
	c.draw_circle(ctp_gear, 29.0, Color(0.47, 0.33, 0.17))
	for ctp_sk in 5:
		var ctp_sa: float = ctp_ga + float(ctp_sk) / 5.0 * TAU
		c.draw_line(ctp_gear, ctp_gear + Vector2(cos(ctp_sa), sin(ctp_sa)) * 41.0,
			Color(0.76, 0.55, 0.28), 11.0, true)
	c.draw_circle(ctp_gear, 12.0, Color(0.90, 0.68, 0.34))
	var ctp_pad: Vector2 = ctp_gear + Vector2(cos(ctp_ga - 1.2), sin(ctp_ga - 1.2)) * 52.0
	rrect(c, Rect2(ctp_pad - Vector2(34, 7), Vector2(68, 15)), 6,
		Color(0.86, 0.63, 0.32), Color(0.50, 0.36, 0.17), 3)
	# keeper standing on the pad
	c.draw_circle(ctp_pad + Vector2(0, -34), 11.0, Color(0.96, 0.76, 0.58))
	c.draw_arc(ctp_pad + Vector2(0, -38), 11.0, PI * 0.95, PI * 2.05, 14,
		Color(0.34, 0.30, 0.42), 8.0, true)
	rrect(c, Rect2(ctp_pad + Vector2(-12, -24), Vector2(24, 20)), 8,
		Color(0.24, 0.42, 0.66))
	# pendulum swinging bottom-right
	var ctp_pivot: Vector2 = center + Vector2(122, 18)
	var ctp_theta: float = 0.5 * sin(time_alive * 2.4)
	var ctp_bob: Vector2 = ctp_pivot + Vector2(sin(ctp_theta) * 96.0,
		cos(ctp_theta) * 96.0)
	c.draw_rect(Rect2(ctp_pivot - Vector2(38, 8), Vector2(76, 15)),
		Color(0.38, 0.26, 0.16))
	c.draw_line(ctp_pivot, ctp_bob, Color(0.80, 0.64, 0.38), 6.0, true)
	c.draw_circle(ctp_pivot, 8.0, accent())
	c.draw_circle(ctp_bob, 24.0, Color(0.82, 0.61, 0.30))
	c.draw_circle(ctp_bob + Vector2(-7, -7), 9.0, Color(0.97, 0.80, 0.46))
	rrect(c, Rect2(ctp_bob - Vector2(36, 30), Vector2(72, 14)), 6,
		Color(0.52, 0.38, 0.24), Color(0.34, 0.24, 0.14), 3)
	# tick lamp pill under the tower
	rrect(c, Rect2(center + Vector2(-104, 124), Vector2(208, 34)), 17,
		Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.35), 2)
	var ctp_lamp_on: bool = fmod(time_alive, 1.0) < 0.18
	c.draw_circle(center + Vector2(-72, 141), 11.0,
		accent() if ctp_lamp_on else Color(0.45, 0.38, 0.30))
	dtext(c, "ON THE TICK", center + Vector2(14, 141), 22, Color.WHITE)
