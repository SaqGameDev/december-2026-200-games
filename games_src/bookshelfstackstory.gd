# Bookshelf Stack Story — one-tap stacker with a genre twist. Every
# book sliding over the stack belongs to a genre, shown by its spine
# colour, icon and name. Land three books of the same genre in a row
# (consecutive layers) to earn a bookmark: the bookmark clamps the
# stack, pulling every layer toward centre and damping the wobble,
# and a held bookmark also saves the stack once if it would topple.
# The next book is previewed in the panel — tap the preview to swap
# it with the sliding book and plan your genre runs. Overhanging
# drops slide off, and a leaning stack topples.
extends "res://scripts/core.gd"

var layers: Array = []       # {off, genre, squash, seed, ribbon}
var falling: Array = []      # {cx, y, genre, vy, vx, rot}
var motes: Array = []        # ambient dust {p, v, r, ph}
var cur_off: float = -155.0
var cur_dir: float = 1.0
var speed: float = 320.0
var drop_anim: float = 0.0
var cur_genre: int = 0
var next_genre: int = 1
var last_gen_genre: int = 0
var goal: int = 12
var hearts: int = 3
var streak: int = 0
var bookmarks: int = 0
var drops_made: int = 0
var lean: float = 0.0
var cam_y: float = 0.0
var game_t: float = 0.0
var stabilise_t: float = 0.0
var save_cool: float = 0.0
var swap_flash: float = 0.0
var warned: bool = false
var bot_next_i: int = 0
var bot_swapped: bool = false
const BOOK_H := 46.0
const TOPPLE_LEAN := 150.0
const TOPPLE_REL := 192.0
const CHIP_RECT := Rect2(512, 106, 168, 76)

var genre_names := ["Mystery", "Romance", "Sci-Fi", "History", "Poetry"]
var genre_cols: Array[Color] = [
	Color(0.42, 0.27, 0.68), Color(0.70, 0.20, 0.36),
	Color(0.07, 0.44, 0.49), Color(0.62, 0.34, 0.09),
	Color(0.16, 0.46, 0.24)]
var genre_widths := [332.0, 302.0, 352.0, 362.0, 288.0]

func game_config() -> Dictionary:
	return {
		"title": "Bookshelf Stack Story",
		"subtitle": "Three of a genre earns a bookmark.",
		"howto": "Tap anywhere to drop the sliding book onto the stack. Every book belongs to a genre — Mystery, Romance, Sci-Fi, History or Poetry — shown by its spine colour, icon and name.\n\nLand three books of the same genre in a row to earn a bookmark. The bookmark clamps the stack: every layer is pulled toward centre and the wobble settles. A held bookmark also saves the stack once if it would topple. The next book is previewed in the top panel — tap the preview to swap it with the sliding book and plan your runs.\n\nBooks dropped with too much overhang slide off, and a stack that leans too far topples. Reach the target height. Higher levels slide faster and ask for taller stacks.",
		"hint": "Tap to drop — match genres!",
		"motif": "bookshelfstack",
		"has_levels": true,
		"bg_top": Color(0.17, 0.10, 0.17), "bg_bot": Color(0.08, 0.05, 0.10),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.35, 0.85, 0.75),
		"panel": Color(0.13, 0.08, 0.14, 0.94),
	}

func _centre_x() -> float: return W() / 2.0
func _ground_y() -> float: return H() - 212.0
func _total_h() -> float: return float(layers.size()) * BOOK_H

func _layer_top_y(index: int) -> float:
	return _ground_y() - float(index + 1) * BOOK_H + cam_y

func _landing_y() -> float:
	return _ground_y() - _total_h() - BOOK_H + cam_y

func _top_off() -> float:
	if layers.is_empty():
		return 0.0
	return float(layers[layers.size() - 1]["off"])

func _top_genre() -> int:
	if layers.is_empty():
		return -1
	return int(layers[layers.size() - 1]["genre"])

func _run_count() -> int:
	if layers.is_empty():
		return 0
	var g := _top_genre()
	var n := 0
	var i := layers.size() - 1
	while i >= 0 and int(layers[i]["genre"]) == g:
		n += 1
		i -= 1
	return n

func _msg_y() -> float:
	return clampf(_landing_y() - 132.0, 300.0, 980.0)

func _gen_genre() -> int:
	# biased toward repeating the last generated genre so three-in-a-row
	# runs are always within reach, especially with the swap
	if rng.randf() < 0.42:
		return last_gen_genre
	var g := rng.randi_range(0, genre_names.size() - 2)
	if g >= last_gen_genre:
		g += 1
	last_gen_genre = g
	return g

