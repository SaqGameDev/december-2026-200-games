# Pancake Stack Panic — one-tap stacker with a syrup twist. Pancakes are
# never trimmed: they land full-width, then keep sliding and wobbling on
# the syrup, so the whole stack leans. Aim drops against the lean. Every
# fourth piece is a butter pat — land it well and its grip damps the
# sliding for a few seconds. Slide speed rises with height and level.
extends "res://scripts/core.gd"

var layers: Array = []       # {off, vel, kind, tone, wob, squash, sp}
var falling: Array = []      # {cx, y, w, kind, tone, vy, vx, rot}
var drips: Array = []        # {p, vy, life}
var cur_off: float = -150.0  # sliding piece centre offset from plate centre
var cur_dir: float = 1.0
var cur_butter: bool = false
var speed: float = 350.0
var drop_anim: float = 0.0   # 0 idle, >0 falling into place
var cakes: int = 0
var goal: int = 9
var berries: int = 3
var streak: int = 0
var drops_made: int = 0
var grip: float = 0.0        # butter-grip seconds left (damps sliding)
var lean: float = 0.0
var cam_y: float = 0.0
var game_t: float = 0.0
var drip_timer: float = 0.4
var warned: bool = false
const CAKE_W := 372.0
const CAKE_H := 58.0
const BUTTER_W := 156.0
const TOPPLE_REL := 185.0
const TOPPLE_LEAN := 165.0
var tones: Array[Color] = [Color(0.96, 0.72, 0.38), Color(0.93, 0.64, 0.30),
	Color(0.98, 0.78, 0.45), Color(0.90, 0.60, 0.27), Color(0.95, 0.68, 0.34)]

func game_config() -> Dictionary:
	return {
		"title": "Pancake Stack Panic",
		"subtitle": "Syrup makes everything slide.",
		"howto": "Tap anywhere to drop the sliding pancake onto the stack.\n\nNothing is trimmed — but every pancake keeps sliding and wobbling on the syrup, so the stack leans further with each layer. Aim your drops against the lean, and watch the lean gauge: slide too far and the whole stack topples.\n\nEvery fourth piece is a butter pat. Land it near the middle and its grip calms the sliding for a few seconds. Miss the stack completely and you lose a berry — three splats ends breakfast.\n\nReach the target stack to complete the level. Taller stacks slide faster.",
		"hint": "Tap to drop — aim against the lean",
		"motif": "pancake",
		"has_levels": true,
		"bg_top": Color(0.55, 0.29, 0.18), "bg_bot": Color(0.29, 0.14, 0.09),
		"accent": Color(0.97, 0.79, 0.29), "accent2": Color(0.90, 0.28, 0.30),
		"panel": Color(0.24, 0.12, 0.08, 0.94),
	}

func _plate_cx() -> float: return W() / 2.0
func _plate_y() -> float: return H() - 212.0

func _total_sp() -> float:
	var s := 0.0
	for lay in layers:
		s += float(lay["sp"])
	return s

func _layer_top_y(index: int) -> float:
	# screen y of the top face of layer `index` (0 = bottom)
	var s := 0.0
	for i in index + 1:
		s += float(layers[i]["sp"])
	return _plate_y() - s + cam_y

func _landing_y() -> float:
	# screen y where the sliding piece's top face will rest
	var sp := 24.0 if cur_butter else 48.0
	return _plate_y() - _total_sp() - sp + cam_y

func _top_off() -> float:
	if layers.is_empty():
		return 0.0
	return float(layers[layers.size() - 1]["off"])

func reset_game() -> void:
	goal = mini(7 + level * 2, 21)
	layers.clear()
	# breakfast starts with three pancakes already on the plate
	for spec in [[-8.0, 0], [7.0, 1], [-3.0, 2]]:
		layers.append({"off": float(spec[0]), "vel": 0.0, "kind": "cake",
			"tone": int(spec[1]), "wob": 2.0, "squash": 0.0, "sp": 48.0})
	cakes = 3
	berries = 3
	streak = 0
	drops_made = 0
	grip = 0.0
	lean = 0.0
	cam_y = 0.0
	game_t = 0.0
	drop_anim = 0.0
	warned = false
	falling.clear()
	drips.clear()
	_spawn_next()

