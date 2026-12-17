# Desert Mirage Runner — landscape dodger over the dunes.
# You run for the oasis, jumping low rocks and cacti and ducking
# under rock arches and palm fronds. The twist: half of what you
# see is a mirage. Mirages are pale, wavy and translucent with a
# shimmering pool under them and NO shadow — and they dissolve
# as you approach, so running straight through one is safe and
# pays a nerve bonus. Real obstacles are solid, dark-outlined,
# cast a solid shadow and shimmer with rising heat lines. The
# shadow is the tell: trust it, not the shimmer.
extends "res://scripts/core.gd"

const GROUND_Y := 596.0
const RUNNER_X := 308.0
const GRAVITY := 2350.0
const JUMP_V := -1020.0

var runner_y: float = GROUND_Y
var runner_vy: float = 0.0
var ducking: bool = false
var duck_hold: bool = false
var grounded: bool = true
var hearts: int = 3
var dist_m: float = 0.0
var goal_m: float = 850.0
var scroll: float = 0.0
var obstacles: Array = []  # {x, kind, mirage, w, h, passed, seed, dissolve}
var drops: Array = []      # {p, seed} water drops
var dust: Array = []       # {p, v, t, r}
var spawn_t: float = 1.6
var drop_t: float = 6.0
var dust_t: float = 0.0
var invuln_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var jumped: int = 0
var ducked: int = 0
var mirages_seen: int = 0
var nerve: int = 0
var hits: int = 0
var last_mark: int = 0
var last_say_t: float = -10.0
var bot_cooldown: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Desert Mirage Runner",
		"subtitle": "Real ones cast a shadow.",
		"howto": "You are running the dunes to the oasis. Tap JUMP (or the right side) to leap low rocks and cacti; hold DUCK (or the left side) to slide under rock arches and palm fronds.\n\nHalf of what you see is a mirage. Learn the tell: a mirage is pale, wavy and see-through, with a shimmering pool beneath it and no shadow at all — and it dissolves as you get close, so run straight through it for a nerve bonus. A real obstacle is solid with a dark outline, casts a solid shadow, and shimmers with heat lines rising off it. Trust the shadow, not the shimmer.\n\nGrab water drops, keep your three hearts, and reach the oasis. Later runs are longer, faster, and full of more convincing mirages.",
		"hint": "Jump rocks, duck arches",
		"motif": "desertmirage",
		"has_levels": true,
		"bg_top": Color(0.98, 0.62, 0.30), "bg_bot": Color(0.99, 0.85, 0.55),
		"accent": Color(0.85, 0.32, 0.18), "accent2": Color(0.10, 0.55, 0.60),
		"panel": Color(0.36, 0.16, 0.08, 0.94),
	}

func run_speed() -> float:
	return 400.0 + float(mini(level, 8)) * 18.0 \
		+ clampf(dist_m / goal_m, 0.0, 1.0) * 110.0

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func _say(text: String, color: Color, y: float) -> void:
	if time_alive - last_say_t < 0.6:
		return
	last_say_t = time_alive
	# centre-clamped anchor, dark text on the bright sky
	popup(Vector2(W() / 2.0, y), text, color)

func reset_game() -> void:
	runner_y = GROUND_Y
	runner_vy = 0.0
	ducking = false
	duck_hold = false
	grounded = true
	hearts = 3
	dist_m = 0.0
	# Patch 10: cap distance at L12 — speed/spawn cap at L8;
	# uncapped L25 was 3780m on 3 hearts.
	goal_m = 780.0 + float(mini(level, 12)) * 120.0
	scroll = 0.0
	obstacles.clear()
	drops.clear()
	dust.clear()
	spawn_t = 2.4
	drop_t = rng.randf_range(5.0, 8.0)
	dust_t = 0.0
	invuln_t = 0.0
	t_run = 0.0
	finished = false
	jumped = 0
	ducked = 0
	mirages_seen = 0
	nerve = 0
	hits = 0
	last_mark = 0
	last_say_t = -10.0
	bot_cooldown = 0
	# opening set teaches the tell: a mirage cactus first (safe to
	# run through), then a real rock to jump
	_add_obstacle(W() * 0.72, 1, true)
	_add_obstacle(W() + 260.0, 0, false)
	_add_obstacle(W() + 760.0, 2, true)

func jump_rect() -> Rect2:
	return Rect2(W() - 196.0, H() - 168.0, 168.0, 128.0)

func duck_rect() -> Rect2:
	return Rect2(28.0, H() - 168.0, 168.0, 128.0)

func press(pos: Vector2) -> void:
	if finished:
		return
	if duck_rect().has_point(pos) or pos.x < W() * 0.32:
		duck_hold = true
		if grounded and not ducking:
			ducked += 1
			sfx("bounce", 0.7)
	else:
		_do_jump()

func release(_pos: Vector2) -> void:
	duck_hold = false

func drag(_pos: Vector2, rel: Vector2) -> void:
	if finished:
		return
	if rel.y < -26.0:
		_do_jump()
	elif rel.y > 26.0:
		duck_hold = true

func _do_jump() -> void:
	if grounded and not finished:
		grounded = false
		ducking = false
		duck_hold = false
		runner_vy = JUMP_V
		jumped += 1
		sfx("bounce", 1.25)
		buzz(12)
		for k in 8:
			dust.append({"p": Vector2(RUNNER_X - 18.0, GROUND_Y + 4.0),
				"v": Vector2(rng.randf_range(-150.0, -40.0),
					rng.randf_range(-70.0, -10.0)),
				"t": 0.0, "r": rng.randf_range(6.0, 12.0)})

# kind: 0 low rock (jump), 1 cactus (jump), 2 rock arch (duck),
# 3 palm frond (duck)
func _add_obstacle(x: float, kind: int, mirage: bool) -> void:
	var w: float = [86.0, 54.0, 120.0, 150.0][kind]
	var h: float = [64.0, 104.0, 150.0, 132.0][kind]
	obstacles.append({"x": x, "kind": kind, "mirage": mirage,
		"w": w, "h": h, "passed": false, "seed": rng.randf() * 10.0,
		"dissolve": 0.0})