func reset_game() -> void:
	goal = mini(12 + level, 21)
	layers.clear()
	last_gen_genre = rng.randi_range(0, genre_names.size() - 1)
	# the story starts with two books already on the shelf
	layers.append({"off": -6.0, "genre": _gen_genre(), "squash": 0.0,
		"seed": 3, "ribbon": false})
	layers.append({"off": 5.0, "genre": _gen_genre(), "squash": 0.0,
		"seed": 7, "ribbon": false})
	hearts = 3
	streak = 0
	bookmarks = 0
	drops_made = 0
	lean = 0.0
	cam_y = 0.0
	game_t = 0.0
	drop_anim = 0.0
	stabilise_t = 0.0
	save_cool = 0.0
	swap_flash = 0.0
	warned = false
	bot_next_i = 0
	bot_swapped = false
	falling.clear()
	motes.clear()
	for i in 34:
		motes.append({"p": Vector2(rng.randf() * W(), rng.randf() * H()),
			"v": rng.randf_range(6.0, 20.0), "r": rng.randf_range(1.6, 3.6),
			"ph": rng.randf() * TAU})
	cur_genre = _gen_genre()
	next_genre = _gen_genre()
	_spawn_next()

func _spawn_next() -> void:
	speed = minf(300.0 + float(layers.size()) * 13.0 \
		+ float(level - 1) * 24.0, 680.0)
	cur_dir = 1.0 if rng.randf() < 0.5 else -1.0
	cur_off = -155.0 * cur_dir
	bot_swapped = false

func press(pos: Vector2) -> void:
	if CHIP_RECT.has_point(pos):
		# swap the sliding book with the previewed next book
		var tmp := cur_genre
		cur_genre = next_genre
		next_genre = tmp
		swap_flash = 0.45
		sfx("select", 1.15)
		buzz(12)
		burst(CHIP_RECT.get_center(), accent2(), 10, 150.0)
		return
	if drop_anim > 0.0:
		return
	drop_anim = 0.0001
	sfx("tap", 0.95)

func _shrink_offsets(factor: float) -> void:
	for lay in layers:
		lay["off"] = float(lay["off"]) * factor

func _resolve_drop() -> void:
	drops_made += 1
	var rel := cur_off - _top_off()
	var land_cx := _centre_x() + cur_off
	var land_y := _landing_y()
	var top_w := 340.0
	if not layers.is_empty():
		top_w = float(genre_widths[_top_genre()])
	var overhang_limit := (float(genre_widths[cur_genre]) + top_w) / 2.0 - 72.0
	if absf(rel) > overhang_limit:
		falling.append({"cx": land_cx, "y": land_y + BOOK_H / 2.0,
			"genre": cur_genre, "vy": 40.0,
			"vx": signf(rel) * 120.0, "rot": 0.0})
		hearts -= 1
		streak = 0
		do_shake(10.0)
		sfx("fail", 0.85)
		buzz(70)
		cur_genre = next_genre
		next_genre = _gen_genre()
		if hearts <= 0:
			game_over(false, "Three books lost at %d of %d high." \
				% [layers.size(), goal])
			return
		popup(Vector2(W() / 2.0, _msg_y()),
			"It slid off! %d hearts left" % hearts, Color(1.0, 0.55, 0.45))
		_spawn_next()
		return
	layers.append({"off": cur_off, "genre": cur_genre, "squash": 0.65,
		"seed": rng.randi_range(0, 40), "ribbon": false})
	for i in layers.size() - 1:
		var lay: Dictionary = layers[i]
		lay["squash"] = maxf(float(lay["squash"]), 0.30)
	var perfect := absf(rel) <= 16.0
	if perfect:
		streak += 1
		add_score(60 + streak * 15, Vector2(land_cx, land_y - 18.0), accent())
		burst(Vector2(land_cx, land_y + 12.0), Color(1.0, 0.90, 0.65), 20, 270.0)
		sfx("merge", 0.95 + float(streak) * 0.05)
		buzz(24)
	else:
		streak = 0
		add_score(25 + layers.size() * 2, Vector2(land_cx, land_y - 18.0),
			Color.WHITE)
		sfx("hit", 1.05)
		buzz(14)
	# genre run: every third consecutive book of a genre earns a bookmark
	var run := _run_count()
	if run > 0 and run % 3 == 0:
		bookmarks = mini(bookmarks + 1, 3)
		layers[layers.size() - 1]["ribbon"] = true
		_shrink_offsets(0.70)
		stabilise_t = 3.0
		add_score(150)
		popup(Vector2(W() / 2.0, _msg_y()),
			"Bookmark! The stack settles", accent2())
		burst(Vector2(_centre_x(), land_y + 30.0), accent2(), 30, 350.0)
		sfx("levelup", 1.1)
		buzz(30)
	elif run == 2:
		popup(Vector2(W() / 2.0, _msg_y()),
			"Two %s — one more!" % genre_names[cur_genre], accent())
	cur_genre = next_genre
	next_genre = _gen_genre()
	if layers.size() >= goal:
		add_score(hearts * 100 + bookmarks * 75)
		game_over(true, "A %d-book stack, bookmarked and standing." \
			% layers.size())
		return
	_spawn_next()

