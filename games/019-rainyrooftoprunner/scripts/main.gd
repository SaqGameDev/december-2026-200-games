# Rainy Rooftop Runner — endless rooftop leaper in the rain. Hold to jump
# higher, release for a short hop. Wet roofs make every landing slide, so
# jump distance has to be judged early: land too close to an edge or a
# chimney and the skid carries you into trouble. Umbrella pickups save
# you once. Landscape.
extends "res://scripts/core.gd"

const JUMP_V := 820.0
const GRAV := 2250.0
const HOLD_GRAV := 980.0
const CUT_V := -470.0
const HOLD_MAX := 0.30
const SLIDE_BONUS := 170.0

var wx: float = 300.0          # player world x (feet centre)
var feet_y: float = 505.0
var vy: float = 0.0
var grounded: bool = true
var ground_y: float = 505.0
var holding: bool = false
var hold_t: float = 0.0
var slide_t: float = 0.0
var slide_total: float = 0.001
var jump_buffer: float = 0.0
var coyote_t: float = 0.0
var shield: bool = false
var invuln_t: float = 0.0
var dead: bool = false
var t_run: float = 0.0
var run_phase: float = 0.0
var roofs: Array = []          # {x,w,top,seed,obs{},drops[],puddles[]}
var next_x: float = 0.0
var drops_got: int = 0
var near_misses: int = 0
var last_score_m: int = 0
var rain: Array = []           # screen-space streaks {x,y,len,sp}
var splashes: Array = []       # {x,y,t} screen-space roof splashes
var splash_t: float = 0.0
var skids: Array = []          # {x1,x2,y,t} world-space skid segments
var skid_last_x: float = -9999.0
var lightning_t: float = 6.0
var flash: float = 0.0
var bot_release_at: int = -1
var roofs_made: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Rainy Rooftop Runner",
		"subtitle": "Leap the wet rooftops. Mind the skid.",
		"howto": "You run on your own — press and hold to jump, release early for a short hop.\n\nWet roofs are slippery: every landing skids forward, harder from higher falls. Land with room to spare or the slide carries you off the edge or into a chimney.\n\nGrab glowing raindrops, skim chimneys for near-miss bonuses, and pick up an umbrella to survive one fall or crash.",
		"hint": "Hold to jump higher — landings slide!",
		"motif": "rooftop",
		"has_levels": false,
		"bg_top": Color(0.07, 0.13, 0.24), "bg_bot": Color(0.16, 0.24, 0.38),
		"accent": Color(1.0, 0.78, 0.25), "accent2": Color(0.45, 0.85, 1.0),
		"panel": Color(0.08, 0.14, 0.28, 0.94),
	}

func speed_at(x: float) -> float:
	return minf(395.0 + (x / 55.0) * 1.05, 740.0)

func player_screen_x() -> float:
	return W() * 0.235

func cam_x() -> float:
	return wx - player_screen_x()

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

# ---------------------------------------------------------------- generation
func make_roof(x: float, w: float, top: float, with_obs: bool) -> Dictionary:
	roofs_made += 1
	var roof: Dictionary = {"x": x, "w": w, "top": top, "seed": rng.randf() * 100.0,
		"obs": {}, "drops": [], "puddles": []}
	for i in 3:
		roof["puddles"].append({"dx": rng.randf_range(50.0, maxf(90.0, w - 90.0)),
			"w": rng.randf_range(56.0, 120.0)})
	if with_obs and w >= 820.0:
		var kinds: Array = ["chimney", "vent", "antenna"]
		var kind: String = kinds[rng.randi_range(0, 2)]
		var ow: float = 62.0
		var oh: float = 84.0
		if kind == "vent":
			ow = 78.0
			oh = 58.0
		elif kind == "antenna":
			ow = 30.0
			oh = 118.0
		roof["obs"] = {"dx": rng.randf_range(350.0, w - 470.0), "w": ow, "h": oh,
			"kind": kind, "nm": false, "smashed": false}
	# a low row of raindrops to collect while running
	var row_y: float = top - 50.0
	if rng.randf() < 0.4:
		row_y = top - 138.0
	var start_dx: float = rng.randf_range(90.0, maxf(140.0, w - 320.0))
	for i in 3:
		roof["drops"].append({"x": x + start_dx + i * 68.0, "y": row_y,
			"kind": "drop", "taken": false})
	if roofs_made % 6 == 4:
		roof["drops"].append({"x": x + w * 0.55, "y": top - 165.0,
			"kind": "umbrella", "taken": false})
	return roof

func add_gap_drops(x0: float, x1: float, top0: float, top1: float) -> void:
	# arc of drops over the gap, attached to the roof being left
	if roofs.is_empty():
		return
	var roof: Dictionary = roofs[roofs.size() - 1]
	var base_y: float = minf(top0, top1) - 92.0
	for i in 4:
		var t: float = float(i + 1) / 5.0
		var kind: String = "star" if i == 1 and rng.randf() < 0.35 else "drop"
		roof["drops"].append({"x": lerpf(x0, x1, t),
			"y": base_y - sin(t * PI) * 42.0, "kind": kind, "taken": false})

func generate_ahead() -> void:
	while next_x < wx + W() + 1100.0:
		var prev: Dictionary = roofs[roofs.size() - 1]
		var prev_end: float = float(prev["x"]) + float(prev["w"])
		var prev_top: float = float(prev["top"])
		var diff: float = clampf((speed_at(next_x) - 395.0) / 345.0, 0.0, 1.0)
		var gap: float = 140.0 + rng.randf() * 80.0 + diff * 110.0
		var top: float = clampf(prev_top + rng.randf_range(-65.0, 65.0), 445.0, 570.0)
		if top < prev_top - 40.0:
			gap *= 0.85
		var w: float = rng.randf_range(540.0, 920.0)
		var roof: Dictionary = make_roof(prev_end + gap, w, top, rng.randf() < 0.62)
		add_gap_drops(prev_end, prev_end + gap, prev_top, top)
		roofs.append(roof)
		next_x = prev_end + gap + w

