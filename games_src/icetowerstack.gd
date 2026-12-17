# Ice Tower Stack — one-tap stacker with a melting twist. Ice blocks
# melt from the bottom up: the lowest blocks thin fastest, so the whole
# tower sinks as you build, and uneven melt on the sunny side makes
# every layer creep and tilt until the tower leans. A block that melts
# through collapses into slush and the tower drops a storey. Perfect
# drops earn chill — three in a row trigger a cold snap that refreezes
# every block and pauses the melt. Reach the target height standing.
extends "res://scripts/core.gd"

var layers: Array = []       # {off, melt, side, tone, squash, seed}
var falling: Array = []      # {cx, y, melt, tone, vy, vx, rot}
var drips: Array = []        # {p, vy, life}
var flakes: Array = []       # ambient snowfall {p, v, r, ph}
var cur_off: float = -155.0
var cur_dir: float = 1.0
var speed: float = 340.0
var drop_anim: float = 0.0
var goal: int = 8
var hearts: int = 3
var streak: int = 0
var chill: int = 0           # perfect drops banked toward a cold snap
var cold_t: float = 0.0      # cold-snap seconds left (melt paused)
var drops_made: int = 0
var lean: float = 0.0
var cam_y: float = 0.0
var game_t: float = 0.0
var drip_timer: float = 0.3
var warned: bool = false
const BLOCK_W := 344.0
const BLOCK_H := 56.0
const TOPPLE_REL := 196.0
const TOPPLE_LEAN := 148.0
const MELT_GONE := 0.30
var tones: Array[Color] = [Color(0.55, 0.82, 0.97), Color(0.42, 0.74, 0.95),
	Color(0.66, 0.88, 0.99), Color(0.36, 0.68, 0.93), Color(0.60, 0.85, 0.96)]

func game_config() -> Dictionary:
	return {
		"title": "Ice Tower Stack",
		"subtitle": "Build fast. The base is melting.",
		"howto": "Tap anywhere to drop the sliding ice block onto the tower.\n\nThe tower melts from the bottom up. The lowest blocks thin fastest, so your tower keeps sinking — and the sunny side melts unevenly, making every layer creep and tilt until the whole tower leans. Aim your drops against the lean and watch the gauge.\n\nIf a block melts right through, it collapses into slush and the tower drops a storey. Land blocks dead centre to earn chill: three perfect drops trigger a cold snap that refreezes every block and pauses the melt.\n\nReach the target height with the tower still standing. Higher levels melt faster and ask for taller towers.",
		"hint": "Tap to drop — base ice melts!",
		"motif": "icetower",
		"has_levels": true,
		"bg_top": Color(0.06, 0.23, 0.36), "bg_bot": Color(0.03, 0.12, 0.20),
		"accent": Color(0.50, 0.83, 1.0), "accent2": Color(1.0, 0.82, 0.40),
		"panel": Color(0.04, 0.16, 0.26, 0.94),
	}

func _centre_x() -> float: return W() / 2.0
func _ground_y() -> float: return H() - 212.0

func _layer_h(lay: Dictionary) -> float:
	return BLOCK_H * (0.45 + 0.55 * float(lay["melt"]))

func _total_h() -> float:
	var s := 0.0
	for lay in layers:
		s += _layer_h(lay)
	return s

func _layer_top_y(index: int) -> float:
	var s := 0.0
	for i in index + 1:
		s += _layer_h(layers[i])
	return _ground_y() - s + cam_y

func _landing_y() -> float:
	return _ground_y() - _total_h() - BLOCK_H + cam_y

func _top_off() -> float:
	if layers.is_empty():
		return 0.0
	return float(layers[layers.size() - 1]["off"])

func _msg_y() -> float:
	return clampf(_landing_y() - 118.0, 292.0, 920.0)

func reset_game() -> void:
	goal = mini(7 + level, 18)
	layers.clear()
	# the tower starts on two blocks that are already melting
	layers.append({"off": -6.0, "melt": 0.80, "side": 0.85,
		"tone": 1, "squash": 0.0, "seed": 3})
	layers.append({"off": 5.0, "melt": 0.90, "side": 0.60,
		"tone": 0, "squash": 0.0, "seed": 7})
	hearts = 3
	streak = 0
	chill = 0
	cold_t = 0.0
	drops_made = 0
	lean = 0.0
	cam_y = 0.0
	game_t = 0.0
	drop_anim = 0.0
	drip_timer = 0.3
	warned = false
	falling.clear()
	drips.clear()
	flakes.clear()
	for i in 46:
		flakes.append({"p": Vector2(rng.randf() * W(), rng.randf() * H()),
			"v": rng.randf_range(34.0, 86.0), "r": rng.randf_range(2.0, 5.0),
			"ph": rng.randf() * TAU})
	_spawn_next()

