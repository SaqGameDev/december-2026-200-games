# Planet Bubble Orbit — bubble shooter around a small planet.
# Bubbles cling in rings around the planet and the whole cluster
# slowly rotates. Your shots are pulled by the planet's gravity,
# so every trajectory bends toward it — the dotted preview is a
# true simulation of the shot, curve and all, and marks the slot
# the bubble will stick to. Match 3 or more to pop, cut-off
# bubbles drift away, and meteors join the orbit on later levels.
extends "res://scripts/core.gd"

const PLANET := Vector2(360.0, 470.0)
const PLANET_R := 86.0
const BUBBLE_R := 27.0
const RING_RADII: Array = [107.0, 153.0, 199.0, 245.0]
const RING_COUNTS: Array = [13, 18, 24, 30]
const GRAV_MU := 80000000.0
const GRAV_SOFT := 120.0
const SHOT_SPEED := 920.0
const PHYS_DT := 1.0 / 240.0

var slot_ring: Array = []
var slot_rad: Array = []
var slot_ang: Array = []
var slot_adj: Array = []       # slot -> Array of neighbouring slots
var grid: Dictionary = {}      # slot -> type
var cluster_rot: float = 0.0
var rot_speed: float = 0.045
var rot_dir: float = 1.0
var types: int = 5
var current: int = 0
var next_b: int = 1
var flying: Dictionary = {}
var trail: Array = []
var aim_angle: float = -PI / 2.0
var aiming: bool = false
var shots: int = 0
var shots_limit: int = 22
var popped: int = 0
var quota: int = 30
var meteor_every: int = 0
var falling: Array = []        # {p, v, type, t} cut-off bubbles
var rings_fx: Array = []       # {p, t, col} pop shockwaves
var preview_points: Array = []
var preview_slot: int = -1
var preview_timer: float = 0.0
var preview_aim: float = 0.0
var next_rect := Rect2()
var last_say_t: float = -10.0
var seed_offset: int = 0
var bot_aiming: bool = false
var bot_cooldown: int = 0
var bubble_cols: Array[Color] = [Color(0.94, 0.36, 0.42),
	Color(0.20, 0.82, 0.72), Color(0.62, 0.46, 0.96),
	Color(0.98, 0.68, 0.22), Color(0.30, 0.66, 0.98),
	Color(0.96, 0.50, 0.78)]
var bubble_names: Array[String] = ["Coral", "Lagoon", "Violet",
	"Amber", "Azure", "Rose"]

func game_config() -> Dictionary:
	return {
		"title": "Planet Bubble\nOrbit",
		"subtitle": "Gravity bends every shot.",
		"howto": "Drag to aim, release to shoot. Bubbles cling in rings around the little planet and the whole cluster slowly rotates — and the planet's gravity bends every shot toward it, so straight aim misses.\n\nThe dotted preview is the true curved path of your shot, and the ghost bubble marks where it will stick. Use the bend to slingshot around the cluster and reach the far side. Match 3 or more of a colour to pop them; cut-off bubbles drift away for bonus points. Tap the Next bubble to swap it.\n\nPop the quota before your shots run out. Later levels rotate faster, add a sixth colour, and meteors join the orbit. If the outer ring gets overcrowded, the orbit collapses!",
		"hint": "Gravity bends shots — trust dots",
		"motif": "planetorbit",
		"has_levels": true,
		"bg_top": Color(0.035, 0.055, 0.160), "bg_bot": Color(0.075, 0.045, 0.180),
		"accent": Color(0.980, 0.720, 0.300), "accent2": Color(0.350, 0.880, 0.820),
		"panel": Color(0.055, 0.075, 0.200, 0.94),
	}

func _layout() -> void:
	next_rect = Rect2(44.0, 972.0, 156.0, 140.0)

func _shooter() -> Vector2:
	return Vector2(base_w() / 2.0, 1076.0)

func _build_slots() -> void:
	if not slot_ring.is_empty():
		return
	for ring in 4:
		for i in int(RING_COUNTS[ring]):
			slot_ring.append(ring)
			slot_rad.append(float(RING_RADII[ring]))
			slot_ang.append(float(i) * TAU / float(RING_COUNTS[ring]) \
				+ float(ring) * 0.13)
	for a in slot_ring.size():
		var neighbours: Array = []
		var pa: Vector2 = _slot_pos_at(a, 0.0)
		for b in slot_ring.size():
			if a != b and pa.distance_to(_slot_pos_at(b, 0.0)) < 58.0:
				neighbours.append(b)
		slot_adj.append(neighbours)

func _slot_pos_at(slot: int, rot: float) -> Vector2:
	var ang: float = float(slot_ang[slot]) + rot
	return PLANET + Vector2(cos(ang), sin(ang)) * float(slot_rad[slot])

func _slot_pos(slot: int) -> Vector2:
	return _slot_pos_at(slot, cluster_rot)

func _say(text: String, color: Color, pos: Vector2) -> void:
	if time_alive - last_say_t < 0.55:
		return
	last_say_t = time_alive
	popup(pos, text, color)

func reset_game() -> void:
	_build_slots()
	_layout()
	grid.clear()
	flying.clear()
	trail.clear()
	falling.clear()
	rings_fx.clear()
	shots = 0
	popped = 0
	last_say_t = -10.0
	bot_aiming = false
	bot_cooldown = 0
	aiming = false
	aim_angle = -PI / 2.0
	types = 5 if level <= 4 else 6
	# Patch 10: cap quota growth — shots cap at 30 and only ~49
	# bubbles start on the planet (supply ~84); L25 quota was 126.
	quota = [30, 34, 38, 42, 46][mini(level, 5) - 1] \
		+ mini(maxi(0, level - 5), 2) * 4
	shots_limit = [22, 22, 24, 26, 30][mini(level, 5) - 1]
	rot_speed = minf(0.13, 0.045 + float(level - 1) * 0.014)
	rot_dir = 1.0 if level % 2 == 1 else -1.0
	meteor_every = 0 if level <= 2 else maxi(6, 12 - level)
	var r := RandomNumberGenerator.new()
	r.seed = 14803 + level * 104729 + seed_offset * 31337
	cluster_rot = r.randf() * TAU
	_gen_cluster(r)
	current = _pick_bubble()
	next_b = _pick_bubble()
	preview_timer = 0.0
	_update_preview()

