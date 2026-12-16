# Canyon Glider Dodge — endless hang-glider flight through a red-rock
# canyon. Hold to climb, release to sink. Golden thermal columns lift you
# hard, slate downdrafts shove you down; thread the gaps between rock
# pillars and arches, grab rings and feathers, and mind your three hull
# hearts. Speed rises and gaps narrow the further you fly. Landscape.
extends "res://scripts/core.gd"

const GLIDER_X := 300.0
const GLIDER_R := 26.0

var gy: float = 350.0
var vy: float = 0.0
var holding: bool = false
var world_x: float = 0.0
var speed: float = 335.0
var dist_m: float = 0.0
var hull: int = 3
var invuln_t: float = 0.0
var pillars: Array = []    # {x,w,gap_y,gap_h,kind,seed,passed}
var columns: Array = []    # {x,w,kind,seed,inside}
var pickups: Array = []    # {x,y,kind,taken,seed}
var trail: Array = []
var next_pillar_x: float = 780.0
var next_col_x: float = 560.0
var gap_walk: float = 360.0
var pillar_count: int = 0
var rings_got: int = 0
var feathers_got: int = 0
var gates_passed: int = 0
var last_score_m: int = 0
var last_milestone: int = 0
var banner_text: String = ""
var banner_t: float = 0.0
var t_run: float = 0.0
var finished: bool = false
var in_column: String = ""

func game_config() -> Dictionary:
	return {
		"title": "Canyon Glider Dodge",
		"subtitle": "Ride the thermals. Thread the rock.",
		"howto": "Hold anywhere to climb, release to sink. Your glider always flies forward.\n\nGolden thermal columns lift you strongly — ride them up. Slate downdraft columns shove you down, so climb early or dive through fast.\n\nThread the gaps between rock pillars and arches. Rings and feathers pay bonus points, and skimming a gap edge pays extra. A crash costs one of three hull hearts; lose them all and the flight ends. The canyon gets faster and tighter the further you go.",
		"hint": "Hold to climb — release to sink",
		"motif": "canyon",
		"has_levels": false,
		"bg_top": Color(0.24, 0.50, 0.65), "bg_bot": Color(0.95, 0.65, 0.35),
		"accent": Color(1.0, 0.81, 0.30), "accent2": Color(1.0, 0.42, 0.29),
		"panel": Color(0.23, 0.13, 0.10, 0.94),
	}

func hash01(n: float) -> float:
	var v: float = sin(n * 12.9898) * 43758.5453
	return v - floor(v)

func spacing_now() -> float:
	return clampf(525.0 - dist_m * 0.35, 405.0, 525.0)

func gap_h_now() -> float:
	return clampf(264.0 - dist_m * 0.06, 198.0, 264.0)

func reset_game() -> void:
	gy = H() * 0.48
	vy = 0.0
	holding = false
	world_x = 0.0
	speed = 335.0
	dist_m = 0.0
	hull = 3
	invuln_t = 0.0
	pillars.clear()
	columns.clear()
	pickups.clear()
	trail.clear()
	next_pillar_x = 800.0
	next_col_x = 540.0
	gap_walk = H() * 0.5
	pillar_count = 0
	rings_got = 0
	feathers_got = 0
	gates_passed = 0
	last_score_m = 0
	last_milestone = 0
	banner_text = ""
	banner_t = 0.0
	t_run = 0.0
	finished = false
	in_column = ""
	generate_ahead()

func generate_ahead() -> void:
	while next_pillar_x < world_x + W() + 900.0:
		pillar_count += 1
		gap_walk = clampf(gap_walk + rng.randf_range(-190.0, 190.0), 205.0, H() - 205.0)
		var kind: String = "both"
		var roll: float = rng.randf()
		if pillar_count > 3 and roll < 0.16:
			kind = "top"
		elif pillar_count > 3 and roll < 0.32:
			kind = "bottom"
		elif pillar_count % 5 == 0:
			kind = "arch"
		var gh: float = gap_h_now()
		if kind == "top" or kind == "bottom":
			gh += 90.0
		var px: float = next_pillar_x
		var pw: float = rng.randf_range(104.0, 148.0)
		pillars.append({"x": px, "w": pw, "gap_y": gap_walk, "gap_h": gh,
			"kind": kind, "seed": rng.randf() * 100.0, "passed": false})
		# a ring in the gap, or a feather arc just past it
		var proll: float = rng.randf()
		if proll < 0.55:
			pickups.append({"x": px + pw * 0.5, "y": gap_walk, "kind": "ring",
				"taken": false, "seed": rng.randf() * 100.0})
		elif proll < 0.85:
			for k in 3:
				pickups.append({"x": px + pw + 90.0 + float(k) * 74.0,
					"y": gap_walk + sin(float(k) * 1.1) * 52.0, "kind": "feather",
					"taken": false, "seed": rng.randf() * 100.0})
		next_pillar_x += spacing_now() * rng.randf_range(0.94, 1.10)
	while next_col_x < world_x + W() + 900.0:
		# first column is always a friendly thermal; downdrafts join later
		var kind2: String = "thermal"
		if columns.size() + int(dist_m / 60.0) > 1 and rng.randf() < clampf(0.34 + dist_m * 0.0002, 0.34, 0.52):
			kind2 = "downdraft"
		columns.append({"x": next_col_x, "w": rng.randf_range(160.0, 215.0),
			"kind": kind2, "seed": rng.randf() * 100.0, "inside": false})
		next_col_x += rng.randf_range(760.0, 1150.0)

