# Lighthouse Stack Keeper — one-tap segment stacker at night. The lamp
# room's beam sweeps once per rotation; the incoming striped segment is a
# faint ghost and is only fully revealed (crisp edges + drop guide) while
# the beam passes over it. Overhang trims, perfect drops regrow width.
# Reach the level's target height to light the coast.
extends "res://scripts/core.gd"

var blocks: Array = []        # {x, w, idx} bottom..top
var cur_x: float = 0.0
var cur_w: float = 330.0
var cur_dir: float = 1.0
var speed: float = 350.0
var cam_y: float = 0.0
var falling: Array = []       # {x, w, y, vy, idx, splashed}
var perfect_streak: int = 0
var game_t: float = 0.0
var beam_a: float = 0.0       # beam angle, rotates once per period
var reveal: float = 0.0       # 0 ghost .. 1 fully lit by the beam
var drop_anim: float = 0.0    # >0 while the segment falls into place
var crossings: int = 0        # centre crossings of the current slider
var prev_side: float = 0.0
var goal: int = 12
const SEG_H := 56.0
const RED := Color(0.86, 0.24, 0.26)
const CREAM := Color(0.97, 0.94, 0.86)

func game_config() -> Dictionary:
	return {
		"title": "Lighthouse Stack Keeper",
		"subtitle": "Stack by lamplight. Trust the beam.",
		"howto": "Tap anywhere to drop the striped segment sliding above your lighthouse.\n\nThe lamp room beam sweeps round once per rotation. Between sweeps the segment is only a faint ghost — it is fully revealed, with its drop guide, just while the beam passes over it. Judge the rest by timing and memory.\n\nOverhang is trimmed away. A perfect drop regrows width and builds your streak. Every six segments the fog horn sounds.\n\nReach the target height to complete the level. Miss the tower and the light goes out.",
		"hint": "Tap to drop — watch for the beam",
		"motif": "lighthouse",
		"has_levels": true,
		"bg_top": Color(0.04, 0.10, 0.24), "bg_bot": Color(0.05, 0.28, 0.38),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.35, 0.90, 0.85),
		"panel": Color(0.06, 0.14, 0.30, 0.94),
	}

func _base_y() -> float: return H() - 210.0
func _height() -> int: return blocks.size() - 1
func _seg_y(index: int) -> float: return _base_y() - index * SEG_H + cam_y
func _top() -> Dictionary: return blocks[blocks.size() - 1]
func _top_cx() -> float:
	var t: Dictionary = _top()
	return float(t["x"]) + float(t["w"]) / 2.0
func _beam_period() -> float: return maxf(2.9, 3.8 - float(mini(level, 6)) * 0.12)
func _lamp_pos() -> Vector2: return Vector2(_top_cx(), _seg_y(blocks.size() - 1) - 52.0)

func reset_game() -> void:
	goal = mini(6 + level * 6, 30)  # cap: 156 at L25; width only regrows on +-10px perfects at up to 740px/s, one miss ends it (Pass 10)
	blocks = [{"x": W() / 2.0 - 180.0, "w": 360.0, "idx": 0}]
	cur_w = 330.0
	cur_x = 14.0
	cur_dir = 1.0
	speed = 350.0 + float(level - 1) * 22.0
	cam_y = 0.0
	falling.clear()
	perfect_streak = 0
	game_t = 0.0
	# beam points straight up (full reveal) at about t = 0.45s
	beam_a = -PI / 2.0 - TAU / _beam_period() * 0.45
	reveal = 0.0
	drop_anim = 0.0
	crossings = 0
	prev_side = -1.0

func press(_pos: Vector2) -> void:
	if drop_anim > 0.0:
		return
	drop_anim = 0.0001
	sfx("tap", 0.9)

