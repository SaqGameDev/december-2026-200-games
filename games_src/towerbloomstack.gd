# Towerbloom Stack — one-tap tower stacker. Overhang is trimmed away,
# perfect drops regrow width and bloom a flower. Wind gusts at height.
extends "res://scripts/core.gd"

var blocks: Array = []      # {x, w, col} bottom..top, in world units (px)
var cur_x: float = 0.0
var cur_w: float = 340.0
var cur_dir: float = 1.0
var speed: float = 330.0
var cam_y: float = 0.0      # camera offset (px scrolled)
var falling_pieces: Array = []  # {x, w, y, vy, col, rot}
var perfect_streak: int = 0
var blooms: int = 0
var game_t: float = 0.0
var wind: float = 0.0
var wind_timer: float = 0.0
const BLOCK_H := 54.0
var palette: Array[Color] = [Color(1.0, 0.55, 0.65), Color(1.0, 0.72, 0.35),
	Color(1.0, 0.88, 0.40), Color(0.55, 0.92, 0.55), Color(0.40, 0.85, 0.95),
	Color(0.62, 0.60, 1.0), Color(0.92, 0.55, 0.95)]

func game_config() -> Dictionary:
	return {
		"title": "Towerbloom Stack",
		"subtitle": "Stack high. Bloom brighter.",
		"howto": "Tap anywhere to drop the sliding block.\n\nAny overhang is trimmed off, so your tower narrows with every sloppy drop. Land a perfect drop to regrow width, build your streak and bloom a flower.\n\nEvery 10 blocks the garden celebrates. From 12 blocks up, wind gusts nudge the sliding block.\n\nHow tall can your tower bloom?",
		"hint": "Tap to drop the block",
		"motif": "stack",
		"has_levels": false,
		"bg_top": Color(0.36, 0.62, 0.96), "bg_bot": Color(0.98, 0.78, 0.62),
		"accent": Color(1.0, 0.55, 0.65), "accent2": Color(0.35, 0.85, 0.55),
		"panel": Color(0.20, 0.34, 0.62, 0.94),
	}

func _base_y() -> float: return H() - 190.0

func reset_game() -> void:
	blocks = [{"x": W() / 2.0 - 190.0, "w": 380.0, "col": palette[0]}]
	cur_w = 340.0
	cur_x = 40.0
	cur_dir = 1.0
	speed = 330.0
	cam_y = 0.0
	falling_pieces.clear()
	perfect_streak = 0
	blooms = 0
	game_t = 0.0
	wind = 0.0
	wind_timer = 6.0

func _height() -> int:
	return blocks.size() - 1

func _block_screen_y(index: int) -> float:
	# index 0 = base; camera keeps the top ~9 blocks visible
	return _base_y() - index * BLOCK_H + cam_y

func press(_pos: Vector2) -> void:
	_drop()

