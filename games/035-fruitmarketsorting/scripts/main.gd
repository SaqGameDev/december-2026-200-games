# Fruit Market Sorting — sort conveyor fruit into the right crates.
# Ripe fruit goes to its type crate, pale unripe fruit to the ripening
# tray, bruised fruit (brown spot) to the juice bin, golden fruit anywhere.
# Wrong crates, expired patience and a full belt each cost a strike.
extends "res://scripts/core.gd"

# fruit types: 0 apple, 1 orange, 2 pear
# fruit kinds: 0 ripe, 1 unripe (pale), 2 bruised, 3 golden
# crates: 0 apple, 1 orange, 2 pear, 3 ripening tray, 4 juice bin
const CRATE_NAMES := ["APPLES", "ORANGES", "PEARS", "RIPENING TRAY", "JUICE BIN"]
const BELT_MAX := 5

var queue: Array = []        # fruit dicts on the belt
var flying: Array = []       # sorted fruit animating into a crate
var splats: Array = []       # {p, t, col} splat marks
var sorted_count: int = 0
var goal: int = 12
var strikes: int = 0
var combo: int = 0
var spawn_t: float = 0.0
var spawn_every: float = 2.0
var patience_max: float = 14.0
var drag_fruit: Dictionary = {}
var drag_pos := Vector2.ZERO
var drag_moved: float = 0.0
var selected: Dictionary = {}
var crate_flash: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var crate_good: Array = [true, true, true, true, true]
var belt_scroll: float = 0.0
var bot_t: int = 0

var ripe_cols: Array[Color] = [Color(0.90, 0.20, 0.20), Color(0.98, 0.55, 0.10),
	Color(0.55, 0.80, 0.25)]
var pale_cols: Array[Color] = [Color(0.96, 0.72, 0.62), Color(0.98, 0.82, 0.52),
	Color(0.82, 0.92, 0.60)]

func game_config() -> Dictionary:
	return {
		"title": "Fruit Market Sorting",
		"subtitle": "Sort the stall's fruit before the belt backs up.",
		"howto": "Drag each fruit from the belt to the right crate — or tap a fruit, then tap its crate.\n\nRipe fruit goes to its own crate: apples, oranges or pears.\n\nPale, unripe fruit goes to the RIPENING TRAY. Fruit with a brown bruise spot goes to the JUICE BIN, whatever type it is. Golden ★ fruit can go in any crate for a bonus.\n\nWatch the patience bar under each fruit. A wrong crate, a fruit left too long, or a full belt costs a strike — three strikes close the stall. Sort the level's quota to win!",
		"hint": "Drag fruit to the right crate",
		"motif": "fruitcrate",
		"has_levels": true,
		"bg_top": Color(1.0, 0.878, 0.631), "bg_bot": Color(1.0, 0.635, 0.369),
		"accent": Color(0.851, 0.227, 0.169), "accent2": Color(0.180, 0.620, 0.341),
		"panel": Color(0.98, 0.92, 0.80, 0.96),
		"ink": Color(0.251, 0.149, 0.059),
	}

# ---------------------------------------------------------------- layout
func _belt_y() -> float:
	return H() * 0.335

func _slot_pos(i: int) -> Vector2:
	var spread := minf(W() - 150.0, 560.0)
	var x := W() / 2.0 - spread / 2.0 + spread * float(i) / float(BELT_MAX - 1)
	return Vector2(x, _belt_y())

func _crate_rect(i: int) -> Rect2:
	var top := H() * 0.505
	var bottom := H() - 150.0
	var row_h := (bottom - top - 22.0) / 2.0
	var margin := 26.0
	if i < 3:
		var cw := (W() - margin * 2.0 - 32.0) / 3.0
		return Rect2(margin + i * (cw + 16.0), top, cw, row_h)
	var cw2 := (W() - margin * 2.0 - 18.0) / 2.0
	return Rect2(margin + (i - 3) * (cw2 + 18.0), top + row_h + 22.0, cw2, row_h)