func _spawn_obstacle() -> void:
	var kind: int = rng.randi_range(0, 3)
	var mirage_chance: float = clampf(0.34 + float(level) * 0.02, 0.34, 0.52)
	_add_obstacle(W() + 120.0, kind, rng.randf() < mirage_chance)

func tick_game(delta: float) -> void:
	if finished:
		return
	var dt: float = minf(delta, 0.05)
	t_run += dt
	invuln_t = maxf(0.0, invuln_t - dt)
	var spd: float = run_speed()
	scroll += spd * dt
	dist_m += spd * dt * 0.085
	var mark: int = int(dist_m) / 25
	if mark > last_mark:
		last_mark = mark
		add_score(10)
	# runner physics
	ducking = duck_hold and grounded
	if not grounded:
		runner_vy += GRAVITY * dt
		runner_y += runner_vy * dt
		if runner_y >= GROUND_Y:
			runner_y = GROUND_Y
			runner_vy = 0.0
			grounded = true
			sfx("tap", 0.8)
			for k in 6:
				dust.append({"p": Vector2(RUNNER_X - 10.0, GROUND_Y + 4.0),
					"v": Vector2(rng.randf_range(-170.0, -60.0),
						rng.randf_range(-50.0, -8.0)),
					"t": 0.0, "r": rng.randf_range(5.0, 10.0)})
	# dust kicked up while running
	dust_t -= dt
	if dust_t <= 0.0 and grounded:
		dust_t = 0.09
		dust.append({"p": Vector2(RUNNER_X - 26.0, GROUND_Y + 2.0),
			"v": Vector2(-spd * 0.45 + rng.randf_range(-30.0, 10.0),
				rng.randf_range(-46.0, -12.0)),
			"t": 0.0, "r": rng.randf_range(5.0, 11.0)})
	var di: int = dust.size() - 1
	while di >= 0:
		var d: Dictionary = dust[di]
		d["t"] = float(d["t"]) + dt
		d["p"] = (d["p"] as Vector2) + (d["v"] as Vector2) * dt
		if float(d["t"]) > 0.8:
			dust.remove_at(di)
		di -= 1
	# spawning with fair gaps that shrink a little per level
	spawn_t -= dt
	if spawn_t <= 0.0:
		_spawn_obstacle()
		var gap_s: float = clampf(1.85 - float(mini(level, 8)) * 0.07,
			1.25, 1.85)
		spawn_t = gap_s * rng.randf_range(0.9, 1.25) * (430.0 / spd)
	drop_t -= dt
	if drop_t <= 0.0:
		drop_t = rng.randf_range(6.0, 10.0)
		drops.append({"p": Vector2(W() + 80.0,
			GROUND_Y - rng.randf_range(70.0, 210.0)),
			"seed": rng.randf() * 10.0})
	_step_obstacles(dt, spd)
	if finished:
		return
	# water drops
	var pi: int = drops.size() - 1
	while pi >= 0:
		var pk: Dictionary = drops[pi]
		var pp: Vector2 = pk["p"]
		pp.x -= spd * dt
		pk["p"] = pp
		var centre: Vector2 = Vector2(RUNNER_X, runner_y - (34.0 if ducking else 58.0))
		if pp.distance_to(centre) < 62.0:
			if hearts < 3:
				hearts += 1
				_say("Water! Heart restored", Color(0.35, 0.95, 1.0), 150.0)
			else:
				add_score(60)
				_say("Water +60", Color(0.35, 0.95, 1.0), 150.0)
			burst(pp, accent2(), 18, 240.0)
			sfx("collect", 1.15)
			buzz(16)
			drops.remove_at(pi)
		elif pp.x < -70.0:
			drops.remove_at(pi)
		pi -= 1
	if dist_m >= goal_m:
		var bonus: int = hearts * 100 + nerve * 15
		add_score(bonus)
		finish(true, "You reached the oasis!\nMirages seen through: %d  Nerve bonus +%d" % [nerve, bonus])

func _obstacle_rect(o: Dictionary) -> Rect2:
	var x: float = float(o["x"])
	var w: float = float(o["w"])
	var h: float = float(o["h"])
	if int(o["kind"]) <= 1:
		return Rect2(x - w / 2.0, GROUND_Y - h, w, h)
	# overhead obstacles hang down to duck height
	return Rect2(x - w / 2.0, GROUND_Y - h - 58.0, w, h)

func _runner_rect() -> Rect2:
	if ducking:
		return Rect2(RUNNER_X - 34.0, runner_y - 52.0, 72.0, 52.0)
	return Rect2(RUNNER_X - 26.0, runner_y - 118.0, 54.0, 118.0)

func _step_obstacles(dt: float, spd: float) -> void:
	var i: int = obstacles.size() - 1
	while i >= 0:
		var o: Dictionary = obstacles[i]
		o["x"] = float(o["x"]) - spd * dt
		var x: float = float(o["x"])
		if bool(o["mirage"]):
			# mirages dissolve on approach, well before contact
			var gap: float = x - RUNNER_X
			if gap < 330.0:
				o["dissolve"] = clampf(1.0 - maxf(gap, 0.0) / 330.0, 0.0, 1.0)
			if not bool(o["passed"]) and x < RUNNER_X - 20.0:
				o["passed"] = true
				mirages_seen += 1
				if grounded and not ducking:
					nerve += 1
					add_score(25)
					_say("Just a mirage! +25", Color(0.35, 0.95, 1.0), 150.0)
					sfx("pop", 1.5)
				else:
					_say("That was a mirage", Color(1.0, 0.85, 0.55), 150.0)
		else:
			var rect: Rect2 = _obstacle_rect(o)
			if not bool(o["passed"]) and rect.end.x < RUNNER_X - 30.0:
				o["passed"] = true
				add_score(30)
				_say("Cleared! +30", Color(1.0, 0.62, 0.42), 150.0)
				sfx("pop", 1.3)
			if invuln_t <= 0.0 and rect.intersects(_runner_rect()):
				o["passed"] = true
				_hit(o)
				if finished:
					return
		if x < -220.0:
			obstacles.remove_at(i)
		i -= 1