func _spawn_next() -> void:
	cur_butter = (drops_made + 1) % 4 == 0
	speed = minf(335.0 + float(cakes) * 15.0 + float(level - 1) * 20.0, 760.0)
	cur_dir = 1.0 if rng.randf() < 0.5 else -1.0
	cur_off = -150.0 * cur_dir
	if cur_butter:
		popup(Vector2(W() / 2.0, 216.0), "Butter pat — land it central!", accent())
		sfx("pop", 1.2)

func press(_pos: Vector2) -> void:
	if drop_anim > 0.0:
		return
	drop_anim = 0.0001
	sfx("tap", 0.9)

func _resolve_drop() -> void:
	drops_made += 1
	var rel := cur_off - _top_off()
	var land_cx := _plate_cx() + cur_off
	var land_y := _landing_y()
	if cur_butter:
		if absf(rel) <= 95.0:
			var perfect_b := absf(rel) <= 30.0
			layers.append({"off": cur_off, "vel": cur_dir * 8.0, "kind": "butter",
				"tone": 0, "wob": 3.0, "squash": 0.5, "sp": 24.0})
			grip = 8.0 if perfect_b else 6.0
			for lay in layers:
				lay["vel"] = float(lay["vel"]) * 0.22
			streak += 1
			add_score(140 if perfect_b else 80, Vector2(land_cx, land_y - 26.0), accent())
			popup(Vector2(W() / 2.0, 216.0),
				"Perfect butter grip!" if perfect_b else "Butter grip — sliding calmed", accent())
			burst(Vector2(land_cx, land_y + 12.0), Color(1.0, 0.88, 0.42), 22, 280.0)
			sfx("merge", 1.05)
			buzz(26)
		else:
			falling.append({"cx": land_cx, "y": land_y + 14.0, "w": BUTTER_W,
				"kind": "butter", "tone": 0, "vy": 40.0, "vx": signf(rel) * 130.0, "rot": 0.0})
			streak = 0
			popup(Vector2(W() / 2.0, 216.0), "The butter slipped off!", accent2())
			sfx("fail", 1.15)
			buzz(40)
		_spawn_next()
		return
	# pancake
	if absf(rel) > 202.0:
		falling.append({"cx": land_cx, "y": land_y + 24.0, "w": CAKE_W,
			"kind": "cake", "tone": cakes % tones.size(), "vy": 30.0,
			"vx": signf(rel) * 90.0, "rot": 0.0})
		berries -= 1
		streak = 0
		do_shake(10.0)
		sfx("fail", 0.85)
		buzz(70)
		if berries <= 0:
			game_over(false, "Three splats — breakfast is on the floor at %d pancakes." % cakes)
			return
		popup(Vector2(W() / 2.0, 216.0), "Splat! %d berries left" % berries, accent2())
		_spawn_next()
		return
	var perfect := absf(rel) <= 16.0
	layers.append({"off": cur_off, "vel": cur_dir * 24.0 + rel * 0.35,
		"kind": "cake", "tone": cakes % tones.size(), "wob": 6.5,
		"squash": 0.65, "sp": 48.0})
	cakes += 1
	# the landing sets the layers below wobbling too
	for i in layers.size() - 1:
		var lay: Dictionary = layers[i]
		lay["wob"] = maxf(float(lay["wob"]), 3.2)
		lay["vel"] = float(lay["vel"]) + rel * 0.05
	if perfect:
		streak += 1
		add_score(60 + streak * 20, Vector2(land_cx, land_y - 30.0), accent())
		popup(Vector2(W() / 2.0, 216.0), "Perfect landing! x%d" % streak, accent())
		burst(Vector2(land_cx, land_y + 16.0), Color(1.0, 0.82, 0.40), 24, 310.0)
		sfx("merge", 0.95 + float(streak) * 0.05)
		buzz(24)
	else:
		streak = 0
		add_score(25 + cakes * 2, Vector2(land_cx, land_y - 26.0), Color.WHITE)
		sfx("hit", 1.05)
		buzz(14)
	# syrup splash drips from the new layer's edges
	for sx in [-0.42, -0.18, 0.15, 0.42]:
		drips.append({"p": Vector2(land_cx + sx * CAKE_W, land_y + 34.0),
			"vy": rng.randf_range(30.0, 90.0), "life": rng.randf_range(0.5, 1.1)})
	if cakes >= goal:
		add_score(250 + berries * 100, Vector2(W() / 2.0, 300.0), accent())
		game_over(true, "A %d-pancake stack, still standing. Breakfast is served!" % cakes)
		return
	_spawn_next()

