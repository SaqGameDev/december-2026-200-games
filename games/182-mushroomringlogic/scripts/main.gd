# Mushroom Ring Logic — find the poison in the fairy ring.
# Mushrooms grow in concentric rings around a clearing. There are
# no edges and no corners: every ring wraps all the way round, so
# a mushroom's neighbours are the two beside it on its own ring
# plus, on each ring inside and outside it, the mushroom on the
# same spoke and the ones one sector either side. A revealed safe
# mushroom shows its spore count — how many of those neighbours
# are poisonous. Flag every poisonous mushroom and reveal every
# safe one to clear the ring. Revealing poison costs a heart;
# a few spore tests check a mushroom without revealing it.
# The first reveal is always safe, and so are its neighbours.
extends "res://scripts/core.gd"

var rings: int = 2
var sectors: int = 10
var poison_total: int = 4
var hearts: int = 3
var tests: int = 3
var poison: Dictionary = {}      # id -> true (placed on 1st reveal)
var revealed: Dictionary = {}    # id -> true (safe, clue shown)
var flagged: Dictionary = {}     # id -> true
var exposed: Dictionary = {}     # id -> true (poison revealed, heart lost)
var tested: Dictionary = {}      # id -> bool (true = poisonous)
var flag_scored: Dictionary = {}
var reveal_at: Dictionary = {}   # id -> game_t when pop anim starts
var safe_revealed: int = 0
var started: bool = false
var finished: bool = false
var mode: int = 0                # 0 reveal, 1 flag, 2 test
var game_t: float = 0.0
var centre := Vector2.ZERO
var radii: Array[float] = []
var press_id: int = -1
var press_t: float = 0.0
var press_active: bool = false
var long_done: bool = false
var deny_t: float = 0.0
var highlight_id: int = -1
var highlight_t: float = 0.0
var bot_actions: int = 0

const CLUE_COLS: Array = [
	Color(0.30, 0.48, 0.34), Color(0.07, 0.38, 0.68),
	Color(0.05, 0.48, 0.32), Color(0.54, 0.37, 0.01),
	Color(0.68, 0.32, 0.04), Color(0.78, 0.18, 0.13),
	Color(0.68, 0.12, 0.30), Color(0.50, 0.16, 0.56),
	Color(0.28, 0.16, 0.60),
]
const CREAM := Color(0.98, 0.96, 0.88)
const INK := Color(0.10, 0.26, 0.20)
const CAP_COLS: Array = [
	Color(0.20, 0.72, 0.66), Color(0.96, 0.62, 0.28),
	Color(0.88, 0.42, 0.52),
]

func game_config() -> Dictionary:
	return {
		"title": "Mushroom Ring Logic",
		"subtitle": "Flag the poison in the fairy ring!",
		"howto": "Poisonous mushrooms hide in a fairy ring of concentric circles. Tap a mushroom to reveal it. A safe mushroom shows its spore count: how many of its neighbours are poisonous.\n\nNeighbours wrap around the ring — there are no edges. Count the two mushrooms beside it on its own ring, plus the mushrooms on the ring inside and the ring outside that share its spoke or sit one sector either side. Inner and outer mushrooms have five neighbours; a middle ring has eight. Tap any revealed clue to light up exactly which mushrooms it counts.\n\nSwitch to FLAG mode, or long-press, to mark mushrooms you believe are poisonous. TEST spends one of your few spore tests to check a mushroom without revealing it. Revealing poison costs one of your three hearts, and the exposed mushroom must still be flagged. Your first reveal is always safe, and so are its neighbours. Clear the ring by flagging every poisonous mushroom and revealing every safe one. Higher levels grow a third ring and more poison.",
		"hint": "Clues count ring neighbours",
		"motif": "mushroomring",
		"has_levels": true,
		"bg_top": Color(0.04, 0.15, 0.13), "bg_bot": Color(0.08, 0.30, 0.21),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.45, 0.95, 0.70),
		"panel": Color(0.06, 0.22, 0.17, 0.94),
	}

func reset_game() -> void:
	if level <= 1:
		rings = 2
		sectors = 10
		poison_total = 4
	elif level == 2:
		rings = 2
		sectors = 12
		poison_total = 6
	elif level == 3:
		rings = 3
		sectors = 10
		poison_total = 7
	elif level == 4:
		rings = 3
		sectors = 12
		poison_total = 9
	else:
		rings = 3
		sectors = mini(12 + (level - 5) / 2, 14)
		poison_total = mini(10 + (level - 5),
			int(float(rings * sectors) * 0.28))
	hearts = 3
	tests = 3 if level < 6 else 2
	poison.clear()
	revealed.clear()
	flagged.clear()
	exposed.clear()
	tested.clear()
	flag_scored.clear()
	reveal_at.clear()
	safe_revealed = 0
	started = false
	finished = false
	mode = 0
	game_t = 0.0
	press_id = -1
	press_active = false
	deny_t = 0.0
	highlight_id = -1
	highlight_t = 0.0
	bot_actions = 0
	_layout()