func reset_game() -> void:
	wx = 300.0
	feet_y = 505.0
	ground_y = 505.0
	vy = 0.0
	grounded = true
	holding = false
	hold_t = 0.0
	slide_t = 0.0
	jump_buffer = 0.0
	coyote_t = 0.0
	shield = false
	invuln_t = 0.0
	dead = false
	t_run = 0.0
	run_phase = 0.0
	drops_got = 0
	near_misses = 0
	last_score_m = 0
	roofs_made = 0
	skids.clear()
	splashes.clear()
	bot_release_at = -1
	lightning_t = rng.randf_range(5.0, 9.0)
	flash = 0.0
	roofs.clear()
	var first: Dictionary = make_roof(-320.0, 1080.0, 505.0, false)
	first["drops"].clear()
	for i in 3:
		first["drops"].append({"x": 520.0 + i * 70.0, "y": 455.0,
			"kind": "drop", "taken": false})
	roofs.append(first)
	var second: Dictionary = make_roof(930.0, 860.0, 488.0, true)
	second["obs"] = {"dx": 460.0, "w": 62.0, "h": 84.0, "kind": "chimney",
		"nm": false, "smashed": false}
	add_gap_drops(760.0, 930.0, 505.0, 488.0)
	roofs.append(second)
	next_x = 1790.0
	generate_ahead()
	rain.clear()
	for i in 140:
		rain.append({"x": rng.randf() * (W() + 200.0), "y": rng.randf() * H(),
			"len": rng.randf_range(16.0, 34.0), "sp": rng.randf_range(620.0, 980.0)})

# ---------------------------------------------------------------- input
func do_jump() -> void:
	vy = -JUMP_V
	grounded = false
	hold_t = 0.0
	slide_t = 0.0
	jump_buffer = 0.0
	coyote_t = 0.0
	sfx("bounce", rng.randf_range(0.95, 1.1))
	burst(Vector2(player_screen_x(), feet_y - 4.0), Color(0.65, 0.85, 1.0, 0.9), 8, 150.0)

func press(_pos: Vector2) -> void:
	holding = true
	if dead:
		return
	if grounded and slide_t <= 0.0:
		do_jump()
	elif grounded:
		jump_buffer = 0.42   # fire as soon as the skid ends
	elif coyote_t > 0.0:
		do_jump()
	else:
		jump_buffer = 0.16

func release(_pos: Vector2) -> void:
	holding = false
	if not grounded and vy < CUT_V:
		vy = CUT_V

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

# ---------------------------------------------------------------- surfaces
# Highest landable surface crossed between prev_y and new_y at world x.
# Returns its y, or -1. Antennae are not landable.
func landing_surface(x: float, prev_y: float, new_y: float) -> float:
	var best: float = -1.0
	for r in roofs:
		var roof: Dictionary = r
		var rx: float = float(roof["x"])
		var rw: float = float(roof["w"])
		if x >= rx - 6.0 and x <= rx + rw + 6.0:
			var top: float = float(roof["top"])
			if prev_y <= top + 6.0 and new_y >= top:
				if best < 0.0 or top < best:
					best = top
		var obs: Dictionary = roof["obs"]
		if not obs.is_empty() and not bool(obs["smashed"]) and str(obs["kind"]) != "antenna":
			var ox: float = rx + float(obs["dx"])
			var otop: float = float(roof["top"]) - float(obs["h"])
			if x >= ox - 4.0 and x <= ox + float(obs["w"]) + 4.0:
				if prev_y <= otop + 6.0 and new_y >= otop:
					if best < 0.0 or otop < best:
						best = otop
	return best

func supported(x: float, y: float) -> bool:
	for r in roofs:
		var roof: Dictionary = r
		var rx: float = float(roof["x"])
		if x >= rx - 6.0 and x <= rx + float(roof["w"]) + 6.0 and absf(float(roof["top"]) - y) < 3.0:
			return true
		var obs: Dictionary = roof["obs"]
		if not obs.is_empty() and not bool(obs["smashed"]) and str(obs["kind"]) != "antenna":
			var ox: float = rx + float(obs["dx"])
			if x >= ox - 4.0 and x <= ox + float(obs["w"]) + 4.0 \
					and absf(float(roof["top"]) - float(obs["h"]) - y) < 3.0:
				return true
	return false

func surface_below(x: float, y: float) -> float:
	var best: float = -1.0
	for r in roofs:
		var roof: Dictionary = r
		var rx: float = float(roof["x"])
		if x >= rx and x <= rx + float(roof["w"]) and float(roof["top"]) >= y - 2.0:
			if best < 0.0 or float(roof["top"]) < best:
				best = float(roof["top"])
	return best

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
	if dead:
		return
	t_run += delta
	var steps: int = maxi(1, int(ceil(delta / (1.0 / 60.0))))
	var dt: float = delta / float(steps)
	for s in steps:
		step_physics(dt)
		if dead:
			return
	# distance score: +10 every 10 m
	var dist_m: int = int(wx / 55.0)
	if dist_m / 10 > last_score_m / 10:
		add_score(10)
	last_score_m = dist_m
	generate_ahead()
	while roofs.size() > 2 and float(roofs[0]["x"]) + float(roofs[0]["w"]) < wx - 500.0:
		roofs.pop_front()
	# rain + splashes (screen space)
	for d in rain:
		var drop: Dictionary = d
		drop["y"] = float(drop["y"]) + float(drop["sp"]) * delta
		drop["x"] = float(drop["x"]) - float(drop["sp"]) * 0.18 * delta
		if float(drop["y"]) > H() + 40.0:
			drop["y"] = -40.0
			drop["x"] = rng.randf() * (W() + 260.0)
	splash_t -= delta
	if splash_t <= 0.0:
		splash_t = 0.035
		var vis: Array = []
		for r in roofs:
			var roof: Dictionary = r
			var sx: float = float(roof["x"]) - cam_x()
			if sx + float(roof["w"]) > 0.0 and sx < W():
				vis.append(roof)
		if not vis.is_empty():
			var roof2: Dictionary = vis[rng.randi_range(0, vis.size() - 1)]
			var sx0: float = maxf(0.0, float(roof2["x"]) - cam_x())
			var sx1: float = minf(W(), float(roof2["x"]) + float(roof2["w"]) - cam_x())
			if sx1 > sx0 + 10.0:
				splashes.append({"x": rng.randf_range(sx0, sx1),
					"y": float(roof2["top"]) + rng.randf_range(2.0, 10.0), "t": 0.0})
	var i: int = splashes.size() - 1
	while i >= 0:
		splashes[i]["t"] = float(splashes[i]["t"]) + delta
		if float(splashes[i]["t"]) > 0.38:
			splashes.remove_at(i)
		i -= 1
	i = skids.size() - 1
	while i >= 0:
		skids[i]["t"] = float(skids[i]["t"]) + delta
		if float(skids[i]["t"]) > 2.6:
			skids.remove_at(i)
		i -= 1
	lightning_t -= delta
	if lightning_t <= 0.0:
		lightning_t = rng.randf_range(6.0, 13.0)
		flash = 0.16
	flash = maxf(0.0, flash - delta * 0.55)
	invuln_t = maxf(0.0, invuln_t - delta)