func _spawn_next() -> void:
	speed = minf(320.0 + float(layers.size()) * 14.0 \
		+ float(level - 1) * 22.0, 720.0)
	cur_dir = 1.0 if rng.randf() < 0.5 else -1.0
	cur_off = -155.0 * cur_dir

func press(_pos: Vector2) -> void:
	if drop_anim > 0.0:
		return
	drop_anim = 0.0001
	sfx("tap", 0.95)

func _resolve_drop() -> void:
	drops_made += 1
	var rel := cur_off - _top_off()
	var land_cx := _centre_x() + cur_off
	var land_y := _landing_y()
	if absf(rel) > 205.0:
		falling.append({"cx": land_cx, "y": land_y + BLOCK_H / 2.0,
			"melt": 1.0, "tone": drops_made % tones.size(),
			"vy": 40.0, "vx": signf(rel) * 110.0, "rot": 0.0})
		hearts -= 1
		streak = 0
		do_shake(10.0)
		sfx("fail", 0.85)
		buzz(70)
		if hearts <= 0:
			game_over(false, "Three blocks lost to the lake at %d of %d high." \
				% [layers.size(), goal])
			return
		popup(Vector2(W() / 2.0, _msg_y()),
			"Splash! %d hearts left" % hearts, Color(1.0, 0.55, 0.45))
		_spawn_next()
		return
	var side := rng.randf_range(0.45, 1.0)
	if rng.randf() < 0.22:
		side = -side
	layers.append({"off": cur_off, "melt": 1.0, "side": side,
		"tone": drops_made % tones.size(), "squash": 0.65,
		"seed": rng.randi_range(0, 40)})
	# the landing jars the melting layers below
	for i in layers.size() - 1:
		var lay: Dictionary = layers[i]
		lay["squash"] = maxf(float(lay["squash"]), 0.30)
	var perfect := absf(rel) <= 16.0
	if perfect:
		streak += 1
		chill += 1
		add_score(60 + streak * 20, Vector2(land_cx, land_y - 18.0), accent())
		burst(Vector2(land_cx, land_y + 14.0), Color(0.85, 0.96, 1.0), 22, 290.0)
		sfx("merge", 0.95 + float(streak) * 0.05)
		buzz(24)
		if chill >= 3:
			chill = 0
			cold_t = 6.0
			for lay2 in layers:
				lay2["melt"] = minf(1.0, float(lay2["melt"]) + 0.35)
			add_score(150)
			popup(Vector2(W() / 2.0, _msg_y()),
				"Perfect! COLD SNAP — refrozen!", accent2())
			burst(Vector2(_centre_x(), land_y + 60.0), accent(), 34, 380.0)
			sfx("levelup", 1.1)
		else:
			popup(Vector2(W() / 2.0, _msg_y()),
				"Perfect! Chill %d/3" % chill, accent())
	else:
		streak = 0
		add_score(25 + layers.size() * 2, Vector2(land_cx, land_y - 18.0),
			Color.WHITE)
		sfx("hit", 1.1)
		buzz(14)
	for sx in [-0.40, 0.38]:
		drips.append({"p": Vector2(land_cx + sx * BLOCK_W, land_y + 40.0),
			"vy": rng.randf_range(30.0, 80.0), "life": rng.randf_range(0.5, 1.0)})
	if layers.size() >= goal:
		var melt_sum := 0.0
		for lay3 in layers:
			melt_sum += float(lay3["melt"])
		add_score(hearts * 100 + int(melt_sum / float(layers.size()) * 200.0))
		game_over(true, "A %d-block ice tower, still standing. Winter wins!" \
			% layers.size())
		return
	_spawn_next()

func _topple() -> void:
	for i in layers.size():
		var lay: Dictionary = layers[i]
		falling.append({"cx": _centre_x() + float(lay["off"]),
			"y": _layer_top_y(i) + _layer_h(lay) / 2.0,
			"melt": float(lay["melt"]), "tone": int(lay["tone"]),
			"vy": -30.0 - float(i) * 24.0,
			"vx": signf(lean if lean != 0.0 else 1.0) * (60.0 + float(i) * 38.0),
			"rot": 0.0})
	layers.clear()
	do_shake(14.0)
	sfx("fail", 0.7)
	buzz(110)
	game_over(false, "The melt leaned it too far — the tower toppled.")