func _crate_at(pos: Vector2) -> int:
	for i in 5:
		if _crate_rect(i).grow(8.0).has_point(pos):
			return i
	return -1

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	queue.clear()
	flying.clear()
	splats.clear()
	sorted_count = 0
	strikes = 0
	combo = 0
	goal = mini(10 + level * 3, 34)
	spawn_every = maxf(2.3 - level * 0.16, 1.05)
	patience_max = maxf(15.0 - level * 0.7, 8.5)
	spawn_t = spawn_every
	drag_fruit = {}
	selected = {}
	crate_flash = [0.0, 0.0, 0.0, 0.0, 0.0]
	bot_t = 0
	for i in 3:
		_spawn_fruit(true)

func _spawn_fruit(initial: bool = false) -> void:
	var roll := rng.randf()
	var bruise_p := minf(0.10 + level * 0.015, 0.24)
	var unripe_p := minf(0.14 + level * 0.015, 0.28)
	var kind := 0
	if roll < 0.05:
		kind = 3
	elif roll < 0.05 + bruise_p:
		kind = 2
	elif roll < 0.05 + bruise_p + unripe_p:
		kind = 1
	var start := _slot_pos(queue.size())
	if not initial:
		start = Vector2(-70.0, _belt_y())
	queue.append({
		"ftype": rng.randi_range(0, 2), "kind": kind,
		"p": start, "patience": patience_max, "phase": rng.randf() * TAU,
	})

func _correct_crate(f: Dictionary) -> int:
	var kind := int(f["kind"])
	if kind == 3:
		return -2  # golden: any crate
	if kind == 2:
		return 4   # bruised -> juice bin
	if kind == 1:
		return 3   # unripe -> ripening tray
	return int(f["ftype"])

func _fruit_col(f: Dictionary) -> Color:
	var kind := int(f["kind"])
	if kind == 3:
		return Color(1.0, 0.80, 0.22)
	if kind == 1:
		return pale_cols[int(f["ftype"])]
	return ripe_cols[int(f["ftype"])]

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	var crate := _crate_at(pos)
	if crate >= 0 and not selected.is_empty() and queue.has(selected):
		var f: Dictionary = selected
		selected = {}
		_sort_fruit(f, crate)
		return
	# pick up the nearest fruit
	var best: Dictionary = {}
	var best_d := 96.0
	for f in queue:
		var d := pos.distance_to(f["p"])
		if d < best_d:
			best_d = d
			best = f
	if not best.is_empty():
		drag_fruit = best
		drag_pos = pos
		drag_moved = 0.0
		sfx("tap", 1.25)

func drag(pos: Vector2, rel: Vector2) -> void:
	if not drag_fruit.is_empty():
		drag_pos = pos
		drag_moved += rel.length()

func release(pos: Vector2) -> void:
	if drag_fruit.is_empty():
		return
	var f: Dictionary = drag_fruit
	drag_fruit = {}
	var crate := _crate_at(pos)
	if crate >= 0 and queue.has(f):
		selected = {}
		_sort_fruit(f, crate)
	elif drag_moved < 26.0:
		# a tap: select it, then tap a crate
		selected = f
		sfx("select", 1.2)
		popup((f["p"] as Vector2) + Vector2(0, -84), "Now tap its crate", ink())
	else:
		selected = {}

func _sort_fruit(f: Dictionary, crate: int) -> void:
	if not queue.has(f):
		return
	queue.erase(f)
	var want := _correct_crate(f)
	var rect := _crate_rect(crate)
	var target := rect.get_center() + Vector2(0, -rect.size.y * 0.18)
	flying.append({"p": f["p"], "target": target, "t": 0.0,
		"ftype": int(f["ftype"]), "kind": int(f["kind"]), "phase": float(f["phase"])})
	if want == -2 or want == crate:
		combo += 1
		sorted_count += 1
		var pts := 100 + mini(combo - 1, 8) * 10
		if int(f["kind"]) == 3:
			pts = 250
		elif int(f["kind"]) == 2:
			pts = 120
		elif int(f["kind"]) == 1:
			pts = 90
		add_score(pts, target + Vector2(0, -70), Color(0.16, 0.55, 0.25))
		if combo >= 4:
			popup(Vector2(W() / 2, H() * 0.44), "Combo x%d!" % combo, accent())
		crate_flash[crate] = 0.45
		crate_good[crate] = true
		sfx("collect", 0.95 + mini(combo, 8) * 0.045)
		buzz(16)
		if sorted_count >= goal:
			var bonus := (3 - strikes) * 150
			add_score(bonus, Vector2(W() / 2, H() * 0.40), accent())
			game_over(true, "Quota sorted: %d fruit with %d strike%s. Stall bonus +%d." % [
				sorted_count, strikes, "" if strikes == 1 else "s", bonus])
	else:
		combo = 0
		crate_flash[crate] = 0.55
		crate_good[crate] = false
		splats.append({"p": target, "t": 0.0, "col": _fruit_col(f)})
		_strike("Wrong crate! %s" % _rule_hint(f))