func step_physics(dt: float) -> void:
	var spd: float = speed_at(wx)
	jump_buffer = maxf(0.0, jump_buffer - dt)
	coyote_t = maxf(0.0, coyote_t - dt)
	if grounded:
		var bonus: float = 0.0
		if slide_t > 0.0:
			bonus = SLIDE_BONUS * (slide_t / slide_total)
			slide_t -= dt
			if wx - skid_last_x > 13.0:
				skid_last_x = wx
				skids.append({"x1": wx - 15.0, "x2": wx + 4.0, "y": feet_y, "t": 0.0})
				if skids.size() > 130:
					skids.pop_front()
			if rng.randf() < 0.55:
				burst(Vector2(player_screen_x() - 14.0, feet_y - 3.0),
					Color(0.7, 0.9, 1.0, 0.85), 2, 120.0)
			if slide_t <= 0.0 and jump_buffer > 0.0:
				do_jump()
				return
		else:
			run_phase += spd * dt * 0.048
		wx += (spd + bonus) * dt
		if not supported(wx, ground_y):
			grounded = false
			vy = 0.0
			coyote_t = 0.09
			slide_t = 0.0
	else:
		hold_t += dt
		var g: float = GRAV
		if holding and vy < 0.0 and hold_t < HOLD_MAX:
			g = HOLD_GRAV
		var prev_y: float = feet_y
		vy += g * dt
		feet_y += vy * dt
		wx += spd * dt
		if vy >= 0.0:
			var surf: float = landing_surface(wx, prev_y, feet_y)
			if surf >= 0.0:
				land(surf)
	check_obstacles()
	check_pickups()
	if not grounded and vy > 0.0 and feet_y > H() - 150.0 and shield:
		# umbrella rescue: pop open and bounce back up to the roofs
		shield = false
		vy = -800.0
		holding = false
		invuln_t = 1.2
		popup(Vector2(player_screen_x(), feet_y - 110.0), "UMBRELLA SAVE!", accent2())
		sfx("levelup", 0.95)
		burst(Vector2(player_screen_x(), feet_y - 60.0), accent2(), 22, 280.0)
		buzz(45)
	if feet_y > H() + 30.0:
		die("You slipped off after %dm. Drops: %d, near misses: %d." % [
			int(wx / 55.0), drops_got, near_misses])

func land(surf: float) -> void:
	var vy_land: float = vy
	feet_y = surf
	ground_y = surf
	grounded = true
	vy = 0.0
	slide_total = clampf(vy_land / 3800.0, 0.13, 0.30)
	slide_t = slide_total
	skid_last_x = wx - 20.0
	sfx("pop", 0.75)
	burst(Vector2(player_screen_x(), feet_y - 3.0), Color(0.7, 0.9, 1.0, 0.9),
		10, 190.0)
	if jump_buffer > 0.0:
		jump_buffer = slide_total + 0.06   # pressed just before landing: jump after skid
	if vy_land > 880.0:
		do_shake(3.5)
		popup(Vector2(player_screen_x(), feet_y - 118.0), "SKID!", accent2())

func check_obstacles() -> void:
	for r in roofs:
		var roof: Dictionary = r
		var obs: Dictionary = roof["obs"]
		if obs.is_empty() or bool(obs["smashed"]):
			continue
		var ox: float = float(roof["x"]) + float(obs["dx"])
		var ow: float = float(obs["w"])
		var otop: float = float(roof["top"]) - float(obs["h"])
		if wx < ox - 90.0 or wx > ox + ow + 90.0:
			continue
		# near-miss: skim just above the top while crossing its centre
		if not bool(obs["nm"]) and not grounded and wx >= ox + ow * 0.5 \
				and feet_y < otop and feet_y > otop - 88.0:
			obs["nm"] = true
			near_misses += 1
			add_score(40, Vector2(player_screen_x(), feet_y - 120.0), accent())
			popup(Vector2(player_screen_x(), feet_y - 162.0), "NEAR MISS!", accent())
			sfx("collect", 1.4)
		var overlap: bool = wx + 15.0 > ox and wx - 15.0 < ox + ow
		if overlap and feet_y > otop + 16.0 and feet_y - 86.0 < float(roof["top"]):
			if invuln_t > 0.0:
				continue
			if shield:
				shield = false
				obs["smashed"] = true
				invuln_t = 1.4
				popup(Vector2(player_screen_x(), feet_y - 130.0),
					"UMBRELLA SMASH!", accent2())
				burst(Vector2(player_screen_x() + 26.0, otop + 30.0),
					Color(0.75, 0.6, 0.5), 26, 320.0)
				sfx("hit", 0.9)
				do_shake(8.0)
				buzz(60)
			else:
				burst(Vector2(player_screen_x() + 20.0, feet_y - 44.0),
					Color(1.0, 0.6, 0.4), 34, 380.0)
				do_shake(12.0)
				die("You crashed into a %s at %dm. Drops: %d." % [
					str(obs["kind"]), int(wx / 55.0), drops_got])
				return