func _topple() -> void:
	for i in layers.size():
		var lay: Dictionary = layers[i]
		falling.append({"cx": _plate_cx() + float(lay["off"]),
			"y": _layer_top_y(i) + 24.0,
			"w": BUTTER_W if str(lay["kind"]) == "butter" else CAKE_W,
			"kind": str(lay["kind"]), "tone": int(lay["tone"]),
			"vy": -30.0 - float(i) * 22.0, "vx": signf(lean) * (60.0 + float(i) * 36.0),
			"rot": 0.0})
	layers.clear()
	do_shake(14.0)
	sfx("fail", 0.7)
	buzz(110)
	game_over(false, "The stack slid off its syrup at %d of %d pancakes." % [cakes, goal])

func tick_game(delta: float) -> void:
	game_t += delta
	grip = maxf(0.0, grip - delta)
	# sliding piece
	if drop_anim > 0.0:
		drop_anim += delta / 0.16
		if drop_anim >= 1.0:
			drop_anim = 0.0
			_resolve_drop()
			if state != ST_PLAYING:
				return
	else:
		cur_off += speed * cur_dir * delta
		var lim := 168.0 if cur_butter else 158.0
		if cur_off < -lim:
			cur_off = -lim
			cur_dir = 1.0
		if cur_off > lim:
			cur_off = lim
			cur_dir = -1.0
	# syrup physics: every layer above the plate keeps creeping
	# syrup creep level term capped at L12 (Pass 10)
	var syrup := (0.85 + float(cakes) * 0.10 + float(mini(level - 1, 11)) * 0.16) \
		* (0.20 if grip > 0.0 else 1.0)
	var damp := 3.4 if grip > 0.0 else 1.05
	var n := layers.size()
	for i in range(1, n):
		var lay: Dictionary = layers[i]
		var rel := float(lay["off"]) - float(layers[i - 1]["off"])
		var accel := rel * syrup
		accel += lean * 0.38 * (float(i) / float(maxi(n - 1, 1))) \
			* (0.30 if grip > 0.0 else 1.0)
		var vel := float(lay["vel"]) + accel * delta
		vel *= exp(-damp * delta)
		lay["vel"] = vel
		lay["off"] = float(lay["off"]) + vel * delta
	for lay in layers:
		lay["wob"] = move_toward(float(lay["wob"]), 0.7, delta * 3.2)
		lay["squash"] = move_toward(float(lay["squash"]), 0.0, delta * 3.6)
	# lean = height-weighted average offset
	var wsum := 0.0
	var osum := 0.0
	for i in layers.size():
		var wt := float(i + 1)
		wsum += wt
		osum += float(layers[i]["off"]) * wt
	lean = osum / wsum if wsum > 0.0 else 0.0
	if absf(lean) > 108.0 and not warned:
		warned = true
		popup(Vector2(W() / 2.0, 216.0), "It's leaning — drop against it!", accent2())
		sfx("pop", 0.7)
		buzz(45)
	elif absf(lean) < 70.0:
		warned = false
	# topple check
	if n >= 2:
		var toppled := absf(lean) > TOPPLE_LEAN
		for i in range(1, n):
			if absf(float(layers[i]["off"]) - float(layers[i - 1]["off"])) > TOPPLE_REL:
				toppled = true
		if toppled:
			_topple()
			return
	# camera keeps the landing zone in view
	var target_cam := maxf(0.0, 348.0 - (_plate_y() - _total_sp()))
	cam_y = lerpf(cam_y, target_cam, minf(1.0, delta * 4.5))
	# ambient syrup drips from the top layers
	drip_timer -= delta
	if drip_timer <= 0.0 and layers.size() >= 2:
		drip_timer = rng.randf_range(0.35, 0.9)
		var li := layers.size() - 1 - rng.randi_range(0, mini(2, layers.size() - 1))
		var lay2: Dictionary = layers[li]
		var hw := (BUTTER_W if str(lay2["kind"]) == "butter" else CAKE_W) * 0.5
		drips.append({"p": Vector2(_plate_cx() + float(lay2["off"]) \
			+ rng.randf_range(-hw, hw) * 0.85, _layer_top_y(li) + 36.0),
			"vy": rng.randf_range(20.0, 70.0), "life": rng.randf_range(0.6, 1.3)})
	var di := drips.size() - 1
	while di >= 0:
		var d: Dictionary = drips[di]
		d["vy"] = float(d["vy"]) + 900.0 * delta
		d["p"] = (d["p"] as Vector2) + Vector2(0, float(d["vy"]) * delta)
		d["life"] = float(d["life"]) - delta
		if float(d["life"]) <= 0.0 or (d["p"] as Vector2).y > H() + 30.0:
			drips.remove_at(di)
		di -= 1
	var fi := falling.size() - 1
	while fi >= 0:
		var f: Dictionary = falling[fi]
		f["vy"] = float(f["vy"]) + 1500.0 * delta
		f["y"] = float(f["y"]) + float(f["vy"]) * delta
		f["cx"] = float(f["cx"]) + float(f["vx"]) * delta
		f["rot"] = float(f["rot"]) + signf(float(f["vx"])) * delta * 1.6
		if float(f["y"]) > H() + 90.0:
			falling.remove_at(fi)
		fi -= 1

