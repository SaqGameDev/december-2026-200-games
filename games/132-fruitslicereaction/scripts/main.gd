# Fruit Slice Reaction — swipe-blade reaction game (landscape).
# Twist: ripe fruit is tossed in arcs across the market stall and
# you slice it mid-air with a swipe blade; unripe fruit — pale
# green, marked with a white ✕ badge — must be left to fall, and
# slicing one costs a heart. Missed ripe fruit breaks your combo
# chain. Multi-fruit volleys reward one clean swipe through several
# ripe fruit (combo bonus), a rare golden apple pays big and adds
# time, and you must hit the slice target score before the 60 s
# stall clock runs out. Distinct from Traffic Light Reaction (#28,
# tap timing), Colour Word Reaction (#54, Stroop), Whack Garden
# Moles (#80, fixed holes) and Lightning Reflex Storm (#106, tap
# the strike point): here the input is a moving blade path through
# physics arcs, and restraint — not slicing — is half the skill.
extends "res://scripts/core.gd"

# ripe kinds: name, skin, flesh, radius, points
const KINDS: Array = [
	["apple", Color(0.88, 0.22, 0.20), Color(0.99, 0.92, 0.78), 46.0, 20],
	["orange", Color(0.97, 0.55, 0.12), Color(1.0, 0.78, 0.42), 48.0, 20],
	["lemon", Color(0.98, 0.85, 0.18), Color(1.0, 0.95, 0.62), 42.0, 25],
	["plum", Color(0.48, 0.24, 0.66), Color(0.86, 0.62, 0.80), 42.0, 25],
	["melon", Color(0.18, 0.58, 0.30), Color(0.94, 0.30, 0.34), 62.0, 35],
	["pear", Color(0.62, 0.82, 0.28), Color(0.96, 0.98, 0.82), 44.0, 20],
]
const GRAV: float = 1500.0

var fruits: Array = []     # {p, v, kind, unripe, golden, r, rot, vr, id}
var halves: Array = []     # sliced halves flying apart
var splats: Array = []     # juice splats on the stall backdrop
var blade: Array = []      # {p, t} recent blade points (trail)
var blade_down: bool = false
var blade_last := Vector2.ZERO
var swipe_slices: int = 0  # ripe sliced in the current swipe
var next_id: int = 1
var hearts: int = 3
var sliced: int = 0
var unripe_sliced: int = 0
var unripe_left: int = 0   # unripe correctly left to fall
var missed: int = 0
var chain: int = 0         # consecutive ripe slices, no miss/unripe
var best_chain: int = 0
var best_swipe: int = 0
var target_score: int = 650
var time_left: float = 60.0
var total_time: float = 60.0
var elapsed: float = 0.0
var spawn_t: float = 0.5
var msg: String = ""
var msg_t: float = 0.0
var popup_flip: bool = false
var flash_t: float = 0.0   # red edge flash on unripe slice

func game_config() -> Dictionary:
	return {
		"title": "Fruit Slice Reaction",
		"subtitle": "Slice the ripe fruit — spare the green!",
		"howto": "Swipe across the stall to swing your blade. Ripe fruit is tossed in arcs — slice it mid-air for points. One swipe through several ripe fruit earns a combo bonus, and keeping a clean chain raises your multiplier.\n\nUnripe fruit is pale green with a white ✕ badge: leave it to fall! Slicing one costs a heart and breaks your chain. Letting ripe fruit drop breaks the chain too. A rare golden apple pays big and adds 3 seconds.\n\nHit the target score before the 60-second clock runs out. Later levels toss faster, in bigger volleys, with more unripe fruit mixed in.",
		"hint": "Swipe to slice — spare green ✕ fruit!",
		"motif": "fruitslice",
		"has_levels": true,
		"bg_top": Color(0.110, 0.302, 0.227),
		"bg_bot": Color(0.059, 0.173, 0.133),
		"accent": Color(1.0, 0.812, 0.302),
		"accent2": Color(1.0, 0.478, 0.349),
		"panel": Color(0.07, 0.20, 0.15, 0.94),
	}

func _mult() -> int:
	return mini(1 + chain / 8, 3)

func reset_game() -> void:
	# Patch 10: cap target at L12 — spawn/volley/unripe all cap by
	# ~L9 in a fixed 60s; uncapped L25 asked 3625.
	target_score = 500 + mini(level, 12) * 125
	total_time = 60.0
	time_left = total_time
	elapsed = 0.0
	hearts = 3
	sliced = 0
	unripe_sliced = 0
	unripe_left = 0
	missed = 0
	chain = 0
	best_chain = 0
	best_swipe = 0
	fruits.clear()
	halves.clear()
	splats.clear()
	blade.clear()
	blade_down = false
	swipe_slices = 0
	spawn_t = 0.15
	msg = ""
	msg_t = 0.0
	popup_flip = false
	flash_t = 0.0

func _show_msg(t: String) -> void:
	msg = t
	msg_t = 2.2