func _resolve_drop() -> void:
	var top: Dictionary = _top()
	var top_x := float(top["x"])
	var top_w := float(top["w"])
	var left := maxf(cur_x, top_x)
	var right := minf(cur_x + cur_w, top_x + top_w)
	var overlap := right - left
	var y := _seg_y(blocks.size())
	var idx := blocks.size()
	if overlap <= 10.0:
		falling.append({"x": cur_x, "w": cur_w, "y": y, "vy": 60.0, "idx": idx, "splashed": false})
		do_shake(11.0)
		sfx("fail", 0.8)
		game_over(false, "The segment fell into the sea at height %d of %d." % [_height(), goal])
		return
	var perfect := absf(cur_x - top_x) <= 10.0
	if cur_x < left - 2.0:
		falling.append({"x": cur_x, "w": left - cur_x, "y": y, "vy": 40.0, "idx": idx, "splashed": false})
	if cur_x + cur_w > right + 2.0:
		falling.append({"x": right, "w": cur_x + cur_w - right, "y": y, "vy": 40.0, "idx": idx, "splashed": false})
	var new_w := overlap
	var new_x := left
	if perfect:
		perfect_streak += 1
		new_w = minf(top_w + 18.0, 400.0)
		new_x = clampf(top_x + top_w / 2.0 - new_w / 2.0, 14.0, W() - new_w - 14.0)
		add_score(60 + perfect_streak * 30, Vector2(new_x + new_w / 2.0, y - 36.0), accent())
		popup(Vector2(W() / 2.0, 216.0), "PERFECT! x%d" % perfect_streak, accent())
		burst(Vector2(new_x + new_w / 2.0, y + 8.0), Color(1.0, 0.82, 0.40), 24, 310.0)
		sfx("merge", 0.95 + float(perfect_streak) * 0.05)
		buzz(24)
	else:
		perfect_streak = 0
		add_score(25 + _height() * 2, Vector2(new_x + new_w / 2.0, y - 28.0), Color.WHITE)
		sfx("hit", 1.1)
		buzz(14)
	blocks.append({"x": new_x, "w": new_w, "idx": idx})
	if _height() >= goal:
		add_score(300 + int(new_w), Vector2(W() / 2.0, 300.0), accent())
		game_over(true, "Height %d reached — the beam guides every ship home." % _height())
		return
	if _height() % 6 == 0:
		add_score(150, Vector2(W() / 2.0, 268.0), accent2())
		popup(Vector2(W() / 2.0, 300.0), "Fog horn! %d high" % _height(), accent2())
		sfx("levelup", 0.5)  # low fog-horn blast
		buzz(45)
		for i in 3:
			burst(Vector2(W() * (0.25 + 0.25 * float(i)), 380.0), accent2(), 20, 320.0)
	_spawn_next(new_w)

func _spawn_next(new_w: float) -> void:
	cur_w = new_w
	speed = minf(350.0 + float(level - 1) * 22.0 + float(_height()) * 13.0, 740.0)
	var side := 1.0 if rng.randf() < 0.5 else -1.0
	var offset := minf(300.0, W() / 2.0 - cur_w / 2.0 - 16.0)
	var cx := clampf(_top_cx() + side * offset, cur_w / 2.0 + 14.0, W() - cur_w / 2.0 - 14.0)
	cur_x = cx - cur_w / 2.0
	cur_dir = -side
	crossings = 0
	prev_side = signf(cx - _top_cx())
	if prev_side == 0.0:
		prev_side = side

