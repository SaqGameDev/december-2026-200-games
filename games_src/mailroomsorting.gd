# Mail Room Sorting — sort letters into postcode pigeonholes while bulky
# parcels wait for the trolley. Parcels cannot fit the pigeonholes: they
# must be loaded onto the trolley, which has few slots and departs on a
# timer, so loading before it leaves (and not wasting a departure) is the
# tension. Fragile parcels crack if dragged — tap them, then tap the
# trolley. Express letters pay double but lose patience fast, and a
# mis-sorted letter jams its pigeonhole shut for a few seconds.
extends "res://scripts/core.gd"

# item kinds: 0 letter, 1 express letter, 2 parcel, 3 fragile parcel
const CODES := ["AB", "CD", "EF", "GH", "JK", "LM"]
const CODE_NAMES := ["RED", "BLUE", "GREEN", "PURPLE", "ORANGE", "TEAL"]
const TRAY_MAX := 6

var queue: Array = []        # item dicts waiting in the in-tray
var flying: Array = []       # sorted items animating to hole / trolley
var sorted_count: int = 0
var goal: int = 20
var strikes: int = 0
var combo: int = 0
var spawn_t: float = 0.0
var spawn_every: float = 1.1
var patience_max: float = 18.0
var active_holes: int = 4
var hole_jam: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var hole_count: Array = [0, 0, 0, 0, 0, 0]
var hole_flash: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var trolley_slots: int = 3
var trolley_load: Array = []  # kinds loaded, for drawing
var depart_every: float = 15.0
var depart_t: float = 8.0
var departing: float = 0.0    # >0 while the trolley is away
var drag_item: Dictionary = {}
var drag_pos := Vector2.ZERO
var drag_moved: float = 0.0
var selected: Dictionary = {}
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0

var code_cols: Array[Color] = [Color(0.72, 0.16, 0.14), Color(0.12, 0.34, 0.72),
	Color(0.10, 0.52, 0.24), Color(0.46, 0.24, 0.68), Color(0.72, 0.34, 0.05),
	Color(0.06, 0.50, 0.53)]

func game_config() -> Dictionary:
	return {
		"title": "Mail Room Sorting",
		"subtitle": "Letters to pigeonholes. Parcels to the trolley.",
		"howto": "Drag each letter to the pigeonhole with its postcode colour and code — or tap a letter, then tap its hole. A wrong hole jams shut for a few seconds and costs points.\n\nParcels are too bulky for pigeonholes. Load them onto the trolley instead — but it only holds a few, and it departs on its timer whether it is full or not. A full trolley earns a departure bonus.\n\nFRAGILE parcels crack if you drag them: tap the parcel, then tap the trolley. Gold EXPRESS letters pay double but run out of patience fast. Three strikes — expired patience or an overflowing in-tray — close the mail room. Sort the quota to finish the shift!",
		"hint": "Drag letters to matching holes",
		"motif": "mailroom",
		"has_levels": true,
		"bg_top": Color(0.969, 0.910, 0.788), "bg_bot": Color(0.949, 0.753, 0.471),
		"accent": Color(0.753, 0.224, 0.169), "accent2": Color(0.122, 0.435, 0.545),
		"panel": Color(0.373, 0.243, 0.153, 0.94),
		"ink": Color(0.290, 0.188, 0.102),
	}

# ---------------------------------------------------------------- layout
func _hole_rect(i: int) -> Rect2:
	var margin := 26.0
	var gap := 14.0
	var cw := (W() - margin * 2.0 - gap * 2.0) / 3.0
	var col_i := i % 3
	var row_i := int(i / 3)
	return Rect2(margin + col_i * (cw + gap), 198.0 + row_i * 156.0, cw, 142.0)

func _hole_at(pos: Vector2) -> int:
	for i in 6:
		if _hole_rect(i).grow(6.0).has_point(pos):
			return i
	return -1

func _tray_y() -> float:
	return H() * 0.520

func _slot_pos(i: int) -> Vector2:
	var spread := minf(W() - 130.0, 590.0)
	var x := W() / 2.0 - spread / 2.0 + spread * float(i) / float(TRAY_MAX - 1)
	return Vector2(x, _tray_y())

func _trolley_rect() -> Rect2:
	return Rect2(46.0, H() * 0.648, W() - 92.0, H() * 0.205)