func hud_text() -> String:
	return "Cakes %d/%d ♥%d" % [cakes, goal, berries]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_cake(c: Control, cx: float, cy: float, w: float, tone: int,
		squash: float, wobble_x: float) -> void:
	var base: Color = tones[tone % tones.size()]
	var h := CAKE_H * (1.0 - squash * 0.32)
	var ww := w * (1.0 + squash * 0.10)
	var x := cx + wobble_x
	# body with toasted side shading
	rrect(c, Rect2(x - ww / 2.0, cy - h / 2.0, ww, h), 27, base.darkened(0.16),
		Color(0.42, 0.22, 0.08, 0.65), 3)
	rrect(c, Rect2(x - ww / 2.0, cy - h / 2.0, ww, h * 0.62), 27, base)
	# golden top face
	_ellipse(c, Vector2(x, cy - h / 2.0 + 8.0), ww / 2.0 - 5.0, 17.0, base.lightened(0.16))
	# glossy syrup pool with drips over the front edge
	var syrup_col := Color(0.62, 0.30, 0.08, 0.92)
	_ellipse(c, Vector2(x, cy - h / 2.0 + 8.0), ww * 0.33, 12.5, syrup_col)
	for k in 5:
		var fx := -0.30 + float(k) * 0.15 + float((tone + k) % 3) * 0.02
		var dl := 9.0 + float((tone * 3 + k * 7) % 4) * 4.0
		var dx := x + fx * ww
		rrect(c, Rect2(dx - 5.0, cy - h / 2.0 + 10.0, 10.0, dl), 5, syrup_col)
		c.draw_circle(Vector2(dx, cy - h / 2.0 + 10.0 + dl), 5.5, syrup_col)
	_ellipse(c, Vector2(x - ww * 0.16, cy - h / 2.0 + 3.0), ww * 0.13, 4.5,
		Color(1.0, 0.85, 0.55, 0.55))
	# toasted spots
	for k in 4:
		var sx := x + (-0.36 + float(k) * 0.24) * ww
		c.draw_circle(Vector2(sx, cy + 8.0 + float((tone + k) % 2) * 7.0), 5.5,
			Color(0.55, 0.32, 0.12, 0.45))

func _draw_butter(c: Control, cx: float, cy: float, w: float, squash: float,
		melted: bool) -> void:
	var h := 34.0 * (1.0 - squash * 0.30)
	if melted:
		_ellipse(c, Vector2(cx, cy + h / 2.0 - 2.0), w * 0.78, 9.0,
			Color(1.0, 0.84, 0.35, 0.55))
	# top face (slab seen at an angle) + front face
	c.draw_polygon(PackedVector2Array([
		Vector2(cx - w / 2.0 + 14.0, cy - h / 2.0 - 13.0),
		Vector2(cx + w / 2.0 + 14.0, cy - h / 2.0 - 13.0),
		Vector2(cx + w / 2.0, cy - h / 2.0),
		Vector2(cx - w / 2.0, cy - h / 2.0)]),
		PackedColorArray([Color(1.0, 0.92, 0.55)]))
	rrect(c, Rect2(cx - w / 2.0, cy - h / 2.0, w, h), 8, Color(0.98, 0.82, 0.36),
		Color(0.72, 0.52, 0.14, 0.8), 3)
	rrect(c, Rect2(cx - w / 2.0 + 8.0, cy - h / 2.0 + 5.0, w * 0.4, 9.0), 4,
		Color(1.0, 0.96, 0.72, 0.8))