func tick_game(delta: float) -> void:
	game_t += delta
	beam_a = wrapf(beam_a + TAU / _beam_period() * delta, -PI, PI)
	if drop_anim > 0.0:
		drop_anim += delta / 0.14
		if drop_anim >= 1.0:
			drop_anim = 0.0
			_resolve_drop()
	else:
		cur_x += speed * cur_dir * delta
		if cur_x < 14.0:
			cur_x = 14.0
			cur_dir = 1.0
		if cur_x + cur_w > W() - 14.0:
			cur_x = W() - 14.0 - cur_w
			cur_dir = -1.0
		var side := signf(cur_x + cur_w / 2.0 - _top_cx())
		if side != 0.0 and prev_side != 0.0 and side != prev_side:
			crossings += 1
		if side != 0.0:
			prev_side = side
	# reveal: how squarely the beam points at the incoming segment
	var slider_c := Vector2(cur_x + cur_w / 2.0, _slider_y() + SEG_H / 2.0)
	var want := (slider_c - _lamp_pos()).angle()
	var diff := absf(wrapf(beam_a - want, -PI, PI))
	reveal = clampf(1.0 - diff / 0.62, 0.0, 1.0)
	# camera keeps the lamp room and slider in frame
	var target_cam := maxf(0.0, float(blocks.size() - 11) * SEG_H)
	cam_y = lerpf(cam_y, target_cam, minf(1.0, delta * 5.0))
	var sea_y := _base_y() + SEG_H + cam_y + 30.0
	var i := falling.size() - 1
	while i >= 0:
		var f: Dictionary = falling[i]
		f["vy"] = float(f["vy"]) + 1500.0 * delta
		f["y"] = float(f["y"]) + float(f["vy"]) * delta
		if not bool(f["splashed"]) and float(f["y"]) + SEG_H > sea_y and sea_y < H():
			f["splashed"] = true
			burst(Vector2(float(f["x"]) + float(f["w"]) / 2.0, sea_y),
				Color(0.75, 0.92, 1.0), 18, 240.0)
			sfx("bounce", 0.6)
		if float(f["y"]) > H() + 90.0:
			falling.remove_at(i)
		i -= 1

func _slider_y() -> float:
	var landing := _seg_y(blocks.size())
	if drop_anim > 0.0:
		return lerpf(landing - 100.0, landing, clampf(drop_anim, 0.0, 1.0))
	return landing - 100.0 + sin(time_alive * 4.2) * 2.5

func hud_text() -> String:
	return "Height %d/%d" % [_height(), goal]

# ---------------------------------------------------------------- drawing
func _draw_segment(c: Control, x: float, y: float, w: float, idx: int, alpha: float) -> void:
	var base := RED if idx % 2 == 0 else CREAM
	base.a = alpha
	var inset := minf(7.0, w * 0.04)
	var pts := PackedVector2Array([
		Vector2(x + inset, y), Vector2(x + w - inset, y),
		Vector2(x + w, y + SEG_H - 5.0), Vector2(x, y + SEG_H - 5.0)])
	c.draw_polygon(pts, PackedColorArray([base]))
	# shading: dark foot band, lit edge, outline
	var dark := base.darkened(0.28)
	dark.a = alpha
	c.draw_rect(Rect2(x + 2.0, y + SEG_H - 16.0, w - 4.0, 11.0), dark)
	var edge := Color(1, 1, 1, 0.55 * alpha)
	c.draw_polyline(PackedVector2Array([pts[0], pts[1], pts[2], pts[3], pts[0]]), edge, 2.5, true)
	c.draw_line(Vector2(x + inset + 5.0, y + 4.0), Vector2(x + 7.0, y + SEG_H - 10.0),
		Color(1, 1, 1, 0.30 * alpha), 5.0, true)
	# rivets along the foot band
	var n := int(w / 46.0)
	for i in n:
		var rx := x + 24.0 + float(i) * 46.0
		if rx < x + w - 14.0:
			c.draw_circle(Vector2(rx, y + SEG_H - 10.5), 2.6, Color(0.15, 0.12, 0.14, 0.65 * alpha))
	# lit keeper window
	if w > 96.0:
		var wx := x + w / 2.0
		rrect(c, Rect2(wx - 13.0, y + 13.0, 26.0, 30.0), 9,
			Color(1.0, 0.80, 0.42, alpha), Color(0.25, 0.16, 0.14, alpha), 3)
		c.draw_line(Vector2(wx, y + 14.0), Vector2(wx, y + 42.0), Color(0.25, 0.16, 0.14, alpha), 3.0, true)
		c.draw_line(Vector2(wx - 12.0, y + 28.0), Vector2(wx + 12.0, y + 28.0),
			Color(0.25, 0.16, 0.14, alpha), 3.0, true)