func check_pickups() -> void:
	var centre := Vector2(wx, feet_y - 46.0)
	for r in roofs:
		var roof: Dictionary = r
		if float(roof["x"]) > wx + 320.0:
			continue
		for d in roof["drops"]:
			var drop: Dictionary = d
			if bool(drop["taken"]):
				continue
			var p := Vector2(float(drop["x"]), float(drop["y"]))
			var rad: float = 62.0 if str(drop["kind"]) == "umbrella" else 54.0
			if centre.distance_to(p) < rad:
				drop["taken"] = true
				var sp := Vector2(p.x - cam_x(), p.y)
				match str(drop["kind"]):
					"drop":
						drops_got += 1
						add_score(25, sp, accent2())
						sfx("collect", 1.0 + float(drops_got % 8) * 0.04)
						burst(sp, accent2(), 10, 200.0)
					"star":
						drops_got += 1
						add_score(60, sp, accent())
						sfx("collect", 1.3)
						burst(sp, accent(), 16, 260.0)
					"umbrella":
						shield = true
						add_score(30, sp, accent2())
						popup(sp + Vector2(0, -44), "UMBRELLA!", accent2())
						sfx("success", 1.05)
						burst(sp, accent2(), 18, 260.0)

func die(msg: String) -> void:
	if dead:
		return
	dead = true
	buzz(90)
	game_over(false, msg)

func hud_text() -> String:
	var s: String = "%dm   Drops %d" % [int(wx / 55.0), drops_got]
	if shield:
		s += "   Umbrella ready"
	return s