func _hit(o: Dictionary) -> void:
	hearts -= 1
	hits += 1
	invuln_t = 1.3
	do_shake(9.0)
	buzz(75)
	sfx("hit", 0.9)
	burst(Vector2(RUNNER_X + 30.0, runner_y - 60.0),
		Color(0.85, 0.40, 0.22), 24, 300.0)
	var what: String = ["Real rock!", "Real cactus!",
		"Real arch — duck!", "Real fronds — duck!"][int(o["kind"])]
	_say(what, Color(1.0, 0.52, 0.44), 222.0)
	if hearts <= 0:
		finish(false, "The desert wins this time.\nDistance: %d m of %d m  Mirages seen through: %d" % [int(dist_m), int(goal_m), nerve])

func finish(win: bool, msg: String) -> void:
	if finished:
		return
	finished = true
	game_over(win, msg)

func hud_text() -> String:
	# hearts/distance live in draw_meters; core centres this label
	# where the oasis progress bar sits
	return ""

# ------------------------------------------------------------ drawing
func _dune_y(x: float, base: float, amp: float, freq: float,
		phase: float) -> float:
	return base + sin((x + phase) * freq) * amp \
		+ sin((x + phase) * freq * 2.7) * amp * 0.35

func draw_game(c: Control) -> void:
	var w: float = W()
	var h: float = H()
	# sun with heat halo
	var sun := Vector2(w * 0.82, 128.0)
	c.draw_circle(sun, 96.0, Color(1.0, 0.85, 0.45, 0.30))
	c.draw_circle(sun, 62.0, Color(1.0, 0.90, 0.55, 0.85))
	c.draw_circle(sun, 46.0, Color(1.0, 0.96, 0.72))
	# far and near dune ridges, parallax scrolling
	_draw_dunes(c, 452.0, 34.0, 0.0042, scroll * 0.22,
		Color(0.94, 0.62, 0.36, 0.75))
	_draw_dunes(c, 522.0, 26.0, 0.0058, scroll * 0.48,
		Color(0.96, 0.70, 0.42, 0.90))
	# distant mesas
	for k in 4:
		var mx: float = fmod(float(k) * 430.0 - scroll * 0.16, w + 420.0)
		if mx < 0.0:
			mx += w + 420.0
		mx -= 210.0
		var mh: float = 74.0 + hash01(float(k * 13)) * 46.0
		c.draw_polygon(PackedVector2Array([
			Vector2(mx - 130, 470), Vector2(mx - 84, 470 - mh),
			Vector2(mx + 84, 470 - mh), Vector2(mx + 130, 470)]),
			PackedColorArray([Color(0.78, 0.42, 0.30, 0.55)]))
	# ground the runner actually runs on
	c.draw_rect(Rect2(0, GROUND_Y, w, h - GROUND_Y),
		Color(0.97, 0.78, 0.48))
	c.draw_rect(Rect2(0, GROUND_Y, w, 10.0), Color(0.90, 0.64, 0.34))
	for k in 26:
		var gx: float = fmod(hash01(float(k * 29)) * (w + 160.0) - scroll,
			w + 160.0)
		if gx < 0.0:
			gx += w + 160.0
		gx -= 80.0
		var gy: float = GROUND_Y + 26.0 + hash01(float(k * 11)) * 74.0
		c.draw_line(Vector2(gx, gy),
			Vector2(gx + 22.0 + hash01(float(k * 7)) * 30.0, gy),
			Color(0.88, 0.62, 0.32, 0.65), 4.0, true)
	# oasis shimmer at the goal as it nears (this one is real)
	var remain: float = clampf(1.0 - (goal_m - dist_m) / 220.0, 0.0, 1.0)
	if remain > 0.0:
		var ox: float = w - 110.0
		c.draw_circle(Vector2(ox, GROUND_Y - 8.0), 60.0 + remain * 50.0,
			Color(0.20, 0.75, 0.78, 0.10 + remain * 0.16))
		_draw_palm(c, Vector2(ox + 30.0, GROUND_Y), 1.15, 1.0, false, 3.0)
		dtext(c, "OASIS", Vector2(ox, GROUND_Y - 196.0), 24,
			Color(0.06, 0.38, 0.42, 0.45 + remain * 0.55))
	for o_v in obstacles:
		_draw_obstacle(c, o_v)
	for pk_v in drops:
		_draw_drop(c, pk_v)
	# dust behind the runner
	for d_v in dust:
		var d: Dictionary = d_v
		var t: float = float(d["t"]) / 0.8
		c.draw_circle(d["p"], float(d["r"]) * (1.0 + t * 1.3),
			Color(0.94, 0.74, 0.46, 0.50 * (1.0 - t)))
	_draw_runner(c)
	_draw_meters(c)
	_draw_buttons(c)