func press(_pos: Vector2) -> void:
	holding = true

func drag(_pos: Vector2, _rel: Vector2) -> void:
	holding = true

func release(_pos: Vector2) -> void:
	holding = false

func column_at(wx: float) -> Dictionary:
	for col_v in columns:
		var col: Dictionary = col_v
		if wx >= float(col["x"]) and wx <= float(col["x"]) + float(col["w"]):
			return col
	return {}

func damage(from_below: bool, at: Vector2) -> void:
	if finished or invuln_t > 0.0:
		return
	hull -= 1
	invuln_t = 1.6
	vy = -300.0 if from_below else 300.0
	burst(at, Color(0.85, 0.45, 0.28), 30, 360.0)
	burst(Vector2(GLIDER_X, gy), accent2(), 18, 300.0)
	do_shake(12.0)
	buzz(80)
	sfx("hit", 0.85)
	if hull <= 0:
		finished = true
		game_over(false, "Down in the canyon at %dm. Gates: %d, rings: %d." % [
			int(dist_m), gates_passed, rings_got])
	else:
		popup(Vector2(GLIDER_X + 40.0, gy - 84.0), "HULL %d LEFT" % hull, accent2())

func circle_hits_rect(centre: Vector2, r: float, rect: Rect2) -> bool:
	var cx: float = clampf(centre.x, rect.position.x, rect.position.x + rect.size.x)
	var cy: float = clampf(centre.y, rect.position.y, rect.position.y + rect.size.y)
	return centre.distance_squared_to(Vector2(cx, cy)) < r * r

