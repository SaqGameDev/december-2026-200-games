# Barbecue Grill Timing — burgers and corn on a six-slot grill, each
# side cooked separately to the ticket's doneness. Dripping fat telegraphs
# with sizzle and smoke, then flares: flip or drag that item clear at once
# or the side chars fast. Two-sided management plus per-item flare-ups.
extends "res://scripts/core.gd"

const KIND_BURGER := 0
const KIND_CORN := 1
const SLOT_X := [225.0, 465.0, 705.0]
const SLOT_Y := [318.0, 528.0]
# Doneness windows per side, in seconds of grill time.
const BURGER_NAMES := ["RARE", "MEDIUM", "WELL"]
# Patch Pass 4 balance: windows widened 0.6 s each side (was
# LO [3.2,4.8,6.4] HI [5.2,6.8,8.6]). Bot strikes were all burnt
# items overcooking past a 2.0 s window while no ticket matched;
# flare/patience tuning was inert. See workerD-balance.md.
const BURGER_LO := [2.6, 4.2, 5.8]
const BURGER_HI := [5.8, 7.4, 9.2]
const CORN_NAMES := ["LIGHT", "GOLDEN"]
const CORN_LO := [3.2, 5.2]
const CORN_HI := [6.4, 8.6]
const BURNT_AT := 11.5

var slots: Array = []    # {kind (-1 empty), cook [a, b], down, flare, seed}
var orders: Array = []   # {kind, done, pat, max_pat, face, pop}
var selected: int = KIND_BURGER
var served: int = 0
var target_served: int = 9
var strikes: int = 0
var combo: int = 0
var time_left: float = 125.0
var clock: float = 0.0
var flare_next: float = 6.0
var smoke: Array = []
var smoke_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var ended: bool = false
var drag_slot: int = -1
var drag_pos := Vector2.ZERO
var drag_from := Vector2.ZERO
var bot_next: float = 3.0

func game_config() -> Dictionary:
	return {
		"title": "Barbecue Grill Timing",
		"subtitle": "Flip burgers. Dodge the flare.",
		"howto": "Burgers and corn share a six-slot grill, and every side cooks on its own. Tickets ask for a burger RARE, MEDIUM or WELL, or corn LIGHT or GOLDEN — both sides must land in that window.\n\nPick BURGER or CORN below, TAP an empty slot to put food on. TAP food to FLIP it. The two bars under each item show side A and side B; when both glow SERVE, tap to plate it for a matching ticket.\n\nFat drips onto the coals: sizzle and smoke warn you, then that one item FLARES UP and chars fast. Flip it or DRAG it to a cool empty slot at once to kill the flare. Leave food too long and it burns — tap burnt food to bin it.\n\nOnly cook what the tickets ask for — extra food just burns. Serve the target before closing. Three strikes — burnt food, walk-aways — end the night.",
		"hint": "Tap flip, drag to move food",
		"motif": "barbecuegrill",
		"has_levels": true,
		"bg_top": Color(0.17, 0.08, 0.05), "bg_bot": Color(0.35, 0.14, 0.07),
		"accent": Color(1.0, 0.48, 0.18), "accent2": Color(1.0, 0.82, 0.25),
		"panel": Color(0.16, 0.07, 0.05, 0.94),
	}

func hud_text() -> String:
	return "Served %d/%d %ds" % [served, target_served,
		maxi(0, int(ceil(time_left)))]

func _slot_centre(i: int) -> Vector2:
	return Vector2(SLOT_X[i % 3], SLOT_Y[i / 3])

func _slot_rect(i: int) -> Rect2:
	return Rect2(_slot_centre(i) - Vector2(108, 96), Vector2(216, 192))

func _supply_rect(kind: int) -> Rect2:
	return Rect2(120.0 + float(kind) * 260.0, 640.0, 240.0, 64.0)

func _order_rect(i: int) -> Rect2:
	return Rect2(872.0, 150.0 + float(i) * 128.0, 384.0, 116.0)

func _window(kind: int, done: int) -> Vector2:
	if kind == KIND_BURGER:
		return Vector2(BURGER_LO[done], BURGER_HI[done])
	return Vector2(CORN_LO[done], CORN_HI[done])

func _done_name(kind: int, done: int) -> String:
	return BURGER_NAMES[done] if kind == KIND_BURGER else CORN_NAMES[done]

func _make_order(kind: int, done: int) -> Dictionary:
	var pat := 58.0 - minf(float(level - 1) * 2.0, 10.0)
	return {"kind": kind, "done": done, "pat": pat, "max_pat": pat,
		"face": rng.randi_range(0, 3), "pop": 0.0}

func _refill_order() -> void:
	var kind := rng.randi_range(0, 1)
	var done := rng.randi_range(0, 2) if kind == KIND_BURGER \
		else rng.randi_range(0, 1)
	orders.append(_make_order(kind, done))

func _empty_slot(kind: int, cook_a: float, cook_b: float,
		down: int) -> Dictionary:
	return {"kind": kind, "cook": [cook_a, cook_b], "down": down,
		"flare": 0.0, "warn": 0.0, "seed": rng.randf() * TAU}