func _topple() -> void:
	for i in layers.size():
		var lay: Dictionary = layers[i]
		falling.append({"cx": _centre_x() + float(lay["off"]),
			"y": _layer_top_y(i) + BOOK_H / 2.0,
			"genre": int(lay["genre"]),
			"vy": -30.0 - float(i) * 22.0,
			"vx": signf(lean if lean != 0.0 else 1.0) * (60.0 + float(i) * 36.0),
			"rot": 0.0})
	layers.clear()
	do_shake(14.0)
	sfx("fail", 0.7)
	buzz(110)
	game_over(false, "The stack leaned too far and toppled.")

func tick_game(delta: float) -> void:
	game_t += delta
	stabilise_t = maxf(0.0, stabilise_t - delta)
	save_cool = maxf(0.0, save_cool - delta)
	swap_flash = maxf(0.0, swap_flash - delta)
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
	for lay in layers:
		lay["squash"] = move_toward(float(lay["squash"]), 0.0, delta * 3.6)
	# lean = height-weighted offset of the stack
	var wsum := 0.0
	var osum := 0.0
	for i in layers.size():
		var wt := float(i + 1)
		wsum += wt
		osum += float(layers[i]["off"]) * wt
	lean = osum / wsum if wsum > 0.0 else 0.0
	if absf(lean) > 104.0 and not warned:
		warned = true
		popup(Vector2(W() / 2.0, _msg_y()),
			"It's leaning — drop against it!", Color(1.0, 0.55, 0.45))
		sfx("pop", 0.7)
		buzz(45)
	elif absf(lean) < 66.0:
		warned = false
	if layers.size() >= 2 and save_cool <= 0.0:
		var toppled := absf(lean) > TOPPLE_LEAN
		for i in range(1, layers.size()):
			if absf(float(layers[i]["off"]) \
					- float(layers[i - 1]["off"])) > TOPPLE_REL:
				toppled = true
		if toppled:
			if bookmarks > 0:
				# a held bookmark saves the stack, once
				bookmarks -= 1
				_shrink_offsets(0.45)
				stabilise_t = 3.0
				save_cool = 2.5
				do_shake(8.0)
				popup(Vector2(W() / 2.0, _msg_y()),
					"Bookmark saved the stack!", accent2())
				burst(Vector2(_centre_x(), _landing_y() + 80.0),
					accent2(), 30, 340.0)
				sfx("success", 0.9)
				buzz(50)
			else:
				_topple()
				return
	var target_cam := maxf(0.0, 400.0 - (_ground_y() - _total_h() - BOOK_H))
	cam_y = lerpf(cam_y, target_cam, minf(1.0, delta * 4.5))
	for m in motes:
		var p: Vector2 = m["p"]
		p.y += float(m["v"]) * delta
		p.x += sin(game_t * 0.9 + float(m["ph"])) * 14.0 * delta
		if p.y > H() + 8.0:
			p.y = -8.0
			p.x = rng.randf() * W()
		m["p"] = p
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
	return "Books %d/%d ♥%d" % [layers.size(), goal, hearts]

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 28:
		var a := TAU * float(i) / 28.0
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_genre_icon(c: Control, pos: Vector2, genre: int, r: float,
		colr: Color) -> void:
	match genre:
		0: # mystery: magnifying glass
			c.draw_arc(pos + Vector2(-r * 0.18, -r * 0.18), r * 0.62,
				0, TAU, 24, colr, r * 0.30, true)
			c.draw_line(pos + Vector2(r * 0.28, r * 0.28),
				pos + Vector2(r * 0.85, r * 0.85), colr, r * 0.34, true)
			c.draw_circle(pos + Vector2(-r * 0.38, -r * 0.38), r * 0.16,
				Color(1, 1, 1, 0.85))
		1: # romance: heart
			c.draw_polygon(heart_points(pos, r * 0.95),
				PackedColorArray([colr]))
		2: # sci-fi: ringed planet
			c.draw_circle(pos, r * 0.58, colr)
			c.draw_circle(pos + Vector2(-r * 0.2, -r * 0.2), r * 0.16,
				Color(1, 1, 1, 0.7))
			var ring := PackedVector2Array()
			for i in 25:
				var a := TAU * float(i) / 24.0
				ring.append(pos + Vector2(cos(a) * r * 1.05,
					sin(a) * r * 0.34 - cos(a) * r * 0.16))
			c.draw_polyline(ring, colr, r * 0.22, true)
		3: # history: classical column
			c.draw_rect(Rect2(pos.x - r * 0.75, pos.y - r * 0.85,
				r * 1.5, r * 0.32), colr)
			c.draw_rect(Rect2(pos.x - r * 0.75, pos.y + r * 0.55,
				r * 1.5, r * 0.32), colr)
			for k in 3:
				var lx := pos.x + (float(k) - 1.0) * r * 0.45
				c.draw_line(Vector2(lx, pos.y - r * 0.45),
					Vector2(lx, pos.y + r * 0.48), colr, r * 0.26, true)
		4: # poetry: feather quill
			var leaf := PackedVector2Array()
			for i in 13:
				var t := float(i) / 12.0
				leaf.append(pos + Vector2(
					-r * 0.55 + t * r * 1.25,
					r * 0.75 - t * r * 1.55 - sin(t * PI) * r * 0.42))
			for i in range(12, -1, -1):
				var t2 := float(i) / 12.0
				leaf.append(pos + Vector2(
					-r * 0.55 + t2 * r * 1.25 + sin(t2 * PI) * r * 0.30,
					r * 0.75 - t2 * r * 1.55 + sin(t2 * PI) * r * 0.10))
			c.draw_polygon(leaf, PackedColorArray([colr]))
			c.draw_line(pos + Vector2(-r * 0.62, r * 0.85),
				pos + Vector2(r * 0.68, -r * 0.72),
				Color(0.25, 0.16, 0.10, 0.65), r * 0.16, true)