func _rule_hint(f: Dictionary) -> String:
	match int(f["kind"]):
		1: return "Pale fruit → ripening tray."
		2: return "Bruised fruit → juice bin."
		_: return "That fruit has its own crate."

func _strike(msg: String) -> void:
	strikes += 1
	combo = 0
	do_shake(9.0)
	buzz(70)
	popup(Vector2(W() / 2, H() * 0.44), "✕ " + msg, Color(0.75, 0.12, 0.10))
	sfx("fail", 1.0)
	if strikes >= 3 and state == ST_PLAYING:
		game_over(false, "Three strikes — the stall closes. Sorted %d of %d fruit." % [sorted_count, goal])

func tick_game(delta: float) -> void:
	belt_scroll = fmod(belt_scroll + delta * 130.0, 64.0)
	for i in 5:
		crate_flash[i] = maxf(0.0, float(crate_flash[i]) - delta)
	# spawning / belt pressure
	spawn_t -= delta
	if spawn_t <= 0.0:
		spawn_t = spawn_every
		if queue.size() >= BELT_MAX:
			_strike("The belt is full!")
			spawn_t = spawn_every * 1.6
		else:
			_spawn_fruit()
			sfx("pop", 1.35)
	# fruit slide to slots, patience drains
	var i := queue.size() - 1
	while i >= 0:
		var f: Dictionary = queue[i]
		if f != drag_fruit:
			var target := _slot_pos(i)
			f["p"] = (f["p"] as Vector2).lerp(target, minf(1.0, delta * 6.0))
		f["patience"] = float(f["patience"]) - delta
		if float(f["patience"]) <= 0.0 and state == ST_PLAYING:
			splats.append({"p": f["p"], "t": 0.0, "col": _fruit_col(f)})
			if selected == f:
				selected = {}
			if drag_fruit == f:
				drag_fruit = {}
			queue.remove_at(i)
			_strike("A fruit went past its best!")
		i -= 1
	# sorted fruit flies into its crate
	i = flying.size() - 1
	while i >= 0:
		var fl: Dictionary = flying[i]
		fl["t"] = float(fl["t"]) + delta * 3.4
		if float(fl["t"]) >= 1.0:
			burst(fl["target"], ripe_cols[int(fl["ftype"])], 12, 210.0)
			flying.remove_at(i)
		i -= 1
	i = splats.size() - 1
	while i >= 0:
		splats[i]["t"] = float(splats[i]["t"]) + delta
		if float(splats[i]["t"]) > 1.1:
			splats.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Lv%d %d/%d ✕%d/3" % [level, sorted_count, goal, strikes]