func _trolley_offset() -> float:
	# slides out to the right, waits away, rolls back in from the left
	if departing <= 0.0:
		return 0.0
	var total := 2.4
	var t := 1.0 - departing / total
	if t < 0.32:
		return (t / 0.32) * (W() + 160.0)
	if t < 0.68:
		return W() + 160.0
	return -(W() + 160.0) * (1.0 - (t - 0.68) / 0.32)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	queue.clear()
	flying.clear()
	sorted_count = 0
	strikes = 0
	combo = 0
	goal = mini(18 + level * 2, 38)
	spawn_every = maxf(1.18 - level * 0.06, 0.72)
	patience_max = maxf(19.0 - level * 0.8, 11.0)
	active_holes = clampi(3 + level, 4, 6)
	trolley_slots = 3 if level < 4 else 4
	trolley_load.clear()
	depart_every = maxf(16.0 - level * 0.7, 11.0)
	depart_t = 8.0
	departing = 0.0
	hole_jam = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	hole_count = [0, 0, 0, 0, 0, 0]
	hole_flash = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	spawn_t = spawn_every
	drag_item = {}
	selected = {}
	msg = ""
	msg_t = 0.0
	bot_t = 0
	# a teaching first tray: letter, parcel, express letter, letter, parcel
	_spawn_item(0, true)
	_spawn_item(2, true)
	_spawn_item(1, true)
	_spawn_item(0, true)
	_spawn_item(2, true)

func _spawn_item(force_kind: int = -1, initial: bool = false) -> void:
	var kind := force_kind
	if kind < 0:
		var roll := rng.randf()
		var parcel_p := minf(0.26 + level * 0.015, 0.38)
		if roll < parcel_p:
			kind = 3 if rng.randf() < 0.32 else 2
		elif roll < parcel_p + 0.16:
			kind = 1
		else:
			kind = 0
	var patience := patience_max
	if kind == 1:
		patience = maxf(8.5 - level * 0.4, 5.5)
	elif kind >= 2:
		patience = patience_max * 1.25
	var start := _slot_pos(queue.size())
	if not initial:
		start = Vector2(-80.0, _tray_y())
	queue.append({
		"kind": kind, "code": rng.randi_range(0, active_holes - 1),
		"p": start, "patience": patience, "patience0": patience,
		"phase": rng.randf() * TAU,
	})

func _is_parcel(f: Dictionary) -> bool:
	return int(f["kind"]) >= 2

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	if not selected.is_empty() and queue.has(selected):
		var hole := _hole_at(pos)
		if hole >= 0:
			var f: Dictionary = selected
			selected = {}
			_drop_on_hole(f, hole)
			return
		if _trolley_rect().grow(10.0).has_point(pos):
			var f2: Dictionary = selected
			selected = {}
			_drop_on_trolley(f2, true)
			return
	var best: Dictionary = {}
	var best_d := 92.0
	for f in queue:
		var d := pos.distance_to(f["p"])
		if d < best_d:
			best_d = d
			best = f
	if not best.is_empty():
		drag_item = best
		drag_pos = pos
		drag_moved = 0.0
		selected = {}
		sfx("tap", 1.25)
		if int(best["kind"]) == 3:
			_say("Fragile! Tap it, then the trolley.")

func drag(pos: Vector2, rel: Vector2) -> void:
	if not drag_item.is_empty():
		drag_pos = pos
		drag_moved += rel.length()

func release(pos: Vector2) -> void:
	if drag_item.is_empty():
		return
	var f: Dictionary = drag_item
	drag_item = {}
	if not queue.has(f):
		return
	if drag_moved < 26.0:
		selected = f
		sfx("select", 1.2)
		if _is_parcel(f):
			_say("Now tap the trolley.")
		else:
			_say("Now tap its pigeonhole.")
		return
	var hole := _hole_at(pos)
	if hole >= 0:
		_drop_on_hole(f, hole)
	elif _trolley_rect().grow(10.0).has_point(pos):
		_drop_on_trolley(f, false)
	else:
		selected = {}

func _fly(f: Dictionary, target: Vector2) -> void:
	flying.append({"p": f["p"], "target": target, "t": 0.0,
		"kind": int(f["kind"]), "code": int(f["code"]), "phase": float(f["phase"])})