func tick_game(delta: float) -> void:
	if finished:
		return
	var dt: float = minf(delta, 0.05)
	t_run += dt
	banner_t = maxf(0.0, banner_t - dt)
	invuln_t = maxf(0.0, invuln_t - dt)
	speed = minf(335.0 + dist_m * 0.22, 625.0)
	world_x += speed * dt
	dist_m = world_x / 55.0
	# distance score + milestones
	var dm: int = int(dist_m)
	if dm >= last_score_m + 10:
		last_score_m = dm - (dm % 10)
		add_score(10)
	if dm >= last_milestone + 250:
		last_milestone = dm - (dm % 250)
		add_score(100, Vector2(W() * 0.5, 168.0), accent())
		banner_text = "%dm — keep gliding!" % last_milestone
		banner_t = 1.8
		sfx("levelup", 1.1)
	# vertical flight: hold climbs, release sinks, columns shove hard
	var wx: float = world_x + GLIDER_X
	var col: Dictionary = column_at(wx)
	var col_kind: String = str(col.get("kind", ""))
	if col_kind != in_column:
		if col_kind == "thermal":
			popup(Vector2(GLIDER_X + 70.0, gy - 88.0), "THERMAL!", accent())
			sfx("bounce", 1.25)
			burst(Vector2(GLIDER_X, gy + 30.0), accent(), 12, 190.0)
		elif col_kind == "downdraft":
			popup(Vector2(GLIDER_X + 80.0, gy - 88.0), "DOWNDRAFT!", Color(0.75, 0.85, 1.0))
			sfx("bounce", 0.65)
		in_column = col_kind
	var target_vy: float = -305.0 if holding else 255.0
	var rate: float = 880.0
	if col_kind == "thermal":
		target_vy -= 265.0
		rate = 1500.0
	elif col_kind == "downdraft":
		target_vy += 305.0
		rate = 1500.0
	vy = move_toward(vy, clampf(target_vy, -460.0, 475.0), rate * dt)
	gy += vy * dt
	# canyon rim and floor
	if gy < 112.0:
		gy = 112.0
		if vy < -120.0:
			damage(false, Vector2(GLIDER_X, gy - 24.0))
		vy = maxf(vy, 60.0)
	if gy > H() - 92.0:
		gy = H() - 92.0
		if vy > 120.0:
			damage(true, Vector2(GLIDER_X, gy + 24.0))
		vy = minf(vy, -60.0)
		if finished:
			return
	trail.push_front(Vector2(GLIDER_X - 58.0, gy + 16.0))
	if trail.size() > 18:
		trail.pop_back()
	generate_ahead()
	# pillars: collision + passing
	var centre := Vector2(wx, gy)
	for pil_v in pillars:
		var pil: Dictionary = pil_v
		var px: float = float(pil["x"])
		var pw: float = float(pil["w"])
		var gap_y: float = float(pil["gap_y"])
		var gap_h: float = float(pil["gap_h"])
		var kind: String = str(pil["kind"])
		if wx + GLIDER_R > px and wx - GLIDER_R < px + pw:
			var hit: bool = false
			if kind != "bottom":
				hit = circle_hits_rect(centre, GLIDER_R,
					Rect2(px, -40.0, pw, gap_y - gap_h * 0.5 + 40.0))
			if not hit and kind != "top":
				hit = circle_hits_rect(centre, GLIDER_R,
					Rect2(px, gap_y + gap_h * 0.5, pw, H() - gap_y - gap_h * 0.5 + 40.0))
			if hit:
				damage(gy > gap_y, Vector2(GLIDER_X + 30.0, gy))
				if finished:
					return
		if not bool(pil["passed"]) and px + pw < wx - GLIDER_R:
			pil["passed"] = true
			gates_passed += 1
			add_score(15)
			var edge_d: float = minf(absf(gy - (gap_y - gap_h * 0.5)),
				absf(gy - (gap_y + gap_h * 0.5)))
			if kind == "both" or kind == "arch":
				if edge_d < 62.0:
					add_score(35, Vector2(GLIDER_X + 30.0, gy - 70.0), accent())
					popup(Vector2(GLIDER_X + 30.0, gy - 112.0), "CLOSE!", accent())
					sfx("collect", 1.4)
	# pickups
	for pk_v in pickups:
		var pk: Dictionary = pk_v
		if bool(pk["taken"]):
			continue
		var p := Vector2(float(pk["x"]), float(pk["y"]))
		if centre.distance_to(p) < 56.0:
			pk["taken"] = true
			var sp := Vector2(p.x - world_x, p.y)
			if str(pk["kind"]) == "ring":
				rings_got += 1
				add_score(50, sp, accent())
				sfx("collect", 1.0 + float(rings_got % 6) * 0.06)
				burst(sp, accent(), 16, 260.0)
			else:
				feathers_got += 1
				add_score(25, sp, Color(1.0, 0.95, 0.85))
				sfx("pop", 1.3)
				burst(sp, Color(1.0, 0.95, 0.85), 10, 200.0)
	# cull behind
	while pillars.size() > 0 and float(pillars[0]["x"]) + float(pillars[0]["w"]) < world_x - 220.0:
		pillars.pop_front()
	while columns.size() > 0 and float(columns[0]["x"]) + float(columns[0]["w"]) < world_x - 220.0:
		columns.pop_front()
	while pickups.size() > 0 and float(pickups[0]["x"]) < world_x - 220.0:
		pickups.pop_front()

func hud_text() -> String:
	return "%dm  Hull %d" % [int(dist_m), maxi(hull, 0)]

# ---------------------------------------------------------------- drawing
func draw_mesa_layer(c: Control, par: float, base_y: float, hgt: float,
		col: Color, seed_off: float) -> void:
	var seg: float = 380.0
	var off: float = fmod(world_x * par, seg)
	var first: int = int(floor(world_x * par / seg))
	for i in range(-1, 6):
		var idx: float = float(first + i) + seed_off
		var x0: float = float(i) * seg - off
		var top_y: float = base_y - hgt * (0.55 + hash01(idx * 3.1) * 0.65)
		var inset: float = 46.0 + hash01(idx * 7.7) * 60.0
		c.draw_polygon(PackedVector2Array([
			Vector2(x0 - 30.0, base_y), Vector2(x0 + inset, top_y),
			Vector2(x0 + seg - inset, top_y), Vector2(x0 + seg + 30.0, base_y)]),
			PackedColorArray([col]))
		c.draw_line(Vector2(x0 + inset, top_y), Vector2(x0 + seg - inset, top_y),
			col.lightened(0.16), 5.0, true)