# ---------------------------------------------------------------- drawing
func _draw_fruit(c: Control, center: Vector2, ftype: int, kind: int, r: float, phase: float) -> void:
	var colr := Color(1.0, 0.80, 0.22) if kind == 3 else (pale_cols[ftype] if kind == 1 else ripe_cols[ftype])
	var bob := sin(time_alive * 3.0 + phase) * 2.5
	var p := center + Vector2(0, bob)
	c.draw_circle(p + Vector2(0, r * 0.92), r * 0.72, Color(0, 0, 0, 0.16))
	if ftype == 2:
		# pear: narrow top, round bottom
		c.draw_circle(p + Vector2(0, r * 0.34), r * 0.82, colr)
		c.draw_circle(p + Vector2(0, -r * 0.42), r * 0.52, colr)
	else:
		c.draw_circle(p, r, colr)
		if ftype == 0:
			c.draw_circle(p + Vector2(0, -r * 0.88), r * 0.34, colr.darkened(0.10))
	# gloss
	c.draw_circle(p + Vector2(-r * 0.36, -r * 0.40), r * 0.24, Color(1, 1, 1, 0.55))
	if ftype == 1:
		for k in 7:
			var a := phase + float(k) * 2.4
			c.draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.62, 3.2, colr.darkened(0.22))
	# stem + leaf
	c.draw_line(p + Vector2(0, -r * 0.86), p + Vector2(r * 0.10, -r * 1.24),
		Color(0.42, 0.27, 0.13), 6.0, true)
	c.draw_polygon(PackedVector2Array([p + Vector2(r * 0.10, -r * 1.20),
		p + Vector2(r * 0.72, -r * 1.38), p + Vector2(r * 0.58, -r * 0.86)]),
		PackedColorArray([Color(0.30, 0.72, 0.34)]))
	if kind == 1:
		# pale ring + sprout marks unripe
		c.draw_arc(p, r * 1.10, 0, TAU, 40, Color(0.45, 0.75, 0.35, 0.85), 4.0, true)
	elif kind == 2:
		# brown bruise blotch
		var bp := p + Vector2(r * 0.34, r * 0.26)
		c.draw_circle(bp, r * 0.40, Color(0.48, 0.30, 0.14, 0.92))
		c.draw_circle(bp + Vector2(-r * 0.22, r * 0.16), r * 0.26, Color(0.55, 0.36, 0.18, 0.9))
		c.draw_circle(bp + Vector2(r * 0.18, -r * 0.20), r * 0.20, Color(0.40, 0.24, 0.10, 0.9))
	elif kind == 3:
		c.draw_polygon(star_points(p + Vector2(r * 0.62, -r * 0.78), r * 0.34, r * 0.16),
			PackedColorArray([Color(1, 0.95, 0.55)]))
		c.draw_arc(p, r * 1.12, 0, TAU, 40, Color(1, 0.85, 0.30, 0.8), 4.0, true)

func _draw_crate(c: Control, i: int) -> void:
	var rect := _crate_rect(i)
	var wood := Color(0.72, 0.50, 0.28)
	var wood_dark := Color(0.55, 0.36, 0.18)
	if i == 3:
		wood = Color(0.62, 0.68, 0.42)
		wood_dark = Color(0.46, 0.52, 0.30)
	elif i == 4:
		wood = Color(0.62, 0.42, 0.55)
		wood_dark = Color(0.46, 0.30, 0.42)
	var flash := float(crate_flash[i])
	# shadow + body
	rrect(c, Rect2(rect.position + Vector2(0, 10), rect.size), 18, Color(0, 0, 0, 0.20))
	rrect(c, rect, 18, wood, wood_dark, 4)
	# slats
	for k in range(1, 4):
		var y := rect.position.y + rect.size.y * float(k) / 4.0
		c.draw_line(Vector2(rect.position.x + 12, y), Vector2(rect.position.x + rect.size.x - 12, y),
			Color(wood_dark, 0.55), 5.0, true)
	for k in range(1, 4):
		var x := rect.position.x + rect.size.x * float(k) / 4.0
		c.draw_line(Vector2(x, rect.position.y + 10), Vector2(x, rect.position.y + rect.size.y - 10),
			Color(wood_dark, 0.30), 4.0, true)
	# rim opening
	var rim := Rect2(rect.position + Vector2(14, 12), Vector2(rect.size.x - 28, rect.size.y * 0.34))
	rrect(c, rim, 14, Color(0.30, 0.19, 0.10, 0.85))
	if i < 3:
		for k in 3:
			var fp := rim.get_center() + Vector2((k - 1) * rim.size.x * 0.27, 4)
			_draw_fruit(c, fp, i, 0, minf(rim.size.y * 0.42, 34.0), float(k) * 2.1)
	elif i == 3:
		for k in 2:
			var fp2 := rim.get_center() + Vector2((k * 2 - 1) * rim.size.x * 0.20, 4)
			_draw_fruit(c, fp2, k, 1, minf(rim.size.y * 0.42, 34.0), float(k) * 1.7)
	else:
		# juice jug
		var jp := rim.get_center()
		c.draw_polygon(PackedVector2Array([jp + Vector2(-30, -26), jp + Vector2(30, -26),
			jp + Vector2(22, 30), jp + Vector2(-22, 30)]),
			PackedColorArray([Color(0.98, 0.62, 0.20)]))
		c.draw_line(jp + Vector2(10, -26), jp + Vector2(34, -48), Color(0.90, 0.25, 0.35), 8.0, true)
		c.draw_circle(jp + Vector2(-10, 4), 7, Color(1, 1, 1, 0.65))
	# label plate
	var label_h := 52.0
	var plate := Rect2(rect.position.x + 12, rect.position.y + rect.size.y - label_h - 12,
		rect.size.x - 24, label_h)
	rrect(c, plate, 12, Color(1.0, 0.96, 0.86, 0.96), wood_dark, 2)
	dtext(c, CRATE_NAMES[i], plate.get_center(), 30 if i < 3 else 32, Color(0.30, 0.18, 0.08))
	if flash > 0.0:
		var fc := Color(0.35, 0.95, 0.45, flash * 0.75) if bool(crate_good[i]) else Color(0.95, 0.25, 0.20, flash * 0.75)
		rrect(c, rect, 18, fc)