func _draw_book(c: Control, cx: float, cy: float, genre: int,
		squash: float, seed_v: int, ribbon: bool) -> void:
	var base: Color = genre_cols[genre]
	var w := float(genre_widths[genre]) * (1.0 + squash * 0.05)
	var h := BOOK_H * (1.0 - squash * 0.20)
	# page block peeking out on the right and bottom edges
	rrect(c, Rect2(cx - w / 2.0 + 10.0, cy - h / 2.0 + 6.0, w - 8.0, h - 6.0),
		7, Color(0.96, 0.92, 0.82))
	for k in 3:
		var py := cy - h * 0.22 + float(k) * h * 0.22
		c.draw_line(Vector2(cx + w * 0.30, py), Vector2(cx + w / 2.0 - 4.0, py),
			Color(0.78, 0.72, 0.60), 2.5, true)
	# cover / spine
	rrect(c, Rect2(cx - w / 2.0, cy - h / 2.0, w - 16.0, h), 8, base,
		base.darkened(0.35), 3)
	rrect(c, Rect2(cx - w / 2.0 + 5.0, cy - h / 2.0 + 4.0, w - 26.0, h * 0.34),
		6, Color(1, 1, 1, 0.16))
	# gilt spine bands near the left edge
	for k in 2:
		var bx := cx - w / 2.0 + 18.0 + float(k) * 13.0
		c.draw_line(Vector2(bx, cy - h / 2.0 + 5.0),
			Vector2(bx, cy + h / 2.0 - 5.0), Color(1.0, 0.85, 0.45, 0.85), 4.0, true)
	_draw_genre_icon(c, Vector2(cx - w / 2.0 + 66.0, cy), genre, 15.0,
		Color(0.98, 0.94, 0.84))
	# genre name + title lines, offset by seed so spines differ
	dtext(c, genre_names[genre], Vector2(cx - 6.0, cy - 1.0), 28,
		Color(0.98, 0.94, 0.84))
	var line_off := float(seed_v % 5) * 7.0
	for k in 2:
		var ly := cy - 9.0 + float(k) * 18.0
		c.draw_line(Vector2(cx + 58.0 + line_off, ly),
			Vector2(cx + w / 2.0 - 40.0, ly), Color(1, 1, 1, 0.45), 4.0, true)
	# bookmark ribbon earned by this layer, hanging over the front
	if ribbon:
		var rx := cx + w * 0.30
		c.draw_polygon(PackedVector2Array([
			Vector2(rx - 10.0, cy - h / 2.0), Vector2(rx + 10.0, cy - h / 2.0),
			Vector2(rx + 10.0, cy + h / 2.0 + 30.0),
			Vector2(rx, cy + h / 2.0 + 17.0),
			Vector2(rx - 10.0, cy + h / 2.0 + 30.0)]),
			PackedColorArray([accent2()]))
		c.draw_polygon(star_points(Vector2(rx, cy + 2.0), 8, 4),
			PackedColorArray([Color(0.10, 0.25, 0.22)]))