# ------------------------------------------------------------ topology
func _layout() -> void:
	centre = Vector2(W() / 2.0, H() * 0.462)
	var outer: float = minf(282.0, W() / 2.0 - 54.0)
	radii.clear()
	if rings == 2:
		radii = [outer * 0.50, outer]
	else:
		radii = [outer * 0.362, outer * 0.681, outer]

func _total() -> int:
	return rings * sectors

func _ring_of(id: int) -> int:
	return clampi(id / sectors, 0, rings - 1)

func _sector_of(id: int) -> int:
	return ((id % sectors) + sectors) % sectors

func _id(ring: int, sector: int) -> int:
	return ring * sectors + ((sector % sectors) + sectors) % sectors

func _neighbours(id: int) -> Array[int]:
	# Ring sides (wrapping) + spoke triples on rings in/out.
	var out: Array[int] = []
	if id < 0 or id >= _total():
		return out
	var r: int = _ring_of(id)
	var s: int = _sector_of(id)
	out.append(_id(r, s - 1))
	out.append(_id(r, s + 1))
	for dr in [-1, 1]:
		var r2: int = r + dr
		if r2 < 0 or r2 >= rings:
			continue
		for ds in range(-1, 2):
			out.append(_id(r2, s + ds))
	return out

func _clue(id: int) -> int:
	var n: int = 0
	for q in _neighbours(id):
		if poison.has(q):
			n += 1
	return n

func _pos(id: int) -> Vector2:
	_layout()
	var r: int = _ring_of(id)
	var a: float = -PI / 2.0 + float(_sector_of(id)) * TAU / float(sectors)
	return centre + Vector2(cos(a), sin(a)) * radii[r]

func _cap_r(id: int) -> float:
	var r: int = _ring_of(id)
	var base: float = 30.0 + float(r) * 5.0
	if sectors >= 14:
		base -= 4.0
	elif sectors >= 12:
		base -= 2.0
	return base

func _node_at(pt: Vector2) -> int:
	var best: int = -1
	var best_d: float = 1e9
	for id in _total():
		var d: float = pt.distance_to(_pos(id))
		if d < best_d:
			best_d = d
			best = id
	if best >= 0 and best_d <= maxf(56.0, _cap_r(best) + 22.0):
		return best
	return -1

func _fmt_time(t: float) -> String:
	var s: int = int(t)
	return "%d:%02d" % [s / 60, s % 60]

func _hash(id: int, k: int) -> float:
	var v: int = (id * 374761393 + k * 1442695041) & 0x7fffffff
	return float(v % 1000) / 1000.0

# ------------------------------------------------------------ actions
func _score_slot() -> Vector2:
	_layout()
	return centre + Vector2(0, -44.0)

func _alert_slot() -> Vector2:
	_layout()
	return centre + Vector2(0, 44.0)

func _deny(text: String) -> void:
	if deny_t > 0.0:
		return
	deny_t = 0.75
	popup(_alert_slot(), text, Color(1.0, 0.82, 0.45))
	sfx("tap", 0.8)