func draw_game(c: Control) -> void:
	var w := W()
	# market awning stripes with scalloped edge
	var awn_h := 74.0
	var stripe_w := w / 9.0
	for i in 9:
		var colr := accent() if i % 2 == 0 else Color(1.0, 0.97, 0.90)
		c.draw_rect(Rect2(i * stripe_w, 108, stripe_w + 1, awn_h), colr)
		c.draw_circle(Vector2(i * stripe_w + stripe_w / 2.0, 108 + awn_h), stripe_w / 2.0, colr)
	c.draw_rect(Rect2(0, 104, w, 8), Color(0.45, 0.28, 0.14))
	# quota progress + strikes
	var bar := Rect2(40, 212, w - 80, 30)
	rrect(c, bar, 15, Color(0, 0, 0, 0.58))
	var frac := clampf(float(sorted_count) / float(maxi(goal, 1)), 0.0, 1.0)
	if frac > 0.0:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 15, Color(0.10, 0.48, 0.25))
	dtext(c, "Sorted %d / %d" % [sorted_count, goal], bar.get_center(), 28, Color.WHITE)
	for i in 3:
		var sp := Vector2(w / 2.0 + (i - 1) * 56.0, 272)
		dtext(c, "✕" if i < strikes else "○", sp, 36,
			Color(0.80, 0.15, 0.12) if i < strikes else Color(0.45, 0.30, 0.16, 0.7))
	# conveyor belt
	var belt := Rect2(14, _belt_y() + 44, w - 28, 58)
	rrect(c, belt, 16, Color(0.30, 0.30, 0.34), Color(0.16, 0.16, 0.20), 3)
	var x := 30.0 - belt_scroll
	while x < w - 30.0:
		c.draw_line(Vector2(x, belt.position.y + 10), Vector2(x + 26, belt.position.y + belt.size.y - 10),
			Color(1, 1, 1, 0.20), 7.0, true)
		x += 64.0
	for i in BELT_MAX:
		c.draw_circle(_slot_pos(i) + Vector2(0, 73), 11, Color(0.55, 0.55, 0.60))
		c.draw_circle(_slot_pos(i) + Vector2(0, 73), 5, Color(0.25, 0.25, 0.28))
	# chute at the left where fruit arrives
	rrect(c, Rect2(-16, _belt_y() - 96, 74, 150), 14, Color(0.55, 0.36, 0.18), Color(0.40, 0.25, 0.11), 3)
	dtext(c, "→", Vector2(22, _belt_y() - 22), 40, Color(1.0, 0.96, 0.86))
	# legend
	var legend_y := _belt_y() + 122.0
	rrect(c, Rect2(18, legend_y, w - 36, 86), 18, Color(1.0, 0.97, 0.90, 0.88))
	dtext(c, "Pale ring → Ripening tray   •   Brown spot → Juice bin",
		Vector2(w / 2, legend_y + 27), 25, ink(), false)
	dtext(c, "Golden ★ → any crate   •   Ripe → its own crate",
		Vector2(w / 2, legend_y + 62), 25, ink(), false)
	# crates
	for i in 5:
		_draw_crate(c, i)
	# splats
	for s in splats:
		var sc: Color = s["col"]
		sc.a = 0.75 * (1.0 - float(s["t"]) / 1.1)
		var sp2: Vector2 = s["p"]
		c.draw_circle(sp2, 30.0, sc)
		for k in 6:
			var a := float(k) * TAU / 6.0
			c.draw_circle(sp2 + Vector2(cos(a), sin(a)) * 40.0, 10.0, sc)
	# belt fruit (dragged one last, on top)
	for f in queue:
		if f == drag_fruit:
			continue
		_draw_belt_fruit(c, f, f["p"], 1.0)
	if not drag_fruit.is_empty() and queue.has(drag_fruit):
		_draw_belt_fruit(c, drag_fruit, drag_pos + Vector2(0, -30), 1.18)
	# flying fruit
	for fl in flying:
		var t := float(fl["t"])
		var p: Vector2 = (fl["p"] as Vector2).lerp(fl["target"], t)
		p.y -= sin(t * PI) * 90.0
		_draw_fruit(c, p, int(fl["ftype"]), int(fl["kind"]), 44.0 * (1.0 - t * 0.35), float(fl["phase"]))