func _draw_scene(c: Control) -> void:
	var w := W()
	var h := H()
	# wall panelling
	for k in 5:
		var px := 90.0 + float(k) * 135.0
		c.draw_line(Vector2(px, 200.0), Vector2(px, _ground_y() + cam_y),
			Color(1, 1, 1, 0.05), 3.0, true)
	# side bookshelves, rows of quiet spines (background)
	for side in 2:
		var sx := 6.0 if side == 0 else w - 70.0
		rrect(c, Rect2(sx, 206, 64, 856), 10, Color(0.23, 0.14, 0.10, 0.95),
			Color(0.36, 0.23, 0.15), 3)
		for row in 7:
			var ry := 226.0 + float(row) * 118.0
			var bx := sx + 8.0
			for b in 4:
				var bw2 := 10.0 + absf(sin(float(row * 7 + b * 3 + side * 11) \
					* 2.39)) * 7.0
				var bh := 74.0 + absf(cos(float(row * 5 + b * 7) * 1.71)) * 22.0
				var gcol: Color = genre_cols[(row + b + side * 2) % 5]
				rrect(c, Rect2(bx, ry + 96.0 - bh, bw2, bh), 3,
					gcol.darkened(0.28))
				bx += bw2 + 3.0
			c.draw_rect(Rect2(sx + 3, ry + 96, 58, 9),
				Color(0.36, 0.23, 0.15))
	# reading lamp glow behind the stack, right
	var lamp := Vector2(w - 118.0, _ground_y() - 150.0 + cam_y)
	c.draw_circle(lamp, 150.0, Color(1.0, 0.78, 0.42, 0.13))
	c.draw_circle(lamp, 92.0, Color(1.0, 0.80, 0.45, 0.16))
	if lamp.y < h + 60.0:
		c.draw_line(lamp + Vector2(0, 34), lamp + Vector2(0, 150),
			Color(0.30, 0.22, 0.16), 9.0, true)
		c.draw_polygon(PackedVector2Array([lamp + Vector2(-44, 36),
			lamp + Vector2(44, 36), lamp + Vector2(28, -34),
			lamp + Vector2(-28, -34)]),
			PackedColorArray([Color(0.96, 0.72, 0.38)]))
		c.draw_circle(lamp + Vector2(0, 30), 13.0, Color(1.0, 0.92, 0.70))
	# potted plant, left
	var plant := Vector2(118.0, _ground_y() + cam_y)
	if plant.y < h + 60.0:
		for k in 6:
			var a := -PI / 2.0 + (float(k) - 2.5) * 0.42 \
				+ sin(time_alive * 1.3 + float(k)) * 0.05
			var tip := plant + Vector2(cos(a), sin(a)) * 86.0 \
				+ Vector2(0, -34)
			c.draw_line(plant + Vector2(0, -34), tip,
				Color(0.24, 0.52, 0.30), 7.0, true)
			_ellipse(c, tip, 17.0, 9.0, Color(0.32, 0.66, 0.38))
		c.draw_polygon(PackedVector2Array([plant + Vector2(-34, -40),
			plant + Vector2(34, -40), plant + Vector2(25, 0),
			plant + Vector2(-25, 0)]),
			PackedColorArray([Color(0.72, 0.38, 0.24)]))
	# shelf plank the stack stands on, with brackets
	var gy := _ground_y() + cam_y
	if gy < h + 80.0:
		rrect(c, Rect2(84, gy, w - 168, 26), 8, Color(0.42, 0.27, 0.16),
			Color(0.58, 0.39, 0.23), 3)
		for bx2 in [150.0, w - 150.0]:
			c.draw_polygon(PackedVector2Array([Vector2(bx2 - 16, gy + 26),
				Vector2(bx2 + 16, gy + 26), Vector2(bx2, gy + 66)]),
				PackedColorArray([Color(0.30, 0.19, 0.11)]))
		# cabinet below the shelf
		rrect(c, Rect2(64, gy + 74, w - 128, h - gy - 40), 14,
			Color(0.26, 0.16, 0.11), Color(0.40, 0.26, 0.16), 3)
		for k in 2:
			var dx := 96.0 + float(k) * 272.0
			rrect(c, Rect2(dx, gy + 96, 240, 120), 10,
				Color(0.30, 0.19, 0.13), Color(0.44, 0.29, 0.18), 3)
			c.draw_circle(Vector2(dx + 120, gy + 156), 8.0, accent())
		# rug + sleeping cat, bottom left
		_ellipse(c, Vector2(w / 2.0, h - 46), 300, 40,
			Color(0.48, 0.22, 0.30, 0.85))
		_ellipse(c, Vector2(w / 2.0, h - 46), 238, 29,
			Color(0.58, 0.30, 0.36, 0.85))
		var cat := Vector2(150.0, gy + 118.0)
		var breathe := sin(time_alive * 1.8) * 2.0
		_ellipse(c, cat, 56.0, 27.0 + breathe, Color(0.20, 0.17, 0.24))
		c.draw_circle(cat + Vector2(48, -12 + breathe * 0.4), 24.0,
			Color(0.20, 0.17, 0.24))
		c.draw_polygon(PackedVector2Array([cat + Vector2(32, -30),
			cat + Vector2(42, -48), cat + Vector2(50, -28)]),
			PackedColorArray([Color(0.20, 0.17, 0.24)]))
		c.draw_polygon(PackedVector2Array([cat + Vector2(52, -32),
			cat + Vector2(64, -46), cat + Vector2(68, -24)]),
			PackedColorArray([Color(0.20, 0.17, 0.24)]))
		c.draw_arc(cat + Vector2(44, -10), 8.0, PI * 0.15, PI * 0.85, 10,
			Color(0.85, 0.80, 0.88), 3.0, true)
		c.draw_arc(cat + Vector2(-52, 6), 30.0, PI * 0.9, PI * 1.75, 16,
			Color(0.20, 0.17, 0.24), 11.0, true)
	# drifting dust motes in the lamplight
	for m in motes:
		c.draw_circle(m["p"], float(m["r"]), Color(1.0, 0.90, 0.70, 0.40))