func _draw_dunes(c: Control, base: float, amp: float, freq: float,
		phase: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	var x: float = -20.0
	while x <= W() + 20.0:
		pts.append(Vector2(x, _dune_y(x, base, amp, freq, phase)))
		x += 44.0
	pts.append(Vector2(W() + 20.0, H()))
	pts.append(Vector2(-20.0, H()))
	c.draw_polygon(pts, PackedColorArray([colr]))
	# crest highlight
	var crest := PackedVector2Array()
	x = -20.0
	while x <= W() + 20.0:
		crest.append(Vector2(x, _dune_y(x, base, amp, freq, phase)))
		x += 44.0
	c.draw_polyline(crest, Color(1.0, 0.88, 0.60, 0.55), 4.0, true)

func _draw_palm(c: Control, base: Vector2, s: float, alpha: float,
		wavy: bool, seed: float) -> void:
	var trunk := Color(0.52, 0.36, 0.20, alpha)
	var top: Vector2 = base + Vector2(26.0 * s, -150.0 * s)
	var wob: float = sin(time_alive * 6.0 + seed) * 6.0 if wavy else 0.0
	for seg in 6:
		var t0: float = float(seg) / 6.0
		var t1: float = float(seg + 1) / 6.0
		var p0: Vector2 = base.lerp(top, t0) \
			+ Vector2(sin(t0 * 2.2) * 8.0 * s + wob * t0, 0)
		var p1: Vector2 = base.lerp(top, t1) \
			+ Vector2(sin(t1 * 2.2) * 8.0 * s + wob * t1, 0)
		c.draw_line(p0, p1, trunk, (13.0 - t0 * 5.0) * s, true)
	for k in 7:
		var a: float = -PI * 0.92 + float(k) * PI / 6.5
		var dir := Vector2(cos(a), sin(a))
		var end_p: Vector2 = top + dir * 86.0 * s \
			+ Vector2(wob, 34.0 * s)
		var mid: Vector2 = top + dir * 48.0 * s + Vector2(0, -14.0 * s)
		c.draw_polyline(PackedVector2Array([top, mid, end_p]),
			Color(0.16, 0.55, 0.34, alpha), 7.0 * s, true)
	c.draw_circle(top + Vector2(-8.0 * s, 8.0 * s), 8.0 * s,
		Color(0.45, 0.30, 0.16, alpha))
	c.draw_circle(top + Vector2(8.0 * s, 10.0 * s), 8.0 * s,
		Color(0.45, 0.30, 0.16, alpha))

func _draw_obstacle(c: Control, o: Dictionary) -> void:
	var kind: int = int(o["kind"])
	var mirage: bool = bool(o["mirage"])
	var x: float = float(o["x"])
	var w: float = float(o["w"])
	var h: float = float(o["h"])
	var seed: float = float(o["seed"])
	var dissolve: float = float(o["dissolve"])
	var alpha: float = 1.0
	var wob: float = 0.0
	if mirage:
		# THE TELL, part 1: pale, translucent, wavy, no shadow,
		# a shimmering pool beneath — and it dissolves on approach
		alpha = 0.62 * (1.0 - dissolve)
		wob = sin(time_alive * 7.0 + seed * 5.0) * 5.0
		if alpha > 0.03:
			for ring_i in 3:
				var rw: float = w * (0.75 + float(ring_i) * 0.34) \
					+ sin(time_alive * 5.0 + seed + float(ring_i)) * 8.0
				c.draw_arc(Vector2(x, GROUND_Y + 14.0), rw * 0.5,
					0.08 * PI, 0.92 * PI, 26,
					Color(0.45, 0.85, 0.92, alpha * (0.75 - float(ring_i) * 0.2)),
					4.0, true)
			var pool := PackedVector2Array()
			for k in 18:
				var a: float = TAU * float(k) / 18.0
				pool.append(Vector2(x + cos(a) * w * 0.72,
					GROUND_Y + 14.0 + sin(a) * 11.0))
			c.draw_polygon(pool,
				PackedColorArray([Color(0.55, 0.88, 0.94, alpha * 0.45)]))
	else:
		# THE TELL, part 2: solid shadow + rising heat lines
		var shadow := PackedVector2Array()
		for k in 18:
			var a2: float = TAU * float(k) / 18.0
			shadow.append(Vector2(x - 14.0 + cos(a2) * w * 0.62,
				GROUND_Y + 12.0 + sin(a2) * 10.0))
		c.draw_polygon(shadow,
			PackedColorArray([Color(0.45, 0.26, 0.12, 0.45)]))
		for k in 3:
			var hx: float = x - w * 0.28 + float(k) * w * 0.28
			var top_y: float = GROUND_Y - h - (64.0 if kind >= 2 else 6.0)
			var pts := PackedVector2Array()
			for seg in 5:
				var t: float = float(seg) / 4.0
				pts.append(Vector2(
					hx + sin(time_alive * 6.0 + seed + t * 5.0) * 5.0,
					top_y - t * 40.0))
			c.draw_polyline(pts, Color(1.0, 0.55, 0.25, 0.55), 3.5, true)
	if alpha <= 0.03:
		return
	match kind:
		0:  # low rock: jump it
			var base_y: float = GROUND_Y
			var rock := PackedVector2Array([
				Vector2(x - w / 2.0 + wob, base_y),
				Vector2(x - w * 0.34 + wob, base_y - h * 0.72),
				Vector2(x - w * 0.08 - wob, base_y - h),
				Vector2(x + w * 0.30 + wob, base_y - h * 0.82),
				Vector2(x + w / 2.0 - wob, base_y)])
			var fill: Color = Color(0.62, 0.78, 0.88, alpha) if mirage \
				else Color(0.58, 0.44, 0.38)
			c.draw_polygon(rock, PackedColorArray([fill]))
			c.draw_polyline(PackedVector2Array([rock[0], rock[1], rock[2],
				rock[3], rock[4]]),
				Color(0.30, 0.20, 0.16, alpha) if not mirage \
					else Color(0.75, 0.92, 0.97, alpha), 4.0, true)
			c.draw_line(Vector2(x - w * 0.10, base_y - h * 0.86),
				Vector2(x + w * 0.06, base_y - h * 0.30),
				Color(0.38, 0.28, 0.24, alpha) if not mirage \
					else Color(0.85, 0.95, 0.98, alpha), 4.0, true)
			if not mirage:
				c.draw_circle(Vector2(x + w * 0.18, base_y - h * 0.55),
					6.0, Color(0.42, 0.32, 0.28))
		1:  # cactus: jump it
			var green: Color = Color(0.55, 0.80, 0.82, alpha) if mirage \
				else Color(0.18, 0.52, 0.32)
			var dark_g: Color = Color(0.75, 0.92, 0.94, alpha) if mirage \
				else Color(0.10, 0.36, 0.22)
			rrect(c, Rect2(x - 15.0 + wob, GROUND_Y - h, 30.0, h), 15,
				green, dark_g, 3)
			rrect(c, Rect2(x - 42.0 - wob, GROUND_Y - h * 0.72, 20.0, 44.0),
				10, green, dark_g, 3)
			c.draw_line(Vector2(x - 32.0, GROUND_Y - h * 0.72 + 40.0),
				Vector2(x - 14.0, GROUND_Y - h * 0.72 + 40.0), green, 16.0, true)
			rrect(c, Rect2(x + 24.0 + wob, GROUND_Y - h * 0.86, 20.0, 40.0),
				10, green, dark_g, 3)
			c.draw_line(Vector2(x + 14.0, GROUND_Y - h * 0.86 + 36.0),
				Vector2(x + 34.0, GROUND_Y - h * 0.86 + 36.0), green, 16.0, true)
			if not mirage:
				c.draw_circle(Vector2(x + wob, GROUND_Y - h - 4.0), 8.0,
					Color(0.96, 0.45, 0.55))
				for k in 4:
					c.draw_line(Vector2(x - 8.0 + float(k) * 6.0,
						GROUND_Y - h + 18.0),
						Vector2(x - 8.0 + float(k) * 6.0, GROUND_Y - 16.0),
						Color(0.12, 0.40, 0.25, 0.7), 3.0, true)
		2:  # rock arch overhead: duck under it
			var top_y2: float = GROUND_Y - h - 58.0
			var stone: Color = Color(0.62, 0.78, 0.88, alpha) if mirage \
				else Color(0.62, 0.42, 0.32)
			var stone_d: Color = Color(0.78, 0.92, 0.96, alpha) if mirage \
				else Color(0.42, 0.26, 0.20)
			# far pillar behind, lintel across the top
			rrect(c, Rect2(x + w * 0.30 + wob, top_y2 + 30.0, 30.0,
				h + 28.0), 10, stone.darkened(0.18) if not mirage else stone,
				stone_d, 3)
			var lintel := PackedVector2Array([
				Vector2(x - w / 2.0 + wob, top_y2 + 44.0),
				Vector2(x - w * 0.30 - wob, top_y2),
				Vector2(x + w * 0.34 + wob, top_y2 + 6.0),
				Vector2(x + w / 2.0 - wob, top_y2 + 52.0),
				Vector2(x + w * 0.20, top_y2 + h * 0.62),
				Vector2(x - w * 0.24, top_y2 + h * 0.66)])
			c.draw_polygon(lintel, PackedColorArray([stone]))
			c.draw_polyline(PackedVector2Array([lintel[0], lintel[1],
				lintel[2], lintel[3], lintel[4], lintel[5], lintel[0]]),
				stone_d, 4.0, true)
			# hanging teeth that define the duck gap
			for k in 3:
				var tx: float = x - w * 0.26 + float(k) * w * 0.26
				c.draw_polygon(PackedVector2Array([
					Vector2(tx - 13.0, top_y2 + h * 0.60),
					Vector2(tx + 13.0, top_y2 + h * 0.60),
					Vector2(tx, GROUND_Y - 62.0)]),
					PackedColorArray([stone]))
		_:  # palm fronds overhead: duck under them
			_draw_palm(c, Vector2(x + w * 0.42, GROUND_Y), 1.28,
				alpha, mirage, seed)
			# low frond sweeping across the duck gap
			var frond_col: Color = Color(0.55, 0.82, 0.84, alpha) if mirage \
				else Color(0.16, 0.55, 0.34)
			var fy: float = GROUND_Y - 96.0 + wob
			var pts2 := PackedVector2Array()
			for seg in 9:
				var t: float = float(seg) / 8.0
				pts2.append(Vector2(x + w * 0.55 - t * w * 1.25,
					fy - sin(t * PI) * 44.0 + t * 30.0))
			c.draw_polyline(pts2, frond_col, 9.0, true)
			for seg in 6:
				var t2: float = float(seg) / 5.0
				var fp: Vector2 = Vector2(x + w * 0.55 - t2 * w * 1.25,
					fy - sin(t2 * PI) * 44.0 + t2 * 30.0)
				c.draw_line(fp, fp + Vector2(-16.0, 30.0), frond_col, 5.0, true)
				c.draw_line(fp, fp + Vector2(12.0, 32.0), frond_col, 5.0, true)
	# mirage label while it is still far enough to read
	if mirage and dissolve < 0.25 and x > RUNNER_X + 340.0:
		dtext(c, "mirage?", Vector2(x, GROUND_Y - h - 92.0), 24,
			Color(0.05, 0.30, 0.38, alpha), false)

func _draw_drop(c: Control, pk: Dictionary) -> void:
	var p: Vector2 = pk["p"] + Vector2(0,
		sin(t_run * 3.0 + float(pk["seed"]) * 3.0) * 6.0)
	c.draw_circle(p, 40.0, Color(0.20, 0.75, 0.85, 0.22))
	c.draw_polygon(PackedVector2Array([
		p + Vector2(0, -34), p + Vector2(20, 8), p + Vector2(12, 26),
		p + Vector2(-12, 26), p + Vector2(-20, 8)]),
		PackedColorArray([Color(0.16, 0.66, 0.88)]))
	c.draw_circle(p + Vector2(-7, 6), 7.0, Color(1, 1, 1, 0.75))

func _draw_runner(c: Control) -> void:
	var blink: bool = invuln_t > 0.0 and int(t_run * 14.0) % 2 == 0
	var alpha: float = 0.45 if blink else 1.0
	var feet_y: float = runner_y
	# shadow on the sand (the runner is real, so he has one)
	var air_h: float = clampf((GROUND_Y - runner_y) / 240.0, 0.0, 1.0)
	var sh := PackedVector2Array()
	for k in 16:
		var a: float = TAU * float(k) / 16.0
		sh.append(Vector2(RUNNER_X + cos(a) * (44.0 - air_h * 18.0),
			GROUND_Y + 12.0 + sin(a) * 8.0))
	c.draw_polygon(sh, PackedColorArray(
		[Color(0.45, 0.26, 0.12, 0.42 - air_h * 0.20)]))
	var skin := Color(0.72, 0.50, 0.34, alpha)
	var robe := Color(0.96, 0.92, 0.84, alpha)
	var sash := Color(0.85, 0.32, 0.18, alpha)
	var scarf := Color(0.10, 0.55, 0.60, alpha)
	var run_ph: float = t_run * 11.0
	if ducking:
		# low slide: body pitched forward, one leg trailing
		var hip := Vector2(RUNNER_X - 6.0, feet_y - 40.0)
		c.draw_line(hip, Vector2(RUNNER_X - 52.0, feet_y - 6.0), skin, 13.0, true)
		c.draw_line(hip, Vector2(RUNNER_X + 34.0, feet_y - 8.0), skin, 13.0, true)
		c.draw_line(hip, Vector2(RUNNER_X + 30.0, feet_y - 58.0), robe, 26.0, true)
		c.draw_line(Vector2(RUNNER_X + 16.0, feet_y - 50.0),
			Vector2(RUNNER_X + 52.0, feet_y - 30.0), skin, 11.0, true)
		var head_d := Vector2(RUNNER_X + 46.0, feet_y - 66.0)
		c.draw_circle(head_d, 17.0, skin)
		c.draw_arc(head_d, 18.0, PI * 0.95, PI * 2.05, 18, scarf, 11.0, true)
		c.draw_line(head_d + Vector2(-14, -6),
			head_d + Vector2(-52, 2 + sin(run_ph) * 6.0), scarf, 9.0, true)
		c.draw_circle(head_d + Vector2(8, -2), 3.2, Color(0.12, 0.10, 0.10, alpha))
		return
	var hip2 := Vector2(RUNNER_X, feet_y - 62.0)
	var shoulder := Vector2(RUNNER_X + 8.0, feet_y - 108.0)
	# legs: scissoring run cycle, tucked in the air
	if grounded:
		for side in 2:
			var ph: float = run_ph + float(side) * PI
			var knee: Vector2 = hip2 + Vector2(sin(ph) * 30.0,
				26.0 + maxf(0.0, -cos(ph)) * 8.0)
			var foot: Vector2 = Vector2(RUNNER_X + sin(ph + 0.7) * 38.0,
				feet_y - maxf(0.0, cos(ph)) * 20.0)
			c.draw_line(hip2, knee, skin, 13.0, true)
			c.draw_line(knee, foot, skin, 11.0, true)
			c.draw_circle(foot, 7.0, sash)
	else:
		c.draw_line(hip2, hip2 + Vector2(30.0, 24.0), skin, 13.0, true)
		c.draw_line(hip2 + Vector2(30.0, 24.0),
			hip2 + Vector2(16.0, 52.0), skin, 11.0, true)
		c.draw_line(hip2, hip2 + Vector2(-26.0, 30.0), skin, 13.0, true)
		c.draw_line(hip2 + Vector2(-26.0, 30.0),
			hip2 + Vector2(-44.0, 48.0), skin, 11.0, true)
	# robe torso with sash, arms pumping opposite the legs
	c.draw_line(hip2 + Vector2(0, 8.0), shoulder, robe, 30.0, true)
	c.draw_line(hip2 + Vector2(-13.0, -6.0), hip2 + Vector2(15.0, -16.0),
		sash, 12.0, true)
	for side2 in 2:
		var ph2: float = run_ph + float(side2) * PI
		var hand: Vector2 = shoulder + Vector2(sin(ph2) * 30.0,
			34.0 + cos(ph2) * 8.0)
		if not grounded:
			hand = shoulder + Vector2(34.0 if side2 == 0 else -30.0,
				-16.0 if side2 == 0 else 22.0)
		c.draw_line(shoulder, hand, skin, 11.0, true)
		c.draw_circle(hand, 6.5, skin)
	# head, headscarf with trailing tail, determined eye
	var head := shoulder + Vector2(6.0, -24.0)
	c.draw_circle(head, 18.0, skin)
	c.draw_arc(head, 19.0, PI * 0.9, PI * 2.1, 20, scarf, 12.0, true)
	c.draw_line(head + Vector2(-16, -8),
		head + Vector2(-58, 4 + sin(run_ph * 0.9) * 8.0), scarf, 10.0, true)
	c.draw_line(head + Vector2(-14, 2),
		head + Vector2(-46, 20 + cos(run_ph * 0.9) * 7.0), scarf, 8.0, true)
	c.draw_circle(head + Vector2(9, -2), 3.4, Color(0.12, 0.10, 0.10, alpha))
	c.draw_line(head + Vector2(4, -10), head + Vector2(14, -8),
		Color(0.12, 0.10, 0.10, alpha), 3.5, true)

func _draw_meters(c: Control) -> void:
	var w: float = W()
	var bar := Rect2(w * 0.5 - 230.0, 20.0, 460.0, 36.0)
	rrect(c, bar, 18, Color(0.30, 0.14, 0.06, 0.72),
		Color(1, 1, 1, 0.45), 2)
	var frac: float = clampf(dist_m / goal_m, 0.0, 1.0)
	if frac > 0.02:
		rrect(c, Rect2(bar.position + Vector2(4, 4),
			Vector2((bar.size.x - 8.0) * frac, bar.size.y - 8.0)), 14,
			accent2())
	var label: String = "OASIS %d/%dm" % [int(dist_m), int(goal_m)]
	dtext(c, label, Vector2(w * 0.5 + 1.5, 39.5), 25, Color(0, 0, 0, 0.65))
	dtext(c, label, Vector2(w * 0.5, 38.0), 25, Color.WHITE)
	# the tell, always on screen in small print
	var pill := Rect2(w * 0.5 - 262.0, 66.0, 524.0, 34.0)
	rrect(c, pill, 17, Color(0.30, 0.14, 0.06, 0.74))
	dtext(c, "solid shadow = real   •   pale + wavy = mirage",
		Vector2(w * 0.5, 83.0), 22, Color(1.0, 0.95, 0.85), false)
	for k in 3:
		var hp: Vector2 = Vector2(52.0 + float(k) * 46.0, 128.0)
		var hc: Color = Color(0.88, 0.28, 0.26) if k < hearts \
			else Color(0.45, 0.26, 0.12, 0.35)
		c.draw_polygon(heart_points(hp, 19.0), PackedColorArray([hc]))

func _draw_buttons(c: Control) -> void:
	var jr: Rect2 = jump_rect()
	rrect(c, jr, 26, Color(0.72, 0.26, 0.14, 0.88),
		Color(1, 1, 1, 0.55), 3)
	dtext(c, "▲", jr.get_center() + Vector2(0, -22), 46, Color.WHITE)
	dtext(c, "JUMP", jr.get_center() + Vector2(0, 30), 28, Color.WHITE)
	var dr: Rect2 = duck_rect()
	rrect(c, dr, 26, Color(0.08, 0.42, 0.48, 0.92) if duck_hold \
		else Color(0.08, 0.42, 0.48, 0.72), Color(1, 1, 1, 0.55), 3)
	dtext(c, "▼", dr.get_center() + Vector2(0, -22), 46, Color.WHITE)
	dtext(c, "DUCK", dr.get_center() + Vector2(0, 30), 28, Color.WHITE)

func selftest_step(_i: int) -> void:
	# Bot: reads the same tell the player does — it only reacts
	# to real obstacles (solid shadow), jumping low ones and
	# ducking under high ones, and runs straight through
	# mirages. Paced by the run itself; the oasis is far enough
	# that it cannot finish during screenshots.
	if finished:
		return
	if bot_cooldown > 0:
		bot_cooldown -= 1
	var spd: float = run_speed()
	var nearest: Dictionary = {}
	var nearest_gap: float = 1e12
	for o_v in obstacles:
		var o: Dictionary = o_v
		if bool(o["mirage"]) or bool(o["passed"]):
			continue
		var gap: float = float(o["x"]) - float(o["w"]) / 2.0 - RUNNER_X
		# stay ducked until an overhead obstacle has fully passed
		if gap > -float(o["w"]) - 70.0 and gap < nearest_gap:
			nearest_gap = gap
			nearest = o
	if nearest.is_empty():
		duck_hold = false
		return
	if int(nearest["kind"]) <= 1:
		duck_hold = false
		# jump so the arc peaks over the obstacle
		if grounded and nearest_gap < spd * 0.34 and bot_cooldown <= 0:
			_do_jump()
			bot_cooldown = 6
	else:
		# duck while the overhead obstacle is over the runner
		duck_hold = nearest_gap < spd * 0.30

# Menu motif (extracted verbatim from core draw_menu_art, "desertmirage" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# dunes under a hot sun: a solid cactus with a shadow
	# on the left, a pale wavy mirage cactus with a pool
	# and no shadow on the right, runner between them
	var dmr_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, dmr_panel, 30, Color(0.99, 0.72, 0.42))
	c.draw_circle(center + Vector2(138, -104), 45.0,
		Color(1.0, 0.88, 0.50, 0.45))
	c.draw_circle(center + Vector2(138, -104), 36.0,
		Color(1.0, 0.94, 0.66))
	# far dune ridge
	var dmr_dune := PackedVector2Array()
	for dmr_k in 13:
		var dmr_x: float = -196.0 + float(dmr_k) * 32.6
		dmr_dune.append(center + Vector2(dmr_x,
			28.0 + sin(float(dmr_k) * 0.9) * 18.0))
	dmr_dune.append(center + Vector2(196, 124))
	dmr_dune.append(center + Vector2(168, 152))
	dmr_dune.append(center + Vector2(-168, 152))
	dmr_dune.append(center + Vector2(-196, 124))
	c.draw_polygon(dmr_dune, PackedColorArray([Color(0.96, 0.66, 0.38)]))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-196, 104), center + Vector2(196, 104),
		center + Vector2(196, 124), center + Vector2(168, 152),
		center + Vector2(-168, 152), center + Vector2(-196, 124)]),
		PackedColorArray([Color(0.97, 0.78, 0.48)]))
	c.draw_rect(Rect2(center + Vector2(-196, 104),
		Vector2(392, 7)), Color(0.90, 0.64, 0.34))
	# REAL cactus, left: solid, dark outline, solid shadow,
	# heat lines rising
	var dmr_real: Vector2 = center + Vector2(-128, 104)
	var dmr_sh := PackedVector2Array()
	for dmr_k2 in 16:
		var dmr_a: float = TAU * float(dmr_k2) / 16.0
		dmr_sh.append(dmr_real + Vector2(-8.0 + cos(dmr_a) * 40.0,
			8.0 + sin(dmr_a) * 7.0))
	c.draw_polygon(dmr_sh,
		PackedColorArray([Color(0.45, 0.26, 0.12, 0.45)]))
	for dmr_k3 in 3:
		var dmr_hx: float = dmr_real.x - 18.0 + float(dmr_k3) * 18.0
		var dmr_pts := PackedVector2Array()
		for dmr_seg in 5:
			var dmr_t: float = float(dmr_seg) / 4.0
			dmr_pts.append(Vector2(
				dmr_hx + sin(time_alive * 6.0 + dmr_t * 5.0
					+ float(dmr_k3)) * 4.0,
				dmr_real.y - 118.0 - dmr_t * 34.0))
		c.draw_polyline(dmr_pts, Color(1.0, 0.55, 0.25, 0.6), 3.5, true)
	rrect(c, Rect2(dmr_real + Vector2(-14, -112), Vector2(28, 112)),
		14, Color(0.18, 0.52, 0.32), Color(0.10, 0.36, 0.22), 3)
	rrect(c, Rect2(dmr_real + Vector2(-40, -82), Vector2(19, 42)),
		9, Color(0.18, 0.52, 0.32), Color(0.10, 0.36, 0.22), 3)
	c.draw_line(dmr_real + Vector2(-30, -44),
		dmr_real + Vector2(-13, -44), Color(0.18, 0.52, 0.32), 15.0, true)
	rrect(c, Rect2(dmr_real + Vector2(23, -96), Vector2(19, 38)),
		9, Color(0.18, 0.52, 0.32), Color(0.10, 0.36, 0.22), 3)
	c.draw_line(dmr_real + Vector2(13, -62),
		dmr_real + Vector2(33, -62), Color(0.18, 0.52, 0.32), 15.0, true)
	c.draw_circle(dmr_real + Vector2(0, -116), 8.0,
		Color(0.96, 0.45, 0.55))
	dtext(c, "REAL", dmr_real + Vector2(0, 27), 21,
		Color(0.45, 0.20, 0.08))
	# MIRAGE cactus, right: pale, wavy, translucent, pool
	# beneath, NO shadow
	var dmr_wob: float = sin(time_alive * 7.0) * 5.0
	var dmr_mir: Vector2 = center + Vector2(128, 104)
	var dmr_pool := PackedVector2Array()
	for dmr_k4 in 18:
		var dmr_a2: float = TAU * float(dmr_k4) / 18.0
		dmr_pool.append(dmr_mir + Vector2(cos(dmr_a2) * 52.0,
			10.0 + sin(dmr_a2) * 9.0))
	c.draw_polygon(dmr_pool,
		PackedColorArray([Color(0.55, 0.88, 0.94, 0.40)]))
	for dmr_ring in 2:
		var dmr_rpts := PackedVector2Array()
		for dmr_seg2 in 25:
			var dmr_ra: float = 0.08 * PI \
				+ float(dmr_seg2) / 24.0 * 0.84 * PI
			dmr_rpts.append(dmr_mir + Vector2(
				cos(dmr_ra) * (34.0 + float(dmr_ring) * 18.0),
				10.0 + sin(dmr_ra) * (9.0 + float(dmr_ring) * 4.0)))
		c.draw_polyline(dmr_rpts,
			Color(0.45, 0.85, 0.92, 0.55 - float(dmr_ring) * 0.2),
			3.5, true)
	rrect(c, Rect2(dmr_mir + Vector2(-14 + dmr_wob, -112),
		Vector2(28, 112)), 14, Color(0.55, 0.80, 0.82, 0.55),
		Color(0.75, 0.92, 0.94, 0.55), 3)
	rrect(c, Rect2(dmr_mir + Vector2(-40 - dmr_wob, -82),
		Vector2(19, 42)), 9, Color(0.55, 0.80, 0.82, 0.55),
		Color(0.75, 0.92, 0.94, 0.55), 3)
	rrect(c, Rect2(dmr_mir + Vector2(23 + dmr_wob, -96),
		Vector2(19, 38)), 9, Color(0.55, 0.80, 0.82, 0.55),
		Color(0.75, 0.92, 0.94, 0.55), 3)
	dtext(c, "MIRAGE", dmr_mir + Vector2(0, 27), 21,
		Color(0.10, 0.42, 0.50))
	# runner between them, scarf trailing, dust at his heels
	var dmr_run: Vector2 = center + Vector2(-6, 104)
	var dmr_ph: float = time_alive * 11.0
	var dmr_sh2 := PackedVector2Array()
	for dmr_k5 in 16:
		var dmr_a3: float = TAU * float(dmr_k5) / 16.0
		dmr_sh2.append(dmr_run + Vector2(cos(dmr_a3) * 40.0,
			9.0 + sin(dmr_a3) * 7.0))
	c.draw_polygon(dmr_sh2,
		PackedColorArray([Color(0.45, 0.26, 0.12, 0.42)]))
	for dmr_k6 in 4:
		c.draw_circle(dmr_run + Vector2(-34.0 - float(dmr_k6) * 16.0,
			-4.0 - float(dmr_k6) * 3.0),
			6.0 + float(dmr_k6) * 2.5,
			Color(0.94, 0.74, 0.46, 0.55 - float(dmr_k6) * 0.11))
	var dmr_hip: Vector2 = dmr_run + Vector2(0, -56)
	var dmr_shoulder: Vector2 = dmr_run + Vector2(8, -98)
	for dmr_side in 2:
		var dmr_p: float = dmr_ph + float(dmr_side) * PI
		var dmr_knee: Vector2 = dmr_hip + Vector2(sin(dmr_p) * 27.0,
			24.0 + maxf(0.0, -cos(dmr_p)) * 7.0)
		var dmr_foot: Vector2 = dmr_run + Vector2(
			sin(dmr_p + 0.7) * 34.0, -maxf(0.0, cos(dmr_p)) * 18.0)
		c.draw_line(dmr_hip, dmr_knee, Color(0.72, 0.50, 0.34), 12.0, true)
		c.draw_line(dmr_knee, dmr_foot, Color(0.72, 0.50, 0.34), 10.0, true)
		c.draw_circle(dmr_foot, 6.5, Color(0.85, 0.32, 0.18))
	c.draw_line(dmr_hip + Vector2(0, 7), dmr_shoulder,
		Color(0.96, 0.92, 0.84), 28.0, true)
	c.draw_line(dmr_hip + Vector2(-12, -5), dmr_hip + Vector2(14, -14),
		Color(0.85, 0.32, 0.18), 11.0, true)
	for dmr_side2 in 2:
		var dmr_p2: float = dmr_ph + float(dmr_side2) * PI
		var dmr_hand: Vector2 = dmr_shoulder + Vector2(
			sin(dmr_p2) * 27.0, 31.0 + cos(dmr_p2) * 7.0)
		c.draw_line(dmr_shoulder, dmr_hand,
			Color(0.72, 0.50, 0.34), 10.0, true)
	var dmr_head: Vector2 = dmr_shoulder + Vector2(6, -22)
	c.draw_circle(dmr_head, 17.0, Color(0.72, 0.50, 0.34))
	c.draw_arc(dmr_head, 18.0, PI * 0.9, PI * 2.1, 20,
		Color(0.10, 0.55, 0.60), 11.0, true)
	c.draw_line(dmr_head + Vector2(-15, -7),
		dmr_head + Vector2(-54, 4 + sin(dmr_ph * 0.9) * 7.0),
		Color(0.10, 0.55, 0.60), 9.0, true)
	c.draw_circle(dmr_head + Vector2(8, -2), 3.2,
		Color(0.12, 0.10, 0.10))
	rrect(c, Rect2(center + Vector2(-152, -146), Vector2(304, 42)),
		21, Color(0.36, 0.16, 0.08, 0.92), Color(1, 1, 1, 0.8), 3)
	dtext(c, "TRUST THE SHADOW", center + Vector2(0, -125),
		26, Color.WHITE)
	rrect(c, dmr_panel, 30, Color(0, 0, 0, 0),
		Color(0.62, 0.32, 0.14), 8)