func _drop_on_hole(f: Dictionary, hole: int) -> void:
	if not queue.has(f):
		return
	if _is_parcel(f):
		_say("Too bulky — parcels → trolley!")
		sfx("fail", 1.3)
		do_shake(4.0)
		return
	if hole >= active_holes:
		_say("That hole is still shuttered.")
		sfx("fail", 1.2)
		return
	if float(hole_jam[hole]) > 0.0:
		_say("Jammed shut! Wait for it to clear.")
		sfx("hit", 0.9)
		return
	queue.erase(f)
	var rect := _hole_rect(hole)
	var target := rect.get_center() + Vector2(0, -18)
	_fly(f, target)
	if int(f["code"]) == hole:
		combo += 1
		sorted_count += 1
		hole_count[hole] = int(hole_count[hole]) + 1
		hole_flash[hole] = 0.45
		var pts := 100 + mini(combo - 1, 8) * 10
		if int(f["kind"]) == 1:
			pts *= 2
		add_score(pts, Vector2(target.x, rect.position.y + rect.size.y + 16),
			Color(0.14, 0.52, 0.24))
		if int(f["kind"]) == 1:
			popup(Vector2(W() / 2, H() * 0.952), "Express! Double points", accent())
		elif combo >= 5:
			popup(Vector2(W() / 2, H() * 0.952), "Combo x%d!" % combo, accent())
		sfx("collect", 0.95 + mini(combo, 8) * 0.045)
		buzz(16)
		_check_quota()
	else:
		combo = 0
		hole_jam[hole] = 5.0
		add_score(-25, Vector2(target.x, rect.position.y + rect.size.y + 16),
			Color(0.78, 0.14, 0.10))
		_say("Mis-sorted! %s hole is jammed." % CODES[hole])
		sfx("fail", 1.0)
		buzz(55)
		do_shake(7.0)

func _drop_on_trolley(f: Dictionary, gentle: bool) -> void:
	if not queue.has(f):
		return
	if not _is_parcel(f):
		_say("Letters go in the pigeonholes!")
		sfx("fail", 1.3)
		return
	if int(f["kind"]) == 3 and not gentle:
		queue.erase(f)
		_fly(f, _trolley_rect().get_center())
		_strike("The fragile parcel cracked!")
		return
	if departing > 0.0:
		_say("Trolley away — wait for it!")
		sfx("fail", 1.15)
		return
	if trolley_load.size() >= trolley_slots:
		_say("Trolley full! It leaves soon.")
		sfx("fail", 1.15)
		do_shake(4.0)
		return
	queue.erase(f)
	trolley_load.append(int(f["kind"]))
	combo += 1
	sorted_count += 1
	var rect := _trolley_rect()
	var pts := 200 if int(f["kind"]) == 3 else 130
	pts += mini(combo - 1, 8) * 10
	add_score(pts, Vector2(rect.get_center().x, rect.position.y - 26),
		Color(0.14, 0.52, 0.24))
	sfx("bounce", 0.9)
	buzz(20)
	_check_quota()

func _check_quota() -> void:
	if sorted_count >= goal and state == ST_PLAYING:
		var bonus := (3 - strikes) * 150
		add_score(bonus, Vector2(W() / 2, H() * 0.952), accent())
		game_over(true, "Quota sorted: %d items with %d strike%s. Shift bonus +%d." % [
			sorted_count, strikes, "" if strikes == 1 else "s", bonus])

func _strike(text: String) -> void:
	strikes += 1
	combo = 0
	do_shake(9.0)
	buzz(70)
	popup(Vector2(W() / 2, H() * 0.952), "✕ " + text, Color(0.75, 0.12, 0.10))
	sfx("fail", 1.0)
	if strikes >= 3 and state == ST_PLAYING:
		game_over(false, "Three strikes — the mail room closes. Sorted %d of %d." % [sorted_count, goal])

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	for i in 6:
		hole_jam[i] = maxf(0.0, float(hole_jam[i]) - delta)
		hole_flash[i] = maxf(0.0, float(hole_flash[i]) - delta)
	# trolley departures: the heart of the game
	if departing > 0.0:
		departing -= delta
		if departing <= 0.0:
			departing = 0.0
			depart_t = depart_every
			_say("Trolley back — load the parcels!")
			sfx("pop", 1.1)
	else:
		depart_t -= delta
		if depart_t <= 0.0:
			var n := trolley_load.size()
			if n > 0:
				var bonus := n * 40 + (100 if n >= trolley_slots else 0)
				add_score(bonus, Vector2(W() / 2, _trolley_rect().position.y - 26), accent())
				popup(Vector2(W() / 2, _trolley_rect().position.y - 78),
					"Trolley away with %d parcel%s!" % [n, "" if n == 1 else "s"], accent2())
				burst(_trolley_rect().get_center(), accent2(), 20, 260.0)
			else:
				_say("The trolley left empty!")
			trolley_load.clear()
			departing = 2.4
			sfx("shoot", 0.75)
			buzz(30)
	# spawning / in-tray pressure
	spawn_t -= delta
	if spawn_t <= 0.0:
		spawn_t = spawn_every
		if queue.size() >= TRAY_MAX:
			_strike("The in-tray is overflowing!")
			spawn_t = spawn_every * 1.7
		else:
			_spawn_item()
			sfx("pop", 1.35)
	var i := queue.size() - 1
	while i >= 0:
		var f: Dictionary = queue[i]
		if f != drag_item:
			f["p"] = (f["p"] as Vector2).lerp(_slot_pos(i), minf(1.0, delta * 6.0))
		f["patience"] = float(f["patience"]) - delta
		if float(f["patience"]) <= 0.0 and state == ST_PLAYING:
			if selected == f:
				selected = {}
			if drag_item == f:
				drag_item = {}
			queue.remove_at(i)
			_strike("Express letter missed!" if int(f["kind"]) == 1 else "An item waited too long!")
		i -= 1
	i = flying.size() - 1
	while i >= 0:
		var fl: Dictionary = flying[i]
		fl["t"] = float(fl["t"]) + delta * 3.4
		if float(fl["t"]) >= 1.0:
			burst(fl["target"], Color(1.0, 0.85, 0.45), 10, 200.0)
			flying.remove_at(i)
		i -= 1