func _spawn_volley() -> void:
	var count: int = 1
	var roll: float = rng.randf()
	var multi_chance: float = minf(0.30 + float(level) * 0.07, 0.72)
	if roll < multi_chance:
		count = 2
	if roll < multi_chance * 0.38 and level >= 2:
		count = 3
	if level >= 4 and rng.randf() < 0.16:
		count = 4
	var unripe_chance: float = minf(0.16 + float(level) * 0.025, 0.34)
	var speed_up: float = 1.0 + float(mini(level - 1, 9)) * 0.045  # Patch 10: cap toss speed (was x2.08 at L25)
	for k in count:
		var x: float = rng.randf_range(W() * 0.14, W() * 0.86)
		if count > 1:
			x = W() * (0.20 + 0.60 * float(k) / float(maxi(count - 1, 1))) \
				+ rng.randf_range(-50.0, 50.0)
		var golden: bool = rng.randf() < 0.045
		var unripe: bool = not golden and rng.randf() < unripe_chance
		# never toss an all-unripe volley: at least one ripe to chase
		if k == count - 1 and unripe:
			var any_ripe: bool = false
			for f in fruits:
				if int(f["id"]) >= next_id - k and not bool(f["unripe"]):
					any_ripe = true
			if not any_ripe:
				unripe = false
		var kind: int = rng.randi() % KINDS.size()
		var vy: float = -rng.randf_range(1130.0, 1290.0) * speed_up
		var vx: float = (W() * 0.5 - x) * rng.randf_range(0.10, 0.30) \
			+ rng.randf_range(-60.0, 60.0)
		fruits.append({
			"p": Vector2(x, H() + 70.0), "v": Vector2(vx, vy),
			"kind": kind, "unripe": unripe, "golden": golden,
			"r": 44.0 if golden else float(KINDS[kind][3]),
			"rot": rng.randf() * TAU, "vr": rng.randf_range(-2.2, 2.2),
			"id": next_id,
		})
		next_id += 1
	spawn_t = maxf(0.55, 1.04 - float(level) * 0.06) \
		* rng.randf_range(0.82, 1.18)

func _slice_fruit(f: Dictionary, blade_dir: Vector2) -> void:
	var p: Vector2 = f["p"]
	var kind: int = int(f["kind"])
	var skin: Color = KINDS[kind][1]
	var flesh: Color = KINDS[kind][2]
	if bool(f["golden"]):
		skin = Color(1.0, 0.78, 0.20)
		flesh = Color(1.0, 0.94, 0.62)
	if bool(f["unripe"]):
		skin = Color(0.55, 0.78, 0.42)
		flesh = Color(0.82, 0.92, 0.66)
	# two halves fly apart perpendicular to the blade
	var perp := Vector2(-blade_dir.y, blade_dir.x)
	if perp.length() < 0.1:
		perp = Vector2(1, 0)
	perp = perp.normalized()
	for sx in [-1.0, 1.0]:
		halves.append({
			"p": p, "v": (f["v"] as Vector2) * 0.45
				+ perp * sx * 190.0 + Vector2(0, -60.0),
			"r": float(f["r"]), "skin": skin, "flesh": flesh,
			"ang": perp.angle() + (0.0 if sx > 0.0 else PI),
			"vr": sx * rng.randf_range(3.0, 5.5), "t": 0.0,
		})
	splats.append({"p": p, "c": flesh, "r": float(f["r"]) * 0.9, "t": 0.0})
	if splats.size() > 14:
		splats.pop_front()
	burst(p, flesh, 20, 320.0)
	burst(p, skin, 10, 220.0)
	if bool(f["unripe"]):
		unripe_sliced += 1
		hearts -= 1
		chain = 0
		flash_t = 0.35
		do_shake(10.0)
		buzz(90)
		sfx("fail", 0.85)
		popup(Vector2(230.0, H() - 96.0), "UNRIPE! -♥",
			Color(0.72, 0.95, 0.55))
		_show_msg("That one was unripe — leave green ✕ fruit!")
		if hearts <= 0:
			game_over(false,
				"Too much unripe fruit sliced. %d ripe sliced." % sliced)
		return
	sliced += 1
	swipe_slices += 1
	chain += 1
	best_chain = maxi(best_chain, chain)
	var pts: int = (100 if bool(f["golden"])
		else int(KINDS[kind][4])) * _mult()
	if bool(f["golden"]):
		time_left = minf(time_left + 3.0, total_time + 6.0)
		_show_msg("Golden apple! +3 seconds")
	add_score(pts)
	popup_flip = not popup_flip
	var pp: Vector2 = p + Vector2(84.0 if popup_flip else -84.0,
		-88.0 if popup_flip else -150.0)
	pp.x = clampf(pp.x, 120.0, W() - 120.0)
	pp.y = clampf(pp.y, 196.0, H() - 150.0)
	popup(pp, "+%d" % pts,
		Color(1.0, 0.88, 0.35) if bool(f["golden"]) else Color(1, 1, 1))
	sfx("hit", 1.25 + float(_mult()) * 0.12)
	sfx("pop", 1.1 + rng.randf() * 0.3)
	buzz(18)
	if chain > 0 and chain % 8 == 0 and _mult() > 1:
		popup(Vector2(W() - 230.0, H() - 96.0),
			"CHAIN x%d" % _mult(), accent())
		sfx("success", 1.25)
	if score >= target_score:
		var bonus: int = hearts * 100 + int(time_left) * 6
		add_score(bonus)
		game_over(true, "Target smashed with %ds left. %d sliced, "
			% [int(ceil(time_left)), sliced]
			+ "best chain %d. Bonus +%d." % [best_chain, bonus])