func draw_column(c: Control, col: Dictionary) -> void:
	var sx: float = float(col["x"]) - world_x
	var w: float = float(col["w"])
	if sx + w < -40.0 or sx > W() + 40.0:
		return
	var thermal: bool = str(col["kind"]) == "thermal"
	var seed_v: float = float(col["seed"])
	var tint := Color(1.0, 0.78, 0.30, 0.20) if thermal else Color(0.55, 0.68, 0.95, 0.22)
	c.draw_rect(Rect2(sx, 96.0, w, H() - 168.0), tint)
	var tint2 := Color(1.0, 0.84, 0.42, 0.13) if thermal else Color(0.70, 0.82, 1.0, 0.13)
	c.draw_rect(Rect2(sx + w * 0.22, 96.0, w * 0.56, H() - 168.0), tint2)
	var edge := Color(1.0, 0.84, 0.40, 0.55) if thermal else Color(0.70, 0.82, 1.0, 0.55)
	c.draw_line(Vector2(sx + 4.0, 110.0), Vector2(sx + 4.0, H() - 86.0), edge, 3.0, true)
	c.draw_line(Vector2(sx + w - 4.0, 110.0), Vector2(sx + w - 4.0, H() - 86.0), edge, 3.0, true)
	# chevrons streaming up (thermal) or down (downdraft)
	for k in 6:
		var phase: float = fmod(t_run * (0.55 if thermal else 0.8) + float(k) / 6.0 + seed_v * 0.01, 1.0)
		var yy: float = lerpf(H() - 110.0, 130.0, phase) if thermal else lerpf(130.0, H() - 110.0, phase)
		var cx: float = sx + w * (0.30 + 0.40 * hash01(seed_v + float(k) * 9.0))
		var dir: float = -1.0 if thermal else 1.0
		var a: float = 0.75 * sin(phase * PI)
		var cc := Color(1.0, 0.86, 0.42, a) if thermal else Color(0.78, 0.88, 1.0, a)
		c.draw_polyline(PackedVector2Array([
			Vector2(cx - 26.0, yy - dir * 14.0), Vector2(cx, yy + dir * 14.0),
			Vector2(cx + 26.0, yy - dir * 14.0)]), cc, 6.0, true)
	if thermal:
		# birds circling in the lift
		for b in 3:
			var ang: float = t_run * (1.1 + float(b) * 0.23) + seed_v + float(b) * 2.1
			var bp := Vector2(sx + w * 0.5 + cos(ang) * w * 0.30,
				250.0 + float(b) * 90.0 + sin(ang) * 26.0)
			var flap: float = sin(t_run * 9.0 + float(b) * 2.0) * 7.0
			c.draw_polyline(PackedVector2Array([
				bp + Vector2(-17.0, -flap), bp, bp + Vector2(17.0, -flap)]),
				Color(0.20, 0.16, 0.22, 0.85), 4.0, true)
	else:
		# falling dust
		for d_i in 14:
			var dx: float = sx + 14.0 + hash01(seed_v + float(d_i) * 13.0) * (w - 28.0)
			var dy: float = 110.0 + fmod(t_run * 330.0 + hash01(seed_v + float(d_i) * 29.0) * 560.0, H() - 200.0)
			c.draw_line(Vector2(dx, dy), Vector2(dx - 4.0, dy + 26.0),
				Color(0.82, 0.88, 1.0, 0.55), 3.5, true)