func hud_text() -> String:
	return "Lv%d %d/%d ✕%d/3" % [level, sorted_count, goal, strikes]

# ---------------------------------------------------------------- drawing
func _draw_envelope(c: Control, center: Vector2, code: int, express: bool, sc: float) -> void:
	var w := 104.0 * sc
	var h := 72.0 * sc
	var rect := Rect2(center - Vector2(w, h) / 2.0, Vector2(w, h))
	c.draw_rect(Rect2(rect.position + Vector2(3, 6), rect.size), Color(0, 0, 0, 0.18))
	rrect(c, rect, 8, Color(1.0, 0.99, 0.95),
		Color(0.95, 0.72, 0.16) if express else Color(0.72, 0.62, 0.50),
		5 if express else 2)
	# flap
	c.draw_polyline(PackedVector2Array([rect.position + Vector2(4, 4),
		center + Vector2(0, h * 0.10), rect.position + Vector2(w - 4, 4)]),
		Color(0.78, 0.68, 0.55), 3.0, true)
	# address lines
	for k in 2:
		var ly := center.y + h * (0.16 + 0.20 * float(k))
		c.draw_line(Vector2(center.x - w * 0.36, ly),
			Vector2(center.x + w * (0.10 - 0.14 * float(k)), ly),
			Color(0.55, 0.52, 0.58, 0.8), 4.0, true)
	# postcode stamp
	var stamp := Rect2(rect.position + Vector2(w - 48.0 * sc, 6.0 * sc),
		Vector2(42.0 * sc, 36.0 * sc))
	rrect(c, stamp, 4, code_cols[code], Color.WHITE, 2)
	dtext(c, CODES[code], stamp.get_center(), int(23.0 * sc), Color.WHITE)
	# colour stripe along the bottom
	c.draw_rect(Rect2(rect.position + Vector2(0, h - 11.0 * sc),
		Vector2(w, 11.0 * sc)), code_cols[code])
	if express:
		rrect(c, Rect2(center + Vector2(-54.0 * sc, h * 0.16),
			Vector2(108.0 * sc, 30.0 * sc)), 14, Color(0.78, 0.14, 0.10))
		dtext(c, "EXPRESS", center + Vector2(0, h * 0.16 + 15.0 * sc),
			int(20.0 * sc), Color.WHITE)

func _draw_parcel(c: Control, center: Vector2, fragile: bool, sc: float) -> void:
	var w := 112.0 * sc
	var h := 92.0 * sc
	var rect := Rect2(center - Vector2(w, h) / 2.0, Vector2(w, h))
	c.draw_rect(Rect2(rect.position + Vector2(3, 7), rect.size), Color(0, 0, 0, 0.20))
	rrect(c, rect, 9, Color(0.78, 0.59, 0.37), Color(0.52, 0.37, 0.20), 3)
	# tape cross
	c.draw_rect(Rect2(center.x - 9.0 * sc, rect.position.y, 18.0 * sc, h),
		Color(0.92, 0.80, 0.55, 0.9))
	c.draw_rect(Rect2(rect.position.x, center.y - 8.0 * sc, w, 16.0 * sc),
		Color(0.92, 0.80, 0.55, 0.65))
	# label
	var label := Rect2(center + Vector2(-w * 0.44, h * 0.08), Vector2(w * 0.88, h * 0.36))
	rrect(c, label, 5, Color(1.0, 0.98, 0.92), Color(0.60, 0.48, 0.32), 2)
	if fragile:
		dtext(c, "FRAGILE", label.get_center(), int(20.0 * sc), Color(0.82, 0.14, 0.10))
		# crack lines
		c.draw_polyline(PackedVector2Array([center + Vector2(w * 0.18, -h * 0.44),
			center + Vector2(w * 0.30, -h * 0.22), center + Vector2(w * 0.20, -h * 0.04),
			center + Vector2(w * 0.34, h * 0.16)]), Color(0.40, 0.26, 0.14), 3.0, true)
	else:
		dtext(c, "PARCEL", label.get_center(), int(20.0 * sc), Color(0.42, 0.30, 0.16))
	# up arrows
	for sx in [-0.30, 0.30]:
		var ax: float = center.x + w * float(sx)
		c.draw_line(Vector2(ax, center.y - h * 0.10), Vector2(ax, center.y - h * 0.34),
			Color(0.45, 0.32, 0.18), 5.0, true)
		c.draw_polyline(PackedVector2Array([Vector2(ax - 8.0 * sc, center.y - h * 0.24),
			Vector2(ax, center.y - h * 0.38), Vector2(ax + 8.0 * sc, center.y - h * 0.24)]),
			Color(0.45, 0.32, 0.18), 5.0, true)