func _collapse(index: int) -> void:
	var lay: Dictionary = layers[index]
	var cx := _centre_x() + float(lay["off"])
	var cy := _layer_top_y(index) + _layer_h(lay) / 2.0
	burst(Vector2(cx, cy), Color(0.65, 0.88, 1.0), 30, 330.0)
	burst(Vector2(cx, cy), Color(1, 1, 1), 14, 220.0)
	layers.remove_at(index)
	do_shake(9.0)
	sfx("pop", 0.6)
	buzz(55)
	popup(Vector2(W() / 2.0, _msg_y()),
		"A block melted through!", Color(1.0, 0.62, 0.42))
	if layers.is_empty():
		game_over(false, "Every block melted into the lake.")

func tick_game(delta: float) -> void:
	game_t += delta
	cold_t = maxf(0.0, cold_t - delta)
	if drop_anim > 0.0:
		drop_anim += delta / 0.16
		if drop_anim >= 1.0:
			drop_anim = 0.0
			_resolve_drop()
			if state != ST_PLAYING:
				return
	else:
		cur_off += speed * cur_dir * delta
		if cur_off < -158.0:
			cur_off = -158.0
			cur_dir = 1.0
		if cur_off > 158.0:
			cur_off = 158.0
			cur_dir = -1.0
	# melting: bottom blocks thin fastest, faster as the tower grows
	var n := layers.size()
	# cap melt growth (Pass 10)
	var base_rate := (0.006 + float(mini(level, 12)) * 0.0012 \
		+ float(n) * 0.0004) * (0.05 if cold_t > 0.0 else 1.0)
	var gone := -1
	for i in n:
		var lay: Dictionary = layers[i]
		var depth := lerpf(1.7, 0.45, float(i) / float(maxi(n - 1, 1)))
		var dm := base_rate * depth * delta
		lay["melt"] = float(lay["melt"]) - dm
		# uneven melt: the layer creeps toward its sunny side
		var creep := float(lay["side"]) * dm * 58.0
		if i == 0:
			creep *= 0.45
		lay["off"] = float(lay["off"]) + creep
		lay["squash"] = move_toward(float(lay["squash"]), 0.0, delta * 3.6)
		if float(lay["melt"]) <= MELT_GONE and gone < 0:
			gone = i
	if gone >= 0:
		_collapse(gone)
		if state != ST_PLAYING:
			return
		n = layers.size()
	# lean = height-weighted offset plus melt tilt
	var wsum := 0.0
	var osum := 0.0
	for i in layers.size():
		var lay2: Dictionary = layers[i]
		var wt := float(i + 1)
		var tilt := float(lay2["side"]) * (1.0 - float(lay2["melt"])) * 0.09
		wsum += wt
		osum += (float(lay2["off"]) + tilt * 260.0) * wt
	lean = osum / wsum if wsum > 0.0 else 0.0
	if absf(lean) > 104.0 and not warned:
		warned = true
		popup(Vector2(W() / 2.0, _msg_y()),
			"It's leaning — drop against it!", Color(1.0, 0.55, 0.45))
		sfx("pop", 0.7)
		buzz(45)
	elif absf(lean) < 66.0:
		warned = false
	if n >= 2:
		var toppled := absf(lean) > TOPPLE_LEAN
		for i in range(1, n):
			if absf(float(layers[i]["off"]) \
					- float(layers[i - 1]["off"])) > TOPPLE_REL:
				toppled = true
		if toppled:
			_topple()
			return
	var target_cam := maxf(0.0, 372.0 - (_ground_y() - _total_h()))
	cam_y = lerpf(cam_y, target_cam, minf(1.0, delta * 4.5))
	# meltwater drips off the lowest, wettest blocks
	drip_timer -= delta
	if drip_timer <= 0.0 and n >= 1 and cold_t <= 0.0:
		drip_timer = rng.randf_range(0.22, 0.55)
		var li := rng.randi_range(0, mini(2, n - 1))
		var lay3: Dictionary = layers[li]
		var hw := BLOCK_W * (0.80 + 0.20 * float(lay3["melt"])) * 0.5
		drips.append({"p": Vector2(_centre_x() + float(lay3["off"]) \
			+ rng.randf_range(-hw, hw) * 0.9,
			_layer_top_y(li) + _layer_h(lay3) - 4.0),
			"vy": rng.randf_range(20.0, 60.0),
			"life": rng.randf_range(0.6, 1.2)})
	var di := drips.size() - 1
	while di >= 0:
		var d: Dictionary = drips[di]
		d["vy"] = float(d["vy"]) + 900.0 * delta
		d["p"] = (d["p"] as Vector2) + Vector2(0, float(d["vy"]) * delta)
		d["life"] = float(d["life"]) - delta
		if float(d["life"]) <= 0.0 or (d["p"] as Vector2).y > H() + 30.0:
			drips.remove_at(di)
		di -= 1
	for fl in flakes:
		var p: Vector2 = fl["p"]
		p.y += float(fl["v"]) * delta * (1.6 if cold_t > 0.0 else 1.0)
		p.x += sin(game_t * 1.6 + float(fl["ph"])) * 22.0 * delta
		if p.y > H() + 8.0:
			p.y = -8.0
			p.x = rng.randf() * W()
		fl["p"] = p
	var fi := falling.size() - 1
	while fi >= 0:
		var f: Dictionary = falling[fi]
		f["vy"] = float(f["vy"]) + 1500.0 * delta
		f["y"] = float(f["y"]) + float(f["vy"]) * delta
		f["cx"] = float(f["cx"]) + float(f["vx"]) * delta
		f["rot"] = float(f["rot"]) + signf(float(f["vx"])) * delta * 1.5
		if float(f["y"]) > H() + 90.0:
			falling.remove_at(fi)
		fi -= 1