func draw_pillar(c: Control, pil: Dictionary) -> void:
	var sx: float = float(pil["x"]) - world_x
	var w: float = float(pil["w"])
	if sx + w < -60.0 or sx > W() + 60.0:
		return
	var gap_y: float = float(pil["gap_y"])
	var gap_h: float = float(pil["gap_h"])
	var kind: String = str(pil["kind"])
	var seed_v: float = float(pil["seed"])
	var bands: Array = [Color(0.72, 0.36, 0.22), Color(0.82, 0.47, 0.27),
		Color(0.62, 0.30, 0.20), Color(0.88, 0.57, 0.33)]
	# top spire
	if kind != "bottom":
		var bot: float = gap_y - gap_h * 0.5
		var pts := PackedVector2Array([Vector2(sx - 8.0, -20.0), Vector2(sx + w + 8.0, -20.0),
			Vector2(sx + w - 12.0, bot - 26.0), Vector2(sx + w * 0.55, bot),
			Vector2(sx + 14.0, bot - 30.0)])
		c.draw_polygon(pts, PackedColorArray([bands[1]]))
		for b_i in 7:
			var yy: float = bot - 34.0 - float(b_i) * 62.0
			if yy < -10.0:
				break
			var inset: float = 10.0 + hash01(seed_v + float(b_i) * 5.0) * 16.0
			c.draw_line(Vector2(sx + inset, yy), Vector2(sx + w - inset, yy + 6.0),
				bands[b_i % 4], 13.0, true)
		c.draw_line(Vector2(sx + 14.0, bot - 30.0), Vector2(sx + w * 0.55, bot),
			Color(1.0, 0.78, 0.50), 5.0, true)
		c.draw_line(Vector2(sx + w * 0.55, bot), Vector2(sx + w - 12.0, bot - 26.0),
			Color(1.0, 0.78, 0.50), 5.0, true)
	# bottom spire
	if kind != "top":
		var top: float = gap_y + gap_h * 0.5
		var pts2 := PackedVector2Array([Vector2(sx + 12.0, top + 28.0),
			Vector2(sx + w * 0.48, top), Vector2(sx + w - 14.0, top + 24.0),
			Vector2(sx + w + 10.0, H() + 20.0), Vector2(sx - 10.0, H() + 20.0)])
		c.draw_polygon(pts2, PackedColorArray([bands[0]]))
		for b_i in 7:
			var yy2: float = top + 36.0 + float(b_i) * 62.0
			if yy2 > H() + 10.0:
				break
			var inset2: float = 10.0 + hash01(seed_v + 40.0 + float(b_i) * 5.0) * 16.0
			c.draw_line(Vector2(sx + inset2, yy2), Vector2(sx + w - inset2, yy2 - 6.0),
				bands[(b_i + 2) % 4], 13.0, true)
		c.draw_line(Vector2(sx + 12.0, top + 28.0), Vector2(sx + w * 0.48, top),
			Color(1.0, 0.78, 0.50), 5.0, true)
		c.draw_line(Vector2(sx + w * 0.48, top), Vector2(sx + w - 14.0, top + 24.0),
			Color(1.0, 0.78, 0.50), 5.0, true)
		# a cactus on a ledge of some bottom spires
		if hash01(seed_v * 3.0) < 0.45 and top < H() - 190.0:
			var cp := Vector2(sx + w * 0.78, top + 118.0)
			var green := Color(0.22, 0.55, 0.34)
			c.draw_line(cp, cp + Vector2(0, -44.0), green, 13.0, true)
			c.draw_line(cp + Vector2(0, -26.0), cp + Vector2(-18.0, -26.0), green, 9.0, true)
			c.draw_line(cp + Vector2(-18.0, -26.0), cp + Vector2(-18.0, -42.0), green, 9.0, true)
			c.draw_line(cp + Vector2(0, -34.0), cp + Vector2(17.0, -34.0), green, 9.0, true)
			c.draw_line(cp + Vector2(17.0, -34.0), cp + Vector2(17.0, -48.0), green, 9.0, true)
	# arch lintel curve over the gap
	if kind == "arch":
		var arch_c := Vector2(sx + w * 0.5, gap_y - gap_h * 0.5 + 6.0)
		c.draw_arc(arch_c, w * 0.62, PI, TAU, 28, Color(0.88, 0.57, 0.33), 17.0, true)
		c.draw_arc(arch_c, w * 0.62, PI, TAU, 28, Color(1.0, 0.78, 0.50), 4.0, true)

func draw_pickup(c: Control, pk: Dictionary) -> void:
	if bool(pk["taken"]):
		return
	var sx: float = float(pk["x"]) - world_x
	if sx < -70.0 or sx > W() + 70.0:
		return
	var p := Vector2(sx, float(pk["y"]) + sin(t_run * 3.2 + float(pk["seed"])) * 6.0)
	if str(pk["kind"]) == "ring":
		var pulse: float = 1.0 + sin(t_run * 5.0 + float(pk["seed"])) * 0.08
		c.draw_arc(p, 40.0 * pulse, 0, TAU, 36, Color(1.0, 0.81, 0.30, 0.35), 13.0, true)
		c.draw_arc(p, 40.0 * pulse, 0, TAU, 36, accent(), 7.0, true)
		c.draw_polygon(star_points(p + Vector2(0, -52.0), 13, 6), PackedColorArray([accent()]))
	else:
		var sway: float = sin(t_run * 4.0 + float(pk["seed"])) * 0.35
		var dir := Vector2(sin(sway), -cos(sway))
		var side := Vector2(dir.y, -dir.x)
		var pts := PackedVector2Array()
		for k in 9:
			var t: float = float(k) / 8.0
			pts.append(p + dir * lerpf(-26.0, 30.0, t) + side * sin(t * PI) * 13.0)
		for k in range(8, -1, -1):
			var t2: float = float(k) / 8.0
			pts.append(p + dir * lerpf(-26.0, 30.0, t2) - side * sin(t2 * PI) * 13.0)
		c.draw_polygon(pts, PackedColorArray([Color(1.0, 0.96, 0.88)]))
		c.draw_line(p + dir * -30.0, p + dir * 30.0, Color(0.85, 0.55, 0.30), 3.5, true)