func _draw_diner(c: Control) -> void:
	var w := W()
	var h := H()
	# wall stripes
	for i in 9:
		if i % 2 == 0:
			c.draw_rect(Rect2(float(i) * w / 9.0, 0, w / 9.0, h), Color(1, 1, 1, 0.045))
	# window with morning sky, left
	var win := Rect2(36, 252, 196, 268)
	rrect(c, win, 18, Color(0.98, 0.80, 0.52), Color(0.36, 0.18, 0.10), 6)
	c.draw_circle(win.position + Vector2(52, 62), 30, Color(1.0, 0.88, 0.45))
	c.draw_circle(win.position + Vector2(52, 62), 44, Color(1.0, 0.88, 0.45, 0.30))
	for i in 3:
		var cx := win.position.x + 40.0 + float(i) * 58.0 \
			+ sin(time_alive * 0.5 + float(i) * 2.0) * 6.0
		c.draw_circle(Vector2(cx, win.position.y + 128.0 + float(i % 2) * 44.0), 22,
			Color(1, 1, 1, 0.75))
		c.draw_circle(Vector2(cx + 24.0, win.position.y + 134.0 + float(i % 2) * 44.0), 16,
			Color(1, 1, 1, 0.7))
	c.draw_rect(Rect2(win.position.x, win.position.y + win.size.y - 52.0, win.size.x, 52),
		Color(0.55, 0.72, 0.42))
	c.draw_line(Vector2(win.get_center().x, win.position.y),
		Vector2(win.get_center().x, win.position.y + win.size.y), Color(0.36, 0.18, 0.10), 6.0, true)
	c.draw_line(Vector2(win.position.x, win.get_center().y),
		Vector2(win.position.x + win.size.x, win.get_center().y), Color(0.36, 0.18, 0.10), 6.0, true)
	# menu board, right
	var board := Rect2(w - 224, 252, 188, 232)
	rrect(c, board, 16, Color(0.16, 0.20, 0.18, 0.95), Color(0.85, 0.62, 0.34), 5)
	dtext(c, "MENU", board.get_center() + Vector2(0, -84), 34, accent())
	for i in 5:
		var ly := board.position.y + 76.0 + float(i) * 32.0
		c.draw_line(Vector2(board.position.x + 22, ly),
			Vector2(board.position.x + 108 + float(i % 3) * 14.0, ly),
			Color(1, 1, 1, 0.55), 5.0, true)
		c.draw_circle(Vector2(board.position.x + board.size.x - 30, ly), 6, accent2())
	# hanging lamps
	for lx in [150.0, w - 150.0]:
		c.draw_line(Vector2(lx, 0), Vector2(lx, 196), Color(0.2, 0.1, 0.06), 5.0, true)
		c.draw_polygon(PackedVector2Array([Vector2(lx - 44, 238), Vector2(lx + 44, 238),
			Vector2(lx + 18, 196), Vector2(lx - 18, 196)]),
			PackedColorArray([accent2().darkened(0.15)]))
		c.draw_circle(Vector2(lx, 244), 15, Color(1.0, 0.90, 0.55))
		c.draw_circle(Vector2(lx, 244), 34, Color(1.0, 0.88, 0.50, 0.20))
	# bunting across the back wall + shelf with mugs (mid-ground dressing)
	var bunt_cols: Array[Color] = [accent2(), accent(), Color(0.35, 0.75, 0.85),
		Color(0.98, 0.92, 0.80)]
	var bpts := PackedVector2Array()
	for i in 25:
		var t := float(i) / 24.0
		bpts.append(Vector2(t * w, 548.0 + sin(t * PI) * 34.0))
	c.draw_polyline(bpts, Color(0.30, 0.16, 0.09, 0.8), 3.5, true)
	for i in 11:
		var t2 := (float(i) + 0.5) / 11.0
		var bx2 := t2 * w
		var by2 := 548.0 + sin(t2 * PI) * 34.0
		var sway := sin(time_alive * 1.8 + float(i) * 0.9) * 3.0
		c.draw_polygon(PackedVector2Array([Vector2(bx2 - 17, by2),
			Vector2(bx2 + 17, by2), Vector2(bx2 + sway, by2 + 38)]),
			PackedColorArray([Color(bunt_cols[i % 4], 0.85)]))
	rrect(c, Rect2(30, 706, 168, 14), 6, Color(0.38, 0.20, 0.10))
	for i in 3:
		var mx := 58.0 + float(i) * 56.0
		rrect(c, Rect2(mx - 17, 668, 34, 38), 7, bunt_cols[i % 4])
		c.draw_arc(Vector2(mx + 21, 687), 11, -PI / 2.0, PI / 2.0, 14,
			bunt_cols[i % 4], 5.0, true)
	rrect(c, Rect2(w - 198, 706, 168, 14), 6, Color(0.38, 0.20, 0.10))
	# potted plant on the right shelf
	c.draw_polygon(PackedVector2Array([Vector2(w - 138, 706), Vector2(w - 78, 706),
		Vector2(w - 88, 664), Vector2(w - 128, 664)]),
		PackedColorArray([Color(0.78, 0.38, 0.24)]))
	for i in 5:
		var a := -PI / 2.0 + (float(i) - 2.0) * 0.42
		c.draw_line(Vector2(w - 108, 668),
			Vector2(w - 108, 668) + Vector2(cos(a), sin(a)) * 52.0,
			Color(0.32, 0.68, 0.36), 8.0, true)
		c.draw_circle(Vector2(w - 108, 668) + Vector2(cos(a), sin(a)) * 56.0, 11,
			Color(0.40, 0.78, 0.42))
	# checkered tablecloth (scrolls away as the stack grows)
	var ty := _plate_y() + 34.0 + cam_y
	if ty < h + 40.0:
		c.draw_rect(Rect2(0, ty, w, h - ty + 40.0), Color(0.96, 0.92, 0.84))
		var sq := 60.0
		for ix in int(w / sq) + 1:
			for iy in 5:
				if (ix + iy) % 2 == 0:
					c.draw_rect(Rect2(float(ix) * sq, ty + float(iy) * sq, sq, sq),
						Color(0.88, 0.30, 0.30, 0.55))
		c.draw_rect(Rect2(0, ty, w, 10), Color(0.45, 0.22, 0.12))
		# syrup bottle + berry bowl on the table
		var bx := 62.0
		rrect(c, Rect2(bx - 30, ty - 108, 60, 108), 16, Color(0.55, 0.26, 0.07),
			Color(0.34, 0.15, 0.04), 3)
		rrect(c, Rect2(bx - 13, ty - 134, 26, 30), 6, accent2())
		rrect(c, Rect2(bx - 29, ty - 74, 58, 44), 8, Color(0.98, 0.93, 0.80))
		dtext(c, "SYRUP", Vector2(bx, ty - 52), 15, Color(0.35, 0.16, 0.04))
		var bowl := Vector2(w - 76.0, ty - 34.0)
		_ellipse(c, bowl, 50, 18, Color(0.30, 0.55, 0.85))
		for k in 6:
			var bp := bowl + Vector2(-34.0 + float(k) * 14.0, -14.0 - float(k % 2) * 10.0)
			c.draw_circle(bp, 11, Color(0.85, 0.22, 0.32) if k % 2 == 0 else Color(0.30, 0.35, 0.75))
			c.draw_circle(bp + Vector2(-3, -3), 3.5, Color(1, 1, 1, 0.7))