func _draw_item(c: Control, f: Dictionary, center: Vector2, sc: float) -> void:
	var kind := int(f["kind"])
	if kind >= 2:
		_draw_parcel(c, center, kind == 3, sc)
	else:
		_draw_envelope(c, center, int(f["code"]), kind == 1, sc)

func _draw_hole(c: Control, i: int) -> void:
	var rect := _hole_rect(i)
	var wood := Color(0.62, 0.44, 0.27)
	var wood_dark := Color(0.45, 0.31, 0.18)
	rrect(c, Rect2(rect.position + Vector2(0, 8), rect.size), 16, Color(0, 0, 0, 0.20))
	rrect(c, rect, 16, wood, wood_dark, 4)
	if i >= active_holes:
		# shuttered until a later level
		for k in 4:
			var y := rect.position.y + 16.0 + float(k) * 30.0
			c.draw_line(Vector2(rect.position.x + 14, y),
				Vector2(rect.position.x + rect.size.x - 14, y), wood_dark, 7.0, true)
		rrect(c, Rect2(rect.get_center() + Vector2(-38, 16), Vector2(76, 36)),
			18, Color(0.24, 0.15, 0.08, 0.88))
		dtext(c, "Lv%d" % (i - 2), rect.get_center() + Vector2(0, 34), 28,
			Color(1.0, 0.94, 0.82))
		return
	# dark slot with a stack of sorted letters peeking out
	var slot := Rect2(rect.position + Vector2(16, 14), Vector2(rect.size.x - 32, 66))
	rrect(c, slot, 12, Color(0.20, 0.13, 0.08))
	var stack := mini(int(hole_count[i]), 4)
	for k in stack:
		var ex := slot.position.x + 22.0 + float(k) * (slot.size.x - 64.0) / 3.0
		rrect(c, Rect2(ex, slot.position.y + 26 - float(k % 2) * 8.0, 42, 30), 4,
			Color(1.0, 0.99, 0.94), Color(0.72, 0.62, 0.50), 2)
		c.draw_rect(Rect2(ex, slot.position.y + 26 - float(k % 2) * 8.0, 42, 8), code_cols[i])
	# label plate: code + colour name
	var plate := Rect2(rect.position.x + 12, rect.position.y + rect.size.y - 54,
		rect.size.x - 24, 42)
	rrect(c, plate, 11, code_cols[i], Color(1, 1, 1, 0.75), 2)
	dtext(c, "%s %s" % [CODES[i], CODE_NAMES[i]], plate.get_center(), 29, Color.WHITE)
	var flash := float(hole_flash[i])
	if flash > 0.0:
		rrect(c, rect, 16, Color(0.35, 0.95, 0.45, flash * 0.7))
	if float(hole_jam[i]) > 0.0:
		# a letter wedged diagonally across the slot
		var jc := slot.get_center()
		var pts := PackedVector2Array()
		for o in [Vector2(-58, -16), Vector2(46, -34), Vector2(58, 16), Vector2(-46, 34)]:
			pts.append(jc + (o as Vector2))
		c.draw_polygon(pts, PackedColorArray([Color(1.0, 0.96, 0.88)]))
		c.draw_line(jc + Vector2(-58, -16), jc + Vector2(58, 16), Color(0.80, 0.20, 0.16), 6.0, true)
		c.draw_line(jc + Vector2(46, -34), jc + Vector2(-46, 34), Color(0.80, 0.20, 0.16), 6.0, true)
		rrect(c, Rect2(rect.get_center() + Vector2(-98, -14), Vector2(196, 40)),
			20, Color(1.0, 0.96, 0.88))
		dtext(c, "JAMMED %ds" % int(ceil(float(hole_jam[i]))),
			rect.get_center() + Vector2(0, 6), 28, Color(0.85, 0.16, 0.12))