func reset_game() -> void:
	slots.clear()
	# A grill already working: one burger mid-flip, corn started.
	slots.append(_empty_slot(KIND_BURGER, 3.4, 0.0, 1))
	slots.append(_empty_slot(KIND_CORN, 2.2, 0.0, 0))
	slots.append(_empty_slot(-1, 0.0, 0.0, 0))
	slots.append(_empty_slot(-1, 0.0, 0.0, 0))
	slots.append(_empty_slot(KIND_BURGER, 0.6, 0.0, 0))
	slots.append(_empty_slot(-1, 0.0, 0.0, 0))
	orders.clear()
	orders.append(_make_order(KIND_BURGER, 1))
	orders.append(_make_order(KIND_CORN, 1))
	orders.append(_make_order(KIND_BURGER, 0))
	selected = KIND_BURGER
	served = 0
	target_served = 8 + mini(level - 1, 1)  # Patch 4: was 7+mini(level,3) = 8/9/10, now 8/9/9
	strikes = 0
	combo = 0
	time_left = 125.0
	clock = 0.0
	flare_next = 6.5
	smoke.clear()
	msg = ""
	msg_t = 0.0
	ended = false
	drag_slot = -1
	bot_next = 3.0

func _set_msg(text: String) -> void:
	msg = text
	msg_t = 2.6

func _is_burnt(s: Dictionary) -> bool:
	var cook: Array = s["cook"]
	return float(cook[0]) >= BURNT_AT or float(cook[1]) >= BURNT_AT

# Order index this item can serve right now, or -1. Both sides must sit
# inside the ticket's doneness window.
func _servable_order(s: Dictionary) -> int:
	if int(s["kind"]) < 0 or _is_burnt(s):
		return -1
	var cook: Array = s["cook"]
	for oi in orders.size():
		var o: Dictionary = orders[oi]
		if int(o["kind"]) != int(s["kind"]):
			continue
		var win := _window(int(o["kind"]), int(o["done"]))
		if float(cook[0]) >= win.x and float(cook[0]) <= win.y \
				and float(cook[1]) >= win.x and float(cook[1]) <= win.y:
			return oi
	return -1

func _both_done_somehow(s: Dictionary) -> bool:
	# Both sides at least lightly cooked: a serve attempt is plausible.
	var cook: Array = s["cook"]
	var lo := 2.6 if int(s["kind"]) == KIND_BURGER else 3.2
	return float(cook[0]) >= lo and float(cook[1]) >= lo

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if ended:
		return
	for kind in 2:
		if _supply_rect(kind).has_point(pos):
			selected = kind
			sfx("select", 1.0 + float(kind) * 0.18)
			return
	for i in 6:
		if _slot_rect(i).has_point(pos):
			drag_slot = i
			drag_pos = pos
			drag_from = pos
			return

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if drag_slot >= 0:
		drag_pos = pos

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if ended or drag_slot < 0:
		drag_slot = -1
		return
	var from_slot := drag_slot
	drag_slot = -1
	if pos.distance_to(drag_from) > 46.0:
		# Dragged: move to an empty slot (kills a flare), else snap back.
		for i in 6:
			if i != from_slot and _slot_rect(i).has_point(pos) \
					and int(slots[i]["kind"]) < 0 \
					and int(slots[from_slot]["kind"]) >= 0:
				var moved: Dictionary = slots[from_slot]
				slots[i] = moved
				slots[from_slot] = _empty_slot(-1, 0.0, 0.0, 0)
				moved["flare"] = 0.0
				moved["warn"] = 0.0
				sfx("bounce", 1.1)
				burst(_slot_centre(i), accent2(), 12, 180.0)
				_set_msg("Moved to a cool spot")
				return
		sfx("tap", 0.7)
		return
	_tap_slot(from_slot)

func _tap_slot(i: int) -> void:
	var s: Dictionary = slots[i]
	var centre := _slot_centre(i)
	if int(s["kind"]) < 0:
		slots[i] = _empty_slot(selected, 0.0, 0.0, 0)
		sfx("pop", 0.9 + float(selected) * 0.2)
		burst(centre, Color(1, 0.8, 0.5), 14, 190.0)
		return
	if _is_burnt(s):
		slots[i] = _empty_slot(-1, 0.0, 0.0, 0)
		combo = 0
		sfx("fail", 0.8)
		_set_msg("Burnt — into the bin")
		return
	var oi := _servable_order(s)
	if oi >= 0:
		_serve(i, oi)
		return
	if _both_done_somehow(s) and float(s["flare"]) <= 0.0 \
			and float(s["warn"]) <= 0.0:
		# Patch 13: cooked through but no ticket matches — tap
		# still flips (as taught) so the player can keep both
		# sides short of burnt while waiting for a ticket,
		# instead of watching it burn into a forced strike.
		popup(Vector2(clampf(centre.x - 150.0, 170.0, 700.0),
			centre.y - 118.0), "NO TICKET!", Color(1.0, 0.62, 0.50))
		_set_msg("No ticket yet — flipped to hold it")
	_flip(i)

func _flip(i: int) -> void:
	var s: Dictionary = slots[i]
	s["down"] = 1 - int(s["down"])
	var was_flare := float(s["flare"]) > 0.0 or float(s["warn"]) > 0.0
	s["flare"] = 0.0
	s["warn"] = 0.0
	sfx("bounce", 1.25)
	buzz(30)
	burst(_slot_centre(i) + Vector2(0, -30), Color(1, 0.75, 0.4), 12,
		210.0)
	if was_flare:
		add_score(25, Vector2(clampf(_slot_centre(i).x, 200.0, 760.0),
			_slot_centre(i).y - 118.0), accent2())
		_set_msg("Flare dodged with a flip!")