func _draw_gauge(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 98, w - 56, 78), 24, panel_col(), Color(1, 1, 1, 0.22), 2)
	dtext(c, "LEAN", Vector2(94, 128), 27, ink())
	# gauge bar: green centre, amber shoulders, red edges
	var gx := 152.0
	var gw := 336.0
	var gy := 116.0
	rrect(c, Rect2(gx, gy, gw, 24), 12, Color(0.85, 0.30, 0.28))
	rrect(c, Rect2(gx + gw * 0.18, gy, gw * 0.64, 24), 12, Color(0.98, 0.72, 0.25))
	rrect(c, Rect2(gx + gw * 0.36, gy, gw * 0.28, 24), 12, Color(0.35, 0.85, 0.45))
	var frac := clampf(lean / TOPPLE_LEAN, -1.0, 1.0)
	var nx := gx + gw * (0.5 + frac * 0.5)
	c.draw_polygon(PackedVector2Array([Vector2(nx - 11, gy - 6), Vector2(nx + 11, gy - 6),
		Vector2(nx, gy + 10)]), PackedColorArray([Color.WHITE]))
	c.draw_line(Vector2(nx, gy + 4), Vector2(nx, gy + 22), Color.WHITE, 5.0, true)
	# berries (lives) on the right
	for i in 3:
		var hp := Vector2(548.0 + float(i) * 46.0, 128.0)
		var hcol := accent2() if i < berries else Color(1, 1, 1, 0.22)
		c.draw_polygon(heart_points(hp, 17.0), PackedColorArray([hcol]))
	# butter-grip meter / countdown under the gauge
	if grip > 0.0:
		dtext(c, "Grip", Vector2(94, 162), 25, accent())
		rrect(c, Rect2(gx, 152, gw, 14), 7, Color(0, 0, 0, 0.45))
		rrect(c, Rect2(gx, 152, gw * clampf(grip / 8.0, 0.0, 1.0), 14), 7, accent())
	else:
		var until := 4 - (drops_made % 4)
		dtext(c, "Butter pat in %d drop%s" % [until, "" if until == 1 else "s"],
			Vector2(320, 162), 25, Color(1, 1, 1, 0.92), false)