# Rings of bubbles in coloured arcs: inner ring full, outer rings
# patchier, types copied from neighbours often enough to match.
func _gen_cluster(r: RandomNumberGenerator) -> void:
	var fill: Array = [1.0, 0.85, 0.55, 0.0 if level <= 2 else 0.25]
	for ring in 4:
		var idxs: Array = []
		for k in slot_ring.size():
			if int(slot_ring[k]) == ring:
				idxs.append(k)
		var chosen: Dictionary = {}
		if float(fill[ring]) >= 1.0:
			for k_v in idxs:
				chosen[int(k_v)] = true
		else:
			var arcs: int = r.randi_range(2, 3)
			for a in arcs:
				var start: int = r.randi_range(0, int(RING_COUNTS[ring]) - 1)
				var length: int = int(float(RING_COUNTS[ring]) \
					* float(fill[ring]) / float(arcs)) + r.randi_range(0, 2)
				for j in length:
					chosen[int(idxs[(start + j) % int(RING_COUNTS[ring])])] = true
		var cur: int = r.randi_range(0, types - 1)
		for k_v in idxs:
			var k: int = int(k_v)
			if not chosen.has(k):
				continue
			if r.randf() < 0.55:
				cur = r.randi_range(0, types - 1)
			var t: int = cur
			var inner: Array = []
			for n_v in slot_adj[k]:
				var n: int = int(n_v)
				if int(slot_ring[n]) == ring - 1 and grid.has(n):
					inner.append(n)
			if not inner.is_empty() and r.randf() < 0.25:
				t = int(grid[int(inner[r.randi_range(0, inner.size() - 1)])])
			grid[k] = t
			cur = t
	# Every colour on show at least three times.
	for guard in 40:
		var counts: Array = []
		counts.resize(types)
		for t in types:
			counts[t] = 0
		for k_v in grid.keys():
			counts[int(grid[k_v])] = int(counts[int(grid[k_v])]) + 1
		var min_t: int = 0
		var max_t: int = 0
		for t in types:
			if int(counts[t]) < int(counts[min_t]):
				min_t = t
			if int(counts[t]) > int(counts[max_t]):
				max_t = t
		if int(counts[min_t]) >= 3:
			break
		var keys: Array = grid.keys()
		keys.shuffle()
		for k_v in keys:
			if int(grid[k_v]) == max_t:
				grid[k_v] = min_t
				break

func _pick_bubble() -> int:
	var present: Array = []
	for k_v in grid.keys():
		var t: int = int(grid[k_v])
		if not present.has(t):
			present.append(t)
	if not present.is_empty() and rng.randf() < 0.90:
		return int(present[rng.randi_range(0, present.size() - 1)])
	return rng.randi_range(0, types - 1)

func _cluster_of(g: Dictionary, start: int) -> Array:
	var t: int = int(g[start])
	var seen: Dictionary = {start: true}
	var stack: Array = [start]
	var out: Array = []
	while not stack.is_empty():
		var k: int = int(stack.pop_back())
		out.append(k)
		for n_v in slot_adj[k]:
			var n: int = int(n_v)
			if g.has(n) and int(g[n]) == t and not seen.has(n):
				seen[n] = true
				stack.append(n)
	return out

func _anchored(g: Dictionary) -> Dictionary:
	var seen: Dictionary = {}
	var stack: Array = []
	for k_v in g.keys():
		if int(slot_ring[int(k_v)]) == 0:
			seen[int(k_v)] = true
			stack.append(int(k_v))
	while not stack.is_empty():
		var k: int = int(stack.pop_back())
		for n_v in slot_adj[k]:
			var n: int = int(n_v)
			if g.has(n) and not seen.has(n):
				seen[n] = true
				stack.append(n)
	return seen

# ------------------------------------------------------------ physics
# One gravity step: acceleration toward the planet, softened so
# close passes slingshot instead of snapping. The preview, the
# bot and the real flight all integrate this same step.
func _phys_step(p: Vector2, v: Vector2, dt: float) -> Array:
	var to_planet: Vector2 = PLANET - p
	var d: float = maxf(1.0, to_planet.length())
	var a: float = GRAV_MU / (d * d + GRAV_SOFT * GRAV_SOFT)
	v += to_planet / d * a * dt
	p += v * dt
	if p.x < BUBBLE_R:
		p.x = BUBBLE_R
		v.x = absf(v.x)
	elif p.x > base_w() - BUBBLE_R:
		p.x = base_w() - BUBBLE_R
		v.x = -absf(v.x)
	return [p, v]

func _attach_slot_at(pos: Vector2, rot: float) -> int:
	var best: int = -1
	var best_d: float = 1e12
	for k in slot_ring.size():
		if grid.has(k):
			continue
		if int(slot_ring[k]) > 0:
			var touches: bool = false
			for n_v in slot_adj[k]:
				if grid.has(int(n_v)):
					touches = true
					break
			if not touches:
				continue
		var d: float = pos.distance_squared_to(_slot_pos_at(k, rot))
		if d < best_d:
			best_d = d
			best = k
	return best