func _draw_lamp_room(c: Control) -> void:
	var top: Dictionary = _top()
	var cx := _top_cx()
	var ty := _seg_y(blocks.size() - 1)
	# gallery platform + railing
	var gw := maxf(float(top["w"]) + 34.0, 168.0)
	rrect(c, Rect2(cx - gw / 2.0, ty - 13.0, gw, 13.0), 5, Color(0.16, 0.18, 0.26),
		Color(1, 1, 1, 0.45), 2)
	var posts := int(gw / 26.0)
	for i in posts + 1:
		var px := cx - gw / 2.0 + 6.0 + float(i) * (gw - 12.0) / float(maxi(posts, 1))
		if absf(px - cx) > 44.0:
			c.draw_line(Vector2(px, ty - 13.0), Vector2(px, ty - 34.0), Color(0.85, 0.88, 0.95, 0.8), 3.0, true)
	c.draw_line(Vector2(cx - gw / 2.0 + 4.0, ty - 34.0), Vector2(cx - 46.0, ty - 34.0),
		Color(0.85, 0.88, 0.95, 0.8), 3.0, true)
	c.draw_line(Vector2(cx + 46.0, ty - 34.0), Vector2(cx + gw / 2.0 - 4.0, ty - 34.0),
		Color(0.85, 0.88, 0.95, 0.8), 3.0, true)
	# lamp glass with pulsing glow
	var lamp := _lamp_pos()
	var glow := 0.55 + 0.45 * reveal
	c.draw_circle(lamp, 62.0 + sin(time_alive * 3.0) * 4.0, Color(1.0, 0.78, 0.38, 0.16 * glow + 0.08))
	c.draw_circle(lamp, 40.0, Color(1.0, 0.82, 0.45, 0.22 * glow + 0.10))
	rrect(c, Rect2(cx - 37.0, ty - 76.0, 74.0, 63.0), 8, Color(1.0, 0.80, 0.42),
		Color(0.16, 0.14, 0.20), 4)
	for i in 3:
		var mx := cx - 18.5 + float(i) * 18.5
		c.draw_line(Vector2(mx, ty - 75.0), Vector2(mx, ty - 14.0), Color(0.16, 0.14, 0.20, 0.85), 4.0, true)
	c.draw_circle(lamp, 13.0, Color(1.0, 0.96, 0.82))
	# cone roof + finial
	c.draw_polygon(PackedVector2Array([
		Vector2(cx - 48.0, ty - 76.0), Vector2(cx + 48.0, ty - 76.0), Vector2(cx, ty - 118.0)]),
		PackedColorArray([RED.darkened(0.08)]))
	c.draw_circle(Vector2(cx, ty - 122.0), 7.0, accent())

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	var sea_y := _base_y() + SEG_H + cam_y + 30.0
	# moon with crescent shadow
	c.draw_circle(Vector2(w - 118.0, 196.0), 52.0, Color(0.98, 0.95, 0.82, 0.22))
	c.draw_circle(Vector2(w - 118.0, 196.0), 38.0, Color(0.98, 0.95, 0.82))
	c.draw_circle(Vector2(w - 100.0, 184.0), 33.0, Color(0.05, 0.13, 0.28))
	# drifting fog bands (parallax with camera)
	for k in 3:
		var fy := fmod(float(k) * 360.0 - cam_y * 0.55 + sin(time_alive * 0.4 + float(k)) * 14.0, h + 240.0) - 120.0
		rrect(c, Rect2(-40.0, fy, w + 80.0, 44.0), 22, Color(0.85, 0.92, 1.0, 0.055))
		rrect(c, Rect2(60.0, fy + 30.0, w - 40.0, 30.0), 15, Color(0.85, 0.92, 1.0, 0.045))
	# sea, distant headland and a bobbing ship
	if sea_y < h + 40.0:
		c.draw_rect(Rect2(0, sea_y, w, h - sea_y + 40.0), Color(0.04, 0.30, 0.42))
		for row in 4:
			var wy := sea_y + 26.0 + float(row) * 34.0
			if wy > h + 10.0:
				break
			var pts := PackedVector2Array()
			for i in 25:
				var px := float(i) * w / 24.0
				pts.append(Vector2(px, wy + sin(px * 0.045 + time_alive * 2.2 + float(row) * 1.7) * 4.5))
			c.draw_polyline(pts, Color(0.65, 0.88, 0.98, 0.35 - float(row) * 0.06), 3.0, true)
		c.draw_polygon(PackedVector2Array([
			Vector2(0, sea_y + 6.0), Vector2(120.0, sea_y - 34.0),
			Vector2(230.0, sea_y + 6.0)]), PackedColorArray([Color(0.05, 0.14, 0.24)]))
		var ship := Vector2(w - 128.0 + sin(time_alive * 0.35) * 16.0,
			sea_y - 16.0 + sin(time_alive * 1.8) * 3.0)
		c.draw_polygon(PackedVector2Array([
			ship + Vector2(-42, 0), ship + Vector2(42, 0),
			ship + Vector2(28, 17), ship + Vector2(-28, 17)]),
			PackedColorArray([Color(0.10, 0.12, 0.20)]))
		c.draw_line(ship + Vector2(0, 0), ship + Vector2(0, -46), Color(0.10, 0.12, 0.20), 4.0, true)
		c.draw_polygon(PackedVector2Array([
			ship + Vector2(3, -44), ship + Vector2(3, -6), ship + Vector2(30, -6)]),
			PackedColorArray([Color(0.92, 0.94, 0.96, 0.92)]))
		c.draw_circle(ship + Vector2(-30, -8), 4.5, Color(1.0, 0.75, 0.40))
	# sweeping beam (behind the tower)
	var lamp := _lamp_pos()
	var dir := Vector2(cos(beam_a), sin(beam_a))
	for spec in [[0.17, 0.10], [0.085, 0.16]]:
		var spread := float(spec[0])
		var a1 := beam_a - spread
		var a2 := beam_a + spread
		c.draw_polygon(PackedVector2Array([
			lamp, lamp + Vector2(cos(a1), sin(a1)) * 980.0,
			lamp + dir * 1040.0, lamp + Vector2(cos(a2), sin(a2)) * 980.0]),
			PackedColorArray([Color(1.0, 0.84, 0.45, float(spec[1]) + 0.07 * reveal)]))
	# rock island + keeper's cottage
	var rock_y := _base_y() + SEG_H + cam_y
	if rock_y < h + 90.0:
		var cx := w / 2.0
		c.draw_polygon(PackedVector2Array([
			Vector2(cx - 300.0, rock_y + 88.0), Vector2(cx - 238.0, rock_y + 18.0),
			Vector2(cx - 150.0, rock_y - 4.0), Vector2(cx + 160.0, rock_y - 4.0),
			Vector2(cx + 246.0, rock_y + 22.0), Vector2(cx + 308.0, rock_y + 88.0)]),
			PackedColorArray([Color(0.13, 0.16, 0.24)]))
		c.draw_polyline(PackedVector2Array([
			Vector2(cx - 238.0, rock_y + 18.0), Vector2(cx - 150.0, rock_y - 4.0),
			Vector2(cx + 160.0, rock_y - 4.0), Vector2(cx + 246.0, rock_y + 22.0)]),
			Color(0.55, 0.68, 0.82, 0.6), 4.0, true)
		for i in 7:
			var fx := cx - 270.0 + float(i) * 88.0 + sin(time_alive * 2.6 + float(i) * 2.1) * 9.0
			c.draw_arc(Vector2(fx, rock_y + 66.0), 30.0, PI * 1.08, PI * 1.92, 16,
				Color(0.85, 0.95, 1.0, 0.55), 4.0, true)
		var house := Vector2(cx - 252.0, rock_y - 4.0)
		rrect(c, Rect2(house.x, house.y - 56.0, 78.0, 56.0), 5, CREAM.darkened(0.12),
			Color(0.16, 0.14, 0.20, 0.7), 3)
		c.draw_polygon(PackedVector2Array([
			house + Vector2(-8, -56), house + Vector2(86, -56), house + Vector2(39, -92)]),
			PackedColorArray([RED.darkened(0.15)]))
		rrect(c, Rect2(house.x + 26.0, house.y - 40.0, 24.0, 26.0), 5,
			Color(1.0, 0.80, 0.42), Color(0.25, 0.16, 0.14), 3)
		for i in 3:
			var puff := fmod(time_alive * 22.0 + float(i) * 26.0, 78.0)
			c.draw_circle(house + Vector2(62.0 + puff * 0.22, -86.0 - puff),
				6.0 + puff * 0.13, Color(0.9, 0.93, 0.98, 0.34 * (1.0 - puff / 78.0)))
	# tower segments + milestone flags
	for i in blocks.size():
		var b: Dictionary = blocks[i]
		var y := _seg_y(i)
		if y > h + 70.0 or y < -100.0:
			continue
		_draw_segment(c, float(b["x"]), y, float(b["w"]), int(b["idx"]), 1.0)
		if i > 0 and i % 6 == 0:
			var fx := float(b["x"]) + float(b["w"]) + 4.0
			c.draw_line(Vector2(fx, y + 30.0), Vector2(fx, y - 16.0), Color(0.9, 0.92, 0.96), 3.5, true)
			var wave := sin(time_alive * 6.0 + float(i)) * 3.0
			c.draw_polygon(PackedVector2Array([
				Vector2(fx, y - 16.0), Vector2(fx + 34.0, y - 8.0 + wave), Vector2(fx, y + 1.0)]),
				PackedColorArray([accent2()]))
	_draw_lamp_room(c)
	# falling trimmings
	for f in falling:
		_draw_segment(c, float(f["x"]), float(f["y"]), float(f["w"]), int(f["idx"]), 0.95)
	# incoming segment: ghost until the beam reveals it
	if state == ST_OVER:
		_draw_progress(c, w)
		return
	var sy := _slider_y()
	var alpha := 0.16 + 0.84 * reveal
	if reveal > 0.45 and drop_anim <= 0.0:
		var landing := _seg_y(blocks.size())
		var guide := Color(1.0, 0.86, 0.45, 0.75 * reveal)
		for gx in [cur_x, cur_x + cur_w]:
			var yy := sy + SEG_H + 4.0
			while yy < landing + SEG_H - 6.0:
				c.draw_line(Vector2(gx, yy), Vector2(gx, minf(yy + 13.0, landing + SEG_H - 6.0)), guide, 3.5, true)
				yy += 22.0
		c.draw_rect(Rect2(cur_x, landing, cur_w, SEG_H - 5.0),
			Color(1.0, 0.86, 0.45, 0.16 * reveal), false, 3.0)
	var rope_a := 0.10 + 0.45 * reveal
	c.draw_line(Vector2(cur_x + 26.0, sy + 2.0), Vector2(cur_x + cur_w * 0.38, 112.0),
		Color(0.9, 0.92, 0.96, rope_a), 3.0, true)
	c.draw_line(Vector2(cur_x + cur_w - 26.0, sy + 2.0), Vector2(cur_x + cur_w * 0.62, 112.0),
		Color(0.9, 0.92, 0.96, rope_a), 3.0, true)
	_draw_segment(c, cur_x, sy, cur_w, blocks.size(), alpha)
	if reveal > 0.72 and drop_anim <= 0.0:
		dtext(c, "BEAM!", Vector2(cur_x + cur_w / 2.0, sy - 26.0), 27, accent())
	_draw_progress(c, w)