func _place_poison(first_id: int) -> void:
	# First reveal and all its neighbours are guaranteed safe.
	var safe_zone: Dictionary = {first_id: true}
	for q in _neighbours(first_id):
		safe_zone[q] = true
	var cells: Array[int] = []
	for id in _total():
		if not safe_zone.has(id):
			cells.append(id)
	for i in range(cells.size() - 1, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp: int = cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
	poison.clear()
	for i in mini(poison_total, cells.size()):
		poison[cells[i]] = true
	poison_total = poison.size()

func _reveal(id: int) -> void:
	if finished or id < 0 or id >= _total():
		return
	if revealed.has(id):
		# tap a clue to light up the mushrooms it counts
		highlight_id = id
		highlight_t = 3.0
		sfx("tap", 1.15)
		buzz(10)
		return
	if flagged.has(id):
		_deny("Flagged: unflag first")
		return
	if exposed.has(id):
		_deny("Poison: flag it!")
		return
	if not started:
		started = true
		_place_poison(id)
	if poison.has(id):
		exposed[id] = true
		reveal_at[id] = game_t
		hearts -= 1
		do_shake(11.0)
		buzz(90)
		sfx("hit", 0.8)
		burst(_pos(id), Color(0.78, 0.45, 1.0), 26, 300.0)
		popup(_alert_slot(), "Poison! Hearts %d/3" % hearts,
			Color(1.0, 0.55, 0.50))
		_update_hud()
		if hearts <= 0:
			finished = true
			game_over(false,
				"The ring's poison got you.\nSafe revealed %d of %d." % [
				safe_revealed, _total() - poison_total])
		return
	# flood through zero clues, as spores drift to safe neighbours
	var stack: Array = [[id, 0]]
	var seen: Dictionary = {}
	var gained: int = 0
	var opened: int = 0
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var cur: int = int(item[0])
		var depth: int = int(item[1])
		if seen.has(cur) or revealed.has(cur) or flagged.has(cur) \
				or poison.has(cur):
			continue
		seen[cur] = true
		revealed[cur] = true
		reveal_at[cur] = game_t + float(depth) * 0.07
		safe_revealed += 1
		opened += 1
		var clue: int = _clue(cur)
		gained += 10 + clue * 2
		if clue == 0:
			for q in _neighbours(cur):
				stack.append([q, depth + 1])
	if opened > 0:
		add_score(gained, _score_slot(), Color(0.65, 1.0, 0.78))
		burst(_pos(id), accent2(), 14, 220.0)
		sfx("pop", 1.0 + float(mini(opened, 8)) * 0.04)
		buzz(14)
		highlight_id = id
		highlight_t = 2.0
	_update_hud()
	_check_win()

func _toggle_flag(id: int) -> void:
	if finished or id < 0 or id >= _total():
		return
	if revealed.has(id):
		_deny("That one is safe")
		return
	if not started:
		_deny("Reveal one first!")
		return
	if flagged.has(id):
		flagged.erase(id)
		sfx("tap", 0.85)
		buzz(10)
		_update_hud()
		return
	if flagged.size() >= poison_total:
		_deny("All flags placed")
		return
	flagged[id] = true
	reveal_at[id] = game_t
	sfx("select", 1.15)
	buzz(14)
	burst(_pos(id), accent(), 8, 160.0)
	# no immediate score for a correct flag: flagging is a free,
	# reversible mark, so paying +25 here would let players probe
	# every mushroom and read the poison straight off the score
	_update_hud()
	_check_win()

func _test(id: int) -> void:
	if finished or id < 0 or id >= _total():
		return
	if not started:
		_deny("Reveal one first!")
		return
	if revealed.has(id):
		_deny("Already revealed")
		return
	if flagged.has(id):
		_deny("Flagged: unflag first")
		return
	if exposed.has(id) or tested.has(id):
		_deny("Already known")
		return
	if tests <= 0:
		_deny("No spore tests left!")
		sfx("fail", 0.85)
		return
	tests -= 1
	tested[id] = poison.has(id)
	score = maxi(0, score - 15)
	if poison.has(id):
		popup(_alert_slot(), "Poison: flag it",
			Color(1.0, 0.60, 0.55))
		sfx("hit", 1.2)
	else:
		popup(_alert_slot(), "Safe: reveal it",
			Color(0.60, 1.0, 0.72))
		sfx("collect", 1.15)
	burst(_pos(id), Color(0.85, 0.95, 0.80), 12, 200.0)
	buzz(18)
	_update_hud()

func _check_win() -> void:
	if finished or not started:
		return
	if safe_revealed < _total() - poison_total:
		return
	if flagged.size() != poison_total:
		return
	for id in poison.keys():
		if not flagged.has(id):
			return
	finished = true
	var heart_bonus: int = hearts * 75
	var test_bonus: int = tests * 40
	var time_bonus: int = maxi(0, 300 - int(game_t) * 2)
	add_score(200 + poison_total * 20 + heart_bonus + test_bonus
		+ time_bonus)
	for i in 4:
		burst(Vector2(W() * (0.2 + 0.2 * float(i)), centre.y - 120.0),
			[accent(), accent2(), Color(1.0, 0.55, 0.65),
			Color(0.55, 0.85, 1.0)][i], 26, 340.0)
	game_over(true,
		"Ring cleared in %s!\nHearts +%d  Tests +%d  Speed +%d" % [
		_fmt_time(game_t), heart_bonus, test_bonus, time_bonus])

func tick_game(delta: float) -> void:
	if finished:
		return
	game_t += delta
	deny_t = maxf(0.0, deny_t - delta)
	if highlight_t > 0.0:
		highlight_t -= delta
		if highlight_t <= 0.0:
			highlight_id = -1
	if press_active and not long_done and game_t - press_t > 0.45:
		long_done = true
		if press_id >= 0:
			_toggle_flag(press_id)

func hud_text() -> String:
	return "Lv%d Flags %d/%d" % [level, flagged.size(), poison_total]

# ---------------------------------------------------------------- input
func _btn_rect(i: int) -> Rect2:
	var bw: float = (W() - 56.0 - 24.0) / 3.0
	return Rect2(28.0 + float(i) * (bw + 12.0), H() - 250.0, bw, 84.0)

func press(pt: Vector2) -> void:
	for i in 3:
		if _btn_rect(i).has_point(pt):
			mode = i
			sfx("tap", 1.1 + float(i) * 0.12)
			buzz(10)
			return
	var id: int = _node_at(pt)
	if id >= 0:
		press_id = id
		press_t = game_t
		press_active = true
		long_done = false

func drag(pt: Vector2, _rel: Vector2) -> void:
	if press_active and press_id >= 0 \
			and pt.distance_to(_pos(press_id)) > 96.0:
		press_active = false

func release(pt: Vector2) -> void:
	if not press_active:
		return
	press_active = false
	if long_done or finished or press_id < 0:
		return
	if pt.distance_to(_pos(press_id)) > 96.0:
		return
	if mode == 1:
		_toggle_flag(press_id)
	elif mode == 2:
		_test(press_id)
	else:
		_reveal(press_id)

# ---------------------------------------------------------------- drawing
func _pop_scale(id: int) -> float:
	if not reveal_at.has(id):
		return 1.0
	var t: float = clampf((game_t - float(reveal_at[id])) / 0.28, 0.0, 1.0)
	return 0.25 + 0.75 * t + sin(t * PI) * 0.18

func _draw_flag(c: Control, ctr: Vector2, s: float) -> void:
	var base: Vector2 = ctr + Vector2(s * 0.30, s * 0.18)
	var tip: Vector2 = ctr + Vector2(s * 0.30, -s * 0.95)
	c.draw_line(base, tip, Color(0.42, 0.30, 0.18), 5.0, true)
	var wave: float = sin(time_alive * 5.0 + ctr.x * 0.04) * 3.0
	c.draw_polygon(PackedVector2Array([tip,
		tip + Vector2(s * 0.72, s * 0.20 + wave),
		tip + Vector2(0, s * 0.42)]),
		PackedColorArray([Color(0.92, 0.30, 0.34)]))
	c.draw_circle(tip, 4.5, Color(1.0, 0.85, 0.40))

func _draw_shroom(c: Control, id: int) -> void:
	var ctr: Vector2 = _pos(id)
	var sway: float = sin(time_alive * 1.6 + float(id) * 1.37) * 1.6
	ctr.x += sway
	var r: float = _cap_r(id) * _pop_scale(id)
	if press_active and press_id == id and not long_done:
		c.draw_arc(ctr, r + 9.0, 0, TAU, 36,
			Color(1, 1, 1, 0.85), 4.0, true)
	# soft shadow + stem
	c.draw_circle(ctr + Vector2(0, r * 0.78), r * 0.62,
		Color(0, 0, 0, 0.25))
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-r * 0.30, r * 0.05),
		ctr + Vector2(r * 0.30, r * 0.05),
		ctr + Vector2(r * 0.42, r * 0.82),
		ctr + Vector2(-r * 0.42, r * 0.82)]),
		PackedColorArray([Color(0.96, 0.90, 0.76)]))
	c.draw_line(ctr + Vector2(-r * 0.34, r * 0.52),
		ctr + Vector2(r * 0.34, r * 0.52),
		Color(0.82, 0.72, 0.54), 3.0, true)
	var is_poison: bool = poison.has(id)
	var show_poison: bool = exposed.has(id) \
		or (finished and is_poison and not flagged.has(id))
	var cap_col: Color = CAP_COLS[_ring_of(id) % 3]
	if revealed.has(id):
		cap_col = Color(0.82, 0.94, 0.80)
	elif show_poison:
		cap_col = Color(0.56, 0.30, 0.78)
	elif flagged.has(id):
		cap_col = cap_col.darkened(0.18)
	# cap dome
	var dome := PackedVector2Array()
	for k in 17:
		var a: float = PI - float(k) * PI / 16.0
		dome.append(ctr + Vector2(cos(a) * r, -sin(a) * r * 0.78))
	dome.append(ctr + Vector2(r * 0.92, r * 0.16))
	dome.append(ctr + Vector2(-r * 0.92, r * 0.16))
	c.draw_polygon(dome, PackedColorArray([cap_col]))
	c.draw_arc(ctr + Vector2(0, r * 0.02), r * 0.97, PI * 0.98,
		PI * 2.02, 28, cap_col.darkened(0.25), 3.5, true)
	# gills under the cap rim
	c.draw_line(ctr + Vector2(-r * 0.86, r * 0.15),
		ctr + Vector2(r * 0.86, r * 0.15),
		Color(0.98, 0.92, 0.78), 5.0, true)
	# deterministic cap spots (same for poison and safe alike)
	for k in 4:
		var sx: float = (_hash(id, k + 1) - 0.5) * r * 1.25
		var sy: float = -r * (0.18 + _hash(id, k + 7) * 0.42)
		var sr: float = r * (0.10 + _hash(id, k + 13) * 0.09)
		c.draw_circle(ctr + Vector2(sx, sy), sr,
			Color(1, 1, 1, 0.55 if revealed.has(id) else 0.85))
	if revealed.has(id):
		# spore-count badge on the opened cap
		var clue: int = _clue(id)
		var badge: Vector2 = ctr + Vector2(0, -r * 0.28)
		c.draw_circle(badge, r * 0.58, CREAM)
		c.draw_arc(badge, r * 0.58, 0, TAU, 30,
			CLUE_COLS[mini(clue, 8)], 4.0, true)
		dtext(c, str(clue), badge, int(r * 0.86),
			CLUE_COLS[mini(clue, 8)])
	elif show_poison:
		# crossed eyes on the exposed poison cap
		for side in [-1.0, 1.0]:
			var eye: Vector2 = ctr + Vector2(side * r * 0.34, -r * 0.34)
			var e: float = r * 0.13
			c.draw_line(eye + Vector2(-e, -e), eye + Vector2(e, e),
				Color.WHITE, 4.5, true)
			c.draw_line(eye + Vector2(e, -e), eye + Vector2(-e, e),
				Color.WHITE, 4.5, true)
	if flagged.has(id):
		_draw_flag(c, ctr, r)
		if finished and not is_poison:
			var xr: float = r * 0.34
			c.draw_line(ctr + Vector2(-xr, -xr * 0.4),
				ctr + Vector2(xr, xr * 0.9),
				Color(0.92, 0.26, 0.22), 7.0, true)
			c.draw_line(ctr + Vector2(xr, -xr * 0.4),
				ctr + Vector2(-xr, xr * 0.9),
				Color(0.92, 0.26, 0.22), 7.0, true)
	if tested.has(id) and not revealed.has(id) and not flagged.has(id):
		var bp: Vector2 = ctr + Vector2(-r * 0.82, -r * 0.78)
		var bad: bool = bool(tested[id])
		c.draw_circle(bp, r * 0.40, CREAM)
		c.draw_arc(bp, r * 0.40, 0, TAU, 24,
			Color(0.86, 0.26, 0.30) if bad else Color(0.16, 0.66, 0.38),
			3.5, true)
		if bad:
			var e2: float = r * 0.17
			c.draw_line(bp + Vector2(-e2, -e2), bp + Vector2(e2, e2),
				Color(0.86, 0.26, 0.30), 5.0, true)
			c.draw_line(bp + Vector2(e2, -e2), bp + Vector2(-e2, e2),
				Color(0.86, 0.26, 0.30), 5.0, true)
		else:
			c.draw_line(bp + Vector2(-r * 0.20, 0),
				bp + Vector2(-r * 0.05, r * 0.17),
				Color(0.16, 0.66, 0.38), 5.5, true)
			c.draw_line(bp + Vector2(-r * 0.05, r * 0.17),
				bp + Vector2(r * 0.23, -r * 0.19),
				Color(0.16, 0.66, 0.38), 5.5, true)