# ---------------------------------------------------------------- drawing
func ellipse_pts(centre: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 22:
		var a: float = float(i) / 22.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	return pts

func draw_skyline(c: Control, par: float, base_y: float, col: Color, seed_off: float) -> void:
	var off: float = cam_x() * par
	var first_idx: int = int(floor(off / 150.0))
	for i in range(-1, 11):
		var idx: int = first_idx + i
		var bx: float = float(i) * 150.0 - fmod(off, 150.0)
		var bw: float = 104.0 + hash01(float(idx) * 3.1 + seed_off) * 76.0
		var bh: float = 150.0 + hash01(float(idx) * 7.7 + seed_off) * 240.0
		c.draw_rect(Rect2(bx, base_y - bh, bw, bh + 60.0), col)
		if hash01(float(idx) * 5.3 + seed_off) < 0.5:
			c.draw_rect(Rect2(bx + bw * 0.3, base_y - bh - 26.0, bw * 0.34, 26.0), col)
		for k in 7:
			if hash01(float(idx) * 31.0 + float(k) * 7.0 + seed_off) < 0.55:
				var win := Vector2(bx + 12.0 + hash01(float(idx + k) * 13.0) * (bw - 28.0),
					base_y - bh + 18.0 + hash01(float(idx * 3 + k) * 17.0) * (bh - 50.0))
				c.draw_rect(Rect2(win, Vector2(9, 12)), Color(1.0, 0.82, 0.5, 0.5))

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	var cam: float = cam_x()
	# moon + clouds
	var moon := Vector2(w - 168.0, 168.0)
	c.draw_circle(moon, 58.0, Color(0.9, 0.95, 1.0, 0.14))
	c.draw_circle(moon, 36.0, Color(0.92, 0.95, 1.0, 0.9))
	c.draw_circle(moon + Vector2(-13, -8), 7.0, Color(0.78, 0.83, 0.92, 0.8))
	c.draw_circle(moon + Vector2(11, 13), 5.0, Color(0.78, 0.83, 0.92, 0.8))
	for i in 5:
		var cx: float = fmod(hash01(float(i) * 9.0) * (w + 500.0) - cam * 0.08 - t_run * 9.0, w + 500.0) - 250.0
		var cy: float = 132.0 + hash01(float(i) * 4.0) * 92.0
		var cloud_col := Color(0.16, 0.22, 0.36, 0.85)
		c.draw_polygon(ellipse_pts(Vector2(cx, cy), 118.0, 27.0), PackedColorArray([cloud_col]))
		c.draw_polygon(ellipse_pts(Vector2(cx + 62.0, cy + 9.0), 84.0, 21.0), PackedColorArray([cloud_col]))
	draw_skyline(c, 0.20, h * 0.80, Color(0.13, 0.19, 0.33, 0.9), 3.0)
	draw_skyline(c, 0.45, h * 0.92, Color(0.10, 0.15, 0.27, 0.95), 11.0)
	# street far below, visible through the gaps
	c.draw_rect(Rect2(0, h - 42.0, w, 42.0), Color(0.06, 0.08, 0.15))
	for i in 14:
		var lx: float = fmod(float(i) * 173.0 - cam * 0.92, w + 180.0) - 90.0
		var lcol: Color = Color(1.0, 0.85, 0.55, 0.85) if i % 2 == 0 else Color(1.0, 0.45, 0.4, 0.8)
		c.draw_circle(Vector2(lx, h - 24.0), 4.5, lcol)
		c.draw_line(Vector2(lx, h - 18.0), Vector2(lx, h - 4.0), Color(lcol, 0.35), 3.0, true)
	# roofs / buildings
	for r in roofs:
		var roof: Dictionary = r
		draw_roof(c, roof, cam)
	# skid marks
	for s in skids:
		var skid: Dictionary = s
		var a: float = clampf(0.75 - float(skid["t"]) * 0.26, 0.0, 0.75)
		c.draw_line(Vector2(float(skid["x1"]) - cam, float(skid["y"]) + 3.0),
			Vector2(float(skid["x2"]) - cam, float(skid["y"]) + 3.0),
			Color(0.05, 0.08, 0.14, a), 6.0, true)
		c.draw_line(Vector2(float(skid["x1"]) - cam, float(skid["y"]) + 1.0),
			Vector2(float(skid["x2"]) - cam, float(skid["y"]) + 1.0),
			Color(0.75, 0.9, 1.0, a * 0.5), 2.0, true)
	# splashes
	for s in splashes:
		var sp: Dictionary = s
		var t: float = float(sp["t"]) / 0.38
		var pts: PackedVector2Array = ellipse_pts(Vector2(float(sp["x"]), float(sp["y"])),
			5.0 + t * 15.0, 2.0 + t * 4.5)
		var ring := PackedVector2Array(pts)
		ring.append(pts[0])
		c.draw_polyline(ring, Color(0.75, 0.9, 1.0, 0.55 * (1.0 - t)), 2.0, true)
	draw_player(c)
	# rain in front
	for d in rain:
		var drop: Dictionary = d
		var p := Vector2(float(drop["x"]), float(drop["y"]))
		c.draw_line(p, p + Vector2(float(drop["len"]) * 0.18, float(drop["len"])),
			Color(0.72, 0.86, 1.0, 0.42), 2.0, true)
	if flash > 0.01:
		c.draw_rect(Rect2(0, 0, w, h), Color(0.85, 0.9, 1.0, flash))

func draw_roof(c: Control, roof: Dictionary, cam: float) -> void:
	var rx: float = float(roof["x"]) - cam
	var rw: float = float(roof["w"])
	var top: float = float(roof["top"])
	if rx + rw < -40.0 or rx > W() + 40.0:
		return
	var seed_v: float = float(roof["seed"])
	var palette: Array = [Color(0.20, 0.24, 0.38), Color(0.30, 0.22, 0.30),
		Color(0.16, 0.28, 0.34), Color(0.26, 0.26, 0.34)]
	var body: Color = palette[int(seed_v) % palette.size()]
	c.draw_rect(Rect2(rx, top, rw, H() - top), body)
	c.draw_rect(Rect2(rx, top, 10.0, H() - top), body.lightened(0.10))
	c.draw_rect(Rect2(rx + rw - 10.0, top, 10.0, H() - top), body.darkened(0.16))
	# lit windows
	var cols: int = int(rw / 74.0)
	var rows: int = int((H() - top - 36.0) / 64.0)
	for ix in cols:
		for iy in rows:
			var lit: float = hash01(seed_v + float(ix * 17 + iy * 41))
			var win := Rect2(rx + 26.0 + ix * 74.0, top + 34.0 + iy * 64.0, 34.0, 42.0)
			if lit < 0.42:
				c.draw_rect(win, Color(1.0, 0.80, 0.48, 0.92))
				c.draw_rect(Rect2(win.position, Vector2(34, 5)), Color(1.0, 0.92, 0.68, 0.9))
			else:
				c.draw_rect(win, Color(0.10, 0.14, 0.24, 0.9))
			c.draw_line(win.position + Vector2(17, 0), win.position + Vector2(17, 42),
				Color(0, 0, 0, 0.28), 3.0, true)
	# wet roof slab + sheen + edge warning lip
	c.draw_rect(Rect2(rx - 4.0, top - 13.0, rw + 8.0, 15.0), Color(0.30, 0.38, 0.52))
	c.draw_line(Vector2(rx - 4.0, top - 12.0), Vector2(rx + rw + 4.0, top - 12.0),
		Color(0.75, 0.88, 1.0, 0.75), 3.0, true)
	c.draw_rect(Rect2(rx + rw - 16.0, top - 24.0, 14.0, 12.0), Color(0.85, 0.45, 0.35))
	# puddles
	for p in roof["puddles"]:
		var pud: Dictionary = p
		var centre := Vector2(rx + float(pud["dx"]), top - 4.0)
		c.draw_polygon(ellipse_pts(centre, float(pud["w"]) * 0.5, 6.5),
			PackedColorArray([Color(0.55, 0.78, 1.0, 0.5)]))
		var ripple: float = fmod(t_run * 0.9 + float(pud["dx"]) * 0.05, 1.0)
		var ring: PackedVector2Array = ellipse_pts(centre,
			6.0 + ripple * float(pud["w"]) * 0.36, 2.0 + ripple * 4.0)
		ring.append(ring[0])
		c.draw_polyline(ring, Color(0.85, 0.94, 1.0, 0.5 * (1.0 - ripple)), 2.0, true)
	# obstacle
	var obs: Dictionary = roof["obs"]
	if not obs.is_empty() and not bool(obs["smashed"]):
		draw_obstacle(c, Vector2(rx + float(obs["dx"]), top), obs)
	# pickups
	for d in roof["drops"]:
		var drop: Dictionary = d
		if bool(drop["taken"]):
			continue
		var p := Vector2(float(drop["x"]) - cam, float(drop["y"]))
		if p.x < -60.0 or p.x > W() + 60.0:
			continue
		var bob: float = sin(t_run * 4.0 + float(drop["x"]) * 0.05) * 5.0
		p.y += bob
		match str(drop["kind"]):
			"drop":
				c.draw_circle(p, 24.0, Color(0.45, 0.85, 1.0, 0.25))
				var pts := PackedVector2Array([p + Vector2(0, -19), p + Vector2(11, 4),
					p + Vector2(7, 14), p + Vector2(-7, 14), p + Vector2(-11, 4)])
				c.draw_polygon(pts, PackedColorArray([Color(0.45, 0.85, 1.0)]))
				c.draw_circle(p + Vector2(-4, 5), 4.0, Color(1, 1, 1, 0.85))
			"star":
				c.draw_circle(p, 27.0, Color(1.0, 0.78, 0.25, 0.28))
				c.draw_polygon(star_points(p, 21.0, 10.0, -PI / 2.0 + sin(t_run * 3.0) * 0.2),
					PackedColorArray([accent()]))
			"umbrella":
				c.draw_circle(p, 34.0, Color(0.45, 0.85, 1.0, 0.25))
				draw_umbrella(c, p + Vector2(0, -6), 1.0)

func draw_umbrella(c: Control, centre: Vector2, sc: float) -> void:
	var pts := PackedVector2Array()
	for i in 13:
		var a: float = PI + float(i) / 12.0 * PI
		pts.append(centre + Vector2(cos(a) * 42.0, sin(a) * 30.0) * sc)
	pts.append(centre + Vector2(42, 0) * sc)
	pts.append(centre + Vector2(-42, 0) * sc)
	c.draw_polygon(pts, PackedColorArray([Color(0.92, 0.36, 0.40)]))
	for i in range(1, 4):
		var a2: float = PI + float(i) / 4.0 * PI
		c.draw_line(centre, centre + Vector2(cos(a2) * 42.0, sin(a2) * 30.0) * sc,
			Color(0.65, 0.20, 0.26), 3.0, true)
	c.draw_line(centre, centre + Vector2(0, 34) * sc, Color(0.25, 0.20, 0.18), 5.0, true)
	c.draw_arc(centre + Vector2(-7, 34) * sc, 7.0 * sc, 0.0, PI, 10,
		Color(0.25, 0.20, 0.18), 4.0, true)

func draw_obstacle(c: Control, base: Vector2, obs: Dictionary) -> void:
	var ow: float = float(obs["w"])
	var oh: float = float(obs["h"])
	match str(obs["kind"]):
		"chimney":
			c.draw_rect(Rect2(base + Vector2(0, -oh), Vector2(ow, oh)), Color(0.55, 0.32, 0.30))
			for i in 4:
				c.draw_line(base + Vector2(2, -oh + 16.0 + i * 18.0),
					base + Vector2(ow - 2, -oh + 16.0 + i * 18.0),
					Color(0.38, 0.20, 0.20), 3.0, true)
			c.draw_rect(Rect2(base + Vector2(-6, -oh - 12), Vector2(ow + 12, 14)),
				Color(0.36, 0.30, 0.34))
			c.draw_rect(Rect2(base + Vector2(10, -oh - 8), Vector2(ow - 20, 7)),
				Color(0.08, 0.08, 0.12))
			for i in 3:
				var puff_t: float = fmod(t_run * 0.55 + float(i) * 0.33, 1.0)
				c.draw_circle(base + Vector2(ow * 0.5 - puff_t * 34.0,
					-oh - 24.0 - puff_t * 44.0), 9.0 + puff_t * 13.0,
					Color(0.82, 0.87, 0.95, 0.30 * (1.0 - puff_t)))
		"vent":
			rrect(c, Rect2(base + Vector2(0, -oh), Vector2(ow, oh)), 9,
				Color(0.42, 0.50, 0.60), Color(0.75, 0.85, 0.95, 0.7), 3)
			for i in 3:
				c.draw_line(base + Vector2(10, -oh + 15.0 + i * 15.0),
					base + Vector2(ow - 10, -oh + 15.0 + i * 15.0),
					Color(0.20, 0.26, 0.34), 6.0, true)
			c.draw_rect(Rect2(base + Vector2(-5, -oh - 9), Vector2(ow + 10, 11)),
				Color(0.55, 0.63, 0.72))
			for i in 2:
				var steam_t: float = fmod(t_run * 0.8 + float(i) * 0.5, 1.0)
				c.draw_circle(base + Vector2(ow * 0.5 - steam_t * 20.0,
					-oh - 18.0 - steam_t * 30.0), 7.0 + steam_t * 9.0,
					Color(0.9, 0.95, 1.0, 0.28 * (1.0 - steam_t)))
		"antenna":
			var tip := base + Vector2(ow * 0.5, -oh)
			c.draw_line(base + Vector2(ow * 0.5, 0), tip, Color(0.55, 0.62, 0.72), 6.0, true)
			c.draw_line(base + Vector2(2, -oh * 0.45), base + Vector2(ow - 2, -oh * 0.45),
				Color(0.55, 0.62, 0.72), 4.0, true)
			c.draw_line(base + Vector2(6, -oh * 0.72), base + Vector2(ow - 6, -oh * 0.72),
				Color(0.55, 0.62, 0.72), 4.0, true)
			c.draw_line(base + Vector2(4, 0), base + Vector2(ow * 0.5, -oh * 0.4),
				Color(0.45, 0.52, 0.62), 4.0, true)
			c.draw_line(base + Vector2(ow - 4, 0), base + Vector2(ow * 0.5, -oh * 0.4),
				Color(0.45, 0.52, 0.62), 4.0, true)
			var blink: float = 0.35 + 0.65 * maxf(0.0, sin(t_run * 3.4))
			c.draw_circle(tip, 13.0, Color(1.0, 0.35, 0.35, 0.30 * blink))
			c.draw_circle(tip, 6.5, Color(1.0, 0.40, 0.40, blink))

func draw_player(c: Control) -> void:
	var px: float = player_screen_x()
	var feet := Vector2(px, feet_y)
	# soft shadow on the roof below
	var below: float = surface_below(wx, feet_y)
	if below > 0.0:
		var hgt: float = clampf(below - feet_y, 0.0, 260.0)
		var sh_a: float = lerpf(0.42, 0.10, hgt / 260.0)
		var sh_w: float = lerpf(40.0, 22.0, hgt / 260.0)
		c.draw_polygon(ellipse_pts(Vector2(px, below + 4.0), sh_w, 7.0),
			PackedColorArray([Color(0, 0, 0, sh_a)]))
	var sliding: bool = grounded and slide_t > 0.0
	var lean: float = 0.16
	if sliding:
		lean = -0.34
	elif not grounded:
		lean = clampf(vy * 0.00028, -0.22, 0.30)
	var hip: Vector2 = feet + Vector2(sin(lean) * 46.0, -46.0)
	var shoulder: Vector2 = feet + Vector2(sin(lean) * 78.0, -78.0)
	var head: Vector2 = shoulder + Vector2(7.0, -19.0)
	# scarf fluttering behind
	var wave: float = sin(t_run * 13.0) * 7.0
	var scarf := PackedVector2Array([shoulder + Vector2(-4, -6),
		shoulder + Vector2(-44, -12 + wave), shoulder + Vector2(-66, 2 + wave * 1.4),
		shoulder + Vector2(-38, 8), shoulder + Vector2(-2, 6)])
	c.draw_polygon(scarf, PackedColorArray([Color(0.92, 0.36, 0.40)]))
	# legs
	var boot := Color(0.16, 0.20, 0.30)
	var leg_col := Color(0.24, 0.32, 0.52)
	if sliding:
		c.draw_line(hip, feet + Vector2(30, -4), leg_col, 13.0, true)
		c.draw_line(hip + Vector2(-4, 2), feet + Vector2(16, 0), leg_col, 13.0, true)
		c.draw_circle(feet + Vector2(34, -4), 8.0, boot)
		c.draw_circle(feet + Vector2(20, 0), 8.0, boot)
	elif grounded:
		var swing: float = sin(run_phase) * 30.0
		var lift1: float = maxf(0.0, cos(run_phase)) * 17.0
		var lift2: float = maxf(0.0, -cos(run_phase)) * 17.0
		c.draw_line(hip, feet + Vector2(swing, -lift1), leg_col, 13.0, true)
		c.draw_line(hip, feet + Vector2(-swing, -lift2), leg_col.darkened(0.18), 13.0, true)
		c.draw_circle(feet + Vector2(swing + 4, -lift1), 8.0, boot)
		c.draw_circle(feet + Vector2(-swing + 4, -lift2), 8.0, boot)
	else:
		c.draw_line(hip, feet + Vector2(20, -16), leg_col, 13.0, true)
		c.draw_line(hip, feet + Vector2(-16, -26), leg_col.darkened(0.18), 13.0, true)
		c.draw_circle(feet + Vector2(25, -15), 8.0, boot)
		c.draw_circle(feet + Vector2(-20, -27), 8.0, boot)
	# raincoat body
	var coat := PackedVector2Array([shoulder + Vector2(-17, -8), shoulder + Vector2(19, -6),
		hip + Vector2(24, 10), hip + Vector2(-22, 12)])
	c.draw_polygon(coat, PackedColorArray([accent()]))
	c.draw_line(shoulder + Vector2(6, -4), hip + Vector2(8, 9),
		accent().darkened(0.28), 4.0, true)
	c.draw_circle(shoulder + Vector2(7, 12), 3.6, Color(0.35, 0.25, 0.12))
	c.draw_circle(hip + Vector2(8, -2), 3.6, Color(0.35, 0.25, 0.12))
	# arms
	var arm_swing: float = sin(run_phase) * 20.0 if grounded and not sliding else 0.0
	var hand1: Vector2
	var hand2: Vector2
	if sliding:
		hand1 = shoulder + Vector2(-30, 22)
		hand2 = shoulder + Vector2(24, 26)
	elif not grounded:
		hand1 = shoulder + Vector2(-26, -24)
		hand2 = shoulder + Vector2(30, -12)
	else:
		hand1 = shoulder + Vector2(-arm_swing, 34)
		hand2 = shoulder + Vector2(arm_swing, 34)
	c.draw_line(shoulder + Vector2(-8, 2), hand1, accent().darkened(0.12), 12.0, true)
	c.draw_line(shoulder + Vector2(10, 2), hand2, accent(), 12.0, true)
	c.draw_circle(hand1, 7.0, Color(0.96, 0.76, 0.60))
	c.draw_circle(hand2, 7.0, Color(0.96, 0.76, 0.60))
	# head + hood
	c.draw_circle(head, 17.0, Color(0.96, 0.76, 0.60))
	c.draw_arc(head + Vector2(-2, -3), 19.0, PI * 0.75, PI * 2.05, 20,
		accent().darkened(0.05), 10.0, true)
	c.draw_circle(head + Vector2(8, -2), 3.0, Color(0.12, 0.12, 0.18))
	c.draw_arc(head + Vector2(8, 5), 6.0, 0.15, PI * 0.75, 10,
		Color(0.55, 0.32, 0.24), 2.6, true)
	c.draw_circle(head + Vector2(13, 4), 4.5, Color(1.0, 0.62, 0.55, 0.65))
	if shield:
		draw_umbrella(c, head + Vector2(2, -34), 1.12)

func draw_menu_art(c: Control) -> void:
	var w: float = W()
	var base_y: float = H() * 0.44
	# rainy skyline + two rooftops with a leaping runner between them
	for i in 9:
		var bx: float = float(i) * (w / 8.0) - 40.0
		var bh: float = 90.0 + hash01(float(i) * 6.0) * 130.0
		c.draw_rect(Rect2(bx, base_y - bh, 96.0, bh + 80.0), Color(0.12, 0.18, 0.32, 0.75))
	c.draw_circle(Vector2(w * 0.82, H() * 0.20), 30.0, Color(0.92, 0.95, 1.0, 0.85))
	var roof_col := Color(0.20, 0.26, 0.42)
	c.draw_rect(Rect2(w * 0.06, base_y, w * 0.34, 120.0), roof_col)
	c.draw_rect(Rect2(w * 0.60, base_y - 26.0, w * 0.34, 146.0), roof_col)
	c.draw_line(Vector2(w * 0.06, base_y), Vector2(w * 0.40, base_y),
		Color(0.75, 0.88, 1.0, 0.8), 4.0, true)
	c.draw_line(Vector2(w * 0.60, base_y - 26.0), Vector2(w * 0.94, base_y - 26.0),
		Color(0.75, 0.88, 1.0, 0.8), 4.0, true)
	for i in 6:
		c.draw_rect(Rect2(w * 0.10 + i * w * 0.05, base_y + 26.0, 22.0, 28.0),
			Color(1.0, 0.80, 0.48, 0.9))
		c.draw_rect(Rect2(w * 0.64 + i * w * 0.05, base_y + 4.0, 22.0, 28.0),
			Color(1.0, 0.80, 0.48, 0.9))
	# chimney on the right roof
	c.draw_rect(Rect2(w * 0.84, base_y - 96.0, 44.0, 70.0), Color(0.55, 0.32, 0.30))
	c.draw_rect(Rect2(w * 0.84 - 5.0, base_y - 106.0, 54.0, 12.0), Color(0.36, 0.30, 0.34))
	# runner mid-leap over the gap, umbrella up
	var p := Vector2(w * 0.50, base_y - 118.0 + sin(time_alive * 2.4) * 6.0)
	draw_umbrella(c, p + Vector2(0, -52), 1.05)
	c.draw_circle(p + Vector2(4, -26), 15.0, Color(0.96, 0.76, 0.60))
	c.draw_arc(p + Vector2(2, -29), 17.0, PI * 0.75, PI * 2.05, 18, accent(), 9.0, true)
	var coat := PackedVector2Array([p + Vector2(-15, -14), p + Vector2(17, -12),
		p + Vector2(21, 22), p + Vector2(-19, 24)])
	c.draw_polygon(coat, PackedColorArray([accent()]))
	c.draw_line(p + Vector2(0, 20), p + Vector2(22, 44), Color(0.24, 0.32, 0.52), 12.0, true)
	c.draw_line(p + Vector2(-4, 20), p + Vector2(-24, 36), Color(0.20, 0.27, 0.45), 12.0, true)
	c.draw_line(p + Vector2(-8, -6), p + Vector2(-30, -26), accent().darkened(0.1), 11.0, true)
	c.draw_line(p + Vector2(10, -6), p + Vector2(16, -38), accent(), 11.0, true)
	# rain streaks (formula-driven so the menu animates without state)
	for i in 70:
		var rx: float = fmod(hash01(float(i) * 3.7) * (w + 200.0) - time_alive * 130.0, w + 200.0) - 100.0
		var ry: float = fmod(hash01(float(i) * 8.1) * H() + time_alive * 720.0, H())
		c.draw_line(Vector2(rx, ry), Vector2(rx + 5.0, ry + 26.0),
			Color(0.72, 0.86, 1.0, 0.40), 2.0, true)

# ---------------------------------------------------------------- bot
# Forward-simulate a jump with the exact physics constants; returns the
# landing spot and where the wet-roof skid ends, or {} if it crashes/falls.
func simulate_jump(hold_steps: int) -> Dictionary:
	var dt: float = 1.0 / 60.0
	var x: float = wx
	var y: float = feet_y
	var v: float = -JUMP_V
	var t: float = 0.0
	var released: bool = false
	var hold_dur: float = float(hold_steps) / 30.0
	for step in 110:
		var is_holding: bool = t < hold_dur
		if not is_holding and not released:
			released = true
			if v < CUT_V:
				v = CUT_V
		var g: float = GRAV
		if is_holding and v < 0.0 and t < HOLD_MAX:
			g = HOLD_GRAV
		var prev_y: float = y
		v += g * dt
		y += v * dt
		x += speed_at(x) * dt
		t += dt
		# obstacle crash?
		for r in roofs:
			var roof: Dictionary = r
			var obs: Dictionary = roof["obs"]
			if obs.is_empty() or bool(obs["smashed"]):
				continue
			var ox: float = float(roof["x"]) + float(obs["dx"])
			var otop: float = float(roof["top"]) - float(obs["h"])
			if x + 15.0 > ox and x - 15.0 < ox + float(obs["w"]) and y > otop + 16.0:
				return {}
		if v >= 0.0:
			var surf: float = landing_surface(x, prev_y, y)
			if surf >= 0.0:
				var slide_total_s: float = clampf(v / 3800.0, 0.13, 0.30)
				var slide_end: float = x + speed_at(x) * slide_total_s \
					+ SLIDE_BONUS * 0.5 * slide_total_s
				return {"land_x": x, "land_y": surf, "slide_end": slide_end}
		if y > H() + 40.0:
			return {}
	return {}

func landing_safe(sim: Dictionary, hazard_end: float) -> bool:
	var land_x: float = float(sim["land_x"])
	var slide_end: float = float(sim["slide_end"])
	if land_x < hazard_end + 24.0:
		return false
	for r in roofs:
		var roof: Dictionary = r
		var rx: float = float(roof["x"])
		var rend: float = rx + float(roof["w"])
		if land_x >= rx and land_x <= rend:
			if absf(float(roof["top"]) - float(sim["land_y"])) > 3.0:
				return false   # landed on a chimney/vent, not the roof
			if slide_end > rend - 110.0:
				return false   # skid would leave no run-up to the edge
			var obs: Dictionary = roof["obs"]
			if not obs.is_empty() and not bool(obs["smashed"]):
				var ox: float = rx + float(obs["dx"])
				if ox > land_x and slide_end > ox - 70.0:
					return false   # skid ends too close to the obstacle
			return true
	return false

func selftest_step(i: int) -> void:
	if bot_release_at >= 0 and i >= bot_release_at and holding:
		release(Vector2.ZERO)
		bot_release_at = -1
	if dead or not grounded or slide_t > 0.0:
		return
	# find the next hazard: obstacle on this roof, else the roof edge
	var hazard_x: float = -1.0
	var hazard_end: float = -1.0
	for r in roofs:
		var roof: Dictionary = r
		var rx: float = float(roof["x"])
		var rend: float = rx + float(roof["w"])
		if wx >= rx - 6.0 and wx <= rend + 6.0 and absf(float(roof["top"]) - ground_y) < 3.0:
			var obs: Dictionary = roof["obs"]
			if not obs.is_empty() and not bool(obs["smashed"]) \
					and rx + float(obs["dx"]) > wx + 8.0:
				hazard_x = rx + float(obs["dx"])
				hazard_end = hazard_x + float(obs["w"])
			else:
				hazard_x = rend
				# gap ends where the next roof starts
				hazard_end = rend + 170.0
				for r2 in roofs:
					var roof2: Dictionary = r2
					if float(roof2["x"]) > rend:
						hazard_end = float(roof2["x"])
						break
			break
	if hazard_x < 0.0:
		return
	var hazard_dist: float = hazard_x - wx
	if hazard_dist > 400.0:
		return
	var best_hold: int = -1
	var best_err: float = 1e9
	var desperate_hold: int = -1
	var desperate_err: float = 1e9
	for hold_steps in range(0, 10):
		var sim: Dictionary = simulate_jump(hold_steps)
		if sim.is_empty() or not landing_safe(sim, hazard_end):
			continue
		var land_x: float = float(sim["land_x"])
		var err: float = absf(land_x - (hazard_end + 105.0))
		if land_x <= hazard_end + 205.0 and err < best_err:
			best_err = err
			best_hold = hold_steps
		if err < desperate_err:
			desperate_err = err
			desperate_hold = hold_steps
	var chosen: int = best_hold
	if chosen < 0 and hazard_dist < 80.0:
		chosen = desperate_hold
	if chosen < 0 and hazard_dist < 34.0:
		chosen = 9   # hail mary at the lip
	if chosen >= 0:
		press(Vector2(W() * 0.5, H() * 0.5))
		if chosen == 0:
			release(Vector2.ZERO)
			bot_release_at = -1
		else:
			bot_release_at = i + chosen