func _seg_dist(a: Vector2, b: Vector2, p: Vector2) -> float:
	var ab: Vector2 = b - a
	var len2: float = ab.length_squared()
	if len2 < 0.001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)

# Swing the blade along one segment; slices every fruit it crosses.
func _blade_segment(a: Vector2, b: Vector2) -> void:
	if a.distance_to(b) < 14.0:
		return  # a slow press is not a slice
	var dir: Vector2 = (b - a).normalized()
	var i: int = fruits.size() - 1
	while i >= 0:
		var f: Dictionary = fruits[i]
		if _seg_dist(a, b, f["p"]) <= float(f["r"]) * 0.95:
			fruits.remove_at(i)
			_slice_fruit(f, dir)
			if state != ST_PLAYING:
				return
		i -= 1

func _end_swipe() -> void:
	if swipe_slices >= 3:
		var bonus: int = (swipe_slices - 2) * 30
		add_score(bonus)
		best_swipe = maxi(best_swipe, swipe_slices)
		popup(Vector2(W() - 230.0, H() - 158.0),
			"COMBO x%d +%d" % [swipe_slices, bonus], accent())
		sfx("success", 1.15)
		if score >= target_score and state == ST_PLAYING:
			var win_bonus: int = hearts * 100 + int(time_left) * 6
			add_score(win_bonus)
			game_over(true, "Target smashed with %ds left. %d sliced, "
				% [int(ceil(time_left)), sliced]
				+ "best chain %d. Bonus +%d." % [best_chain, win_bonus])
	swipe_slices = 0

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	flash_t = maxf(0.0, flash_t - delta)
	elapsed += delta
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		game_over(false, "Time! %d/%d points, %d ripe sliced." % [
			score, target_score, sliced])
		return
	spawn_t -= delta
	if spawn_t <= 0.0:
		_spawn_volley()
	var i: int = fruits.size() - 1
	while i >= 0:
		var f: Dictionary = fruits[i]
		var v: Vector2 = f["v"]
		v.y += GRAV * delta
		f["v"] = v
		f["p"] = (f["p"] as Vector2) + v * delta
		f["rot"] = float(f["rot"]) + float(f["vr"]) * delta
		var p: Vector2 = f["p"]
		if p.y > H() + 90.0 and v.y > 0.0:
			fruits.remove_at(i)
			if bool(f["unripe"]):
				unripe_left += 1
				add_score(5)
				if unripe_left % 5 == 0:
					_show_msg("Good restraint — unripe fruit spared!")
					sfx("collect", 0.9)
			elif bool(f["golden"]):
				_show_msg("The golden apple got away!")
				chain = 0
			else:
				missed += 1
				if chain >= 4:
					_show_msg("Ripe fruit dropped — chain broken!")
				chain = 0
				sfx("tap", 0.5)
		i -= 1
	i = halves.size() - 1
	while i >= 0:
		var hf: Dictionary = halves[i]
		hf["t"] = float(hf["t"]) + delta
		var hv: Vector2 = hf["v"]
		hv.y += GRAV * delta
		hf["v"] = hv
		hf["p"] = (hf["p"] as Vector2) + hv * delta
		hf["ang"] = float(hf["ang"]) + float(hf["vr"]) * delta
		if float(hf["t"]) > 1.1 or (hf["p"] as Vector2).y > H() + 90.0:
			halves.remove_at(i)
		i -= 1
	i = splats.size() - 1
	while i >= 0:
		splats[i]["t"] = float(splats[i]["t"]) + delta
		if float(splats[i]["t"]) > 1.6:
			splats.remove_at(i)
		i -= 1
	i = blade.size() - 1
	while i >= 0:
		blade[i]["t"] = float(blade[i]["t"]) + delta
		if float(blade[i]["t"]) > 0.16:
			blade.remove_at(i)
		i -= 1

func press(pos: Vector2) -> void:
	blade_down = true
	blade_last = pos
	swipe_slices = 0
	blade.append({"p": pos, "t": 0.0})

func drag(pos: Vector2, _rel: Vector2) -> void:
	if not blade_down:
		press(pos)
		return
	blade.append({"p": pos, "t": 0.0})
	if blade.size() > 26:
		blade.pop_front()
	_blade_segment(blade_last, pos)
	blade_last = pos

func release(_pos: Vector2) -> void:
	blade_down = false
	_end_swipe()