# Simulate a shot from the shooter. Returns {slot, time, points}
# with slot -1 when the bubble is lost to space. Rotation during
# the flight is included, so the preview is the true path.
func _simulate(angle: float, rot0: float, dt: float,
		want_points: bool) -> Dictionary:
	var p: Vector2 = _shooter()
	var v: Vector2 = Vector2(cos(angle), sin(angle)) * SHOT_SPEED
	var points: Array = []
	var occupied: Array = grid.keys()
	var t: float = 0.0
	var step_i: int = 0
	while t < 3.2:
		var stepped: Array = _phys_step(p, v, dt)
		p = stepped[0]
		v = stepped[1]
		t += dt
		step_i += 1
		if p.y > 1160.0 or p.y < -60.0:
			return {"slot": -1, "time": t, "points": points}
		var rot_t: float = rot0 + rot_dir * rot_speed * t
		var hit: bool = p.distance_to(PLANET) < PLANET_R + BUBBLE_R * 0.85
		if not hit:
			for k_v in occupied:
				if p.distance_to(_slot_pos_at(int(k_v), rot_t)) \
						< BUBBLE_R * 1.84:
					hit = true
					break
		if want_points and step_i % 12 == 0:
			points.append(p)
		if hit:
			return {"slot": _attach_slot_at(p, rot_t), "time": t,
				"points": points}
	return {"slot": -1, "time": t, "points": points}

func _update_preview() -> void:
	if not flying.is_empty():
		preview_points.clear()
		preview_slot = -1
		return
	var sim: Dictionary = _simulate(aim_angle, cluster_rot, PHYS_DT, true)
	preview_points = sim["points"]
	preview_slot = int(sim["slot"])
	preview_aim = aim_angle

# ------------------------------------------------------------ input
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	_layout()
	if next_rect.has_point(pos):
		_swap()
		return
	if not flying.is_empty():
		return
	aiming = true
	_update_aim(pos)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if aiming:
		_update_aim(pos)

func release(_pos: Vector2) -> void:
	if aiming and flying.is_empty():
		_shoot()
	aiming = false

func _update_aim(pos: Vector2) -> void:
	var d: Vector2 = pos - _shooter()
	if d.length() > 24.0:
		aim_angle = clampf(d.angle(), -PI + 0.32, -0.32)

func _swap() -> void:
	if not flying.is_empty():
		sfx("tap", 0.6)
		return
	var t: int = current
	current = next_b
	next_b = t
	sfx("select", 1.05)
	buzz(14)
	burst(next_rect.get_center(), accent(), 8, 160.0)

func _shoot() -> void:
	flying = {"p": _shooter(),
		"v": Vector2(cos(aim_angle), sin(aim_angle)) * SHOT_SPEED,
		"type": current, "t": 0.0}
	current = next_b
	next_b = _pick_bubble()
	shots += 1
	trail.clear()
	preview_points.clear()
	preview_slot = -1
	sfx("shoot", 1.0)
	burst(_shooter() + Vector2(0, 30), accent2(), 8, 150.0)

func tick_game(delta: float) -> void:
	cluster_rot += rot_dir * rot_speed * delta
	var fi: int = falling.size() - 1
	while fi >= 0:
		var f: Dictionary = falling[fi]
		f["t"] = float(f["t"]) + delta
		f["v"] = (f["v"] as Vector2) + Vector2(0, 520.0) * delta
		f["p"] = (f["p"] as Vector2) + (f["v"] as Vector2) * delta
		if float(f["t"]) > 1.1:
			falling.remove_at(fi)
		fi -= 1
	var ri: int = rings_fx.size() - 1
	while ri >= 0:
		rings_fx[ri]["t"] = float(rings_fx[ri]["t"]) + delta
		if float(rings_fx[ri]["t"]) > 0.45:
			rings_fx.remove_at(ri)
		ri -= 1
	if flying.is_empty():
		preview_timer -= delta
		if preview_timer <= 0.0 or absf(aim_angle - preview_aim) > 0.002:
			preview_timer = 0.08
			_update_preview()
		return
	var remaining: float = delta
	while remaining > 0.0 and not flying.is_empty():
		var dt: float = minf(PHYS_DT, remaining)
		remaining -= dt
		var stepped: Array = _phys_step(flying["p"], flying["v"], dt)
		flying["p"] = stepped[0]
		flying["v"] = stepped[1]
		flying["t"] = float(flying["t"]) + dt
		var p: Vector2 = flying["p"]
		if trail.is_empty() or p.distance_to(trail[trail.size() - 1]) > 26.0:
			trail.append(p)
			if trail.size() > 26:
				trail.pop_front()
		if p.y > 1160.0 or p.y < -60.0 or float(flying["t"]) > 3.2:
			var lost_type: int = int(flying["type"])
			flying.clear()
			_say("Lost in space!", Color(1.0, 0.72, 0.55),
				Vector2(base_w() / 2.0, 880.0))
			sfx("fail", 0.8)
			buzz(30)
			_after_shot()
			return
		var hit: bool = p.distance_to(PLANET) < PLANET_R + BUBBLE_R * 0.85
		if not hit:
			for k_v in grid.keys():
				if p.distance_to(_slot_pos(int(k_v))) < BUBBLE_R * 1.84:
					hit = true
					break
		if hit:
			_land(p)
			return