func _draw_mini_shroom(c: Control, ctr: Vector2, r: float,
		col: Color) -> void:
	c.draw_polygon(PackedVector2Array([
		ctr + Vector2(-r * 0.28, 0), ctr + Vector2(r * 0.28, 0),
		ctr + Vector2(r * 0.40, r * 0.85),
		ctr + Vector2(-r * 0.40, r * 0.85)]),
		PackedColorArray([Color(0.96, 0.90, 0.76)]))
	var dome := PackedVector2Array()
	for k in 13:
		var a: float = PI - float(k) * PI / 12.0
		dome.append(ctr + Vector2(cos(a) * r, -sin(a) * r * 0.78))
	dome.append(ctr + Vector2(r * 0.9, r * 0.14))
	dome.append(ctr + Vector2(-r * 0.9, r * 0.14))
	c.draw_polygon(dome, PackedColorArray([col]))
	c.draw_circle(ctr + Vector2(-r * 0.35, -r * 0.38), r * 0.16,
		Color(1, 1, 1, 0.9))
	c.draw_circle(ctr + Vector2(r * 0.30, -r * 0.52), r * 0.13,
		Color(1, 1, 1, 0.9))

func draw_game(c: Control) -> void:
	_layout()
	var w: float = W()
	# status panel: poison count, hearts, timer
	var panel := Rect2(28.0, 100.0, w - 56.0, 66.0)
	rrect(c, panel, 22, CREAM, Color(0.55, 0.80, 0.62), 2)
	var py: float = panel.get_center().y
	_draw_mini_shroom(c, Vector2(74.0, py - 6.0), 26.0,
		Color(0.56, 0.30, 0.78))
	dtext(c, "%d poison" % poison_total, Vector2(178.0, py), 31, INK)
	for i in 3:
		var sp := Vector2(w / 2.0 - 44.0 + float(i) * 44.0, py)
		c.draw_polygon(heart_points(sp, 19.0),
			PackedColorArray([Color(0.92, 0.30, 0.34) if i < hearts
				else Color(0.78, 0.84, 0.80)]))
	dtext(c, _fmt_time(game_t), Vector2(w - 92.0, py), 32, INK)
	# legend: exactly which mushrooms a clue counts
	var legend := Rect2(28.0, 176.0, w - 56.0, 58.0)
	rrect(c, legend, 24, Color(0.05, 0.20, 0.15, 0.90),
		Color(1, 1, 1, 0.28), 2)
	var lc: Vector2 = Vector2(76.0, legend.get_center().y)
	for k in 5:
		var la: float = -PI / 2.0 + float(k - 2) * 0.85
		c.draw_circle(lc + Vector2(cos(la), sin(la)) * 21.0, 6.0,
			accent())
	c.draw_circle(lc, 9.0, CREAM)
	dtext(c, "Clue counts ring sides + spoke rings",
		Vector2(w / 2.0 + 24.0, legend.get_center().y - 14.0), 26,
		Color(0.94, 1.0, 0.95))
	dtext(c, "same spoke and one sector each side",
		Vector2(w / 2.0 + 24.0, legend.get_center().y + 15.0), 24,
		Color(0.80, 0.95, 0.85), false)
	_draw_meadow(c)
	# neighbour highlight threads under the caps
	if highlight_id >= 0 and revealed.has(highlight_id):
		var hp: Vector2 = _pos(highlight_id)
		var pulse: float = 0.45 + 0.30 * sin(time_alive * 5.0)
		for q in _neighbours(highlight_id):
			c.draw_line(hp, _pos(q), Color(1.0, 0.85, 0.40, pulse), 4.0, true)
	# mushrooms back to front
	var ids: Array[int] = []
	for id in _total():
		ids.append(id)
	ids.sort_custom(func(a: int, b: int) -> bool:
		return _pos(a).y < _pos(b).y)
	for id in ids:
		_draw_shroom(c, id)
	if highlight_id >= 0 and revealed.has(highlight_id):
		var pulse2: float = 0.65 + 0.35 * sin(time_alive * 5.0)
		for q in _neighbours(highlight_id):
			c.draw_arc(_pos(q), _cap_r(q) + 7.0, 0, TAU, 32,
				Color(1.0, 0.85, 0.40, pulse2), 4.0, true)
		c.draw_arc(_pos(highlight_id), _cap_r(highlight_id) + 10.0,
			0, TAU, 36, Color(1, 1, 1, pulse2), 4.5, true)
	_draw_centre(c)
	# mode pill + buttons + footer hint
	var mode_y: float = H() - 286.0
	rrect(c, Rect2(w / 2.0 - 300.0, mode_y - 24.0, 600.0, 48.0), 24,
		Color(0.05, 0.20, 0.15, 0.90), Color(1, 1, 1, 0.25), 2)
	var mode_text: Array = ["REVEAL mode — tap a mushroom",
		"FLAG mode — mark suspected poison",
		"TEST mode — spore tests left: %d" % tests]
	dtext(c, str(mode_text[mode]), Vector2(w / 2.0, mode_y), 27,
		Color(0.94, 1.0, 0.95))
	for i in 3:
		_draw_btn(c, i)
	rrect(c, Rect2(w / 2.0 - 270.0, H() - 160.0, 540.0, 44.0), 22,
		Color(0.05, 0.20, 0.15, 0.82), Color(1, 1, 1, 0.20), 2)
	dtext(c, "Tap a clue: see its neighbours",
		Vector2(w / 2.0, H() - 138.0), 26,
		Color(0.90, 0.98, 0.92, 0.97), false)