func _drop() -> void:
	var top: Dictionary = blocks[blocks.size() - 1]
	var top_x := float(top["x"])
	var top_w := float(top["w"])
	var left := maxf(cur_x, top_x)
	var right := minf(cur_x + cur_w, top_x + top_w)
	var overlap := right - left
	var y := _block_screen_y(blocks.size())
	if overlap <= 6.0:
		falling_pieces.append({"x": cur_x, "w": cur_w, "y": y, "vy": 60.0,
			"col": palette[blocks.size() % palette.size()], "rot": 0.0})
		do_shake(10.0)
		game_over(false, "The tower toppled at %d blocks with %d blooms." % [_height(), blooms])
		return
	var perfect := absf(cur_x - top_x) <= 9.0
	# trimmed piece falls
	if cur_x < left - 2.0:
		falling_pieces.append({"x": cur_x, "w": left - cur_x, "y": y, "vy": 40.0,
			"col": palette[blocks.size() % palette.size()], "rot": -0.6})
	if cur_x + cur_w > right + 2.0:
		falling_pieces.append({"x": right, "w": cur_x + cur_w - right, "y": y, "vy": 40.0,
			"col": palette[blocks.size() % palette.size()], "rot": 0.6})
	var new_w := overlap
	var new_x := left
	if perfect:
		perfect_streak += 1
		new_w = minf(top_w + 16.0, 400.0)
		new_x = clampf(top_x + top_w / 2.0 - new_w / 2.0, 16.0, W() - new_w - 16.0)
		blooms += 1
		add_score(50 + perfect_streak * 25, Vector2(new_x + new_w / 2, y - 30), accent())
		popup(Vector2(W() / 2, 210), "PERFECT! ✿ x%d" % perfect_streak, accent())
		burst(Vector2(new_x + new_w / 2, y), Color(1.0, 0.62, 0.78), 22, 300.0)
		sfx("merge", 0.95 + perfect_streak * 0.05)
		buzz(24)
	else:
		perfect_streak = 0
		add_score(25, Vector2(new_x + new_w / 2, y - 24), Color.WHITE)
		sfx("hit", 1.15)
	blocks.append({"x": new_x, "w": new_w, "col": palette[(blocks.size()) % palette.size()]})
	if _height() % 10 == 0 and _height() > 0:
		add_score(200, Vector2(W() / 2, 280), accent2())
		popup(Vector2(W() / 2, 300), "%d BLOCKS! ✦" % _height(), accent2())
		sfx("levelup")
		for i in 3:
			burst(Vector2(W() * (0.25 + 0.25 * i), 360), palette[i * 2], 24, 340.0)
	# next slider
	cur_w = new_w
	speed = minf(330.0 + _height() * 17.0, 820.0)
	cur_dir = 1.0 if rng.randf() < 0.5 else -1.0
	cur_x = 24.0 if cur_dir > 0 else W() - cur_w - 24.0

func tick_game(delta: float) -> void:
	game_t += delta
	# wind gusts from height 12+
	if _height() >= 12:
		wind_timer -= delta
		if wind_timer <= 0.0:
			wind_timer = rng.randf_range(3.5, 6.5)
			wind = rng.randf_range(-1.0, 1.0) * 130.0
			if absf(wind) > 55.0:
				popup(Vector2(W() / 2, 170), "≋ Wind gust!", Color.WHITE)
	else:
		wind = 0.0
	cur_x += (speed * cur_dir + wind) * delta
	if cur_x < 14.0:
		cur_x = 14.0
		cur_dir = 1.0
	if cur_x + cur_w > W() - 14.0:
		cur_x = W() - 14.0 - cur_w
		cur_dir = -1.0
	# camera follows tower top
	var target_cam := maxf(0.0, (blocks.size() - 8) * BLOCK_H)
	cam_y = lerpf(cam_y, target_cam, minf(1.0, delta * 5.0))
	# falling trimmings
	var i := falling_pieces.size() - 1
	while i >= 0:
		var f: Dictionary = falling_pieces[i]
		f["vy"] = float(f["vy"]) + 1500.0 * delta
		f["y"] = float(f["y"]) + float(f["vy"]) * delta
		if float(f["y"]) > H() + 80:
			falling_pieces.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Height %d  •  ✿ %d" % [_height(), blooms]

func _draw_block(c: Control, x: float, y: float, w: float, colr: Color, ghost: bool = false) -> void:
	var cc := colr
	if ghost:
		cc.a = 0.92
	rrect(c, Rect2(x, y, w, BLOCK_H - 5), 13, cc, Color(1, 1, 1, 0.55), 2)
	rrect(c, Rect2(x + 6, y + 5, w - 12, 15), 7, Color(1, 1, 1, 0.38))
	# little windows
	var n := int(w / 64.0)
	for i in n:
		var wx := x + 22.0 + i * 64.0
		if wx + 24 < x + w - 10:
			rrect(c, Rect2(wx, y + 26, 24, 18), 5, Color(1, 0.96, 0.78, 0.9))

func _draw_bloom(c: Control, center: Vector2, s: float) -> void:
	for k in 5:
		var a := -PI / 2.0 + k * TAU / 5.0
		c.draw_circle(center + Vector2(cos(a), sin(a)) * s * 0.55, s * 0.48, Color(1.0, 0.62, 0.80))
	c.draw_circle(center, s * 0.36, Color(1.0, 0.85, 0.35))