func _draw_panel(c: Control) -> void:
	var w := W()
	rrect(c, Rect2(28, 98, w - 56, 92), 24, panel_col(),
		Color(1, 1, 1, 0.22), 2)
	dtext(c, "LEAN", Vector2(74, 128), 28, ink())
	var gx := 116.0
	var gw := 220.0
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
		var hp := Vector2(388.0 + float(i) * 46.0, 128.0)
		var hcol := Color(0.95, 0.36, 0.42) if i < hearts \
			else Color(1, 1, 1, 0.22)
		c.draw_polygon(heart_points(hp, 17.0), PackedColorArray([hcol]))
	# second row: genre run pips + held bookmarks
	dtext(c, "Run", Vector2(74, 166), 27, ink())
	var run := _run_count()
	var pips := run % 3
	var run_col: Color = genre_cols[_top_genre()] if _top_genre() >= 0 \
		else Color(1, 1, 1, 0.3)
	for i in 3:
		var pp := Vector2(120.0 + float(i) * 38.0, 164.0)
		var pcol := run_col.lightened(0.25) if i < pips \
			else Color(1, 1, 1, 0.20)
		c.draw_circle(pp, 14.0, pcol)
		c.draw_arc(pp, 14.0, 0, TAU, 24, Color(1, 1, 1, 0.55), 2.5, true)
	if _top_genre() >= 0:
		dtext(c, genre_names[_top_genre()], Vector2(292, 166), 27, ink())
	for i in 3:
		var rp := Vector2(392.0 + float(i) * 40.0, 150.0)
		var rcol := accent2() if i < bookmarks else Color(1, 1, 1, 0.18)
		c.draw_polygon(PackedVector2Array([rp + Vector2(-10, 0),
			rp + Vector2(10, 0), rp + Vector2(10, 30),
			rp + Vector2(0, 20), rp + Vector2(-10, 30)]),
			PackedColorArray([rcol]))
	# next-book preview chip: tap to swap with the sliding book
	var chip_col := Color(0, 0, 0, 0.45)
	if swap_flash > 0.0:
		chip_col = Color(accent2(), 0.28)
	rrect(c, CHIP_RECT, 18, chip_col, Color(1, 1, 1, 0.55), 2)
	rrect(c, Rect2(CHIP_RECT.position + Vector2(12, 12), Vector2(88, 34)), 7,
		genre_cols[next_genre], genre_cols[next_genre].darkened(0.35), 2)
	_draw_genre_icon(c, CHIP_RECT.position + Vector2(56, 29), next_genre,
		13.0, Color(0.98, 0.94, 0.84))
	dtext(c, "NEXT", CHIP_RECT.position + Vector2(130, 30), 24, ink())
	dtext(c, "tap = swap", CHIP_RECT.position + Vector2(84, 63), 24,
		accent2())

func draw_game(c: Control) -> void:
	_draw_scene(c)
	_draw_panel(c)
	# the stack, each layer tilted by lean and a settling wobble
	var n := layers.size()
	var damp := 0.25 if stabilise_t > 0.0 else 1.0
	for i in n:
		var lay: Dictionary = layers[i]
		var top_y := _layer_top_y(i)
		if top_y > H() + 70.0 or top_y < -90.0:
			continue
		var cx := _centre_x() + float(lay["off"])
		var tilt := lean * 0.00045 * float(i + 1) / float(maxi(n, 1)) \
			+ sin(game_t * 2.3 + float(i) * 0.4) * 0.012 \
			* clampf(absf(lean) / TOPPLE_LEAN, 0.0, 1.0) * damp
		c.draw_set_transform(Vector2(cx, top_y + BOOK_H / 2.0), tilt,
			Vector2.ONE)
		_draw_book(c, 0.0, 0.0, int(lay["genre"]), float(lay["squash"]),
			int(lay["seed"]), bool(lay["ribbon"]))
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# sliding / dropping book + landing guides
	if state == ST_PLAYING:
		var land_y := _landing_y()
		var piece_y := land_y - 104.0 + sin(time_alive * 5.0) * 3.0
		if drop_anim > 0.0:
			piece_y = lerpf(land_y - 104.0, land_y, clampf(drop_anim, 0.0, 1.0))
		var pcx := _centre_x() + cur_off
		var top_cx := _centre_x() + _top_off()
		var top_w := 340.0
		if not layers.is_empty():
			top_w = float(genre_widths[_top_genre()])
		var guide_col := Color(1, 1, 1, 0.38)
		if absf(cur_off - _top_off()) <= 16.0:
			guide_col = Color(0.45, 1.0, 0.55, 0.85)
		c.draw_line(Vector2(top_cx - top_w / 2.0, land_y + BOOK_H + 4.0),
			Vector2(top_cx - top_w / 2.0, piece_y - 4.0), guide_col, 2.5, true)
		c.draw_line(Vector2(top_cx + top_w / 2.0, land_y + BOOK_H + 4.0),
			Vector2(top_cx + top_w / 2.0, piece_y - 4.0), guide_col, 2.5, true)
		_ellipse(c, Vector2(pcx, land_y + BOOK_H + 8.0),
			float(genre_widths[cur_genre]) * 0.42, 12, Color(0, 0, 0, 0.20))
		_draw_book(c, pcx, piece_y + BOOK_H / 2.0, cur_genre, 0.0,
			drops_made * 3, false)
		if stabilise_t > 0.0:
			rrect(c, Rect2(pcx - 130.0, piece_y - 49.0, 260.0, 42.0), 21,
				Color(0, 0, 0, 0.55))
			dtext(c, "BOOKMARKED", Vector2(pcx, piece_y - 28.0), 30, accent2())
	# falling books (rotation resets the shake transform)
	for f in falling:
		c.draw_set_transform(Vector2(float(f["cx"]), float(f["y"])),
			float(f["rot"]), Vector2.ONE)
		_draw_book(c, 0.0, 0.0, int(f["genre"]), 0.0, 5, false)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(i: int) -> void:
	if drop_anim > 0.0:
		return
	# plan genre runs: swap once per book if the preview extends the run
	if not bot_swapped:
		bot_swapped = true
		if _top_genre() >= 0 and cur_genre != _top_genre() \
				and next_genre == _top_genre():
			press(CHIP_RECT.get_center())
			return
	# aim against the lean, small deliberate offsets so wobble shows;
	# paced drops so the shots sequence never reaches the goal
	var offsets := [0.0, 20.0, 0.0, -18.0, 0.0, 14.0, 0.0, -12.0]
	var target := clampf(-lean * 0.65 + _top_off() * 0.35, -75.0, 75.0)
	target += float(offsets[drops_made % offsets.size()])
	if i >= bot_next_i and absf(cur_off - target) <= 16.0:
		bot_next_i = i + 20
		press(Vector2(W() / 2.0, H() / 2.0))