func _draw_meadow(c: Control) -> void:
	var outer: float = radii[radii.size() - 1]
	# mossy clearing disc + paler heart of the ring
	c.draw_circle(centre, outer + 66.0, Color(0.10, 0.34, 0.22))
	c.draw_circle(centre, outer + 52.0, Color(0.13, 0.42, 0.26))
	c.draw_circle(centre, radii[0] - 52.0, Color(0.20, 0.52, 0.32))
	c.draw_arc(centre, outer + 66.0, 0, TAU, 64,
		Color(0.55, 0.90, 0.62, 0.55), 3.0, true)
	# mycelium threads: ring guides and spokes
	for r in radii.size():
		for k in 36:
			if k % 2 == 0:
				c.draw_arc(centre, radii[r],
					float(k) * TAU / 36.0, float(k + 1) * TAU / 36.0,
					6, Color(1, 1, 1, 0.20), 2.5, true)
	for s in sectors:
		var a: float = -PI / 2.0 + float(s) * TAU / float(sectors)
		c.draw_line(centre + Vector2(cos(a), sin(a)) * (radii[0] - 40.0),
			centre + Vector2(cos(a), sin(a)) * outer,
			Color(1, 1, 1, 0.13), 2.5, true)
	# grass tufts around the clearing edge
	for k in 52:
		var ga: float = _hash(k, 31) * TAU
		var gr: float = outer + 24.0 + _hash(k, 37) * 34.0
		var gp: Vector2 = centre + Vector2(cos(ga), sin(ga)) * gr
		var lean: float = sin(time_alive * 1.8 + float(k)) * 3.0
		for blade in 3:
			var off: float = float(blade - 1) * 5.0
			c.draw_line(gp + Vector2(off, 6.0),
				gp + Vector2(off + lean, -12.0 - _hash(k, blade) * 8.0),
				Color(0.30, 0.72, 0.40), 3.0, true)
	# drifting spores / fireflies
	for k in 20:
		var fa: float = _hash(k, 41) * TAU + time_alive * 0.05
		var fr: float = 40.0 + _hash(k, 43) * (outer + 30.0)
		var fp: Vector2 = centre + Vector2(cos(fa), sin(fa)) * fr
		fp.y += sin(time_alive * 1.4 + float(k) * 2.1) * 6.0
		var glow: float = 0.35 + 0.35 * sin(time_alive * 2.6
			+ float(k) * 1.7)
		c.draw_circle(fp, 3.2, Color(1.0, 0.92, 0.55, glow))