func _serve(i: int, oi: int) -> void:
	var s: Dictionary = slots[i]
	var o: Dictionary = orders[oi]
	var cook: Array = s["cook"]
	var win := _window(int(o["kind"]), int(o["done"]))
	var mid := (win.x + win.y) * 0.5
	var exact := 1.0 - clampf(
		(absf(float(cook[0]) - mid) + absf(float(cook[1]) - mid))
		/ (win.y - win.x), 0.0, 1.0)
	slots[i] = _empty_slot(-1, 0.0, 0.0, 0)
	orders.remove_at(oi)
	_refill_order()
	combo += 1
	served += 1
	var pts := 90 + int(exact * 70.0) + int(float(o["pat"]) * 0.9) \
		+ mini(combo - 1, 5) * 12
	var pop := Vector2(clampf(_slot_centre(i).x, 210.0, 750.0),
		_slot_centre(i).y - 118.0)
	add_score(pts, pop, accent2())
	if exact > 0.8:
		popup(pop + Vector2(0, 68), "PERFECT " +
			_done_name(int(o["kind"]), int(o["done"])) + "!", accent())
	sfx("collect", 0.95 + exact * 0.3)
	buzz(45)
	burst(_slot_centre(i), accent2(), 24, 280.0)
	if served >= target_served:
		ended = true
		add_score(int(time_left) * 2)
		game_over(true, "Every ticket fed — grill master!")
	else:
		_set_msg("Served %d of %d" % [served, target_served])

func _strike(why: String) -> void:
	strikes += 1
	combo = 0
	sfx("fail", 0.8)
	buzz(80)
	do_shake(8.0)
	_set_msg(why)
	if strikes >= 3 and not ended:
		ended = true
		game_over(false, "Three strikes — grill closed")

func tick_game(delta: float) -> void:
	if ended:
		return
	clock += delta
	if msg_t > 0.0:
		msg_t -= delta
	time_left -= delta
	# Fat-drip flare-ups: pick a cooking item, telegraph, then flare.
	flare_next -= delta
	if flare_next <= 0.0:
		flare_next = rng.randf_range(4.2, 6.8) \
			- minf(float(level - 1) * 0.35, 1.6)
		var candidates: Array = []
		for i in 6:
			var s: Dictionary = slots[i]
			if int(s["kind"]) >= 0 and not _is_burnt(s) \
					and float(s["warn"]) <= 0.0 \
					and float(s["flare"]) <= 0.0:
				candidates.append(i)
		if not candidates.is_empty():
			var pick: int = candidates[rng.randi_range(0,
				candidates.size() - 1)]
			slots[pick]["warn"] = 1.6
			sfx("hit", 1.5)
			_set_msg("Fat dripping — sizzle warning!")
	for i in 6:
		var s: Dictionary = slots[i]
		if int(s["kind"]) < 0:
			continue
		var cook: Array = s["cook"]
		var down := int(s["down"])
		var rate := 1.0
		if float(s["warn"]) > 0.0:
			s["warn"] = float(s["warn"]) - delta
			if float(s["warn"]) <= 0.0:
				s["flare"] = 2.6
				sfx("hit", 0.9)
				buzz(60)
				do_shake(5.0)
				popup(Vector2(
					clampf(_slot_centre(i).x - 150.0, 170.0, 700.0),
					_slot_centre(i).y - 118.0), "FLARE-UP!",
					Color(1.0, 0.52, 0.36))
				_set_msg("FLARE-UP — flip it or drag it clear!")
		if float(s["flare"]) > 0.0:
			s["flare"] = float(s["flare"]) - delta
			rate = 3.0  # Patch Pass 4: was 3.5 (human flare reaction)
			if float(s["flare"]) <= 0.0:
				_set_msg("It charred in the flare...")
		var before := float(cook[down])
		cook[down] = before + delta * rate
		if before < BURNT_AT and float(cook[down]) >= BURNT_AT:
			_strike("Something burnt black!")
			if ended:
				return
	# Order patience.
	var oi := orders.size() - 1
	while oi >= 0:
		var o: Dictionary = orders[oi]
		o["pat"] = float(o["pat"]) - delta
		o["pop"] = minf(1.0, float(o["pop"]) + delta * 3.5)
		if float(o["pat"]) <= 0.0:
			orders.remove_at(oi)
			_refill_order()
			_strike("A customer walked away hungry!")
			if ended:
				return
		oi -= 1
	# Smoke and sizzle wisps over cooking food.
	smoke_t -= delta
	if smoke_t <= 0.0:
		smoke_t = 0.08
		var cooking: Array = []
		for i in 6:
			if int(slots[i]["kind"]) >= 0:
				cooking.append(i)
		if not cooking.is_empty():
			var pick2: int = cooking[rng.randi_range(0,
				cooking.size() - 1)]
			var hot := float(slots[pick2]["flare"]) > 0.0 \
				or float(slots[pick2]["warn"]) > 0.0
			smoke.append({
				"p": _slot_centre(pick2) + Vector2(
					rng.randf_range(-46.0, 46.0), -44.0),
				"v": Vector2(rng.randf_range(-12.0, 20.0),
					rng.randf_range(-105.0, -65.0)),
				"t": 0.0, "life": rng.randf_range(0.7, 1.3),
				"r": rng.randf_range(8.0, 16.0), "hot": hot})
	var si := smoke.size() - 1
	while si >= 0:
		var sm: Dictionary = smoke[si]
		sm["t"] = float(sm["t"]) + delta
		sm["p"] = (sm["p"] as Vector2) + (sm["v"] as Vector2) * delta
		if float(sm["t"]) >= float(sm["life"]):
			smoke.remove_at(si)
		si -= 1
	if time_left <= 0.0 and not ended:
		ended = true
		game_over(false, "Closing time — %d of %d served"
			% [served, target_served])