func hud_text() -> String:
	return "Ice %d/%d ♥%d" % [layers.size(), goal, hearts]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_block(c: Control, cx: float, cy: float, melt: float, tone: int,
		squash: float, seed_v: int) -> void:
	var base: Color = tones[tone % tones.size()]
	# melted blocks are shorter, narrower and deeper blue
	var wet := 1.0 - melt
	var h := BLOCK_H * (0.45 + 0.55 * melt) * (1.0 - squash * 0.22)
	var w := BLOCK_W * (0.80 + 0.20 * melt) * (1.0 + squash * 0.06)
	var body := base.lerp(Color(0.16, 0.48, 0.78), wet * 0.55)
	rrect(c, Rect2(cx - w / 2.0, cy - h / 2.0, w, h), 12, body,
		Color(0.10, 0.34, 0.58, 0.85), 3)
	# snowy top face
	rrect(c, Rect2(cx - w / 2.0 + 4.0, cy - h / 2.0 + 3.0, w - 8.0,
		maxf(8.0, h * 0.30)), 9, Color(0.93, 0.98, 1.0, 0.95))
	# facet lines inside the ice
	for k in 4:
		var fx := cx - w * 0.36 + float(k) * w * 0.24 \
			+ float((seed_v + k * 7) % 5) * 4.0
		c.draw_line(Vector2(fx, cy - h * 0.28),
			Vector2(fx + 14.0, cy + h * 0.34),
			Color(1, 1, 1, 0.35), 3.0, true)
	# cracks grow as the block melts
	if wet > 0.18:
		var crack_col := Color(0.08, 0.30, 0.52, 0.75)
		var n_crack := 1 + int(wet * 3.0)
		for k in n_crack:
			var sx := cx + (float((seed_v * 3 + k * 11) % 7) - 3.0) * w * 0.11
			var pts := PackedVector2Array()
			for s in 4:
				pts.append(Vector2(sx + float((seed_v + k + s * 5) % 3 - 1) * 9.0,
					cy - h * 0.30 + float(s) * h * 0.22))
			c.draw_polyline(pts, crack_col, 2.5, true)
	# icicles and a wet sheen along the melting underside
	if wet > 0.08:
		for k in 5:
			var ix := cx - w * 0.38 + float(k) * w * 0.19
			var il := 5.0 + wet * 15.0 + float((seed_v + k * 3) % 4) * 2.5
			c.draw_polygon(PackedVector2Array([
				Vector2(ix - 5.0, cy + h / 2.0 - 2.0),
				Vector2(ix + 5.0, cy + h / 2.0 - 2.0),
				Vector2(ix, cy + h / 2.0 + il)]),
				PackedColorArray([Color(0.80, 0.94, 1.0, 0.9)]))
		rrect(c, Rect2(cx - w / 2.0 + 6.0, cy + h / 2.0 - 9.0, w - 12.0, 7.0),
			3, Color(0.30, 0.66, 0.95, 0.55 + wet * 0.35))
	c.draw_circle(Vector2(cx - w * 0.30, cy - h * 0.18), 6.0,
		Color(1, 1, 1, 0.75))