func _draw_centre(c: Control) -> void:
	# stones and a sprout in the clearing; clue badge when lit
	for k in 7:
		var a: float = float(k) * TAU / 7.0 + 0.4
		var sp: Vector2 = centre + Vector2(cos(a), sin(a)) * 44.0
		c.draw_circle(sp, 9.0, Color(0.62, 0.68, 0.66))
		c.draw_circle(sp + Vector2(-3, -3), 5.0,
			Color(0.78, 0.84, 0.82))
	if highlight_id >= 0 and revealed.has(highlight_id):
		c.draw_circle(centre, 34.0, CREAM)
		c.draw_arc(centre, 34.0, 0, TAU, 36, accent(), 4.0, true)
		dtext(c, str(_clue(highlight_id)), centre, 44, INK)
		return
	var sway: float = sin(time_alive * 2.0) * 3.0
	c.draw_line(centre + Vector2(0, 22), centre + Vector2(sway, -8),
		Color(0.35, 0.80, 0.45), 5.0, true)
	c.draw_circle(centre + Vector2(sway - 13, -14), 12.0,
		Color(0.45, 0.90, 0.55))
	c.draw_circle(centre + Vector2(sway + 13, -18), 12.0,
		Color(0.55, 0.95, 0.62))
	_draw_mini_shroom(c, centre + Vector2(0, 26), 17.0, accent())