func _draw_trolley(c: Control) -> void:
	var rect := _trolley_rect()
	var off := _trolley_offset()
	var r := Rect2(rect.position + Vector2(off, 0), rect.size)
	# departure countdown bar above the trolley (stays put while it is away)
	var bar := Rect2(rect.position.x, rect.position.y - 52, rect.size.x, 30)
	rrect(c, bar, 15, Color(0, 0, 0, 0.58))
	if departing > 0.0:
		dtext(c, "Trolley away — back in %ds" % int(ceil(departing)),
			bar.get_center(), 27, Color.WHITE)
	else:
		var frac := clampf(depart_t / depart_every, 0.0, 1.0)
		if frac > 0.01:
			rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 15,
				accent2() if depart_t > 3.0 else Color(0.78, 0.24, 0.16))
		dtext(c, "Trolley departs in %ds  •  %d/%d parcels" % [
			int(ceil(depart_t)), trolley_load.size(), trolley_slots],
			bar.get_center(), 27, Color.WHITE)
	# cage body
	rrect(c, Rect2(r.position + Vector2(0, 10), r.size), 20, Color(0, 0, 0, 0.20))
	rrect(c, r, 20, Color(0.36, 0.48, 0.56), Color(0.22, 0.32, 0.40), 4)
	rrect(c, Rect2(r.position + Vector2(14, 14), Vector2(r.size.x - 28, r.size.y - 62)),
		14, Color(0.24, 0.34, 0.42))
	# cage bars
	var bars := 9
	for k in bars:
		var x := r.position.x + 26.0 + float(k) * (r.size.x - 52.0) / float(bars - 1)
		c.draw_line(Vector2(x, r.position.y + 18), Vector2(x, r.position.y + r.size.y - 52),
			Color(0.65, 0.76, 0.84, 0.55), 5.0, true)
	# loaded parcels in their slots
	var slot_w := (r.size.x - 60.0) / float(trolley_slots)
	for s in trolley_slots:
		var sc := Vector2(r.position.x + 30.0 + slot_w * (float(s) + 0.5),
			r.position.y + (r.size.y - 48.0) / 2.0)
		if s < trolley_load.size():
			_draw_parcel(c, sc, int(trolley_load[s]) == 3, 0.92)
		else:
			c.draw_arc(sc, 40.0, 0, TAU, 36, Color(1, 1, 1, 0.35), 4.0, true)
			dtext(c, "+", sc, 40, Color(1, 1, 1, 0.72))
	# base, handle, wheels
	rrect(c, Rect2(r.position + Vector2(-8, r.size.y - 44), Vector2(r.size.x + 16, 26)),
		12, Color(0.28, 0.38, 0.46), Color(0.18, 0.26, 0.34), 3)
	c.draw_line(r.position + Vector2(r.size.x + 4, 26), r.position + Vector2(r.size.x + 34, -6),
		Color(0.22, 0.32, 0.40), 10.0, true)
	c.draw_line(r.position + Vector2(r.size.x + 34, -6), r.position + Vector2(r.size.x + 34, 44),
		Color(0.22, 0.32, 0.40), 10.0, true)
	for wx in [0.16, 0.84]:
		var wp := Vector2(r.position.x + r.size.x * wx, r.position.y + r.size.y + 6)
		c.draw_circle(wp, 26, Color(0.16, 0.16, 0.20))
		c.draw_circle(wp, 11, Color(0.62, 0.68, 0.74))
		var a := time_alive * 6.0 if departing > 0.0 else 0.6
		c.draw_line(wp, wp + Vector2(cos(a), sin(a)) * 22.0, Color(0.62, 0.68, 0.74), 5.0, true)