func draw_game(c: Control) -> void:
	_draw_diner(c)
	_draw_gauge(c)
	# plate
	var py := _plate_y() + cam_y
	if py < H() + 80.0:
		_ellipse(c, Vector2(_plate_cx(), py + 26.0), 268, 40, Color(0, 0, 0, 0.25))
		_ellipse(c, Vector2(_plate_cx(), py + 20.0), 266, 44, Color(0.35, 0.60, 0.90))
		_ellipse(c, Vector2(_plate_cx(), py + 17.0), 258, 41, Color(0.94, 0.96, 0.98))
		_ellipse(c, Vector2(_plate_cx(), py + 14.0), 214, 31, Color(0.82, 0.88, 0.94))
	# stack
	for i in layers.size():
		var lay: Dictionary = layers[i]
		var top_y := _layer_top_y(i)
		if top_y > H() + 70.0 or top_y < -80.0:
			continue
		var wob_x := sin(game_t * 7.0 + float(i) * 1.35) * float(lay["wob"])
		var cx := _plate_cx() + float(lay["off"])
		if str(lay["kind"]) == "butter":
			_draw_butter(c, cx + wob_x, top_y + 15.0, BUTTER_W,
				float(lay["squash"]), grip > 0.0)
		else:
			_draw_cake(c, cx, top_y + CAKE_H / 2.0 - 4.0, CAKE_W,
				int(lay["tone"]), float(lay["squash"]), wob_x)
	# steam wisps off the top pancake
	if not layers.is_empty():
		var top_cx := _plate_cx() + _top_off()
		var top_y2 := _layer_top_y(layers.size() - 1)
		for k in 3:
			var sx := top_cx - 90.0 + float(k) * 90.0
			var pts := PackedVector2Array()
			for s in 9:
				var t := float(s) / 8.0
				pts.append(Vector2(sx + sin(time_alive * 2.6 + t * 5.0 + float(k) * 2.1) * 13.0,
					top_y2 - 16.0 - t * 74.0))
			c.draw_polyline(pts, Color(1, 1, 1, 0.35), 6.0, true)
	# syrup drips
	for d in drips:
		var p: Vector2 = d["p"]
		c.draw_circle(p, 6.0, Color(0.62, 0.30, 0.08, 0.9))
		c.draw_line(p + Vector2(0, -16), p, Color(0.62, 0.30, 0.08, 0.55), 5.0, true)
	# sliding / falling piece + landing guide
	if state == ST_PLAYING:
		var land_y := _landing_y()
		var piece_y := land_y - 108.0 + sin(time_alive * 5.0) * 3.0
		if drop_anim > 0.0:
			piece_y = lerpf(land_y - 108.0, land_y, clampf(drop_anim, 0.0, 1.0))
		var pcx := _plate_cx() + cur_off
		# guide lines down to the top layer's edges
		var top_cx2 := _plate_cx() + _top_off()
		var guide_col := Color(1, 1, 1, 0.4)
		if absf(cur_off - _top_off()) <= 16.0:
			guide_col = Color(0.45, 1.0, 0.55, 0.85)
		c.draw_line(Vector2(top_cx2 - CAKE_W / 2.0, land_y + 44.0),
			Vector2(top_cx2 - CAKE_W / 2.0, piece_y - 6.0), guide_col, 2.5, true)
		c.draw_line(Vector2(top_cx2 + CAKE_W / 2.0, land_y + 44.0),
			Vector2(top_cx2 + CAKE_W / 2.0, piece_y - 6.0), guide_col, 2.5, true)
		_ellipse(c, Vector2(pcx, land_y + 40.0), CAKE_W * 0.42, 13,
			Color(0, 0, 0, 0.22))
		if cur_butter:
			_draw_butter(c, pcx, piece_y + 15.0, BUTTER_W, 0.0, false)
			dtext(c, "BUTTER", Vector2(pcx, piece_y - 34.0), 27, accent())
		else:
			_draw_cake(c, pcx, piece_y + CAKE_H / 2.0 - 4.0, CAKE_W,
				cakes % tones.size(), 0.0, 0.0)
	# falling pieces (drawn last; rotation resets the shake transform)
	for f in falling:
		c.draw_set_transform(Vector2(float(f["cx"]), float(f["y"])),
			float(f["rot"]), Vector2.ONE)
		if str(f["kind"]) == "butter":
			_draw_butter(c, 0.0, 0.0, BUTTER_W, 0.0, false)
		else:
			_draw_cake(c, 0.0, 0.0, float(f["w"]), int(f["tone"]), 0.0, 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	var bob := sin(time_alive * 2.0) * 6.0
	c.draw_circle(center + Vector2(0, 8), 152.0, Color(accent(), 0.16))
	c.draw_circle(center + Vector2(0, 8), 122.0, Color(1, 1, 1, 0.10))
	# plate
	_ellipse(c, center + Vector2(0, 118 + bob), 196, 34, Color(0.94, 0.96, 0.98))
	_ellipse(c, center + Vector2(0, 112 + bob), 158, 26, Color(0.82, 0.88, 0.94))
	# leaning stack of pancakes with a butter pat on top
	var offs := [-10.0, 8.0, -16.0, 14.0, 30.0]
	for i in 5:
		var wob := sin(time_alive * 3.2 + float(i) * 1.3) * (2.0 + float(i) * 1.6)
		_draw_cake(c, center.x + offs[i], center.y + 92.0 - float(i) * 44.0 + bob,
			302.0, i, 0.0, wob)
	_draw_butter(c, center.x + 44.0, center.y - 108.0 + bob, 112.0, 0.0, true)
	# berries + syrup drips + sparkles
	for bp in [Vector2(-150, 96), Vector2(-118, 108), Vector2(152, 100)]:
		c.draw_circle(center + bp + Vector2(0, bob), 15, Color(0.85, 0.22, 0.32))
		c.draw_circle(center + bp + Vector2(-4, -4 + bob), 4.5, Color(1, 1, 1, 0.75))
	for k in 3:
		var dx := center.x - 90.0 + float(k) * 84.0
		var dy := center.y - 52.0 + bob + fmod(time_alive * 46.0 + float(k) * 37.0, 66.0)
		c.draw_circle(Vector2(dx, dy), 6.5, Color(0.62, 0.30, 0.08, 0.9))
	c.draw_polygon(star_points(center + Vector2(-158, -108 + bob), 22, 10),
		PackedColorArray([accent()]))
	c.draw_polygon(star_points(center + Vector2(164, -64 - bob), 17, 8),
		PackedColorArray([accent2()]))

func selftest_step(_i: int) -> void:
	if drop_anim > 0.0:
		return
	# aim against the lean, with a deliberate offset now and then so the
	# syrup slide and wobble show; butter pats go dead centre
	var offsets := [0.0, 38.0, 0.0, -34.0, 0.0, 30.0, 0.0, -28.0, 0.0, 24.0]
	var target := clampf(-lean * 0.7 + _top_off() * 0.3, -72.0, 72.0)
	if cur_butter:
		target = _top_off()
	else:
		target += float(offsets[drops_made % offsets.size()])
	if absf(cur_off - target) <= 19.0:
		press(Vector2(W() / 2.0, H() / 2.0))