func _draw_btn(c: Control, i: int) -> void:
	var rect: Rect2 = _btn_rect(i)
	var active: bool = mode == i
	var base: Color = Color(0.08, 0.28, 0.21, 0.95)
	if active:
		base = [Color(0.09, 0.46, 0.33), Color(0.74, 0.26, 0.21),
			Color(0.42, 0.32, 0.72)][i]
	rrect(c, rect, 24, base, Color(1, 1, 1, 0.75 if active else 0.35),
		3 if active else 2)
	rrect(c, Rect2(rect.position + Vector2(8, 6),
		Vector2(rect.size.x - 16, 26)), 13,
		Color(1, 1, 1, 0.20 if active else 0.08))
	var ctr: Vector2 = rect.get_center()
	if i == 0:
		_draw_mini_shroom(c, ctr + Vector2(-72.0, -2.0), 30.0,
			Color(0.45, 0.95, 0.70))
		dtext(c, "REVEAL", ctr + Vector2(34.0, 0), 31, Color.WHITE)
	elif i == 1:
		_draw_flag(c, ctr + Vector2(-84.0, 16.0), 46.0)
		dtext(c, "FLAG", ctr + Vector2(30.0, 0), 33, Color.WHITE)
	else:
		# spore-test flask
		var fp: Vector2 = ctr + Vector2(-76.0, 0)
		c.draw_polygon(PackedVector2Array([
			fp + Vector2(-9, -30), fp + Vector2(9, -30),
			fp + Vector2(9, -8), fp + Vector2(24, 24),
			fp + Vector2(-24, 24), fp + Vector2(-9, -8)]),
			PackedColorArray([Color(0.85, 0.95, 0.92)]))
		c.draw_polygon(PackedVector2Array([
			fp + Vector2(-16, 8), fp + Vector2(16, 8),
			fp + Vector2(24, 24), fp + Vector2(-24, 24)]),
			PackedColorArray([Color(0.72, 0.45, 1.0)]))
		c.draw_circle(fp + Vector2(-6, -2), 4.0,
			Color(0.72, 0.45, 1.0))
		c.draw_circle(fp + Vector2(7, -14), 3.2,
			Color(0.72, 0.45, 1.0))
		dtext(c, "TEST x%d" % tests, ctr + Vector2(36.0, 0), 31,
			Color.WHITE if tests > 0 else Color(1, 1, 1, 0.75))

# ---------------------------------------------------------------- bot
func selftest_step(i: int) -> void:
	# Paced ring-clearer: one move every 16 steps from step 6, so
	# the first shot shows the opening flood and the second a
	# half-cleared ring. Reveals and flags interleave, but one
	# poison flag is always held back until every safe mushroom
	# is open and step 198 has passed, so the bot cannot win
	# before the second screenshot.
	if finished or i % 16 != 6:
		return
	if not started:
		bot_actions += 1
		_reveal(_id(rings - 1, 2))
		return
	var safe_hidden: Array[int] = []
	for id in _total():
		if not poison.has(id) and not revealed.has(id):
			safe_hidden.append(id)
	var flags_done: int = 0
	for id in poison.keys():
		if flagged.has(id):
			flags_done += 1
	var can_flag_more: bool = flags_done < poison_total - 1
	var final_flag_ready: bool = safe_hidden.is_empty() \
		and flags_done == poison_total - 1 and i >= 198
	if bot_actions % 3 == 2 and can_flag_more:
		_bot_flag()
		return
	if not safe_hidden.is_empty():
		# prefer a frontier clue that will not flood, so the
		# ring opens gradually across the screenshots
		var pick: int = -1
		for id in safe_hidden:
			if _clue(id) == 0:
				continue
			var frontier: bool = false
			for q in _neighbours(id):
				if revealed.has(q):
					frontier = true
			if frontier:
				pick = id
				break
		if pick < 0:
			for id in safe_hidden:
				if _clue(id) > 0:
					pick = id
					break
		if pick < 0:
			pick = safe_hidden[0]
		bot_actions += 1
		_reveal(pick)
		return
	if can_flag_more or final_flag_ready:
		_bot_flag()

func _bot_flag() -> void:
	for id in _total():
		if poison.has(id) and not flagged.has(id):
			bot_actions += 1
			_toggle_flag(id)
			return