func _land(pos: Vector2) -> void:
	var type: int = int(flying["type"])
	flying.clear()
	var slot: int = _attach_slot_at(pos, cluster_rot)
	if slot < 0:
		_after_shot()
		return
	grid[slot] = type
	sfx("hit", 1.25)
	var cluster: Array = _cluster_of(grid, slot)
	var gained: int = 0
	var message: String = ""
	if cluster.size() >= 3:
		var centroid := Vector2.ZERO
		for k_v in cluster:
			var k: int = int(k_v)
			centroid += _slot_pos(k)
			burst(_slot_pos(k), bubble_cols[type], 11, 260.0)
			grid.erase(k)
		centroid /= float(cluster.size())
		rings_fx.append({"p": centroid, "t": 0.0, "col": bubble_cols[type]})
		popped += cluster.size()
		gained += cluster.size() * 40
		if cluster.size() >= 5:
			gained += (cluster.size() - 4) * 30
		var anchored: Dictionary = _anchored(grid)
		var drops: Array = []
		for k_v in grid.keys():
			if not anchored.has(int(k_v)):
				drops.append(int(k_v))
		for k_v in drops:
			var k2: int = int(k_v)
			var dp: Vector2 = _slot_pos(k2)
			var outward: Vector2 = (dp - PLANET).normalized()
			var tangent := Vector2(-outward.y, outward.x) * rot_dir
			falling.append({"p": dp, "type": int(grid[k2]), "t": 0.0,
				"v": outward * 130.0 + tangent * 90.0})
			grid.erase(k2)
		popped += drops.size()
		gained += drops.size() * 60
		message = "+%d" % gained
		if not drops.is_empty():
			message += " Drifted ×%d" % drops.size()
		sfx("pop", 0.95 + float(cluster.size()) * 0.04)
		buzz(24)
	else:
		sfx("tap", 0.85)
	if gained > 0:
		add_score(gained)
		_say(message, Color(1.0, 0.88, 0.50), Vector2(base_w() / 2.0, 880.0))
	_update_hud()
	_after_shot()

# Meteor pressure, then win/lose checks after every shot.
func _after_shot() -> void:
	trail.clear()
	if state != ST_PLAYING:
		return
	if popped >= quota or grid.is_empty():
		add_score(500 + maxi(0, shots_limit - shots) * 20,
			Vector2(base_w() / 2.0, 880.0), accent())
		burst(PLANET + Vector2(0, -150), accent(), 40, 360.0)
		burst(PLANET + Vector2(-140, 40), accent2(), 28, 300.0)
		game_over(true, "Quota popped in %d shots — %d bubbles cleared from orbit!" %
			[shots, popped])
		return
	if meteor_every > 0 and shots > 0 and shots % meteor_every == 0:
		_meteor()
	var outer: int = 0
	for k_v in grid.keys():
		if int(slot_ring[int(k_v)]) == 3:
			outer += 1
	if outer >= 20:
		game_over(false, "The outer ring overcrowded and the orbit collapsed — popped %d/%d." %
			[popped, quota])
		return
	if shots >= shots_limit:
		game_over(false, "Out of bubbles. Popped %d/%d — use the bend to reach matching colours!" %
			[popped, quota])

func _meteor() -> void:
	var candidates: Array = []
	for k in slot_ring.size():
		if grid.has(k) or int(slot_ring[k]) < 2:
			continue
		for n_v in slot_adj[k]:
			if grid.has(int(n_v)):
				candidates.append(k)
				break
	if candidates.is_empty():
		return
	candidates.sort_custom(func(a: int, b: int) -> bool:
		return int(slot_ring[a]) > int(slot_ring[b]))
	var top_ring: int = int(slot_ring[int(candidates[0])])
	var top: Array = []
	for k_v in candidates:
		if int(slot_ring[int(k_v)]) == top_ring:
			top.append(int(k_v))
	var slot: int = int(top[rng.randi_range(0, top.size() - 1)])
	grid[slot] = _pick_bubble()
	burst(_slot_pos(slot), Color(1.0, 0.62, 0.35), 20, 300.0)
	rings_fx.append({"p": _slot_pos(slot), "t": 0.0,
		"col": Color(1.0, 0.62, 0.35)})
	_say("Meteor joins orbit!", Color(1.0, 0.72, 0.45),
		Vector2(base_w() / 2.0, 880.0))
	sfx("hit", 0.65)
	do_shake(3.0)
	buzz(30)

func hud_text() -> String:
	return "Lv %d Pop %d/%d" % [level, popped, quota]

# ------------------------------------------------------------ drawing
func _draw_bubble(c: Control, center: Vector2, type: int, r: float,
		alpha: float = 1.0) -> void:
	var colr: Color = bubble_cols[type]
	c.draw_circle(center, r * 1.18, Color(colr, 0.16 * alpha))
	c.draw_circle(center, r, Color(colr, alpha))
	c.draw_arc(center, r, 0, TAU, 36, Color(1, 1, 1, 0.65 * alpha), 2.5, true)
	var glyph := Color(1, 1, 1, 0.92 * alpha)
	match type:
		0:  # star
			c.draw_polygon(star_points(center, r * 0.48, r * 0.22),
				PackedColorArray([glyph]))
		1:  # crescent moon
			c.draw_circle(center, r * 0.42, glyph)
			c.draw_circle(center + Vector2(r * 0.20, -r * 0.12), r * 0.36,
				Color(colr, alpha))
		2:  # ringed planet
			c.draw_circle(center, r * 0.30, glyph)
			var ring_pts := PackedVector2Array()
			for k in 25:
				var a: float = TAU * float(k) / 24.0
				ring_pts.append(center + Vector2(cos(a) * r * 0.58,
					sin(a) * r * 0.20 - cos(a) * r * 0.10))
			c.draw_polyline(ring_pts, glyph, 4.0, true)
		3:  # sun
			for k in 8:
				var sa: float = float(k) * TAU / 8.0
				var dir := Vector2(cos(sa), sin(sa))
				c.draw_line(center + dir * r * 0.30, center + dir * r * 0.52,
					glyph, 4.0, true)
			c.draw_circle(center, r * 0.28, glyph)
		4:  # comet: bright head, fanned tail
			for k in 3:
				var off: float = (float(k) - 1.0) * r * 0.22
				var perp := Vector2(0.707, 0.707) * off
				c.draw_line(center + Vector2(r * 0.10, -r * 0.10) + perp * 0.4,
					center + Vector2(-r * 0.54, r * 0.54) + perp,
					Color(1, 1, 1, (0.80 - float(k) * 0.20) * alpha), 4.5, true)
			c.draw_circle(center + Vector2(r * 0.20, -r * 0.20), r * 0.27, glyph)
		_:  # crystal
			c.draw_polygon(PackedVector2Array([
				center + Vector2(0, -r * 0.52), center + Vector2(r * 0.36, 0),
				center + Vector2(0, r * 0.52), center + Vector2(-r * 0.36, 0)]),
				PackedColorArray([glyph]))
			c.draw_line(center + Vector2(0, -r * 0.52),
				center + Vector2(0, r * 0.52),
				Color(colr.darkened(0.25), alpha), 3.0, true)
	c.draw_circle(center + Vector2(-r * 0.34, -r * 0.38), r * 0.20,
		Color(1, 1, 1, 0.60 * alpha))