func hud_text() -> String:
	var hearts_s: String = ""
	for k in 3:
		hearts_s += "♥" if k < hearts else "♡"
	return "Lv%d Sliced %d %s" % [level, sliced, hearts_s]

# ---------------------------------------------------------------- drawing
func _hash1(n: float) -> float:
	var v: float = sin(n * 127.1) * 43758.5453
	return v - floor(v)

func _draw_fruit(c: Control, f: Dictionary) -> void:
	var p: Vector2 = f["p"]
	var r: float = float(f["r"])
	var kind: int = int(f["kind"])
	var name_s: String = str(KINDS[kind][0])
	var skin: Color = KINDS[kind][1]
	if bool(f["golden"]):
		skin = Color(1.0, 0.78, 0.20)
	if bool(f["unripe"]):
		skin = Color(0.55, 0.78, 0.42)
	var up := Vector2(cos(float(f["rot"]) - PI / 2.0),
		sin(float(f["rot"]) - PI / 2.0))
	var side := Vector2(-up.y, up.x)
	c.draw_circle(p + Vector2(0, r * 0.16), r * 0.92,
		Color(0, 0, 0, 0.22))
	if bool(f["golden"]):
		var pulse: float = 0.30 + 0.14 * sin(time_alive * 6.0)
		c.draw_circle(p, r * 1.35, Color(1.0, 0.85, 0.30, pulse))
		for k in 5:
			var a: float = time_alive * 2.4 + float(k) * TAU / 5.0
			var sp: Vector2 = p + Vector2(cos(a), sin(a)) * r * 1.28
			c.draw_polygon(star_points(sp, 11, 5),
				PackedColorArray([Color(1.0, 0.92, 0.50)]))
	if name_s == "pear" and not bool(f["unripe"]):
		c.draw_circle(p - up * r * 0.34, r * 0.62, skin)
		c.draw_circle(p + up * r * 0.30, r * 0.86, skin)
	elif name_s == "lemon" and not bool(f["unripe"]):
		c.draw_circle(p, r * 0.88, skin)
		for sx in [-1.0, 1.0]:
			c.draw_circle(p + side * sx * r * 0.88, r * 0.30, skin)
	else:
		c.draw_circle(p, r, skin)
	# kind markings
	if name_s == "melon" and not bool(f["unripe"]) \
			and not bool(f["golden"]):
		for k in 5:
			var off: float = (float(k) - 2.0) * r * 0.34
			var half_h: float = sqrt(maxf(r * r - off * off, 1.0)) * 0.92
			c.draw_line(p + side * off - up * half_h,
				p + side * off + up * half_h,
				Color(0.10, 0.40, 0.20, 0.75), r * 0.13, true)
	elif name_s == "orange" and not bool(f["unripe"]):
		for k in 8:
			var a2: float = float(k) * 2.4 + float(f["id"])
			var dp: Vector2 = p + Vector2(cos(a2), sin(a2)) * r * 0.62
			c.draw_circle(dp, 3.4, Color(0.80, 0.40, 0.06, 0.7))
	elif name_s == "plum" and not bool(f["unripe"]):
		c.draw_arc(p, r * 0.72, float(f["rot"]) - 0.7,
			float(f["rot"]) + 0.7, 20, Color(1, 1, 1, 0.35), 4.0, true)
	# stem + leaf (not on melon)
	if name_s != "melon":
		var stem_top: Vector2 = p + up * r * 1.02
		c.draw_line(p + up * r * 0.78, stem_top,
			Color(0.36, 0.24, 0.12), 6.0, true)
		var leaf_col: Color = Color(0.30, 0.66, 0.30) \
			if not bool(f["unripe"]) else Color(0.42, 0.62, 0.34)
		c.draw_polygon(PackedVector2Array([
			stem_top, stem_top + side * r * 0.52 - up * r * 0.18,
			stem_top + side * r * 0.62 + up * r * 0.22,
			stem_top + up * r * 0.16]),
			PackedColorArray([leaf_col]))
	# gloss highlight
	c.draw_circle(p - side * r * 0.34 - up * r * 0.36, r * 0.20,
		Color(1, 1, 1, 0.38))
	c.draw_circle(p - side * r * 0.40 - up * r * 0.44, r * 0.09,
		Color(1, 1, 1, 0.55))
	if bool(f["unripe"]):
		# the mark: dashed ring + white ✕ badge, readable at speed
		for k in 12:
			var a3: float = float(k) * TAU / 12.0 + time_alive * 0.8
			c.draw_arc(p, r * 1.14, a3, a3 + 0.30, 6,
				Color(0.85, 1.0, 0.70, 0.85), 4.0, true)
		var badge: Vector2 = p + Vector2(r * 0.62, -r * 0.62)
		c.draw_circle(badge, r * 0.34, Color(1, 1, 1, 0.96))
		c.draw_arc(badge, r * 0.34, 0, TAU, 24,
			Color(0.30, 0.55, 0.24), 3.5, true)
		var xh: float = r * 0.17
		c.draw_line(badge + Vector2(-xh, -xh), badge + Vector2(xh, xh),
			Color(0.82, 0.20, 0.18), 6.0, true)
		c.draw_line(badge + Vector2(xh, -xh), badge + Vector2(-xh, xh),
			Color(0.82, 0.20, 0.18), 6.0, true)