func _draw_progress(c: Control, w: float) -> void:
	# progress panel under the HUD
	rrect(c, Rect2(28.0, 116.0, w - 56.0, 66.0), 24, panel_col(), Color(1, 1, 1, 0.20), 2)
	dtext(c, "Lv %d" % level, Vector2(96.0, 149.0), 30, ink())
	var frac := clampf(float(_height()) / float(goal), 0.0, 1.0)
	rrect(c, Rect2(158.0, 136.0, w - 158.0 - 168.0, 26.0), 13, Color(0, 0, 0, 0.45))
	if frac > 0.01:
		rrect(c, Rect2(158.0, 136.0, (w - 326.0) * frac, 26.0), 13, accent())
	rrect(c, Rect2(158.0 + (w - 326.0) / 2.0 - 76.0, 133.0, 152.0, 32.0), 16, Color(0.98, 0.94, 0.80, 0.94))
	dtext(c, "%d / %d" % [_height(), goal], Vector2(158.0 + (w - 326.0) / 2.0, 150.0), 26,
		Color(0.10, 0.12, 0.20))
	if perfect_streak >= 2:
		dtext(c, "Streak x%d" % perfect_streak, Vector2(w - 104.0, 149.0), 27, accent())
	else:
		dtext(c, "Beam %s" % ("ON" if reveal > 0.45 else "…"), Vector2(w - 104.0, 149.0), 27,
			accent() if reveal > 0.45 else Color(1, 1, 1, 0.85))

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	var bob := sin(time_alive * 1.6) * 5.0
	c.draw_circle(center + Vector2(0, 6), 150.0, Color(accent(), 0.13))
	c.draw_circle(Vector2(W() - 128.0, center.y - 128.0), 34.0, Color(0.98, 0.95, 0.82))
	c.draw_circle(Vector2(W() - 112.0, center.y - 138.0), 29.0, bg_top())
	# rotating beam from the lamp
	var lamp := center + Vector2(0, -95.0 + bob)
	var a := time_alive * TAU / 3.8 - PI / 2.0
	for spec in [[0.17, 0.10], [0.085, 0.17]]:
		var spread := float(spec[0])
		c.draw_polygon(PackedVector2Array([
			lamp, lamp + Vector2(cos(a - spread), sin(a - spread)) * 430.0,
			lamp + Vector2(cos(a), sin(a)) * 470.0,
			lamp + Vector2(cos(a + spread), sin(a + spread)) * 430.0]),
			PackedColorArray([Color(1.0, 0.84, 0.45, float(spec[1]))]))
	# striped tower, narrowing as it rises
	var widths := [196.0, 176.0, 156.0]
	for i in 3:
		var y := center.y + 48.0 - float(i) * 52.0 + bob
		_draw_segment(c, center.x - widths[i] / 2.0, y, widths[i], i, 1.0)
	# gallery + lamp room
	rrect(c, Rect2(center.x - 92.0, center.y - 69.0 + bob, 184.0, 13.0), 5,
		Color(0.16, 0.18, 0.26), Color(1, 1, 1, 0.45), 2)
	c.draw_circle(lamp, 46.0, Color(1.0, 0.82, 0.45, 0.28))
	rrect(c, Rect2(center.x - 37.0, center.y - 121.0 + bob, 74.0, 52.0), 8,
		Color(1.0, 0.80, 0.42), Color(0.16, 0.14, 0.20), 4)
	c.draw_circle(lamp + Vector2(0, -6), 12.0, Color(1.0, 0.96, 0.82))
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-48, -121 + bob), center + Vector2(48, -121 + bob),
		center + Vector2(0, -158 + bob)]), PackedColorArray([RED.darkened(0.08)]))
	# rock + waves
	c.draw_polygon(PackedVector2Array([
		center + Vector2(-210, 152), center + Vector2(-140, 104),
		center + Vector2(140, 104), center + Vector2(212, 152)]),
		PackedColorArray([Color(0.13, 0.16, 0.24)]))
	for i in 5:
		var fx := center.x - 190.0 + float(i) * 94.0 + sin(time_alive * 2.6 + float(i) * 2.1) * 8.0
		c.draw_arc(Vector2(fx, center.y + 146.0), 34.0, PI * 1.08, PI * 1.92, 16,
			Color(0.75, 0.92, 1.0, 0.65), 4.5, true)

func selftest_step(_i: int) -> void:
	if drop_anim > 0.0:
		return
	# mostly centred drops, a deliberate offset now and then so trims and
	# streaks show; every fourth segment let it pass once before dropping
	var offsets := [0.0, 0.0, 36.0, 0.0, -30.0, 0.0, 44.0, 0.0, 0.0, -38.0]
	if _height() % 4 == 3 and crossings < 1:
		return
	var top: Dictionary = _top()
	var target := float(top["x"]) + float(offsets[_height() % offsets.size()])
	if absf(cur_x - target) <= 17.0:
		press(Vector2(W() / 2.0, H() / 2.0))