func _draw_planet(c: Control) -> void:
	# Atmosphere glow and orbit rings.
	c.draw_circle(PLANET, PLANET_R * 1.34, Color(0.35, 0.75, 0.95, 0.10))
	c.draw_circle(PLANET, PLANET_R * 1.16, Color(0.35, 0.75, 0.95, 0.14))
	for ring in 4:
		var rad: float = float(RING_RADII[ring])
		var outer_crowd: float = 0.0
		if ring == 3:
			var outer: int = 0
			for k_v in grid.keys():
				if int(slot_ring[int(k_v)]) == 3:
					outer += 1
			outer_crowd = clampf(float(outer) / 20.0, 0.0, 1.0)
		var ring_col := Color(0.65, 0.85, 1.0, 0.16).lerp(
			Color(1.0, 0.42, 0.36, 0.55), outer_crowd)
		for k in 36:
			var a0: float = TAU * float(k) / 36.0 + cluster_rot * 0.4
			c.draw_arc(PLANET, rad, a0, a0 + TAU / 54.0, 6, ring_col, 2.5, true)
	# Body, continents, polar cap, craters, night side.
	c.draw_circle(PLANET, PLANET_R, Color(0.20, 0.62, 0.86))
	var blobs: Array = [[-34, -18, 30], [26, -38, 24], [38, 26, 28],
		[-20, 40, 22], [4, 2, 18], [-52, 22, 16]]
	for b_v in blobs:
		var b: Array = b_v
		var bp: Vector2 = PLANET + Vector2(float(b[0]), float(b[1]))
		c.draw_circle(bp, float(b[2]), Color(0.28, 0.80, 0.50))
		c.draw_circle(bp + Vector2(-6, -6), float(b[2]) * 0.55,
			Color(0.44, 0.90, 0.58))
	var cap := PackedVector2Array()
	for k in 17:
		var a: float = PI + PI * float(k) / 16.0
		cap.append(PLANET + Vector2(cos(a) * PLANET_R * 0.72,
			-PLANET_R * 0.78 + sin(a) * 13.0))
	cap.append(PLANET + Vector2(PLANET_R * 0.72, -PLANET_R * 0.78))
	c.draw_polygon(cap, PackedColorArray([Color(0.94, 0.98, 1.0, 0.95)]))
	for k in 4:
		var cp: Vector2 = PLANET + Vector2(sin(float(k * 7 + 2)) * 52.0,
			cos(float(k * 5 + 1)) * 48.0)
		c.draw_arc(cp, 7.0 + float(k % 2) * 3.0, 0, TAU, 18,
			Color(0.10, 0.38, 0.58, 0.55), 2.5, true)
	c.draw_circle(PLANET + Vector2(PLANET_R * 0.42, PLANET_R * 0.20),
		PLANET_R * 0.92, Color(0.02, 0.04, 0.14, 0.16))
	c.draw_arc(PLANET, PLANET_R, 0, TAU, 64, Color(0.75, 0.95, 1.0, 0.8), 3.0, true)
	c.draw_circle(PLANET + Vector2(-PLANET_R * 0.36, -PLANET_R * 0.42),
		PLANET_R * 0.20, Color(1, 1, 1, 0.35))
	# Rotation direction chevrons.
	var chev_a: float = time_alive * rot_dir * 0.5
	for k in 3:
		var a2: float = chev_a + float(k) * TAU / 3.0
		var cp2: Vector2 = PLANET + Vector2(cos(a2), sin(a2)) \
			* (float(RING_RADII[3]) + 34.0)
		var tangent := Vector2(-sin(a2), cos(a2)) * rot_dir
		var radial := Vector2(cos(a2), sin(a2))
		c.draw_polyline(PackedVector2Array([
			cp2 - tangent * 13.0 + radial * 8.0, cp2 + tangent * 13.0,
			cp2 - tangent * 13.0 - radial * 8.0]),
			Color(0.75, 0.92, 1.0, 0.55), 4.0, true)

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release subtract
# it, burst/popup positions (scene coords) gain it here, and scene
# layout width is pinned to base_w(). Strict no-op at base size, where
# ox() == oy() == 0 and base_w() == W(). Core gradient/deco already
# fills the screen edges behind the centred scene.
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
	_layout()
	_build_slots()
	# Goal card: quota, shots, progress bar.
	var bar := Rect2(28.0, 104.0, base_w() - 56.0, 84.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "Pop %d/%d  •  Shots %d  •  Orbit %s" %
		[popped, quota, maxi(0, shots_limit - shots),
		"↻" if rot_dir > 0.0 else "↺"],
		Vector2(base_w() / 2.0, bar.position.y + 27.0), 29, ink())
	var track := Rect2(bar.position + Vector2(36, 50),
		Vector2(bar.size.x - 72.0, 20.0))
	rrect(c, track, 10, Color(0.04, 0.06, 0.16, 0.9),
		Color(0.65, 0.90, 1.0, 0.6), 2)
	var fill_w: float = track.size.x \
		* clampf(float(popped) / float(maxi(1, quota)), 0.0, 1.0)
	if fill_w > 14.0:
		rrect(c, Rect2(track.position, Vector2(fill_w, track.size.y)), 10,
			accent2())
	_draw_planet(c)
	# Cluster bubbles, inner rings first.
	for ring in 4:
		for k_v in grid.keys():
			var k: int = int(k_v)
			if int(slot_ring[k]) == ring:
				_draw_bubble(c, _slot_pos(k), int(grid[k]), BUBBLE_R * 0.94)
	# Cut-off bubbles drifting away.
	for f_v in falling:
		var f: Dictionary = f_v
		var alpha: float = clampf(1.1 - float(f["t"]), 0.0, 1.0)
		_draw_bubble(c, f["p"], int(f["type"]), BUBBLE_R * 0.94, alpha)
	# Pop shockwaves.
	for r_v in rings_fx:
		var rd: Dictionary = r_v
		var t: float = clampf(float(rd["t"]) / 0.45, 0.0, 1.0)
		var colr: Color = rd["col"]
		colr.a = 0.75 * (1.0 - t)
		c.draw_arc(rd["p"], 26.0 + t * 74.0, 0, TAU, 40, colr, 5.0, true)
	# Curved aim preview: the true simulated path, ghost at the
	# slot the bubble will stick to.
	if flying.is_empty():
		for i in preview_points.size():
			var fade: float = 0.85 - float(i) * 0.035
			c.draw_circle(preview_points[i],
				maxf(3.0, 7.0 - float(i) * 0.28),
				Color(1.0, 0.92, 0.60, maxf(0.18, fade)))
		if preview_slot >= 0:
			var gp: Vector2 = _slot_pos(preview_slot)
			_draw_bubble(c, gp, current, BUBBLE_R * 0.94, 0.42)
			var pulse: float = 0.5 + 0.5 * sin(time_alive * 6.0)
			c.draw_arc(gp, BUBBLE_R * (1.08 + pulse * 0.10), 0, TAU, 36,
				Color(1.0, 0.92, 0.60, 0.55 + pulse * 0.35), 3.5, true)
	# Flying bubble and its curved trail.
	for i in trail.size():
		var tf: float = float(i + 1) / float(maxi(1, trail.size()))
		c.draw_circle(trail[i], 3.0 + tf * 6.0,
			Color(bubble_cols[int(flying["type"])] if not flying.is_empty()
			else accent2(), tf * 0.45))
	if not flying.is_empty():
		_draw_bubble(c, flying["p"], int(flying["type"]), BUBBLE_R * 0.94)
	# Satellite launcher holding the current bubble.
	var sh: Vector2 = _shooter()
	var dir := Vector2(cos(aim_angle), sin(aim_angle))
	c.draw_line(sh + Vector2(0, 36), sh + dir * 62.0,
		Color(0.35, 0.42, 0.62), 22.0, true)
	c.draw_line(sh + Vector2(0, 36), sh + dir * 62.0,
		Color(0.75, 0.85, 1.0), 11.0, true)
	for side in [-1.0, 1.0]:
		var panel := Rect2(sh + Vector2(side * 92.0 - 44.0, 34.0),
			Vector2(88, 40))
		rrect(c, panel, 8, Color(0.16, 0.32, 0.72),
			Color(0.65, 0.85, 1.0, 0.8), 2)
		for k in 3:
			var px: float = panel.position.x + 14.0 + float(k) * 28.0
			c.draw_line(Vector2(px, panel.position.y + 4),
				Vector2(px, panel.position.y + panel.size.y - 4),
				Color(0.65, 0.85, 1.0, 0.55), 2.5, true)
		c.draw_line(sh + Vector2(side * 30.0, 52.0),
			sh + Vector2(side * 52.0, 52.0), Color(0.75, 0.85, 1.0), 7.0, true)
	var body := Rect2(sh + Vector2(-46, 30), Vector2(92, 52))
	rrect(c, body, 16, Color(0.82, 0.86, 0.94), Color(0.40, 0.46, 0.62), 3)
	c.draw_circle(sh + Vector2(0, 56), 13.0, accent())
	c.draw_arc(sh + Vector2(0, 56), 13.0, 0, TAU, 28,
		Color(0.40, 0.46, 0.62), 3.0, true)
	for side in [-1.0, 1.0]:
		c.draw_circle(sh + Vector2(side * 30.0, 56.0), 6.0,
			Color(0.30, 0.85, 0.55) if sin(time_alive * 4.0 + side) > 0.0
			else Color(0.20, 0.40, 0.32))
	if flying.is_empty():
		_draw_bubble(c, sh, current, BUBBLE_R * 0.94)
	else:
		c.draw_arc(sh, BUBBLE_R * 0.94, 0, TAU, 32,
			Color(1, 1, 1, 0.35), 3.0, true)
	# Next bubble box: tap to swap.
	rrect(c, next_rect, 24, Color(0.65, 0.85, 1.0, 0.14),
		Color(1, 1, 1, 0.50), 2)
	dtext(c, "Next", next_rect.get_center() + Vector2(0, -48), 28,
		Color.WHITE, false)
	_draw_bubble(c, next_rect.get_center() + Vector2(0, 2), next_b,
		BUBBLE_R * 0.82)
	dtext(c, "tap to swap", next_rect.get_center() + Vector2(0, 52), 24,
		accent(), false)
	# Quota box on the right.
	var info_rect := Rect2(base_w() - 200.0, 972.0, 156.0, 140.0)
	rrect(c, info_rect, 24, Color(0.65, 0.85, 1.0, 0.14),
		Color(1, 1, 1, 0.50), 2)
	dtext(c, "Popped", info_rect.get_center() + Vector2(0, -44), 28,
		Color.WHITE, false)
	dtext(c, "%d/%d" % [popped, quota],
		info_rect.get_center() + Vector2(0, 2), 40, accent2())
	dtext(c, "%d shots left" % maxi(0, shots_limit - shots),
		info_rect.get_center() + Vector2(0, 46), 24, ink(), false)
	if shots_limit - shots <= 5 and state == ST_PLAYING:
		dtext(c, "%d shots left!" % (shots_limit - shots),
			Vector2(base_w() / 2.0, 924.0), 29, Color(1.0, 0.62, 0.55))
	elif meteor_every > 0:
		dtext(c, "Meteor every %d shots  •  Dots = true path" % meteor_every,
			Vector2(base_w() / 2.0, 924.0), 26, Color(0.85, 0.92, 1.0), false)
	else:
		dtext(c, "Dots show the true curved path",
			Vector2(base_w() / 2.0, 924.0), 26, Color(0.85, 0.92, 1.0), false)