func _draw_half(c: Control, hf: Dictionary) -> void:
	var p: Vector2 = hf["p"]
	var r: float = float(hf["r"])
	var ang: float = float(hf["ang"])
	var fade: float = clampf(1.15 - float(hf["t"]), 0.0, 1.0)
	var skin: Color = hf["skin"]
	var flesh: Color = hf["flesh"]
	skin.a = fade
	flesh.a = fade
	# semicircle: flat cut face toward ang, rind behind
	var pts := PackedVector2Array()
	for k in 17:
		var a: float = ang + PI / 2.0 + float(k) / 16.0 * PI
		pts.append(p + Vector2(cos(a), sin(a)) * r)
	c.draw_polygon(pts, PackedColorArray([skin]))
	var inner := PackedVector2Array()
	for k in 17:
		var a2: float = ang + PI / 2.0 + float(k) / 16.0 * PI
		inner.append(p + Vector2(cos(a2), sin(a2)) * r * 0.82)
	c.draw_polygon(inner, PackedColorArray([flesh]))
	var cut_dir := Vector2(cos(ang + PI / 2.0), sin(ang + PI / 2.0))
	c.draw_line(p - cut_dir * r * 0.82, p + cut_dir * r * 0.82,
		Color(flesh.lightened(0.25), fade), 5.0, true)
	# seeds on the cut face
	for k in 3:
		var sp: Vector2 = p + cut_dir * (float(k) - 1.0) * r * 0.38 \
			- Vector2(cos(ang), sin(ang)) * r * 0.30
		c.draw_circle(sp, r * 0.07, Color(0.30, 0.20, 0.12, fade))

func _draw_backdrop(c: Control) -> void:
	# bunting under the legend strip
	for row in 2:
		var y0: float = 152.0 + float(row) * 34.0
		var cols_b: Array = [Color(0.92, 0.36, 0.30),
			Color(1.0, 0.78, 0.28), Color(0.36, 0.78, 0.62),
			Color(0.42, 0.62, 0.95)]
		for k in 16:
			var x: float = 30.0 + float(k) * (W() - 60.0) / 15.0
			var sag: float = sin(float(k) / 15.0 * PI) * 22.0
			var sway: float = sin(time_alive * 1.8 + float(k) * 0.9) * 3.0
			var top := Vector2(x, y0 + sag)
			c.draw_polygon(PackedVector2Array([
				top + Vector2(-17, 0), top + Vector2(17, 0),
				top + Vector2(sway, 30)]),
				PackedColorArray([Color(cols_b[(k + row * 2) % 4], 0.55)]))
	# stall silhouettes + crates along the bottom
	for side_i in 2:
		var bx: float = 24.0 if side_i == 0 else W() - 264.0
		rrect(c, Rect2(bx, H() - 168.0, 240.0, 168.0), 10,
			Color(0.05, 0.14, 0.10, 0.85))
		for k in 6:
			var awn_col: Color = Color(0.85, 0.32, 0.28, 0.9) \
				if k % 2 == 0 else Color(0.96, 0.92, 0.84, 0.9)
			c.draw_polygon(PackedVector2Array([
				Vector2(bx - 8.0 + float(k) * 42.0, H() - 168.0),
				Vector2(bx + 34.0 + float(k) * 42.0, H() - 168.0),
				Vector2(bx + 26.0 + float(k) * 42.0, H() - 132.0),
				Vector2(bx + float(k) * 42.0, H() - 132.0)]),
				PackedColorArray([awn_col]))
		for crate in 3:
			var cx0: float = bx + 14.0 + float(crate) * 76.0
			rrect(c, Rect2(cx0, H() - 96.0, 68.0, 52.0), 6,
				Color(0.42, 0.29, 0.16, 0.95),
				Color(0.26, 0.17, 0.09), 3)
			for k2 in 3:
				c.draw_circle(Vector2(cx0 + 14.0 + float(k2) * 20.0,
					H() - 100.0), 11.0,
					KINDS[(crate + k2 + side_i * 2) % KINDS.size()][1])
	# juice splats fading on the backdrop
	for sp in splats:
		var a: float = clampf(0.5 - float(sp["t"]) * 0.3, 0.0, 0.5)
		var col: Color = sp["c"]
		col.a = a
		var p: Vector2 = sp["p"]
		c.draw_circle(p, float(sp["r"]) * 0.55, col)
		for k in 5:
			var ang: float = float(k) * 1.7 + p.x * 0.01
			c.draw_circle(p + Vector2(cos(ang), sin(ang))
				* float(sp["r"]) * 0.75, float(sp["r"]) * 0.16, col)