func draw_game(c: Control) -> void:
	# sun + clouds
	c.draw_circle(Vector2(W() - 110, 190), 54, Color(1.0, 0.90, 0.55, 0.95))
	c.draw_circle(Vector2(W() - 110, 190), 74, Color(1.0, 0.90, 0.55, 0.30))
	for i in 4:
		var cx := fmod(i * 260.0 + time_alive * (12.0 + i * 5.0), W() + 240.0) - 120.0
		var cy := 170.0 + i * 130.0
		c.draw_circle(Vector2(cx, cy), 36, Color(1, 1, 1, 0.75))
		c.draw_circle(Vector2(cx + 42, cy + 6), 28, Color(1, 1, 1, 0.70))
		c.draw_circle(Vector2(cx - 42, cy + 8), 26, Color(1, 1, 1, 0.65))
	# ground (scrolls away)
	var gy := _base_y() + BLOCK_H + cam_y
	if gy < H() + 60:
		c.draw_rect(Rect2(0, gy, W(), H() - gy + 60), Color(0.38, 0.78, 0.42))
		for i in 14:
			var fx := 30.0 + i * (W() - 60.0) / 13.0
			_draw_bloom(c, Vector2(fx, gy + 34.0 + float(i % 3) * 16.0), 13.0)
	# tower
	for i in blocks.size():
		var b: Dictionary = blocks[i]
		var y := _block_screen_y(i)
		if y > H() + 60 or y < -90:
			continue
		_draw_block(c, float(b["x"]), y, float(b["w"]), b["col"])
		if i > 0 and i % 5 == 0:
			_draw_bloom(c, Vector2(float(b["x"]) + float(b["w"]) + 6, y + 16), 17.0)
	# falling trimmings
	for f in falling_pieces:
		_draw_block(c, float(f["x"]), float(f["y"]), float(f["w"]), f["col"], true)
	# slider + guide
	var sy := _block_screen_y(blocks.size())
	var top: Dictionary = blocks[blocks.size() - 1]
	c.draw_line(Vector2(float(top["x"]), sy + BLOCK_H), Vector2(float(top["x"]), sy - 6), Color(1, 1, 1, 0.35), 2.0, true)
	c.draw_line(Vector2(float(top["x"]) + float(top["w"]), sy + BLOCK_H),
		Vector2(float(top["x"]) + float(top["w"]), sy - 6), Color(1, 1, 1, 0.35), 2.0, true)
	_draw_block(c, cur_x, sy - 4.0 + sin(time_alive * 5.0) * 2.0, cur_w,
		palette[blocks.size() % palette.size()])
	if wind != 0.0 and absf(wind) > 20.0:
		dtext(c, "Wind %s" % ("→→" if wind > 0 else "←←"), Vector2(W() / 2, 140), 30, Color.WHITE)

func selftest_step(_i: int) -> void:
	var top: Dictionary = blocks[blocks.size() - 1]
	if absf(cur_x - float(top["x"])) < 26.0:
		press(Vector2(W() / 2, H() / 2))

# Menu motif (extracted verbatim from core draw_menu_art, "stack" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	var cols2: Array[Color] = [accent(), Color(1, 0.78, 0.35), accent2(), Color(0.5, 0.8, 1)]
	var widths := [168.0, 142.0, 154.0, 116.0]
	for i in 4:
		rrect(c, Rect2(center + Vector2(-widths[i] / 2, 62 - i * 40), Vector2(widths[i], 34)),
			10, cols2[i], Color(1, 1, 1, 0.6), 2)
	for k in 5:
		var a := -PI / 2.0 + k * TAU / 5.0
		c.draw_circle(center + Vector2(cos(a), sin(a)) * 20.0 + Vector2(0, -104), 17, Color(1, 0.62, 0.8))
	c.draw_circle(center + Vector2(0, -104), 13, Color(1, 0.86, 0.4))