# ------------------------------------------------------------ bot
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
func _evaluate(slot: int, type: int) -> float:
	if slot < 0:
		return -500.0
	var g: Dictionary = grid.duplicate()
	g[slot] = type
	var cluster: Array = _cluster_of(g, slot)
	if cluster.size() >= 3:
		for k_v in cluster:
			g.erase(int(k_v))
		var anchored: Dictionary = _anchored(g)
		var drops: int = 0
		for k_v in g.keys():
			if not anchored.has(int(k_v)):
				drops += 1
		return float(cluster.size()) * 100.0 + float(drops) * 130.0
	var value: float = -60.0 - float(int(slot_ring[slot])) * 45.0
	if int(slot_ring[slot]) == 3:
		value -= 140.0
	# Building beside matching bubbles sets up the next pop.
	for n_v in slot_adj[slot]:
		var n: int = int(n_v)
		if n != slot and g.has(n) and int(g[n]) == type:
			value += 38.0
	return value

func _bot_decide() -> void:
	# Scan aim angles through the same gravity simulation, value
	# the landing slot for both the held and Next bubble, then
	# refine around the best angle.
	var rot0: float = cluster_rot + rot_dir * rot_speed * 0.14
	var best_value: float = -1e12
	var best_angle: float = -PI / 2.0
	var best_swap: bool = false
	var angle: float = -PI + 0.38
	while angle < -0.38:
		var sim: Dictionary = _simulate(angle, rot0, PHYS_DT, false)
		var slot: int = int(sim["slot"])
		for use_next in 2:
			var t: int = next_b if use_next == 1 else current
			var value: float = _evaluate(slot, t) \
				- absf(angle + PI / 2.0) * 90.0 \
				- float(sim["time"]) * 70.0 \
				- (25.0 if use_next == 1 else 0.0)
			if value > best_value:
				best_value = value
				best_angle = angle
				best_swap = use_next == 1
		angle += 0.045
	var refine: float = best_angle - 0.04
	while refine <= best_angle + 0.04:
		var sim2: Dictionary = _simulate(refine, rot0, PHYS_DT, false)
		var slot2: int = int(sim2["slot"])
		for use_next in 2:
			var t2: int = next_b if use_next == 1 else current
			var value2: float = _evaluate(slot2, t2) \
				- absf(refine + PI / 2.0) * 90.0 \
				- float(sim2["time"]) * 70.0 \
				- (25.0 if use_next == 1 else 0.0)
			if value2 > best_value:
				best_value = value2
				best_angle = refine
				best_swap = use_next == 1
		refine += 0.01
	if best_swap:
		_swap()
	aim_angle = clampf(best_angle, -PI + 0.32, -0.32)
	aiming = true
	_update_preview()