func draw_game(c: Control) -> void:
	if flash_t > 0.0:
		c.draw_rect(Rect2(0, 0, W(), H()),
			Color(0.90, 0.25, 0.20, flash_t * 0.35))
	_draw_backdrop(c)
	for f in fruits:
		_draw_fruit(c, f)
	for hf in halves:
		_draw_half(c, hf)
	# blade trail: tapered glowing ribbon
	if blade.size() >= 2:
		for i in range(1, blade.size()):
			var t: float = 1.0 - float(blade[i]["t"]) / 0.16
			var wdt: float = 3.0 + 11.0 * t \
				* float(i) / float(blade.size())
			c.draw_line(blade[i - 1]["p"], blade[i]["p"],
				Color(0.75, 0.95, 1.0, 0.30 * t), wdt * 2.1, true)
			c.draw_line(blade[i - 1]["p"], blade[i]["p"],
				Color(1, 1, 1, 0.92 * t), wdt, true)
		var tip: Vector2 = blade[blade.size() - 1]["p"]
		c.draw_circle(tip, 7.0, Color(1, 1, 1, 0.95))
	# legend strip under the HUD (top strip y18-74 stays clear)
	var legend := Rect2(24, 88, W() - 48.0, 46)
	rrect(c, legend, 22, Color(0.05, 0.16, 0.11, 0.92),
		Color(1, 1, 1, 0.30), 2)
	_draw_fruit(c, {"p": Vector2(66, 111), "r": 19.0, "kind": 0,
		"unripe": false, "golden": false, "rot": 0.0, "id": 0})
	dtext(c, "slice ripe fruit", Vector2(196, 111), 26,
		Color(1, 1, 1, 0.97))
	_draw_fruit(c, {"p": Vector2(372, 111), "r": 19.0, "kind": 0,
		"unripe": true, "golden": false, "rot": 0.0, "id": 0})
	dtext(c, "green ✕ = leave it!", Vector2(530, 111), 26,
		Color(0.72, 0.95, 0.55))
	_draw_fruit(c, {"p": Vector2(704, 111), "r": 19.0, "kind": 0,
		"unripe": false, "golden": true, "rot": 0.0, "id": 0})
	dtext(c, "golden +3s", Vector2(830, 111), 26, accent())
	dtext(c, "chain x%d · best %d" % [_mult(), best_chain],
		Vector2(1086, 111), 26, accent2())
	# message pill (clear of the strike/combo popup columns)
	if msg_t > 0.0 and msg != "":
		rrect(c, Rect2(W() / 2.0 - 290.0, H() - 176.0, 580.0, 46.0),
			22, Color(0, 0, 0, 0.52))
		dtext(c, msg, Vector2(W() / 2.0, H() - 153.0), 24, accent())
	# bottom bars: target progress (left) + stall clock (right)
	var tbar := Rect2(40, H() - 32.0, 560.0, 24.0)
	rrect(c, tbar, 12, Color(0.05, 0.16, 0.11, 0.92),
		Color(1, 1, 1, 0.35), 2)
	var tfrac: float = clampf(float(score) / float(maxi(target_score, 1)),
		0.0, 1.0)
	if tfrac > 0.02:
		rrect(c, Rect2(tbar.position + Vector2(3, 3),
			Vector2((tbar.size.x - 6.0) * tfrac, tbar.size.y - 6.0)), 9,
			Color(0.92, 0.62, 0.14))
	rrect(c, Rect2(tbar.get_center() - Vector2(100, 11), Vector2(200, 22)),
		11, Color(0.04, 0.10, 0.07, 0.88))
	dtext(c, "Target %d/%d" % [score, target_score], tbar.get_center(),
		22, Color(1, 1, 1, 0.97))
	var cbar := Rect2(W() - 600.0, H() - 32.0, 560.0, 24.0)
	rrect(c, cbar, 12, Color(0.05, 0.16, 0.11, 0.92),
		Color(1, 1, 1, 0.35), 2)
	var cfrac: float = clampf(time_left / maxf(total_time, 1.0), 0.0, 1.0)
	if cfrac > 0.02:
		rrect(c, Rect2(cbar.position + Vector2(3, 3),
			Vector2((cbar.size.x - 6.0) * cfrac, cbar.size.y - 6.0)), 9,
			Color(0.30, 0.72, 0.52) if time_left > 10.0
			else Color(0.90, 0.38, 0.30))
	rrect(c, Rect2(cbar.get_center() - Vector2(80, 11), Vector2(160, 22)),
		11, Color(0.04, 0.10, 0.07, 0.88))
	dtext(c, "Time %ds" % int(ceil(time_left)), cbar.get_center(), 22,
		Color(1, 1, 1, 0.97))