# Menu motif (extracted verbatim from core draw_menu_art, "bookshelfstack" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# library shelf: genre stack with a bookmark ribbon, a
	# sliding book above, lamp glow, side shelves and a cat
	var bks_glow: Vector2 = center + Vector2(150, -64)
	c.draw_circle(bks_glow, 104.0, Color(1.0, 0.78, 0.42, 0.14))
	c.draw_circle(bks_glow, 64.0, Color(1.0, 0.80, 0.45, 0.16))
	for bks_side in 2:
		var bks_sx: float = -196.0 if bks_side == 0 else 150.0
		rrect(c, Rect2(center + Vector2(bks_sx, -96),
			Vector2(46, 226)), 8, Color(0.23, 0.14, 0.10, 0.95),
			Color(0.36, 0.23, 0.15), 3)
		for bks_row in 3:
			var bks_ry: float = -82.0 + float(bks_row) * 72.0
			var bks_bx: float = bks_sx + 6.0
			for bks_b in 3:
				var bks_bw: float = 8.0 + absf(sin(
					float(bks_row * 7 + bks_b * 3 + bks_side * 11)
					* 2.39)) * 5.0
				var bks_cols: Array[Color] = [
					Color(0.42, 0.27, 0.68), Color(0.70, 0.20, 0.36),
					Color(0.07, 0.44, 0.49), Color(0.62, 0.34, 0.09),
					Color(0.16, 0.46, 0.24)]
				rrect(c, Rect2(center + Vector2(bks_bx,
					bks_ry + 8.0), Vector2(bks_bw, 48)), 3,
					bks_cols[(bks_row + bks_b + bks_side * 2) % 5]
					.darkened(0.28))
				bks_bx += bks_bw + 3.0
			c.draw_rect(Rect2(center + Vector2(bks_sx + 3,
				bks_ry + 56), Vector2(40, 7)),
				Color(0.36, 0.23, 0.15))
	# lamp on the right
	c.draw_line(bks_glow + Vector2(0, 26), bks_glow + Vector2(0, 104),
		Color(0.30, 0.22, 0.16), 8.0, true)
	c.draw_polygon(PackedVector2Array([bks_glow + Vector2(-36, 28),
		bks_glow + Vector2(36, 28), bks_glow + Vector2(23, -28),
		bks_glow + Vector2(-23, -28)]),
		PackedColorArray([Color(0.96, 0.72, 0.38)]))
	c.draw_circle(bks_glow + Vector2(0, 24), 11.0,
		Color(1.0, 0.92, 0.70))
	# the genre stack: three Romance in a row earned the ribbon
	var bks_specs: Array = [[1, -6.0], [3, 4.0], [1, -2.0],
		[1, 6.0], [1, 0.0]]
	var bks_names: Array = ["Mystery", "Romance", "Sci-Fi",
		"History", "Poetry"]
	var bks_gcols: Array[Color] = [Color(0.42, 0.27, 0.68),
		Color(0.70, 0.20, 0.36), Color(0.07, 0.44, 0.49),
		Color(0.62, 0.34, 0.09), Color(0.16, 0.46, 0.24)]
	var bks_widths: Array = [252.0, 230.0, 268.0, 276.0, 220.0]
	var bks_y: float = 118.0
	for bks_i in bks_specs.size():
		var bks_g: int = int(bks_specs[bks_i][0])
		var bks_off: float = float(bks_specs[bks_i][1])
		var bks_w: float = float(bks_widths[bks_g])
		bks_y -= 36.0
		var bks_cx: float = center.x + bks_off - 8.0
		var bks_cy: float = center.y + bks_y + 18.0
		rrect(c, Rect2(bks_cx - bks_w / 2.0 + 8, bks_cy - 13,
			bks_w - 6, 30), 6, Color(0.96, 0.92, 0.82))
		rrect(c, Rect2(bks_cx - bks_w / 2.0, bks_cy - 18,
			bks_w - 14, 36), 7, bks_gcols[bks_g],
			bks_gcols[bks_g].darkened(0.35), 3)
		c.draw_line(Vector2(bks_cx - bks_w / 2.0 + 16, bks_cy - 13),
			Vector2(bks_cx - bks_w / 2.0 + 16, bks_cy + 13),
			Color(1.0, 0.85, 0.45, 0.85), 4.0, true)
		dtext(c, str(bks_names[bks_g]),
			Vector2(bks_cx - 4, bks_cy - 1), 25,
			Color(0.98, 0.94, 0.84))
		if bks_i == bks_specs.size() - 1:
			var bks_rx: float = bks_cx + bks_w * 0.30
			c.draw_polygon(PackedVector2Array([
				Vector2(bks_rx - 9, bks_cy - 18),
				Vector2(bks_rx + 9, bks_cy - 18),
				Vector2(bks_rx + 9, bks_cy + 42),
				Vector2(bks_rx, bks_cy + 31),
				Vector2(bks_rx - 9, bks_cy + 42)]),
				PackedColorArray([accent2()]))
			c.draw_polygon(star_points(Vector2(bks_rx, bks_cy), 7, 3),
				PackedColorArray([Color(0.10, 0.25, 0.22)]))
	# sliding book above, guides to the stack top
	var bks_slide: float = sin(time_alive * 1.7) * 46.0
	var bks_pcx: float = center.x - 8.0 + bks_slide
	var bks_pcy: float = center.y - 118.0
	c.draw_line(Vector2(center.x - 130, center.y - 60),
		Vector2(center.x - 130, bks_pcy + 22),
		Color(1, 1, 1, 0.40), 2.5, true)
	c.draw_line(Vector2(center.x + 114, center.y - 60),
		Vector2(center.x + 114, bks_pcy + 22),
		Color(1, 1, 1, 0.40), 2.5, true)
	rrect(c, Rect2(bks_pcx - 118, bks_pcy - 13, 244, 30), 6,
		Color(0.96, 0.92, 0.82))
	rrect(c, Rect2(bks_pcx - 126, bks_pcy - 18, 238, 36), 7,
		bks_gcols[1], bks_gcols[1].darkened(0.35), 3)
	c.draw_polygon(heart_points(Vector2(bks_pcx - 82, bks_pcy), 14),
		PackedColorArray([Color(0.98, 0.94, 0.84)]))
	dtext(c, "Romance", Vector2(bks_pcx - 4, bks_pcy - 1), 25,
		Color(0.98, 0.94, 0.84))
	# shelf plank, rug and sleeping cat
	rrect(c, Rect2(center + Vector2(-168, 118), Vector2(336, 20)), 7,
		Color(0.42, 0.27, 0.16), Color(0.58, 0.39, 0.23), 3)
	var bks_rug := PackedVector2Array()
	for bks_s in 28:
		var bks_a: float = TAU * float(bks_s) / 28.0
		bks_rug.append(center + Vector2(cos(bks_a) * 186.0,
			150.0 + sin(bks_a) * 22.0))
	c.draw_polygon(bks_rug, PackedColorArray([Color(0.48, 0.22, 0.30)]))
	var bks_cat: Vector2 = center + Vector2(-128, 140)
	var bks_body := PackedVector2Array()
	for bks_s in 28:
		var bks_a2: float = TAU * float(bks_s) / 28.0
		bks_body.append(bks_cat + Vector2(cos(bks_a2) * 44.0,
			sin(bks_a2) * 20.0))
	c.draw_polygon(bks_body, PackedColorArray([Color(0.20, 0.17, 0.24)]))
	c.draw_circle(bks_cat + Vector2(38, -9), 19.0,
		Color(0.20, 0.17, 0.24))
	c.draw_polygon(PackedVector2Array([bks_cat + Vector2(25, -23),
		bks_cat + Vector2(33, -38), bks_cat + Vector2(40, -21)]),
		PackedColorArray([Color(0.20, 0.17, 0.24)]))
	c.draw_arc(bks_cat + Vector2(35, -7), 7.0, PI * 0.15, PI * 0.85,
		10, Color(0.85, 0.80, 0.88), 3.0, true)
	c.draw_polygon(star_points(center + Vector2(-158, -128), 17, 8),
		PackedColorArray([accent()]))
	for bks_k in 9:
		var bks_mp: Vector2 = center + Vector2(
			sin(float(bks_k * 47) * 1.93) * 160.0,
			-110.0 + float(bks_k % 4) * 58.0
			+ sin(time_alive * 1.4 + float(bks_k)) * 7.0)
		c.draw_circle(bks_mp, 3.0, Color(1.0, 0.90, 0.70, 0.55))