func draw_game(c: Control) -> void:
	var w := W()
	# quota progress + strikes
	var bar := Rect2(40, 112, w - 80, 32)
	rrect(c, bar, 16, Color(0, 0, 0, 0.58))
	var frac := clampf(float(sorted_count) / float(maxi(goal, 1)), 0.0, 1.0)
	if frac > 0.0:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), 16, accent2())
	dtext(c, "Sorted %d / %d" % [sorted_count, goal], bar.get_center(), 28, Color.WHITE)
	for i in 3:
		var sp := Vector2(w / 2.0 + (i - 1) * 56.0, 168)
		dtext(c, "✕" if i < strikes else "○", sp, 34,
			Color(0.80, 0.15, 0.12) if i < strikes else Color(0.45, 0.30, 0.16, 0.7))
	# pigeonholes
	for i in 6:
		_draw_hole(c, i)
	# message / legend line (kept short so it never clips)
	var line := msg if msg_t > 0.0 else "Parcels → trolley, letters → holes"
	dtext(c, line, Vector2(w / 2, H() * 0.425), 28,
		Color(0.75, 0.14, 0.10) if msg_t > 0.0 else ink(), msg_t > 0.0)
	# in-tray
	var tray := Rect2(18, _tray_y() + 52, w - 36, 54)
	rrect(c, tray, 16, Color(0.42, 0.34, 0.26), Color(0.28, 0.21, 0.15), 3)
	var x := 44.0
	while x < w - 44.0:
		c.draw_line(Vector2(x, tray.position.y + 10), Vector2(x + 24, tray.position.y + 44),
			Color(1, 1, 1, 0.18), 7.0, true)
		x += 58.0
	dtext(c, "IN-TRAY", Vector2(86, _tray_y() - 74), 28, ink())
	for f in queue:
		if f == drag_item:
			continue
		_draw_tray_item(c, f, f["p"], 1.0)
	if not drag_item.is_empty() and queue.has(drag_item):
		_draw_tray_item(c, drag_item, drag_pos + Vector2(0, -34), 1.14)
	for fl in flying:
		var t := float(fl["t"])
		var p: Vector2 = (fl["p"] as Vector2).lerp(fl["target"], t)
		p.y -= sin(t * PI) * 80.0
		var fake := {"kind": int(fl["kind"]), "code": int(fl["code"])}
		_draw_item(c, fake, p, 1.0 - t * 0.30)
	_draw_trolley(c)
	dtext(c, "Fragile parcels: tap, don't drag", Vector2(w / 2, H() - 144), 28, ink(), false)

func _draw_tray_item(c: Control, f: Dictionary, center: Vector2, sc: float) -> void:
	if f == selected:
		c.draw_arc(center, 70.0, 0, TAU, 44, Color(1, 1, 1, 0.95), 5.0, true)
	_draw_item(c, f, center, sc)
	var frac := clampf(float(f["patience"]) / float(f["patience0"]), 0.0, 1.0)
	var bw := 92.0
	var bar := Rect2(center.x - bw / 2.0, center.y + 62.0, bw, 13)
	rrect(c, bar, 6, Color(0, 0, 0, 0.30))
	var pc := Color(0.30, 0.80, 0.35) if frac > 0.45 else (Color(0.98, 0.70, 0.15) if frac > 0.22 else Color(0.92, 0.25, 0.20))
	if frac > 0.02:
		rrect(c, Rect2(bar.position, Vector2(bw * frac, 13)), 6, pc)

func selftest_step(_i: int) -> void:
	bot_t += 1
	if bot_t % 20 != 0 or queue.is_empty():
		return
	# Competent sorter: parcels first when the trolley is about to leave,
	# otherwise whatever is closest to running out of patience. Parcels
	# wait (rather than being wasted) while the trolley is full or away.
	var trolley_ready := departing <= 0.0 and trolley_load.size() < trolley_slots
	var best: Dictionary = {}
	var best_frac := 2.0
	for f in queue:
		if _is_parcel(f) and not trolley_ready:
			continue
		var frac := float(f["patience"]) / float(f["patience0"])
		if _is_parcel(f) and trolley_ready and depart_t < 3.0:
			frac -= 1.0  # load before it leaves
		if frac < best_frac:
			best_frac = frac
			best = f
	if best.is_empty():
		return
	if _is_parcel(best):
		var target := _trolley_rect().get_center()
		if int(best["kind"]) == 3:
			# fragile: gentle tap-to-place, exactly as a player must
			press(best["p"])
			release(best["p"])
			press(target)
		else:
			press(best["p"])
			drag(target, target - (best["p"] as Vector2))
			release(target)
	else:
		var hole := int(best["code"])
		if float(hole_jam[hole]) > 0.0:
			return
		var target2 := _hole_rect(hole).get_center()
		press(best["p"])
		drag(target2, target2 - (best["p"] as Vector2))
		release(target2)