func _draw_belt_fruit(c: Control, f: Dictionary, center: Vector2, scale_f: float) -> void:
	if f == selected:
		c.draw_arc(center, 66.0, 0, TAU, 44, Color(1, 1, 1, 0.95), 5.0, true)
	_draw_fruit(c, center, int(f["ftype"]), int(f["kind"]), 52.0 * scale_f, float(f["phase"]))
	# patience bar
	var frac := clampf(float(f["patience"]) / patience_max, 0.0, 1.0)
	var bw := 92.0
	var bar := Rect2(center.x - bw / 2.0, center.y + 66.0, bw, 13)
	rrect(c, bar, 6, Color(0, 0, 0, 0.30))
	var pc := Color(0.30, 0.80, 0.35) if frac > 0.45 else (Color(0.98, 0.70, 0.15) if frac > 0.22 else Color(0.92, 0.25, 0.20))
	if frac > 0.02:
		rrect(c, Rect2(bar.position, Vector2(bw * frac, 13)), 6, pc)

func selftest_step(_i: int) -> void:
	bot_t += 1
	if bot_t % 11 != 0 or queue.is_empty():
		return
	# sort the most urgent fruit correctly, via real drag input
	var f: Dictionary = queue[0]
	for q in queue:
		if float(q["patience"]) < float(f["patience"]):
			f = q
	var want := _correct_crate(f)
	if want < 0:
		want = 0
	var target := _crate_rect(want).get_center()
	press(f["p"])
	drag(target, target - (f["p"] as Vector2))
	release(target)

# Menu motif (extracted verbatim from core draw_menu_art, "fruitcrate" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# wooden crate heaped with apple, orange and pear, golden star
	var spots: Array[Vector2] = [Vector2(-56, -34), Vector2(0, -52), Vector2(56, -34)]
	var fruit_cols: Array[Color] = [accent(), Color(0.98, 0.55, 0.10), accent2()]
	for i in 3:
		var fp: Vector2 = center + spots[i]
		c.draw_circle(fp, 37, fruit_cols[i])
		c.draw_circle(fp + Vector2(-13, -14), 10, Color(1, 1, 1, 0.55))
		c.draw_line(fp + Vector2(0, -34), fp + Vector2(5, -50), Color(0.42, 0.27, 0.13), 6.0, true)
		c.draw_polygon(PackedVector2Array([fp + Vector2(5, -48), fp + Vector2(30, -58),
			fp + Vector2(24, -34)]), PackedColorArray([Color(0.30, 0.72, 0.34)]))
	rrect(c, Rect2(center + Vector2(-92, -16), Vector2(184, 104)), 14,
		Color(0.72, 0.50, 0.28), Color(0.50, 0.32, 0.15), 4)
	for k in range(1, 3):
		var sy := center.y - 16.0 + float(k) * 35.0
		c.draw_line(Vector2(center.x - 80, sy), Vector2(center.x + 80, sy),
			Color(0.50, 0.32, 0.15, 0.6), 6.0, true)
	for k in range(1, 4):
		var sx := center.x - 92.0 + float(k) * 46.0
		c.draw_line(Vector2(sx, center.y - 6), Vector2(sx, center.y + 78),
			Color(0.50, 0.32, 0.15, 0.4), 5.0, true)
	rrect(c, Rect2(center + Vector2(-92, -24), Vector2(184, 26)), 10,
		Color(0.58, 0.38, 0.19), Color(1, 1, 1, 0.55), 2)
	c.draw_polygon(star_points(center + Vector2(74, 66), 26, 12),
		PackedColorArray([Color(1, 0.82, 0.25)]))