func selftest_step(i: int) -> void:
	# Bot: decide with the gravity sim, hold the aim a few steps
	# (preview dots on show), shoot, wait for the landing.
	if i < 2 or not flying.is_empty():
		return
	if bot_cooldown > 0:
		bot_cooldown -= 1
		return
	if not bot_aiming:
		_bot_decide()
		bot_aiming = true
		bot_cooldown = 2
	else:
		_shoot()
		aiming = false
		bot_aiming = false
		bot_cooldown = 2

# Menu motif (extracted verbatim from core draw_menu_art, "planetorbit" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# little planet with rotating bubble rings, a
	# satellite below and a gravity-bent dotted shot
	var pbo_planet: Vector2 = center + Vector2(-24, -30)
	var pbo_cols: Array = [Color(0.94, 0.36, 0.42),
		Color(0.20, 0.82, 0.72), Color(0.62, 0.46, 0.96),
		Color(0.98, 0.68, 0.22), Color(0.30, 0.66, 0.98)]
	for pbo_k in 14:
		var pbo_sx: float = sin(float(pbo_k * 37 + 11)) * 186.0
		var pbo_sy: float = cos(float(pbo_k * 53 + 7)) * 148.0
		c.draw_circle(center + Vector2(pbo_sx, pbo_sy),
			2.5 + float(pbo_k % 3), Color(1, 1, 1, 0.55))
	c.draw_circle(pbo_planet, 86.0, Color(0.35, 0.75, 0.95, 0.12))
	c.draw_circle(pbo_planet, 74.0, Color(0.35, 0.75, 0.95, 0.14))
	# dashed orbit rings
	for pbo_ring in [84.0, 108.0]:
		for pbo_k in 28:
			var pbo_a0: float = TAU * float(pbo_k) / 28.0 \
				+ time_alive * 0.12
			c.draw_arc(pbo_planet, pbo_ring, pbo_a0,
				pbo_a0 + TAU / 42.0, 6,
				Color(0.65, 0.85, 1.0, 0.30), 2.5, true)
	# planet body, continents, cap, night side
	c.draw_circle(pbo_planet, 64.0, Color(0.20, 0.62, 0.86))
	var pbo_blobs: Array = [[-25, -13, 22], [19, -28, 18],
		[28, 19, 21], [-15, 30, 16], [3, 2, 13]]
	for pbo_b in pbo_blobs:
		var pbo_bp: Vector2 = pbo_planet + Vector2(
			float(pbo_b[0]), float(pbo_b[1]))
		c.draw_circle(pbo_bp, float(pbo_b[2]),
			Color(0.28, 0.80, 0.50))
		c.draw_circle(pbo_bp + Vector2(-5, -5),
			float(pbo_b[2]) * 0.55, Color(0.44, 0.90, 0.58))
	var pbo_cap := PackedVector2Array()
	for pbo_k in 17:
		var pbo_ca: float = PI + PI * float(pbo_k) / 16.0
		pbo_cap.append(pbo_planet + Vector2(
			cos(pbo_ca) * 46.0, -50.0 + sin(pbo_ca) * 10.0))
	pbo_cap.append(pbo_planet + Vector2(46, -50))
	c.draw_polygon(pbo_cap,
		PackedColorArray([Color(0.94, 0.98, 1.0, 0.95)]))
	c.draw_circle(pbo_planet + Vector2(27, 13), 59.0,
		Color(0.02, 0.04, 0.14, 0.18))
	c.draw_arc(pbo_planet, 64.0, 0, TAU, 56,
		Color(0.75, 0.95, 1.0, 0.8), 3.0, true)
	c.draw_circle(pbo_planet + Vector2(-23, -27), 13.0,
		Color(1, 1, 1, 0.35))
	# bubbles clinging in two rings, slowly rotating
	var pbo_rot: float = time_alive * 0.16
	var pbo_ghost_a: float = -0.55
	for pbo_k in 7:
		var pbo_a: float = pbo_rot + float(pbo_k) * TAU / 7.0
		var pbo_pos: Vector2 = pbo_planet \
			+ Vector2(cos(pbo_a), sin(pbo_a)) * 84.0
		c.draw_circle(pbo_pos, 19.0,
			pbo_cols[pbo_k % pbo_cols.size()] as Color)
		c.draw_arc(pbo_pos, 19.0, 0, TAU, 30,
			Color(1, 1, 1, 0.65), 2.5, true)
		c.draw_circle(pbo_pos + Vector2(-6, -7), 4.5,
			Color(1, 1, 1, 0.65))
	for pbo_k in 9:
		var pbo_a2: float = pbo_rot * 0.8 + 0.35 \
			+ float(pbo_k) * TAU / 9.0
		var pbo_wrap: float = wrapf(pbo_a2 - pbo_ghost_a,
			-PI, PI)
		if absf(pbo_wrap) < 0.42:
			continue
		var pbo_pos2: Vector2 = pbo_planet \
			+ Vector2(cos(pbo_a2), sin(pbo_a2)) * 108.0
		c.draw_circle(pbo_pos2, 19.0,
			pbo_cols[(pbo_k + 2) % pbo_cols.size()] as Color)
		c.draw_arc(pbo_pos2, 19.0, 0, TAU, 30,
			Color(1, 1, 1, 0.65), 2.5, true)
		c.draw_circle(pbo_pos2 + Vector2(-6, -7), 4.5,
			Color(1, 1, 1, 0.65))
	# ghost bubble where the bent shot will stick
	var pbo_ghost: Vector2 = pbo_planet + Vector2(
		cos(pbo_ghost_a), sin(pbo_ghost_a)) * 108.0
	c.draw_circle(pbo_ghost, 19.0, Color(pbo_cols[0], 0.42))
	var pbo_pulse: float = 0.5 + 0.5 * sin(time_alive * 6.0)
	c.draw_arc(pbo_ghost, 21.0 + pbo_pulse * 3.0, 0, TAU, 32,
		Color(1.0, 0.92, 0.60, 0.6 + pbo_pulse * 0.35), 3.5, true)
	# satellite launcher bottom-right
	var pbo_sat: Vector2 = center + Vector2(128, 128)
	for pbo_side in [-1.0, 1.0]:
		var pbo_panel := Rect2(pbo_sat
			+ Vector2(pbo_side * 62.0 - 30.0, -6.0),
			Vector2(60, 28))
		rrect(c, pbo_panel, 6, Color(0.16, 0.32, 0.72),
			Color(0.65, 0.85, 1.0, 0.8), 2)
		for pbo_k in 2:
			var pbo_px: float = pbo_panel.position.x \
				+ 16.0 + float(pbo_k) * 26.0
			c.draw_line(Vector2(pbo_px, pbo_panel.position.y + 3),
				Vector2(pbo_px, pbo_panel.end.y - 3),
				Color(0.65, 0.85, 1.0, 0.55), 2.5, true)
	rrect(c, Rect2(pbo_sat + Vector2(-32, -16), Vector2(64, 38)),
		12, Color(0.82, 0.86, 0.94), Color(0.40, 0.46, 0.62), 3)
	c.draw_circle(pbo_sat + Vector2(0, 3), 9.0, accent())
	c.draw_arc(pbo_sat + Vector2(0, 3), 9.0, 0, TAU, 24,
		Color(0.40, 0.46, 0.62), 2.5, true)
	var pbo_loaded: Vector2 = pbo_sat + Vector2(-8, -42)
	c.draw_circle(pbo_loaded, 19.0, pbo_cols[0] as Color)
	c.draw_arc(pbo_loaded, 19.0, 0, TAU, 30,
		Color(1, 1, 1, 0.65), 2.5, true)
	c.draw_circle(pbo_loaded + Vector2(-6, -7), 4.5,
		Color(1, 1, 1, 0.65))
	# dotted gravity-bent path from satellite to ghost
	var pbo_ctrl: Vector2 = (pbo_loaded + pbo_ghost) * 0.5 \
		+ Vector2(118, 26)
	for pbo_k in range(1, 11):
		var pbo_t: float = float(pbo_k) / 11.0
		var pbo_pt: Vector2 = pbo_loaded.lerp(pbo_ctrl, pbo_t) \
			.lerp(pbo_ctrl.lerp(pbo_ghost, pbo_t), pbo_t)
		c.draw_circle(pbo_pt, maxf(3.0, 6.5 - float(pbo_k) * 0.3),
			Color(1.0, 0.92, 0.60, 0.85 - float(pbo_k) * 0.05))