func draw_glider(c: Control) -> void:
	var blink: bool = invuln_t > 0.0 and int(t_run * 14.0) % 2 == 0
	if blink:
		return
	var pitch: float = clampf(vy * 0.00085, -0.34, 0.38)
	var o := Vector2(GLIDER_X, gy)
	var nose: Vector2 = o + Vector2(74.0, 2.0).rotated(pitch)
	var tail_l: Vector2 = o + Vector2(-66.0, -30.0).rotated(pitch)
	var tail_r: Vector2 = o + Vector2(-58.0, 34.0).rotated(pitch)
	# sail: two-tone swept wing
	c.draw_polygon(PackedVector2Array([nose, tail_l, o + Vector2(-18.0, -2.0).rotated(pitch)]),
		PackedColorArray([accent2()]))
	c.draw_polygon(PackedVector2Array([nose, o + Vector2(-18.0, -2.0).rotated(pitch), tail_r]),
		PackedColorArray([accent()]))
	c.draw_line(nose, tail_l, Color(0.35, 0.18, 0.14), 4.0, true)
	c.draw_line(nose, tail_r, Color(0.35, 0.18, 0.14), 4.0, true)
	# kingpost + cables
	var kp: Vector2 = o + Vector2(-8.0, -34.0).rotated(pitch)
	c.draw_line(o + Vector2(-8.0, -2.0).rotated(pitch), kp, Color(0.30, 0.30, 0.36), 4.0, true)
	c.draw_line(kp, nose, Color(0.30, 0.30, 0.36, 0.7), 2.0, true)
	c.draw_line(kp, tail_l, Color(0.30, 0.30, 0.36, 0.7), 2.0, true)
	# control bar + pilot hanging below
	var bar_l: Vector2 = o + Vector2(16.0, 40.0).rotated(pitch)
	var bar_r: Vector2 = o + Vector2(-34.0, 42.0).rotated(pitch)
	c.draw_line(o + Vector2(-8.0, 2.0).rotated(pitch), bar_l, Color(0.30, 0.30, 0.36), 4.0, true)
	c.draw_line(o + Vector2(-8.0, 2.0).rotated(pitch), bar_r, Color(0.30, 0.30, 0.36), 4.0, true)
	c.draw_line(bar_l, bar_r, Color(0.30, 0.30, 0.36), 5.0, true)
	var hip: Vector2 = o + Vector2(-16.0, 52.0).rotated(pitch)
	var shoulder: Vector2 = o + Vector2(8.0, 44.0).rotated(pitch)
	c.draw_line(hip, shoulder, Color(0.16, 0.36, 0.62), 15.0, true)
	c.draw_line(hip, hip + Vector2(-40.0, 12.0).rotated(pitch), Color(0.16, 0.20, 0.38), 11.0, true)
	c.draw_line(shoulder, bar_l, Color(0.16, 0.36, 0.62), 9.0, true)
	var head: Vector2 = shoulder + Vector2(14.0, -8.0).rotated(pitch)
	c.draw_circle(head, 13.0, Color(1.0, 0.80, 0.63))
	c.draw_arc(head, 13.5, PI * 0.95, PI * 2.05, 16, accent(), 8.0, true)
	if in_column == "thermal":
		c.draw_arc(o, 88.0 + sin(t_run * 6.0) * 5.0, 0, TAU, 36,
			Color(1.0, 0.84, 0.40, 0.45), 4.0, true)