func selftest_step(i: int) -> void:
	# Bot: every 3rd step, swing a simulated blade segment through
	# the best ripe fruit, choosing an angle that also catches other
	# ripe fruit and never crosses an unripe one. Paced so the
	# target cannot fall during the screenshot sequence.
	if i % 3 != 0:
		return
	var best: Dictionary = {}
	var best_y: float = 1e9
	for f in fruits:
		if bool(f["unripe"]):
			continue
		var p: Vector2 = f["p"]
		if p.y < 180.0 or p.y > H() - 90.0:
			continue
		if p.y < best_y:
			best_y = p.y
			best = f
	if best.is_empty():
		return
	var center: Vector2 = best["p"]
	var best_a := Vector2.ZERO
	var best_b := Vector2.ZERO
	var best_gain: int = -1
	for ang in [-1.1, -0.65, -0.3, 0.0, 0.3, 0.65, 1.1]:
		var dir := Vector2(cos(ang), sin(ang))
		var a: Vector2 = center - dir * 105.0
		var b: Vector2 = center + dir * 105.0
		var gain: int = 0
		var safe: bool = true
		for f in fruits:
			var d: float = _seg_dist(a, b, f["p"])
			if bool(f["unripe"]):
				if d <= float(f["r"]) + 18.0:
					safe = false
			elif d <= float(f["r"]) * 0.95:
				gain += 1
		if safe and gain > best_gain:
			best_gain = gain
			best_a = a
			best_b = b
	if best_gain < 1:
		return  # every line is guarded by unripe fruit; wait a beat
	press(best_a)
	drag(center, center - best_a)
	drag(best_b, best_b - center)
	release(best_b)