# Menu motif (extracted verbatim from core draw_menu_art, "mushroomring" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
	center.y += 24
	# fairy ring: mossy panel, two concentric mushroom
	# rings around a clearing, one flagged purple poison,
	# a spore-count badge and drifting fireflies
	var mrl_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, mrl_panel, 30, Color(0.07, 0.30, 0.20))
	c.draw_circle(center, 138.0, Color(0.10, 0.40, 0.25))
	c.draw_circle(center, 46.0, Color(0.20, 0.54, 0.33))
	for mrl_ring in [118.0, 72.0]:
		for mrl_k in 24:
			if mrl_k % 2 == 0:
				c.draw_arc(center, mrl_ring,
					float(mrl_k) * TAU / 24.0,
					float(mrl_k + 1) * TAU / 24.0, 5,
					Color(1, 1, 1, 0.22), 2.5, true)
	var mrl_caps: Array = [Color(0.20, 0.72, 0.66),
		accent(), Color(0.88, 0.42, 0.52), accent2()]
	for mrl_i in 16:
		var mrl_outer: bool = mrl_i < 10
		var mrl_n: int = 10 if mrl_outer else 6
		var mrl_idx: int = mrl_i if mrl_outer else mrl_i - 10
		var mrl_a: float = -PI / 2.0 \
			+ float(mrl_idx) * TAU / float(mrl_n) \
			+ (0.0 if mrl_outer else 0.30)
		var mrl_ctr: Vector2 = center + Vector2(
			cos(mrl_a), sin(mrl_a)) \
			* (118.0 if mrl_outer else 72.0)
		var mrl_r: float = 27.0 if mrl_outer else 21.0
		var mrl_col: Color = mrl_caps[mrl_i % 4]
		if mrl_i == 3:
			mrl_col = Color(0.56, 0.30, 0.78)
		if mrl_i == 12:
			mrl_col = Color(0.82, 0.94, 0.80)
		c.draw_polygon(PackedVector2Array([
			mrl_ctr + Vector2(-mrl_r * 0.30, 0),
			mrl_ctr + Vector2(mrl_r * 0.30, 0),
			mrl_ctr + Vector2(mrl_r * 0.42, mrl_r * 0.85),
			mrl_ctr + Vector2(-mrl_r * 0.42, mrl_r * 0.85)]),
			PackedColorArray([Color(0.96, 0.90, 0.76)]))
		var mrl_dome := PackedVector2Array()
		for mrl_s in 13:
			var mrl_sa: float = PI - float(mrl_s) * PI / 12.0
			mrl_dome.append(mrl_ctr + Vector2(
				cos(mrl_sa) * mrl_r,
				-sin(mrl_sa) * mrl_r * 0.78))
		mrl_dome.append(mrl_ctr + Vector2(mrl_r * 0.9,
			mrl_r * 0.14))
		mrl_dome.append(mrl_ctr + Vector2(-mrl_r * 0.9,
			mrl_r * 0.14))
		c.draw_polygon(mrl_dome, PackedColorArray([mrl_col]))
		c.draw_circle(mrl_ctr + Vector2(-mrl_r * 0.35,
			-mrl_r * 0.38), mrl_r * 0.16,
			Color(1, 1, 1, 0.9))
		c.draw_circle(mrl_ctr + Vector2(mrl_r * 0.30,
			-mrl_r * 0.52), mrl_r * 0.13,
			Color(1, 1, 1, 0.9))
		if mrl_i == 3:
			# flag on the poisonous mushroom
			var mrl_tip: Vector2 = mrl_ctr \
				+ Vector2(mrl_r * 0.30, -mrl_r * 1.05)
			c.draw_line(mrl_ctr + Vector2(mrl_r * 0.30,
				mrl_r * 0.2), mrl_tip,
				Color(0.42, 0.30, 0.18), 4.0, true)
			c.draw_polygon(PackedVector2Array([mrl_tip,
				mrl_tip + Vector2(26, 8),
				mrl_tip + Vector2(0, 17)]),
				PackedColorArray(
					[Color(0.92, 0.30, 0.34)]))
		if mrl_i == 12:
			# revealed spore-count badge
			var mrl_bp: Vector2 = mrl_ctr \
				+ Vector2(0, -mrl_r * 0.30)
			c.draw_circle(mrl_bp, 15.0,
				Color(0.98, 0.96, 0.88))
			c.draw_arc(mrl_bp, 15.0, 0, TAU, 24,
				Color(0.68, 0.32, 0.04), 3.5, true)
			dtext(c, "3", mrl_bp, 23,
				Color(0.68, 0.32, 0.04))
	# clearing stones, sprout and fireflies
	for mrl_st in 7:
		var mrl_sta: float = float(mrl_st) * TAU / 7.0 + 0.4
		c.draw_circle(center + Vector2(cos(mrl_sta),
			sin(mrl_sta)) * 36.0, 7.0,
			Color(0.68, 0.74, 0.72))
	c.draw_circle(center + Vector2(-11, -12), 11.0,
		accent2())
	c.draw_circle(center + Vector2(11, -16), 11.0,
		Color(0.55, 0.95, 0.62))
	for mrl_f in 12:
		var mrl_fa: float = float(mrl_f) * 2.39 + bob * 0.02
		var mrl_fp: Vector2 = center + Vector2(
			cos(mrl_fa) * (60.0 + float(mrl_f % 4) * 30.0),
			sin(mrl_fa) * (48.0 + float(mrl_f % 3) * 32.0))
		c.draw_circle(mrl_fp, 3.2,
			Color(1.0, 0.92, 0.55, 0.75))
	rrect(c, mrl_panel, 30, Color(0, 0, 0, 0),
		Color(0.55, 0.95, 0.68, 0.65), 6)