# Menu motif (extracted verbatim from core draw_menu_art, "mailroom" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# pigeonhole shelf, big envelope, fragile parcel, parcel trolley
	rrect(c, Rect2(center + Vector2(-106, -112), Vector2(212, 148)), 12,
		Color(0.62, 0.44, 0.27), Color(0.45, 0.31, 0.18), 4)
	var mr_cols: Array[Color] = [Color(0.72, 0.16, 0.14), Color(0.12, 0.34, 0.72),
		Color(0.10, 0.52, 0.24), Color(0.46, 0.24, 0.68),
		Color(0.72, 0.34, 0.05), Color(0.06, 0.50, 0.53)]
	var mr_codes := ["AB", "CD", "EF", "GH", "JK", "LM"]
	for mr_i in 6:
		var mr_hole := Rect2(center + Vector2(-96 + (mr_i % 3) * 66,
			-102 + int(mr_i / 3) * 70), Vector2(58, 60))
		rrect(c, mr_hole, 8, Color(0.20, 0.13, 0.08))
		if mr_i % 2 == 0:
			rrect(c, Rect2(mr_hole.position + Vector2(9, 20), Vector2(40, 26)), 4,
				Color(1.0, 0.99, 0.94), Color(0.72, 0.62, 0.50), 2)
			c.draw_rect(Rect2(mr_hole.position + Vector2(9, 20), Vector2(40, 7)),
				mr_cols[mr_i])
		rrect(c, Rect2(mr_hole.position + Vector2(3, 38), Vector2(52, 20)), 6,
			mr_cols[mr_i])
		dtext(c, mr_codes[mr_i], mr_hole.position + Vector2(29, 48), 18, Color.WHITE)
	# big express envelope, front left, gently bobbing
	var mr_env := Rect2(center + Vector2(-122, 14 + sin(time_alive * 2.6) * 4.0),
		Vector2(108, 74))
	rrect(c, Rect2(mr_env.position + Vector2(3, 6), mr_env.size), 8,
		Color(0, 0, 0, 0.18))
	rrect(c, mr_env, 8, Color(1.0, 0.99, 0.95), Color(0.95, 0.72, 0.16), 5)
	c.draw_polyline(PackedVector2Array([mr_env.position + Vector2(4, 4),
		mr_env.get_center() + Vector2(0, 8),
		mr_env.position + Vector2(104, 4)]), Color(0.78, 0.68, 0.55), 3.0, true)
	rrect(c, Rect2(mr_env.position + Vector2(68, 7), Vector2(34, 30)), 4,
		accent(), Color.WHITE, 2)
	dtext(c, "AB", mr_env.position + Vector2(85, 22), 21, Color.WHITE)
	c.draw_rect(Rect2(mr_env.position + Vector2(0, 63), Vector2(108, 11)), accent())
	rrect(c, Rect2(mr_env.position + Vector2(2, 40), Vector2(104, 28)), 14,
		Color(0.78, 0.14, 0.10))
	dtext(c, "EXPRESS", mr_env.position + Vector2(54, 54), 19, Color.WHITE)
	# fragile parcel, front right
	var mr_par := Rect2(center + Vector2(26, 22), Vector2(92, 72))
	rrect(c, Rect2(mr_par.position + Vector2(3, 6), mr_par.size), 9,
		Color(0, 0, 0, 0.18))
	rrect(c, mr_par, 9, Color(0.78, 0.59, 0.37), Color(0.52, 0.37, 0.20), 3)
	c.draw_rect(Rect2(mr_par.get_center().x - 8, mr_par.position.y, 16, 72),
		Color(0.92, 0.80, 0.55))
	c.draw_rect(Rect2(mr_par.position.x, mr_par.get_center().y - 7, 92, 14),
		Color(0.92, 0.80, 0.55))
	rrect(c, Rect2(mr_par.position + Vector2(4, 38), Vector2(84, 26)), 5,
		Color(1.0, 0.98, 0.92), Color(0.60, 0.48, 0.32), 2)
	dtext(c, "FRAGILE", mr_par.position + Vector2(46, 51), 17,
		Color(0.82, 0.14, 0.10))
	# parcel trolley along the bottom
	var mr_tr := Rect2(center + Vector2(-84, 96), Vector2(168, 30))
	rrect(c, mr_tr, 10, Color(0.36, 0.48, 0.56), Color(0.22, 0.32, 0.40), 3)
	for mr_b in 7:
		var mr_bx: float = mr_tr.position.x + 16.0 + float(mr_b) * 22.0
		c.draw_line(Vector2(mr_bx, mr_tr.position.y + 5),
			Vector2(mr_bx, mr_tr.position.y + 25), Color(0.65, 0.76, 0.84), 4.0, true)
	c.draw_line(mr_tr.position + Vector2(168, 4), mr_tr.position + Vector2(196, -18),
		Color(0.22, 0.32, 0.40), 8.0, true)
	c.draw_line(mr_tr.position + Vector2(196, -18), mr_tr.position + Vector2(196, 18),
		Color(0.22, 0.32, 0.40), 8.0, true)
	for mr_wx in [-52.0, 52.0]:
		var mr_wp: Vector2 = center + Vector2(mr_wx, 134)
		c.draw_circle(mr_wp, 15, Color(0.16, 0.16, 0.20))
		c.draw_circle(mr_wp, 6, Color(0.62, 0.68, 0.74))
	c.draw_polygon(star_points(center + Vector2(112, -104), 15, 7),
		PackedColorArray([accent2()]))