func draw_game(c: Control) -> void:
	# sun + clouds
	var sun := Vector2(W() * 0.82, 128.0)
	c.draw_circle(sun, 74.0, Color(1.0, 0.88, 0.55, 0.35))
	c.draw_circle(sun, 48.0, Color(1.0, 0.92, 0.66, 0.9))
	for i in 5:
		var cx: float = fmod(hash01(float(i) * 31.0) * 1500.0 - world_x * 0.12, W() + 320.0) - 160.0
		var cy: float = 92.0 + hash01(float(i) * 47.0) * 130.0
		var cc := Color(1.0, 0.96, 0.90, 0.36)
		c.draw_circle(Vector2(cx, cy), 24.0, cc)
		c.draw_circle(Vector2(cx + 32.0, cy + 6.0), 18.0, cc)
		c.draw_circle(Vector2(cx - 32.0, cy + 8.0), 16.0, cc)
	# parallax mesas
	draw_mesa_layer(c, 0.18, H() - 60.0, 235.0, Color(0.78, 0.52, 0.42, 0.75), 11.0)
	draw_mesa_layer(c, 0.42, H() - 40.0, 150.0, Color(0.70, 0.42, 0.30, 0.9), 53.0)
	# air columns behind the rock
	for col_v in columns:
		draw_column(c, col_v)
	# canyon floor + river
	c.draw_rect(Rect2(0, H() - 72.0, W(), 72.0), Color(0.55, 0.30, 0.20))
	var river := PackedVector2Array()
	for k in 33:
		var t: float = float(k) / 32.0
		river.append(Vector2(t * W(), H() - 38.0 + sin(t * 9.0 + world_x * 0.004) * 13.0))
	c.draw_polyline(river, Color(0.35, 0.72, 0.82), 15.0, true)
	c.draw_polyline(river, Color(0.65, 0.90, 0.96), 5.0, true)
	for pil_v in pillars:
		draw_pillar(c, pil_v)
	for pk_v in pickups:
		draw_pickup(c, pk_v)
	# wind trail
	for i in trail.size():
		var t2: float = float(i) / 18.0
		c.draw_circle((trail[i] as Vector2) - Vector2(float(i) * speed * 0.012, 0),
			9.0 * (1.0 - t2), Color(1, 1, 1, 0.28 * (1.0 - t2)))
	draw_glider(c)
	# hull hearts under the score
	for i in 3:
		var hp := Vector2(52.0 + float(i) * 48.0, 112.0)
		var col: Color = Color(1.0, 0.38, 0.42) if i < hull else Color(0.30, 0.22, 0.22, 0.65)
		c.draw_polygon(heart_points(hp, 21.0), PackedColorArray([col]))
	# climb/sink indicator beside the glider
	var ind := Vector2(GLIDER_X - 118.0, gy)
	c.draw_line(ind + Vector2(0, -44.0), ind + Vector2(0, 44.0), Color(1, 1, 1, 0.35), 4.0, true)
	var ind_y: float = clampf(vy / 475.0, -1.0, 1.0) * 40.0
	c.draw_circle(ind + Vector2(0, ind_y), 9.0, accent() if vy < 0.0 else accent2())
	if banner_t > 0.0:
		rrect(c, Rect2(W() * 0.5 - 260.0, 108.0, 520.0, 62.0), 24, Color(0, 0, 0, 0.45))
		dtext(c, banner_text, Vector2(W() * 0.5, 139.0), 32, accent())

func selftest_step(_i: int) -> void:
	# aim for the centre of the next gap; PD control on vertical speed.
	# In a downdraft, start the climb earlier; in a thermal, ease off.
	var wx: float = world_x + GLIDER_X
	var target_y: float = H() * 0.5
	for pil_v in pillars:
		var pil: Dictionary = pil_v
		if float(pil["x"]) + float(pil["w"]) > wx - 30.0:
			target_y = float(pil["gap_y"])
			# look one gate further when very close, to line up early
			if float(pil["x"]) - wx < 190.0:
				var idx: int = pillars.find(pil_v)
				if idx + 1 < pillars.size():
					target_y = lerpf(target_y,
						float(pillars[idx + 1]["gap_y"]), 0.45)
			break
	var desired_vy: float = clampf((target_y - gy) * 2.4, -320.0, 320.0)
	if in_column == "downdraft":
		desired_vy -= 130.0
	elif in_column == "thermal":
		desired_vy += 110.0
	if vy > desired_vy + 18.0:
		press(Vector2(W() * 0.5, H() * 0.5))
	else:
		release(Vector2(W() * 0.5, H() * 0.5))