func _draw_scene(c: Control) -> void:
	var w := W()
	var h := H()
	# aurora ribbons
	for band in 3:
		var pts := PackedVector2Array()
		for s in 25:
			var t := float(s) / 24.0
			pts.append(Vector2(t * w, 210.0 + float(band) * 44.0 \
				+ sin(t * 7.0 + time_alive * 0.7 + float(band) * 1.8) * 26.0))
		var acol := Color(0.35, 0.95, 0.65, 0.16 - float(band) * 0.04)
		if cold_t > 0.0:
			acol.a += 0.14
		c.draw_polyline(pts, acol, 30.0 - float(band) * 7.0, true)
	# low winter sun, the melt culprit, right side
	var sun := Vector2(w - 104.0, 330.0 + cam_y * 0.25)
	c.draw_circle(sun, 74.0, Color(1.0, 0.72, 0.32, 0.22))
	c.draw_circle(sun, 48.0, Color(1.0, 0.80, 0.42, 0.95))
	for k in 8:
		var a := float(k) * TAU / 8.0 + time_alive * 0.15
		c.draw_line(sun + Vector2(cos(a), sin(a)) * 58.0,
			sun + Vector2(cos(a), sin(a)) * 76.0,
			Color(1.0, 0.80, 0.42, 0.65), 6.0, true)
	# moon, left
	c.draw_circle(Vector2(88, 318.0 + cam_y * 0.25), 34.0,
		Color(0.92, 0.96, 1.0, 0.92))
	c.draw_circle(Vector2(104, 306.0 + cam_y * 0.25), 30.0, bg_top())
	# distant snowy mountains (parallax)
	var my := 1030.0 + cam_y * 0.35
	for spec in [[-40.0, 330.0], [210.0, 430.0], [470.0, 360.0]]:
		var mx := float(spec[0])
		var mh := float(spec[1])
		c.draw_polygon(PackedVector2Array([
			Vector2(mx, my), Vector2(mx + 190.0, my - mh),
			Vector2(mx + 380.0, my)]),
			PackedColorArray([Color(0.13, 0.30, 0.46, 0.9)]))
		c.draw_polygon(PackedVector2Array([
			Vector2(mx + 138.0, my - mh * 0.72), Vector2(mx + 190.0, my - mh),
			Vector2(mx + 242.0, my - mh * 0.72),
			Vector2(mx + 214.0, my - mh * 0.80),
			Vector2(mx + 190.0, my - mh * 0.70),
			Vector2(mx + 164.0, my - mh * 0.80)]),
			PackedColorArray([Color(0.90, 0.96, 1.0, 0.95)]))
	# pine trees flanking the lake
	var gy := _ground_y() + cam_y
	for spec2 in [[52.0, 1.0], [116.0, 0.72], [w - 58.0, 0.92], [w - 124.0, 0.66]]:
		var tx := float(spec2[0])
		var ts := float(spec2[1])
		if gy > h + 160.0:
			continue
		c.draw_rect(Rect2(tx - 7.0 * ts, gy - 34.0 * ts, 14.0 * ts, 40.0 * ts),
			Color(0.32, 0.20, 0.12))
		for tier in 3:
			var tw := (86.0 - float(tier) * 20.0) * ts
			var ty := gy - 30.0 * ts - float(tier) * 52.0 * ts
			c.draw_polygon(PackedVector2Array([
				Vector2(tx - tw / 2.0, ty), Vector2(tx + tw / 2.0, ty),
				Vector2(tx, ty - 78.0 * ts)]),
				PackedColorArray([Color(0.10, 0.36, 0.30)]))
			c.draw_polygon(PackedVector2Array([
				Vector2(tx - tw * 0.30, ty - 40.0 * ts),
				Vector2(tx + tw * 0.30, ty - 40.0 * ts),
				Vector2(tx, ty - 78.0 * ts)]),
				PackedColorArray([Color(0.90, 0.96, 1.0, 0.85)]))
	# frozen lake with a growing melt puddle under the tower
	if gy < h + 60.0:
		c.draw_rect(Rect2(0, gy, w, h - gy + 60.0), Color(0.62, 0.82, 0.95))
		c.draw_rect(Rect2(0, gy, w, 12), Color(0.92, 0.97, 1.0))
		for i in 6:
			var ly := gy + 44.0 + float(i) * 30.0
			c.draw_line(Vector2(30.0 + float(i % 3) * 70.0, ly),
				Vector2(190.0 + float(i % 3) * 70.0, ly),
				Color(1, 1, 1, 0.45), 4.0, true)
			c.draw_line(Vector2(w - 220.0 + float(i % 2) * 60.0, ly + 12.0),
				Vector2(w - 60.0, ly + 12.0), Color(1, 1, 1, 0.40), 4.0, true)
		var wet_sum := 0.0
		for lay in layers:
			wet_sum += 1.0 - float(lay["melt"])
		var puddle := 120.0 + wet_sum * 46.0
		_ellipse(c, Vector2(_centre_x(), gy + 26.0), puddle, 20.0,
			Color(0.20, 0.55, 0.85, 0.75))
		_ellipse(c, Vector2(_centre_x() - puddle * 0.3, gy + 20.0),
			puddle * 0.4, 8.0, Color(0.75, 0.92, 1.0, 0.65))
		# igloo, left; a penguin watches the tower, right
		var ig := Vector2(92.0, gy + 6.0)
		var dome := PackedVector2Array()
		for s in 17:
			var a2 := PI * float(s) / 16.0
			dome.append(ig + Vector2(cos(a2) * 74.0, -sin(a2) * 58.0))
		c.draw_polygon(dome, PackedColorArray([Color(0.90, 0.95, 1.0)]))
		for s in 4:
			var bx := ig.x - 54.0 + float(s) * 36.0
			c.draw_line(Vector2(bx, ig.y - 6.0), Vector2(bx, ig.y - 34.0),
				Color(0.62, 0.78, 0.92), 3.5, true)
		c.draw_arc(ig + Vector2(0, -4), 58.0, PI, TAU, 24,
			Color(0.62, 0.78, 0.92), 3.5, true)
		rrect(c, Rect2(ig.x + 26.0, ig.y - 34.0, 34.0, 34.0), 14,
			Color(0.10, 0.24, 0.40))
		var pg := Vector2(w - 92.0, gy - 6.0)
		var hop := absf(sin(time_alive * 3.0)) * 5.0
		_ellipse(c, pg + Vector2(0, -34.0 - hop), 30.0, 40.0,
			Color(0.13, 0.17, 0.26))
		_ellipse(c, pg + Vector2(0, -26.0 - hop), 19.0, 28.0,
			Color(0.96, 0.98, 1.0))
		c.draw_circle(pg + Vector2(-10, -58.0 - hop), 5.0, Color(0.08, 0.10, 0.14))
		c.draw_circle(pg + Vector2(10, -58.0 - hop), 5.0, Color(0.08, 0.10, 0.14))
		c.draw_polygon(PackedVector2Array([
			pg + Vector2(-8, -50.0 - hop), pg + Vector2(8, -50.0 - hop),
			pg + Vector2(0, -40.0 - hop)]),
			PackedColorArray([Color(0.98, 0.62, 0.18)]))
		var flap := sin(time_alive * 6.0) * 10.0
		c.draw_line(pg + Vector2(-28, -44.0 - hop),
			pg + Vector2(-46, -24.0 - hop + flap), Color(0.13, 0.17, 0.26), 11.0, true)
		c.draw_line(pg + Vector2(28, -44.0 - hop),
			pg + Vector2(46, -24.0 - hop - flap), Color(0.13, 0.17, 0.26), 11.0, true)
		_ellipse(c, pg + Vector2(-15, 2), 15.0, 6.0, Color(0.98, 0.62, 0.18))
		_ellipse(c, pg + Vector2(15, 2), 15.0, 6.0, Color(0.98, 0.62, 0.18))
		# red scarf
		rrect(c, Rect2(pg.x - 24.0, pg.y - 48.0 - hop, 48.0, 12.0), 6,
			Color(0.88, 0.26, 0.28))
		rrect(c, Rect2(pg.x + 12.0, pg.y - 40.0 - hop, 13.0, 30.0), 6,
			Color(0.88, 0.26, 0.28))
	# snowfall over everything
	for fl in flakes:
		c.draw_circle(fl["p"], float(fl["r"]), Color(1, 1, 1, 0.75))