# Menu motif (extracted verbatim from core draw_menu_art, "fruitslice" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# stall backdrop, blade slash through a split melon,
	# ripe apple + orange, unripe green fruit with ✕ badge
	var fsr_panel := Rect2(center + Vector2(-198, -140), Vector2(396, 280))
	rrect(c, fsr_panel, 36, Color(0.07, 0.24, 0.17), Color(1.0, 0.81, 0.30, 0.55), 3)
	for fsr_k in 9:
		var fsr_aw: Color = Color(0.85, 0.32, 0.28) if fsr_k % 2 == 0 \
			else Color(0.96, 0.92, 0.84)
		c.draw_polygon(PackedVector2Array([
			center + Vector2(-198 + float(fsr_k) * 44.0, -140),
			center + Vector2(-154 + float(fsr_k) * 44.0, -140),
			center + Vector2(-162 + float(fsr_k) * 44.0, -106),
			center + Vector2(-190 + float(fsr_k) * 44.0, -106)]),
			PackedColorArray([fsr_aw]))
	# juice splat behind the melon
	var fsr_melon: Vector2 = center + Vector2(-18, 6) \
		+ Vector2(0, sin(time_alive * 2.2) * 5.0)
	c.draw_circle(fsr_melon, 92.0, Color(0.94, 0.30, 0.34, 0.22))
	for fsr_k2 in 6:
		var fsr_sa: float = float(fsr_k2) * 1.13 + 0.4
		c.draw_circle(fsr_melon + Vector2(cos(fsr_sa), sin(fsr_sa)) * 104.0,
			13.0, Color(0.94, 0.30, 0.34, 0.30))
	# two melon halves flying apart
	var fsr_sep: float = 30.0 + sin(time_alive * 2.2) * 7.0
	for fsr_sx in [-1.0, 1.0]:
		var fsr_hp: Vector2 = fsr_melon \
			+ Vector2(fsr_sx * fsr_sep, -fsr_sep * 0.45)
		var fsr_pts := PackedVector2Array()
		for fsr_k3 in 17:
			var fsr_a: float = -PI / 2.0 + fsr_sx * 0.5 \
				+ float(fsr_k3) / 16.0 * PI \
				+ (0.0 if fsr_sx > 0.0 else PI)
			fsr_pts.append(fsr_hp + Vector2(cos(fsr_a), sin(fsr_a)) * 72.0)
		c.draw_polygon(fsr_pts, PackedColorArray([Color(0.18, 0.58, 0.30)]))
		var fsr_inner := PackedVector2Array()
		for fsr_k4 in 17:
			var fsr_a2: float = -PI / 2.0 + fsr_sx * 0.5 \
				+ float(fsr_k4) / 16.0 * PI \
				+ (0.0 if fsr_sx > 0.0 else PI)
			fsr_inner.append(fsr_hp
				+ Vector2(cos(fsr_a2), sin(fsr_a2)) * 59.0)
		c.draw_polygon(fsr_inner, PackedColorArray([Color(0.94, 0.30, 0.34)]))
		for fsr_sd in 4:
			var fsr_sp: Vector2 = fsr_hp + Vector2(
				fsr_sx * (14.0 + float(fsr_sd % 2) * 22.0),
				-26.0 + float(fsr_sd) * 16.0)
			c.draw_circle(fsr_sp, 5.0, Color(0.22, 0.14, 0.12))
	# blade slash ribbon across the melon
	var fsr_b0: Vector2 = center + Vector2(-178, 84)
	var fsr_b1: Vector2 = center + Vector2(150, -88)
	for fsr_seg in 14:
		var fsr_t0: float = float(fsr_seg) / 14.0
		var fsr_t1: float = float(fsr_seg + 1) / 14.0
		var fsr_w: float = 2.0 + 13.0 * sin(fsr_t0 * PI)
		c.draw_line(fsr_b0.lerp(fsr_b1, fsr_t0),
			fsr_b0.lerp(fsr_b1, fsr_t1),
			Color(0.75, 0.95, 1.0, 0.35), fsr_w * 2.1, true)
		c.draw_line(fsr_b0.lerp(fsr_b1, fsr_t0),
			fsr_b0.lerp(fsr_b1, fsr_t1),
			Color(1, 1, 1, 0.95), fsr_w, true)
	c.draw_circle(fsr_b1, 8.0, Color(1, 1, 1))
	# ripe apple, lower left
	var fsr_apple: Vector2 = center + Vector2(-142, 82) \
		+ Vector2(0, sin(time_alive * 2.6 + 1.0) * 5.0)
	c.draw_circle(fsr_apple, 44.0, Color(0.88, 0.22, 0.20))
	c.draw_circle(fsr_apple + Vector2(-15, -16), 10.0,
		Color(1, 1, 1, 0.40))
	c.draw_line(fsr_apple + Vector2(0, -38), fsr_apple + Vector2(4, -54),
		Color(0.36, 0.24, 0.12), 6.0, true)
	c.draw_polygon(PackedVector2Array([
		fsr_apple + Vector2(4, -54), fsr_apple + Vector2(34, -64),
		fsr_apple + Vector2(38, -40), fsr_apple + Vector2(8, -42)]),
		PackedColorArray([Color(0.30, 0.66, 0.30)]))
	# ripe orange, upper left
	var fsr_orange: Vector2 = center + Vector2(-150, -52) \
		+ Vector2(0, sin(time_alive * 2.4 + 2.0) * 5.0)
	c.draw_circle(fsr_orange, 40.0, Color(0.97, 0.55, 0.12))
	for fsr_k5 in 7:
		var fsr_oa: float = float(fsr_k5) * 2.4
		c.draw_circle(fsr_orange + Vector2(cos(fsr_oa), sin(fsr_oa)) * 24.0,
			3.4, Color(0.80, 0.40, 0.06, 0.7))
	c.draw_circle(fsr_orange + Vector2(-13, -14), 9.0,
		Color(1, 1, 1, 0.40))
	c.draw_polygon(PackedVector2Array([
		fsr_orange + Vector2(0, -40), fsr_orange + Vector2(28, -52),
		fsr_orange + Vector2(30, -30), fsr_orange + Vector2(4, -30)]),
		PackedColorArray([Color(0.30, 0.66, 0.30)]))
	# unripe green fruit with ✕ badge, lower right — spare it
	var fsr_unripe: Vector2 = center + Vector2(140, 78) \
		+ Vector2(0, sin(time_alive * 2.5 + 3.0) * 5.0)
	for fsr_k6 in 12:
		var fsr_da: float = float(fsr_k6) * TAU / 12.0 + time_alive * 0.8
		c.draw_arc(fsr_unripe, 54.0, fsr_da, fsr_da + 0.30, 6,
			Color(0.85, 1.0, 0.70, 0.85), 4.0, true)
	c.draw_circle(fsr_unripe, 46.0, Color(0.55, 0.78, 0.42))
	c.draw_circle(fsr_unripe + Vector2(-15, -16), 10.0,
		Color(1, 1, 1, 0.38))
	c.draw_line(fsr_unripe + Vector2(0, -40),
		fsr_unripe + Vector2(4, -56), Color(0.36, 0.24, 0.12), 6.0, true)
	var fsr_badge: Vector2 = fsr_unripe + Vector2(30, -30)
	c.draw_circle(fsr_badge, 17.0, Color(1, 1, 1, 0.97))
	c.draw_arc(fsr_badge, 17.0, 0, TAU, 24, Color(0.30, 0.55, 0.24), 3.5, true)
	c.draw_line(fsr_badge + Vector2(-8, -8), fsr_badge + Vector2(8, 8),
		Color(0.82, 0.20, 0.18), 6.0, true)
	c.draw_line(fsr_badge + Vector2(8, -8), fsr_badge + Vector2(-8, 8),
		Color(0.82, 0.20, 0.18), 6.0, true)
	# golden sparkle, upper right
	var fsr_gold: Vector2 = center + Vector2(148, -64)
	c.draw_circle(fsr_gold, 30.0, Color(1.0, 0.78, 0.20))
	c.draw_circle(fsr_gold + Vector2(-10, -11), 7.0,
		Color(1, 1, 1, 0.5))
	for fsr_k7 in 4:
		var fsr_ga: float = time_alive * 2.0 + float(fsr_k7) * TAU / 4.0
		c.draw_polygon(star_points(fsr_gold
			+ Vector2(cos(fsr_ga), sin(fsr_ga)) * 44.0, 10, 4),
			PackedColorArray([accent()]))