# Menu motif (extracted verbatim from core draw_menu_art, "canyon" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# sun over layered mesas
	c.draw_circle(center + Vector2(78, -82), 34, Color(1.0, 0.88, 0.55, 0.35))
	c.draw_circle(center + Vector2(78, -82), 23, Color(1.0, 0.92, 0.66))
	c.draw_polygon(PackedVector2Array([center + Vector2(-122, 62),
		center + Vector2(-84, -34), center + Vector2(-18, -34),
		center + Vector2(16, 62)]), PackedColorArray([Color(0.78, 0.52, 0.42, 0.85)]))
	c.draw_polygon(PackedVector2Array([center + Vector2(28, 62),
		center + Vector2(58, -8), center + Vector2(108, -8),
		center + Vector2(124, 62)]), PackedColorArray([Color(0.70, 0.42, 0.30, 0.9)]))
	for cg_band in 3:
		var cg_y: float = -12.0 + float(cg_band) * 24.0
		c.draw_line(center + Vector2(-96, cg_y), center + Vector2(-2, cg_y + 4),
			Color(0.88, 0.57, 0.33, 0.8), 8.0, true)
		c.draw_line(center + Vector2(44, cg_y + 18), center + Vector2(116, cg_y + 14),
			Color(0.82, 0.47, 0.27, 0.8), 8.0, true)
	# thermal column with rising chevrons and circling birds
	c.draw_rect(Rect2(center + Vector2(-104, -96), Vector2(52, 158)),
		Color(1.0, 0.80, 0.32, 0.30))
	for cg_k in 4:
		var cg_phase: float = fmod(time_alive * 0.5 + float(cg_k) / 4.0, 1.0)
		var cg_cy: float = lerpf(48.0, -78.0, cg_phase)
		var cg_a: float = 0.85 * sin(cg_phase * PI)
		c.draw_polyline(PackedVector2Array([
			center + Vector2(-94, cg_cy + 10), center + Vector2(-78, cg_cy - 10),
			center + Vector2(-62, cg_cy + 10)]), Color(1.0, 0.86, 0.42, cg_a), 5.0, true)
	for cg_b in 2:
		var cg_ang: float = time_alive * 1.2 + float(cg_b) * 2.4
		var cg_bp: Vector2 = center + Vector2(-78 + cos(cg_ang) * 26.0,
			-52.0 + float(cg_b) * 34.0 + sin(cg_ang) * 10.0)
		var cg_flap: float = sin(time_alive * 9.0 + float(cg_b) * 2.0) * 5.0
		c.draw_polyline(PackedVector2Array([cg_bp + Vector2(-14, -cg_flap),
			cg_bp, cg_bp + Vector2(14, -cg_flap)]),
			Color(0.20, 0.16, 0.22, 0.9), 3.5, true)
	# hang glider riding the lift
	var cg_o: Vector2 = center + Vector2(6, -38 + sin(time_alive * 2.2) * 5.0)
	c.draw_polygon(PackedVector2Array([cg_o + Vector2(58, 4),
		cg_o + Vector2(-52, -24), cg_o + Vector2(-14, -2)]),
		PackedColorArray([accent2()]))
	c.draw_polygon(PackedVector2Array([cg_o + Vector2(58, 4),
		cg_o + Vector2(-14, -2), cg_o + Vector2(-46, 28)]),
		PackedColorArray([accent()]))
	c.draw_line(cg_o + Vector2(58, 4), cg_o + Vector2(-52, -24),
		Color(0.35, 0.18, 0.14), 3.5, true)
	c.draw_line(cg_o + Vector2(-6, -2), cg_o + Vector2(-6, -28),
		Color(0.30, 0.30, 0.36), 3.5, true)
	c.draw_line(cg_o + Vector2(-14, 40), cg_o + Vector2(14, 38),
		Color(0.30, 0.30, 0.36), 4.0, true)
	c.draw_line(cg_o + Vector2(-14, 44), cg_o + Vector2(8, 36),
		Color(0.16, 0.36, 0.62), 12.0, true)
	c.draw_line(cg_o + Vector2(-14, 44), cg_o + Vector2(-44, 54),
		Color(0.16, 0.20, 0.38), 9.0, true)
	c.draw_circle(cg_o + Vector2(20, 28), 11, Color(1.0, 0.80, 0.63))
	c.draw_arc(cg_o + Vector2(20, 28), 11.5, PI * 0.95, PI * 2.05, 14, accent(), 7.0, true)
	# ring to thread + cactus ledge
	c.draw_arc(center + Vector2(84, 34), 27, 0, TAU, 32, accent(), 6.0, true)
	c.draw_polygon(star_points(center + Vector2(84, -2), 12, 6),
		PackedColorArray([accent()]))
	var cg_cp: Vector2 = center + Vector2(-58, 62)
	c.draw_line(cg_cp, cg_cp + Vector2(0, -36), Color(0.22, 0.55, 0.34), 11.0, true)
	c.draw_line(cg_cp + Vector2(0, -20), cg_cp + Vector2(-15, -20),
		Color(0.22, 0.55, 0.34), 8.0, true)
	c.draw_line(cg_cp + Vector2(-15, -20), cg_cp + Vector2(-15, -34),
		Color(0.22, 0.55, 0.34), 8.0, true)
	# canyon floor + river
	rrect(c, Rect2(center + Vector2(-122, 62), Vector2(244, 40)), 10,
		Color(0.55, 0.30, 0.20))
	var cg_river := PackedVector2Array()
	for cg_r in 17:
		var cg_t: float = float(cg_r) / 16.0
		cg_river.append(center + Vector2(-118 + cg_t * 236.0,
			84.0 + sin(cg_t * 9.0 + time_alive * 1.5) * 7.0))
	c.draw_polyline(cg_river, Color(0.35, 0.72, 0.82), 11.0, true)
	c.draw_polyline(cg_river, Color(0.65, 0.90, 0.96), 4.0, true)