func _draw_panel(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 98, w - 56, 92), 24, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	dtext(c, "LEAN", Vector2(94, 128), 27, ink())
	var gx := 152.0
	var gw := 336.0
	var gy := 116.0
	rrect(c, Rect2(gx, gy, gw, 24), 12, Color(0.85, 0.30, 0.28))
	rrect(c, Rect2(gx + gw * 0.18, gy, gw * 0.64, 24), 12,
		Color(0.98, 0.72, 0.25))
	rrect(c, Rect2(gx + gw * 0.36, gy, gw * 0.28, 24), 12,
		Color(0.35, 0.85, 0.45))
	var frac := clampf(lean / TOPPLE_LEAN, -1.0, 1.0)
	var nx := gx + gw * (0.5 + frac * 0.5)
	c.draw_polygon(PackedVector2Array([Vector2(nx - 11, gy - 6),
		Vector2(nx + 11, gy - 6), Vector2(nx, gy + 10)]),
		PackedColorArray([Color.WHITE]))
	c.draw_line(Vector2(nx, gy + 4), Vector2(nx, gy + 22), Color.WHITE, 5.0, true)
	for i in 3:
		var hp := Vector2(548.0 + float(i) * 46.0, 128.0)
		var hcol := Color(0.95, 0.36, 0.42) if i < hearts \
			else Color(1, 1, 1, 0.22)
		c.draw_polygon(heart_points(hp, 17.0), PackedColorArray([hcol]))
	# second row: base-block melt bar + chill snowflakes / cold snap
	var base_melt := 1.0
	if not layers.is_empty():
		base_melt = float(layers[0]["melt"])
	dtext(c, "Base ice", Vector2(92, 166), 25, ink())
	rrect(c, Rect2(gx, 156, gw, 16), 8, Color(0, 0, 0, 0.45))
	var melt_frac := clampf((base_melt - MELT_GONE) / (1.0 - MELT_GONE),
		0.0, 1.0)
	if melt_frac > 0.01:
		var bar_col := accent()
		if melt_frac < 0.30:
			bar_col = Color(0.95, 0.40, 0.32)
		elif melt_frac < 0.55:
			bar_col = Color(0.98, 0.72, 0.25)
		rrect(c, Rect2(gx, 156, gw * melt_frac, 16), 8, bar_col)
	if cold_t > 0.0:
		dtext(c, "COLD SNAP %ds" % int(ceil(cold_t)), Vector2(588, 166), 25,
			accent2())
	else:
		dtext(c, "Chill", Vector2(534, 166), 26, ink())
		for i in 3:
			var sp := Vector2(592.0 + float(i) * 38.0, 164.0)
			var scol := accent() if i < chill else Color(1, 1, 1, 0.22)
			for k in 3:
				var a := float(k) * PI / 3.0
				c.draw_line(sp - Vector2(cos(a), sin(a)) * 13.0,
					sp + Vector2(cos(a), sin(a)) * 13.0, scol, 4.5, true)