# ------------------------------------------------------------------ drawing
func _ellipse(c: Control, centre: Vector2, rx: float, ry: float,
		col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(centre + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([col]))

func _face(c: Control, centre: Vector2, kind: int, happy: float) -> void:
	var skins := [Color(0.96, 0.78, 0.60), Color(0.82, 0.60, 0.42),
		Color(0.62, 0.42, 0.28), Color(0.98, 0.84, 0.68)]
	c.draw_circle(centre, 30.0, skins[kind % 4])
	c.draw_arc(centre + Vector2(0, -6), 30.0, PI * 1.05, PI * 1.95, 20,
		Color(0.16, 0.12, 0.10), 13.0, true)
	c.draw_circle(centre + Vector2(-11, -2), 3.6, Color(0.12, 0.10, 0.10))
	c.draw_circle(centre + Vector2(11, -2), 3.6, Color(0.12, 0.10, 0.10))
	if happy > 0.35:
		c.draw_arc(centre + Vector2(0, 4), 13.0, PI * 0.15, PI * 0.85, 16,
			Color(0.35, 0.16, 0.12), 4.0, true)
	else:
		c.draw_line(centre + Vector2(-10, 14), centre + Vector2(10, 14),
			Color(0.35, 0.16, 0.12), 4.0, true)

func _draw_food(c: Control, centre: Vector2, s: Dictionary,
		scale_f: float) -> void:
	var kind := int(s["kind"])
	var cook: Array = s["cook"]
	var up := 1 - int(s["down"])
	var up_cook := float(cook[up])
	var burnt := _is_burnt(s)
	if kind == KIND_BURGER:
		# Patty colour tracks the up side: pink, browned, dark, black.
		var col := Color(0.78, 0.42, 0.36)
		if burnt:
			col = Color(0.10, 0.08, 0.07)
		elif up_cook >= 6.4:
			col = Color(0.36, 0.20, 0.12)
		elif up_cook >= 4.8:
			col = Color(0.52, 0.30, 0.17)
		elif up_cook >= 3.2:
			col = Color(0.66, 0.38, 0.24)
		_ellipse(c, centre + Vector2(0, 10 * scale_f), 74.0 * scale_f,
			34.0 * scale_f, col.darkened(0.35))
		_ellipse(c, centre, 76.0 * scale_f, 38.0 * scale_f, col)
		_ellipse(c, centre + Vector2(-18, -10) * scale_f,
			44.0 * scale_f, 18.0 * scale_f, col.lightened(0.16))
		# grill marks
		for k in 4:
			var gx := centre.x + (float(k) - 1.5) * 34.0 * scale_f
			c.draw_line(Vector2(gx - 10.0 * scale_f, centre.y - 26.0 * scale_f),
				Vector2(gx + 10.0 * scale_f, centre.y + 26.0 * scale_f),
				Color(0.16, 0.09, 0.06, 0.65), 7.0 * scale_f, true)
		if up_cook >= 3.2 and not burnt:
			# melting cheese corner once the up side is cooked
			c.draw_polygon(PackedVector2Array([
				centre + Vector2(-52, -6) * scale_f,
				centre + Vector2(-8, -26) * scale_f,
				centre + Vector2(6, 4) * scale_f,
				centre + Vector2(-30, 18) * scale_f]),
				PackedColorArray([Color(1.0, 0.72, 0.22, 0.92)]))
	else:
		# Corn cob: pale to golden to charred, kernel rows, green husk.
		var col := Color(0.96, 0.86, 0.48)
		if burnt:
			col = Color(0.14, 0.11, 0.08)
		elif up_cook >= 5.8:
			col = Color(0.98, 0.70, 0.20)
		elif up_cook >= 3.8:
			col = Color(0.98, 0.80, 0.32)
		for side in [-1.0, 1.0]:
			c.draw_polygon(PackedVector2Array([
				centre + Vector2(side * 58, 18) * scale_f,
				centre + Vector2(side * 104, 44) * scale_f,
				centre + Vector2(side * 66, 40) * scale_f]),
				PackedColorArray([Color(0.30, 0.62, 0.28)]))
		rrect(c, Rect2(centre - Vector2(84, 30) * scale_f,
			Vector2(168, 60) * scale_f), int(28.0 * scale_f), col,
			col.darkened(0.3), 3)
		for kx in 9:
			for ky in 3:
				var kp := centre + Vector2(
					-68.0 + float(kx) * 17.0
					+ (8.0 if ky % 2 == 0 else 0.0),
					-16.0 + float(ky) * 16.0) * scale_f
				c.draw_circle(kp, 6.5 * scale_f, col.lightened(0.22))
		for k in 4:
			var gx2 := centre.x + (float(k) - 1.5) * 40.0 * scale_f
			c.draw_line(Vector2(gx2, centre.y - 28.0 * scale_f),
				Vector2(gx2, centre.y + 28.0 * scale_f),
				Color(0.45, 0.26, 0.08, 0.55), 6.0 * scale_f, true)

# Patch Pass 4 viewport: fixed base-size scene centred on wide/
# tall/tablet screens. draw_game draws at +_scene_off(),
# press/drag/release subtract it, and burst/popup positions
# (scene coords) gain it here. Strict no-op at base size,
# where ox() == oy() == 0.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
	var w := 1280.0  # fixed scene width, Patch Pass 4 viewport
	var h := 720.0  # fixed scene height, Patch Pass 4 viewport
	# dusk garden: fence, string lights, lawn
	c.draw_rect(Rect2(-ox(), 196, w + 2.0 * ox(), 150), Color(0.30, 0.19, 0.12))  # stretch fence to edges
	for i in 18:
		c.draw_line(Vector2(float(i) * 74.0, 196),
			Vector2(float(i) * 74.0, 346), Color(0.22, 0.13, 0.08), 5.0, true)
	c.draw_rect(Rect2(-ox(), 330, w + 2.0 * ox(), h - 330 + oy()), Color(0.14, 0.32, 0.18))  # stretch lawn to edges
	for i in 12:
		var lx := 50.0 + float(i) * 108.0
		var ly := 178.0 + sin(float(i) * 0.9) * 12.0
		if i > 0:
			var px := 50.0 + float(i - 1) * 108.0
			var py := 178.0 + sin(float(i - 1) * 0.9) * 12.0
			c.draw_line(Vector2(px, py - 16), Vector2(lx, ly - 16),
				Color(0.10, 0.07, 0.06), 3.5, true)
		c.draw_circle(Vector2(lx, ly), 17.0,
			Color(1.0, 0.80, 0.42, 0.30))
		c.draw_circle(Vector2(lx, ly), 9.0, Color(1.0, 0.86, 0.50))
	# grill body: charcoal bed, glowing coals, grate
	rrect(c, Rect2(84, 208, 766, 424), 36, Color(0.16, 0.15, 0.17),
		Color(0.42, 0.42, 0.46), 4)
	rrect(c, Rect2(104, 228, 726, 384), 28, Color(0.24, 0.12, 0.08))
	for i in 60:
		var cx := 126.0 + fmod(float(i) * 97.3, 682.0)
		var cy := 248.0 + fmod(float(i) * 61.7, 344.0)
		var glow := 0.5 + 0.5 * sin(clock * 3.2 + float(i) * 1.7)
		c.draw_circle(Vector2(cx, cy), 13.0 + fmod(float(i) * 5.0, 9.0),
			Color(0.16, 0.13, 0.12).lerp(Color(0.95, 0.42, 0.14),
				glow * 0.75))
	for gx in range(124, 820, 34):
		c.draw_line(Vector2(gx, 232), Vector2(gx, 608),
			Color(0.55, 0.56, 0.60, 0.85), 6.0, true)
	for gy in range(252, 612, 36):
		c.draw_line(Vector2(108, gy), Vector2(826, gy),
			Color(0.48, 0.49, 0.53, 0.7), 5.0, true)
	# slots
	for i in 6:
		_draw_slot(c, i)
	# smoke over the grill
	for sm in smoke:
		var t := float(sm["t"]) / float(sm["life"])
		var col := Color(0.25, 0.22, 0.20, 0.34 * (1.0 - t)) \
			if bool(sm["hot"]) else Color(1, 1, 1, 0.20 * (1.0 - t))
		c.draw_circle(sm["p"], float(sm["r"]) * (0.7 + t * 0.9), col)
	# dragged item follows the finger
	if drag_slot >= 0 and int(slots[drag_slot]["kind"]) >= 0 \
			and drag_pos.distance_to(drag_from) > 46.0:
		_draw_food(c, drag_pos, slots[drag_slot], 0.92)
	# supply buttons
	for kind in 2:
		var rect := _supply_rect(kind)
		var is_sel := selected == kind
		rrect(c, rect, 26,
			accent().darkened(0.32) if is_sel else Color(0, 0, 0, 0.50),
			Color(1, 1, 1, 0.85) if is_sel else Color(0, 0, 0, 0), 3)
		var ghost := {"kind": kind, "cook": [5.0, 5.0], "down": 0}
		_draw_food(c, rect.position + Vector2(58, 32), ghost, 0.42)
		dtext(c, "BURGER" if kind == KIND_BURGER else "CORN",
			rect.position + Vector2(158, 32), 27,
			Color.WHITE)
	# order tickets down the right side
	rrect(c, Rect2(872, 92, 384, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "TICKETS", Vector2(1064, 116), 28, accent2())
	for i in orders.size():
		var o: Dictionary = orders[i]
		var rect := _order_rect(i)
		var pop := float(o["pop"])
		rect = rect.grow(-(1.0 - pop) * 12.0)
		rrect(c, rect, 22, Color(0.97, 0.93, 0.84),
			accent() if i == 0 else Color(0.45, 0.30, 0.20), 3)
		_face(c, rect.position + Vector2(50, 50), int(o["face"]),
			float(o["pat"]) / float(o["max_pat"]))
		var ghost2 := {"kind": int(o["kind"]), "cook": [5.0, 5.0],
			"down": 0}
		_draw_food(c, rect.position + Vector2(150, 48), ghost2, 0.52)
		dtext(c, _done_name(int(o["kind"]), int(o["done"])),
			rect.position + Vector2(292, 48), 30,
			Color(0.32, 0.16, 0.08))
		var frac := clampf(float(o["pat"]) / float(o["max_pat"]),
			0.0, 1.0)
		rrect(c, Rect2(rect.position + Vector2(18, 92),
			Vector2(rect.size.x - 36, 14)), 7, Color(0, 0, 0, 0.16))
		rrect(c, Rect2(rect.position + Vector2(18, 92),
			Vector2((rect.size.x - 36) * frac, 14)), 7,
			accent2() if frac > 0.3 else Color(0.92, 0.34, 0.28))
	# serving tray and strikes under the tickets
	rrect(c, Rect2(872, 548, 384, 72), 24, Color(0, 0, 0, 0.45))
	var strike_txt := ""
	for i in 3:
		strike_txt += "X " if i < strikes else "- "
	dtext(c, "Served %d/%d" % [served, target_served],
		Vector2(1064, 570), 27, Color.WHITE)
	dtext(c, "Strikes %s" % strike_txt, Vector2(1064, 600), 25, Color.WHITE)
	# status pills under the HUD, left of the tickets
	rrect(c, Rect2(24, 92, 380, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "Combo x%d" % maxi(combo, 1), Vector2(214, 116), 28,
		accent2())
	rrect(c, Rect2(420, 92, 420, 48), 22, Color(0, 0, 0, 0.45))
	dtext(c, "Watch for sizzle smoke!", Vector2(630, 116), 27,
		Color.WHITE)
	if msg_t > 0.0 and msg != "":
		var mw := minf(700.0, 80.0 + float(msg.length()) * 15.0)
		rrect(c, Rect2(467.0 - mw / 2.0, 144, mw, 42), 20,
			Color(0, 0, 0, 0.55))
		dtext(c, msg, Vector2(467, 165), 27, Color.WHITE)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func _draw_slot(c: Control, i: int) -> void:
	var centre := _slot_centre(i)
	var s: Dictionary = slots[i]
	if int(s["kind"]) < 0:
		c.draw_arc(centre + Vector2(0, -18), 52.0, 0, TAU, 36,
			Color(1, 1, 1, 0.40), 4.0, true)
		dtext(c, "+", centre + Vector2(0, -18), 44,
			Color(1, 1, 1, 0.75))
		rrect(c, Rect2(centre.x - 78, centre.y + 48, 156, 40), 18,
			Color(0, 0, 0, 0.58))
		dtext(c, "TAP: ADD", centre + Vector2(0, 68), 24, Color.WHITE)
		return
	var kind := int(s["kind"])
	var cook: Array = s["cook"]
	var down := int(s["down"])
	var warn := float(s["warn"])
	var flare := float(s["flare"])
	# flare flames licking round the item
	if flare > 0.0:
		for k in 9:
			var fx := centre.x - 76.0 + float(k) * 19.0
			var fh := 74.0 + sin(clock * 17.0 + float(k) * 2.3) * 26.0
			c.draw_polygon(PackedVector2Array([
				Vector2(fx - 15, centre.y + 30),
				Vector2(fx + 15, centre.y + 30),
				Vector2(fx, centre.y + 30 - fh)]),
				PackedColorArray([Color(0.98, 0.48, 0.12, 0.88)]))
			c.draw_polygon(PackedVector2Array([
				Vector2(fx - 8, centre.y + 30),
				Vector2(fx + 8, centre.y + 30),
				Vector2(fx, centre.y + 30 - fh * 0.62)]),
				PackedColorArray([Color(1.0, 0.82, 0.30, 0.92)]))
	elif warn > 0.0:
		# telegraph: fat drips, sparks, pulsing warning ring
		var pulse := 0.6 + sin(clock * 12.0) * 0.4
		c.draw_arc(centre + Vector2(0, -14), 88.0, 0, TAU, 40,
			Color(1.0, 0.62, 0.20, pulse), 6.0, true)
		for k in 5:
			var dx := centre.x - 52.0 + float(k) * 26.0
			var dy := centre.y + 34.0 + fmod(clock * 130.0
				+ float(k) * 31.0, 44.0)
			c.draw_circle(Vector2(dx, dy), 5.0, Color(1.0, 0.78, 0.35))
		rrect(c, Rect2(centre.x - 92, centre.y - 132, 184, 44), 20,
			Color(0, 0, 0, 0.58))
		dtext(c, "SIZZLE!", centre + Vector2(0, -110), 28,
			Color(1.0, 0.72, 0.35))
	_draw_food(c, centre + Vector2(0, -18), s, 1.0)
	# side A / side B cook bars with the wanted window shaded
	var want_win := Vector2(-1, -1)
	for o in orders:
		if int(o["kind"]) == kind:
			want_win = _window(kind, int(o["done"]))
			break
	for side in 2:
		var bar := Rect2(centre.x - 88.0, centre.y + 34.0
			+ float(side) * 30.0, 176.0, 22.0)
		rrect(c, bar, 10, Color(0, 0, 0, 0.55),
			accent2() if side == down else Color(0, 0, 0, 0), 3)
		if want_win.x >= 0.0:
			var x0 := bar.position.x + 4.0 \
				+ (want_win.x / BURNT_AT) * (bar.size.x - 8.0)
			var x1 := bar.position.x + 4.0 \
				+ (want_win.y / BURNT_AT) * (bar.size.x - 8.0)
			rrect(c, Rect2(x0, bar.position.y + 3, x1 - x0, 16), 7,
				Color(0.45, 0.90, 0.55, 0.55))
		var frac := clampf(float(cook[side]) / BURNT_AT, 0.0, 1.0)
		var fcol := Color(0.98, 0.72, 0.30)
		if float(cook[side]) >= BURNT_AT:
			fcol = Color(0.85, 0.25, 0.20)
		elif want_win.x >= 0.0 and float(cook[side]) >= want_win.x \
				and float(cook[side]) <= want_win.y:
			fcol = Color(0.45, 0.92, 0.55)
		rrect(c, Rect2(bar.position.x + 4, bar.position.y + 4,
			(bar.size.x - 8.0) * frac, 14), 7, fcol)
		dtext(c, "A" if side == 0 else "B",
			Vector2(bar.position.x - 18.0, bar.position.y + 11.0), 23,
			accent2() if side == down else Color(1, 1, 1, 0.92))
	# action badge
	var badge := ""
	var badge_col := Color.WHITE
	if _is_burnt(s):
		badge = "BURNT! BIN IT"
		badge_col = Color(1.0, 0.64, 0.54)
	elif flare > 0.0:
		badge = "FLIP NOW!"
		badge_col = Color(1.0, 0.72, 0.46)
	elif _servable_order(s) >= 0:
		badge = "SERVE!"
		badge_col = accent2()
	elif want_win.x >= 0.0 and float(cook[down]) >= want_win.x \
			and float(cook[1 - down]) < want_win.x:
		badge = "FLIP!"
		badge_col = Color(1.0, 0.64, 0.34)
	if badge != "" and sin(clock * 7.0) > -0.35:
		rrect(c, Rect2(centre.x - 118, centre.y - 132, 236, 44), 20,
			Color(0, 0, 0, 0.58))
		dtext(c, badge, centre + Vector2(0, -110), 27, badge_col)

func selftest_step(_i: int) -> void:
	if ended or clock < bot_next:
		return
	# 1) Flare or sizzle warning: flip that item at once.
	for i in 6:
		var s: Dictionary = slots[i]
		if int(s["kind"]) >= 0 and (float(s["flare"]) > 0.0
				or float(s["warn"]) > 0.0) and not _is_burnt(s) \
				and _servable_order(s) < 0:
			bot_next = clock + 0.9
			press(_scene_off() + (_slot_centre(i)))
			release(_scene_off() + (_slot_centre(i)))
			return
	# 2) Serve anything a ticket wants; bin anything burnt.
	for i in 6:
		var s2: Dictionary = slots[i]
		if int(s2["kind"]) >= 0 and (_servable_order(s2) >= 0
				or _is_burnt(s2)):
			bot_next = clock + 0.9
			press(_scene_off() + (_slot_centre(i)))
			release(_scene_off() + (_slot_centre(i)))
			return
	# 3) Flip when the down side reaches the wanted window and the
	#    other side still needs time; also flip before overcooking.
	for i in 6:
		var s3: Dictionary = slots[i]
		if int(s3["kind"]) < 0:
			continue
		var cook: Array = s3["cook"]
		var down := int(s3["down"])
		var target := -1.0
		for o in orders:
			if int(o["kind"]) == int(s3["kind"]):
				var win := _window(int(o["kind"]), int(o["done"]))
				target = (win.x + win.y) * 0.5
				break
		if target < 0.0:
			target = 5.0
		if float(cook[down]) >= target \
				and float(cook[1 - down]) < target:
			bot_next = clock + 0.9
			press(_scene_off() + (_slot_centre(i)))
			release(_scene_off() + (_slot_centre(i)))
			return
	# 4) Fill an empty slot with whatever the tickets need most.
	var need_burger := 0
	var need_corn := 0
	for o in orders:
		if int(o["kind"]) == KIND_BURGER:
			need_burger += 1
		else:
			need_corn += 1
	for i in 6:
		if int(slots[i]["kind"]) >= 0:
			if int(slots[i]["kind"]) == KIND_BURGER:
				need_burger -= 1
			else:
				need_corn -= 1
	for i in 6:
		if int(slots[i]["kind"]) < 0:
			var kind := KIND_BURGER if need_burger >= need_corn \
				else KIND_CORN
			if selected != kind:
				press(_scene_off() + (_supply_rect(kind).get_center()))
			bot_next = clock + 0.9
			press(_scene_off() + (_slot_centre(i)))
			release(_scene_off() + (_slot_centre(i)))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "barbecuegrill" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# kettle grill: burgers and corn, one fat flare-up
	var bbg_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, bbg_panel, 30, Color(0.35, 0.14, 0.07))
	# dusk fence and string lights
	c.draw_rect(Rect2(center + Vector2(-188, -144),
		Vector2(376, 84)), Color(0.30, 0.19, 0.12))
	for bbg_k in 7:
		var bbg_lx: float = -168.0 + float(bbg_k) * 56.0
		var bbg_ly: float = -118.0 + sin(float(bbg_k) * 0.9) * 9.0
		c.draw_circle(center + Vector2(bbg_lx, bbg_ly), 15.0,
			Color(1.0, 0.80, 0.42, 0.30))
		c.draw_circle(center + Vector2(bbg_lx, bbg_ly), 8.0,
			Color(1.0, 0.86, 0.50))
	# open lid leaning behind the grill
	c.draw_arc(center + Vector2(-112, -38), 64.0, PI * 0.95,
		PI * 1.95, 28, Color(0.16, 0.15, 0.17), 30.0, true)
	c.draw_arc(center + Vector2(-112, -38), 64.0, PI * 0.95,
		PI * 1.95, 28, accent(), 6.0, true)
	c.draw_circle(center + Vector2(-112, -106), 11.0,
		Color(0.42, 0.42, 0.46))
	# charcoal bed with glowing coals
	rrect(c, Rect2(center + Vector2(-168, -52),
		Vector2(336, 150)), 28, Color(0.16, 0.15, 0.17),
		Color(0.42, 0.42, 0.46), 4)
	rrect(c, Rect2(center + Vector2(-152, -38),
		Vector2(304, 122)), 22, Color(0.24, 0.12, 0.08))
	for bbg_k2 in 34:
		var bbg_cx: float = -138.0 + fmod(float(bbg_k2) * 53.7,
			276.0)
		var bbg_cy: float = -24.0 + fmod(float(bbg_k2) * 37.3,
			94.0)
		var bbg_glow: float = 0.5 + 0.5 * sin(time_alive * 3.2
			+ float(bbg_k2) * 1.7)
		c.draw_circle(center + Vector2(bbg_cx, bbg_cy),
			10.0 + fmod(float(bbg_k2) * 5.0, 7.0),
			Color(0.16, 0.13, 0.12).lerp(
				Color(0.95, 0.42, 0.14), bbg_glow * 0.75))
	# grate bars
	for bbg_gx in range(-144, 152, 24):
		c.draw_line(center + Vector2(float(bbg_gx), -36),
			center + Vector2(float(bbg_gx), 82),
			Color(0.55, 0.56, 0.60, 0.85), 5.0, true)
	# flare flames under the right-hand burger
	for bbg_k3 in 7:
		var bbg_fx: float = 58.0 + float(bbg_k3) * 17.0
		var bbg_fh: float = 96.0 + sin(time_alive * 17.0
			+ float(bbg_k3) * 2.3) * 20.0
		c.draw_polygon(PackedVector2Array([
			center + Vector2(bbg_fx - 13, 44),
			center + Vector2(bbg_fx + 13, 44),
			center + Vector2(bbg_fx, 44 - bbg_fh)]),
			PackedColorArray([Color(0.98, 0.48, 0.12, 0.9)]))
		c.draw_polygon(PackedVector2Array([
			center + Vector2(bbg_fx - 7, 44),
			center + Vector2(bbg_fx + 7, 44),
			center + Vector2(bbg_fx, 44 - bbg_fh * 0.62)]),
			PackedColorArray([Color(1.0, 0.82, 0.30, 0.92)]))
	# two burgers with grill marks and melting cheese
	for bbg_b in 2:
		var bbg_bp: Vector2 = center + Vector2(
			-96.0 + float(bbg_b) * 196.0, 6.0)
		var bbg_bpts := PackedVector2Array()
		for bbg_k4 in 36:
			var bbg_ba: float = float(bbg_k4) / 36.0 * TAU
			bbg_bpts.append(bbg_bp + Vector2(0, 8)
				+ Vector2(cos(bbg_ba) * 62.0, sin(bbg_ba) * 30.0))
		c.draw_polygon(bbg_bpts,
			PackedColorArray([Color(0.36, 0.20, 0.12)]))
		var bbg_tpts := PackedVector2Array()
		for bbg_k5 in 36:
			var bbg_ta: float = float(bbg_k5) / 36.0 * TAU
			bbg_tpts.append(bbg_bp + Vector2(cos(bbg_ta) * 64.0,
				sin(bbg_ta) * 32.0))
		c.draw_polygon(bbg_tpts,
			PackedColorArray([Color(0.52, 0.30, 0.17)]))
		for bbg_k6 in 4:
			var bbg_mx: float = bbg_bp.x + (float(bbg_k6) - 1.5) * 28.0
			c.draw_line(Vector2(bbg_mx - 8, bbg_bp.y - 22),
				Vector2(bbg_mx + 8, bbg_bp.y + 22),
				Color(0.16, 0.09, 0.06, 0.65), 6.0, true)
		c.draw_polygon(PackedVector2Array([
			bbg_bp + Vector2(-44, -4), bbg_bp + Vector2(-6, -22),
			bbg_bp + Vector2(6, 4), bbg_bp + Vector2(-24, 16)]),
			PackedColorArray([Color(1.0, 0.72, 0.22, 0.92)]))
	# corn cob between the burgers, husk leaves out
	var bbg_cp: Vector2 = center + Vector2(2, 58)
	for bbg_side in [-1.0, 1.0]:
		c.draw_polygon(PackedVector2Array([
			bbg_cp + Vector2(bbg_side * 52, 14),
			bbg_cp + Vector2(bbg_side * 96, 38),
			bbg_cp + Vector2(bbg_side * 60, 34)]),
			PackedColorArray([Color(0.30, 0.62, 0.28)]))
	rrect(c, Rect2(bbg_cp - Vector2(76, 26), Vector2(152, 52)),
		24, Color(0.98, 0.72, 0.20), Color(0.70, 0.45, 0.10), 3)
	for bbg_kx in 9:
		for bbg_ky in 3:
			var bbg_kp: Vector2 = bbg_cp + Vector2(
				-60.0 + float(bbg_kx) * 15.0
				+ (7.0 if bbg_ky % 2 == 0 else 0.0),
				-14.0 + float(bbg_ky) * 14.0)
			c.draw_circle(bbg_kp, 5.8, Color(1.0, 0.85, 0.38))
	# smoke wisps rising off the grill
	for bbg_k7 in 6:
		var bbg_st: float = fmod(time_alive * 0.35
			+ float(bbg_k7) * 0.17, 1.0)
		var bbg_sp: Vector2 = center + Vector2(
			-110.0 + float(bbg_k7) * 42.0 + bbg_st * 26.0,
			-34.0 - bbg_st * 78.0)
		c.draw_circle(bbg_sp, 9.0 + bbg_st * 13.0,
			Color(1, 1, 1, 0.20 * (1.0 - bbg_st)))
	# kettle legs and wheels
	for bbg_side2 in [-1.0, 1.0]:
		c.draw_line(center + Vector2(bbg_side2 * 96, 96),
			center + Vector2(bbg_side2 * 122, 146),
			Color(0.20, 0.20, 0.24), 11.0, true)
		c.draw_circle(center + Vector2(bbg_side2 * 124, 148),
			13.0, Color(0.14, 0.14, 0.16))
		c.draw_circle(center + Vector2(bbg_side2 * 124, 148),
			5.5, accent2())
	rrect(c, bbg_panel, 30, Color(0, 0, 0, 0),
		Color(0.22, 0.10, 0.06), 8)