func draw_game(c: Control) -> void:
	_draw_scene(c)
	_draw_panel(c)
	# tower, each layer tilted by its uneven melt
	for i in layers.size():
		var lay: Dictionary = layers[i]
		var top_y := _layer_top_y(i)
		var lh := _layer_h(lay)
		if top_y > H() + 70.0 or top_y < -90.0:
			continue
		var cx := _centre_x() + float(lay["off"])
		var tilt := float(lay["side"]) * (1.0 - float(lay["melt"])) * 0.09
		c.draw_set_transform(Vector2(cx, top_y + lh / 2.0), tilt, Vector2.ONE)
		_draw_block(c, 0.0, 0.0, float(lay["melt"]), int(lay["tone"]),
			float(lay["squash"]), int(lay["seed"]))
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# goal flag on the summit once the tower is tall
	if layers.size() >= 3:
		var top_cx := _centre_x() + _top_off()
		var top_y2 := _layer_top_y(layers.size() - 1)
		c.draw_line(Vector2(top_cx + 120.0, top_y2 + 6.0),
			Vector2(top_cx + 120.0, top_y2 - 64.0), Color(0.45, 0.30, 0.16), 6.0, true)
		var wave := sin(time_alive * 7.0) * 5.0
		c.draw_polygon(PackedVector2Array([
			Vector2(top_cx + 120.0, top_y2 - 64.0),
			Vector2(top_cx + 176.0, top_y2 - 52.0 + wave),
			Vector2(top_cx + 120.0, top_y2 - 38.0)]),
			PackedColorArray([Color(0.88, 0.26, 0.28)]))
	# meltwater drips
	for d in drips:
		var p: Vector2 = d["p"]
		c.draw_circle(p, 5.5, Color(0.55, 0.85, 1.0, 0.9))
		c.draw_line(p + Vector2(0, -15), p, Color(0.55, 0.85, 1.0, 0.5), 4.5, true)
	# sliding / dropping block + landing guides
	if state == ST_PLAYING:
		var land_y := _landing_y()
		var piece_y := land_y - 104.0 + sin(time_alive * 5.0) * 3.0
		if drop_anim > 0.0:
			piece_y = lerpf(land_y - 104.0, land_y, clampf(drop_anim, 0.0, 1.0))
		var pcx := _centre_x() + cur_off
		var top_cx2 := _centre_x() + _top_off()
		var guide_col := Color(1, 1, 1, 0.38)
		if absf(cur_off - _top_off()) <= 16.0:
			guide_col = Color(0.45, 1.0, 0.55, 0.85)
		c.draw_line(Vector2(top_cx2 - BLOCK_W / 2.0, land_y + BLOCK_H + 4.0),
			Vector2(top_cx2 - BLOCK_W / 2.0, piece_y - 4.0), guide_col, 2.5, true)
		c.draw_line(Vector2(top_cx2 + BLOCK_W / 2.0, land_y + BLOCK_H + 4.0),
			Vector2(top_cx2 + BLOCK_W / 2.0, piece_y - 4.0), guide_col, 2.5, true)
		_ellipse(c, Vector2(pcx, land_y + BLOCK_H + 8.0), BLOCK_W * 0.42, 12,
			Color(0, 0, 0, 0.20))
		_draw_block(c, pcx, piece_y + BLOCK_H / 2.0, 1.0,
			drops_made % tones.size(), 0.0, drops_made * 3)
		if cold_t > 0.0:
			dtext(c, "COLD SNAP", Vector2(pcx, piece_y - 30.0), 27, accent2())
	# falling blocks (rotation resets the shake transform)
	for f in falling:
		c.draw_set_transform(Vector2(float(f["cx"]), float(f["y"])),
			float(f["rot"]), Vector2.ONE)
		_draw_block(c, 0.0, 0.0, float(f["melt"]), int(f["tone"]), 0.0, 5)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	var bob := sin(time_alive * 1.9) * 6.0
	c.draw_circle(center + Vector2(0, 8), 156.0, Color(accent(), 0.15))
	c.draw_circle(center + Vector2(0, 8), 124.0, Color(1, 1, 1, 0.10))
	# sun melting the tower from the right
	var sun := center + Vector2(186, -76 + bob)
	c.draw_circle(sun, 46.0, Color(1.0, 0.72, 0.32, 0.25))
	c.draw_circle(sun, 30.0, Color(1.0, 0.80, 0.42))
	for k in 8:
		var a := float(k) * TAU / 8.0 + time_alive * 0.4
		c.draw_line(sun + Vector2(cos(a), sin(a)) * 38.0,
			sun + Vector2(cos(a), sin(a)) * 50.0,
			Color(1.0, 0.80, 0.42, 0.8), 6.0, true)
	# leaning stack: thin melted base, fresh blocks above
	var specs := [[0.52, -4.0, 1], [0.72, 6.0, 0], [0.92, 18.0, 2],
		[1.0, 34.0, 3]]
	var y := center.y + 118.0 + bob
	for spec in specs:
		var melt_v := float(spec[0])
		var lh := BLOCK_H * (0.45 + 0.55 * melt_v)
		y -= lh
		var tilt := (1.0 - melt_v) * 0.09
		c.draw_set_transform(Vector2(center.x + float(spec[1]) - 16.0,
			y + lh / 2.0), tilt, Vector2.ONE)
		_draw_block(c, 0.0, 0.0, melt_v, int(spec[2]), 0.0, int(spec[2]) * 4)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# summit flag
	var flag_base := Vector2(center.x + 96.0, y + 8.0)
	c.draw_line(flag_base, flag_base + Vector2(0, -66),
		Color(0.45, 0.30, 0.16), 6.0, true)
	c.draw_polygon(PackedVector2Array([flag_base + Vector2(0, -66),
		flag_base + Vector2(58, -54 + sin(time_alive * 7.0) * 5.0),
		flag_base + Vector2(0, -40)]),
		PackedColorArray([Color(0.88, 0.26, 0.28)]))
	# melt puddle + drips + snow ground
	_ellipse(c, center + Vector2(0, 132 + bob), 196, 26,
		Color(0.90, 0.96, 1.0))
	_ellipse(c, center + Vector2(-6, 126 + bob), 138, 17,
		Color(0.20, 0.55, 0.85, 0.8))
	for k in 3:
		var dx := center.x - 90.0 + float(k) * 86.0
		var dy := center.y + 66.0 + bob \
			+ fmod(time_alive * 52.0 + float(k) * 31.0, 54.0)
		c.draw_circle(Vector2(dx, dy), 6.0, Color(0.55, 0.85, 1.0, 0.9))
	for k in 7:
		var sp := center + Vector2(-170.0 + float(k) * 54.0,
			-120.0 + float(k % 3) * 40.0 + sin(time_alive * 2.0 \
			+ float(k)) * 8.0 + bob)
		for j in 3:
			var a2 := float(j) * PI / 3.0
			c.draw_line(sp - Vector2(cos(a2), sin(a2)) * 11.0,
				sp + Vector2(cos(a2), sin(a2)) * 11.0,
				Color(1, 1, 1, 0.85), 4.0, true)
	c.draw_polygon(star_points(center + Vector2(-164, -70 + bob), 19, 9),
		PackedColorArray([accent2()]))

func selftest_step(_i: int) -> void:
	if drop_anim > 0.0:
		return
	# aim against the lean, with a deliberate offset now and then so the
	# creep and tilt show; perfects bank chill toward a cold snap
	var offsets := [0.0, 34.0, 0.0, -30.0, 0.0, 26.0, 0.0, -24.0, 0.0, 20.0]
	var target := clampf(-lean * 0.7 + _top_off() * 0.3, -70.0, 70.0)
	target += float(offsets[drops_made % offsets.size()])
	if absf(cur_off - target) <= 18.0:
		press(Vector2(W() / 2.0, H() / 2.0))
