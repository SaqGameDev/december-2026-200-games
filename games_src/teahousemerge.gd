# Tea House Merge — a sequence-merge game about priorities.
# Guests take seats through the shift, each ordering a tea with a
# patience meter draining. Merge leaves + water to brew, flavour the
# brew with mint or honey while it steeps, then add a cup once it
# has steeped and tap the finished tea to serve. Nothing burns —
# out-of-order merges are simply refused with a hint — so the real
# puzzle is whose tea to start first: the most impatient guest is
# ringed, steeping takes time, and a brew left too long turns bitter.
extends "res://scripts/core.gd"

const COLS := 4
const ROWS := 4
const SEATS := 4
# tile kinds
const EMPTY := 0
const LEAF := 1
const WATER := 2
const CUP := 3
const MINT := 4
const HONEY := 5
const BREW := 10        # leaves + water, steeping
const BREW_MINT := 11
const BREW_HONEY := 12
const BREW_MH := 13
const TEA := 20
const TEA_MINT := 21
const TEA_HONEY := 22
const TEA_MH := 23
const STEEP_TIME := 3.5    # seconds before a brew can be cupped
const BITTER_TIME := 16.0  # seconds before a brew turns bitter

var grid: Array = []          # grid[y][x] = tile kind
var steep: Dictionary = {}    # "x,y" -> seconds this brew has steeped
var cell: float = 138.0
var origin := Vector2.ZERO
var tray_y: float = 912.0
var selected := Vector2i(-1, -1)
var drag_pos := Vector2.ZERO
var drag_start := Vector2.ZERO
var dragging: bool = false
var sink_mode: bool = false
var guests: Array = []        # per seat: {} or {kind,patience,max_patience,name,look}
var arrival_t: float = 0.0
var served: int = 0
var serve_goal: int = 10
var strikes: int = 0
var time_left: float = 160.0
var shift_len: float = 160.0
var busy: float = 0.0
var ended: bool = false
var anim: Dictionary = {}     # "x,y" -> pop timer
var msg: String = ""
var msg_t: float = 0.0
var tray_kinds := [LEAF, WATER, CUP, MINT, HONEY]
var kind_names := {1: "Leaves", 2: "Water", 3: "Cup", 4: "Mint",
	5: "Honey", 10: "Brew", 11: "Mint brew", 12: "Honey brew",
	13: "Mint-honey brew", 20: "Plain Tea", 21: "Mint Tea",
	22: "Honey Tea", 23: "Mint Honey"}
var kind_short := {1: "Leaves", 2: "Water", 3: "Cup", 4: "Mint",
	5: "Honey", 10: "Brew", 11: "Mint brew", 12: "Honey brew",
	13: "M+H brew", 20: "Plain Tea", 21: "Mint Tea",
	22: "Honey Tea", 23: "Mint Honey"}
var tea_values := {20: 110, 21: 140, 22: 140, 23: 185}
# brew kind that cups into each tea, and flavour steps to reach it
var tea_brew := {20: 10, 21: 11, 22: 12, 23: 13}
var guest_names := ["Mina", "Omar", "Lena", "Yusuf", "Priya", "Tomas",
	"Aiko", "Ruth", "Karim", "Nora", "Felix", "Sana"]
var name_i: int = 0

func game_config() -> Dictionary:
	return {
		"title": "Tea House Merge",
		"subtitle": "Brew in sequence. Serve in time.",
		"howto": "Guests take seats through your shift, each ordering a tea. Tap the pantry tray to put ingredient tiles on the counter, then drag one tile onto another — or tap a tile, then tap its partner — to merge them.\n\nTea brews in sequence: leaves + water makes a brew. Add mint or honey while it steeps, wait for the steam ring to fill, then merge in a cup and tap the finished tea to serve. Out-of-order merges are refused, never burnt — but a brew left steeping too long turns bitter and earns half. The Sink rinses away a tile you no longer need.\n\nEvery guest's patience meter is draining, and the most impatient guest is ringed in red. Start their tea first, keep brews steeping ahead of orders, and serve the goal before closing time. Three guests leaving unserved closes the tea house!",
		"hint": "Leaves + water, steep, then cup",
		"motif": "teahouse",
		"has_levels": true,
		"bg_top": Color(0.09, 0.21, 0.17), "bg_bot": Color(0.17, 0.35, 0.27),
		"accent": Color(1.0, 0.85, 0.54), "accent2": Color(0.95, 0.65, 0.72),
		"panel": Color(0.11, 0.26, 0.20, 0.94),
	}

func _layout() -> void:
	cell = minf((base_w() - 128.0) / COLS, 140.0)
	origin = Vector2((base_w() - cell * COLS) / 2.0, 308.0)
	tray_y = origin.y + cell * ROWS + 52.0

func reset_game() -> void:
	_layout()
	grid.clear()
	for y in ROWS:
		var row: Array = []
		for x in COLS:
			row.append(EMPTY)
		grid.append(row)
	steep.clear()
	selected = Vector2i(-1, -1)
	dragging = false
	sink_mode = false
	served = 0
	# Patch 10: cap serve goal — 160s shift, arrivals floor at 7s
	# (3.5s after a serve); guest supply tops out ~48, L25 asked 58.
	serve_goal = mini(8 + level * 2, 20)
	strikes = 0
	shift_len = 160.0
	time_left = shift_len
	busy = 0.0
	ended = false
	anim.clear()
	msg = ""
	msg_t = 0.0
	name_i = rng.randi_range(0, guest_names.size() - 1)
	guests.clear()
	for i in SEATS:
		guests.append({})
	# two guests already seated, a third arriving soon
	_seat_guest(0)
	_seat_guest(1)
	_seat_guest(2)
	arrival_t = 6.0
	# a friendly opening counter: leaves and water ready to brew
	grid[1][1] = LEAF
	grid[1][2] = WATER
	grid[2][1] = CUP
	anim["1,1"] = 0.0
	anim["2,1"] = 0.0
	anim["1,2"] = 0.0

func _tea_pool() -> Array:
	if level >= 4:
		return [TEA, TEA_MINT, TEA_HONEY, TEA_MH]
	if level >= 2:
		return [TEA, TEA_MINT, TEA_HONEY]
	return [TEA, TEA_MINT]

func _seat_guest(seat: int) -> void:
	var pool := _tea_pool()
	var kind: int = pool[rng.randi_range(0, pool.size() - 1)]
	var patience := maxf(40.0, 62.0 - float(level) * 3.5) \
		+ rng.randf_range(0.0, 12.0)
	guests[seat] = {"kind": kind, "patience": patience,
		"max_patience": patience,
		"name": guest_names[name_i % guest_names.size()],
		"look": rng.randi_range(0, 5)}
	name_i += 1

func _arrival_gap() -> float:
	return maxf(7.0, 11.0 - float(level) * 0.7)

func _center(p: Vector2i) -> Vector2:
	return origin + Vector2((p.x + 0.5) * cell, (p.y + 0.5) * cell)

func _cell_at(pos: Vector2) -> Vector2i:
	var lx := int(floor((pos.x - origin.x) / cell))
	var ly := int(floor((pos.y - origin.y) / cell))
	if lx < 0 or ly < 0 or lx >= COLS or ly >= ROWS:
		return Vector2i(-1, -1)
	return Vector2i(lx, ly)

func _tray_rect(i: int) -> Rect2:
	var bw := (base_w() - 56.0 - 5.0 * 8.0) / 6.0
	return Rect2(28.0 + float(i) * (bw + 8.0), tray_y, bw, 104.0)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.6

func _empty_cells() -> Array:
	var out: Array = []
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == EMPTY:
				out.append(Vector2i(x, y))
	return out

func _find_kind(kind: int) -> Vector2i:
	for y in ROWS:
		for x in COLS:
			if int(grid[y][x]) == kind:
				return Vector2i(x, y)
	return Vector2i(-1, -1)

func _is_brew(kind: int) -> bool:
	return kind >= 10 and kind <= 13

func _is_tea(kind: int) -> bool:
	return kind >= 20 and kind <= 23

func _steep_of(p: Vector2i) -> float:
	return float(steep.get("%d,%d" % [p.x, p.y], 0.0))

func _is_bitter(p: Vector2i) -> bool:
	return _is_brew(int(grid[p.y][p.x])) and _steep_of(p) >= BITTER_TIME

# Seat of the most impatient guest, or -1 when the house is empty.
func _most_impatient() -> int:
	var best := -1
	var best_frac := 2.0
	for i in SEATS:
		var g: Dictionary = guests[i]
		if g.is_empty():
			continue
		var frac := float(g["patience"]) / float(g["max_patience"])
		if frac < best_frac:
			best_frac = frac
			best = i
	return best

# The sequence-merge heart: returns the merged kind, or -1 with a
# reason in _refusal when the sequence is wrong. Nothing burns.
var _refusal: String = ""
func _merge_result(a: int, b: int, brew_pos: Vector2i) -> int:
	var pair := [a, b]
	pair.sort()
	_refusal = ""
	if pair == [LEAF, WATER]:
		return BREW
	if pair == [MINT, BREW]:
		return BREW_MINT
	if pair == [HONEY, BREW]:
		return BREW_HONEY
	if pair == [HONEY, BREW_MINT] or pair == [MINT, BREW_HONEY]:
		return BREW_MH
	if b == CUP and _is_brew(a) or a == CUP and _is_brew(b):
		var brew_kind := a if _is_brew(a) else b
		if _steep_of(brew_pos) < STEEP_TIME:
			_refusal = "Still steeping - wait for the ring"
			return -1
		return brew_kind + 10
	if pair == [LEAF, CUP]:
		_refusal = "Brew the leaves in water first"
	elif pair == [WATER, CUP]:
		_refusal = "Add leaves to the water first"
	elif pair == [MINT, HONEY] or pair == [LEAF, MINT] \
			or pair == [LEAF, HONEY] or pair == [WATER, MINT] \
			or pair == [WATER, HONEY]:
		_refusal = "Start with leaves + water"
	elif _is_tea(a) or _is_tea(b):
		_refusal = "Tap finished tea to serve it"
	elif _is_brew(a) and _is_brew(b):
		_refusal = "One brew per pot!"
	elif pair == [MINT, BREW_MINT] or pair == [HONEY, BREW_HONEY] \
			or pair == [MINT, BREW_MH] or pair == [HONEY, BREW_MH]:
		_refusal = "That flavour is already in"
	else:
		_refusal = "That sequence does not brew"
	return -1

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if busy > 0.0:
		return
	_layout()
	# pantry tray: five ingredients plus the sink
	for i in 6:
		if _tray_rect(i).has_point(pos):
			if i < 5:
				_spawn(int(tray_kinds[i]))
			else:
				sink_mode = not sink_mode
				selected = Vector2i(-1, -1)
				sfx("tap", 0.9)
				_say("Tap a tile to rinse it away" if sink_mode
					else "Sink put away")
			return
	var cpos := _cell_at(pos)
	if cpos.x < 0:
		return
	var kind: int = grid[cpos.y][cpos.x]
	if sink_mode:
		_sink_tile(cpos)
		return
	if selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
		return
	if kind == EMPTY:
		selected = Vector2i(-1, -1)
		return
	if _is_tea(kind) and selected.x < 0:
		_serve(cpos)
		return
	selected = cpos
	drag_start = pos
	drag_pos = pos
	dragging = true
	sfx("tap", 1.15)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if dragging:
		drag_pos = pos

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not dragging:
		return
	dragging = false
	if pos.distance_to(drag_start) < 42.0:
		return # a tap: keep the tile selected for tap-tap merging
	var cpos := _cell_at(pos)
	if cpos.x >= 0 and selected.x >= 0 and cpos != selected:
		_drop_on(selected, cpos)
	else:
		selected = Vector2i(-1, -1)

func _spawn(kind: int) -> void:
	var empties := _empty_cells()
	if empties.is_empty():
		sfx("fail", 1.2)
		_say("Counter full! Merge or rinse a tile")
		buzz(20)
		return
	sink_mode = false
	var p: Vector2i = empties[0]
	grid[p.y][p.x] = kind
	anim["%d,%d" % [p.x, p.y]] = 0.0
	burst(_center(p), Color(0.85, 0.95, 0.80), 8, 160.0)
	sfx("pop", 1.1)

func _sink_tile(cpos: Vector2i) -> void:
	var kind: int = grid[cpos.y][cpos.x]
	sink_mode = false
	if kind == EMPTY:
		return
	grid[cpos.y][cpos.x] = EMPTY
	steep.erase("%d,%d" % [cpos.x, cpos.y])
	selected = Vector2i(-1, -1)
	burst(_center(cpos), Color(0.65, 0.85, 0.95), 12, 190.0)
	sfx("bounce", 0.8)
	_say("Rinsed away")

func _drop_on(from: Vector2i, to: Vector2i) -> void:
	var a: int = grid[from.y][from.x]
	var b: int = grid[to.y][to.x]
	selected = Vector2i(-1, -1)
	dragging = false
	if a == EMPTY:
		return
	if b == EMPTY:
		grid[to.y][to.x] = a
		grid[from.y][from.x] = EMPTY
		# a moved brew keeps its steeping time
		var from_key := "%d,%d" % [from.x, from.y]
		if steep.has(from_key):
			steep["%d,%d" % [to.x, to.y]] = steep[from_key]
			steep.erase(from_key)
		anim["%d,%d" % [to.x, to.y]] = 0.0
		sfx("tap", 1.0)
		return
	# steeping is tracked on whichever cell holds the brew
	var brew_pos := from if _is_brew(a) else to
	var result := _merge_result(a, b, brew_pos)
	if result < 0:
		# refused, not burnt: both tiles stay where they are
		sfx("fail", 1.15)
		buzz(16)
		_say(_refusal)
		popup(_center(to) + Vector2(0, -cell * 0.42), "Not yet",
			Color(1.0, 0.80, 0.55))
		return
	var steeped := _steep_of(brew_pos)
	var was_bitter := steeped >= BITTER_TIME
	grid[from.y][from.x] = EMPTY
	steep.erase("%d,%d" % [from.x, from.y])
	steep.erase("%d,%d" % [to.x, to.y])
	grid[to.y][to.x] = result
	if _is_brew(result):
		# flavouring mid-steep keeps the timer running
		steep["%d,%d" % [to.x, to.y]] = steeped
	anim["%d,%d" % [to.x, to.y]] = 0.0
	busy = 0.14
	burst(_center(to), Color(0.75, 0.95, 0.70), 14, 220.0)
	sfx("merge", 1.0 + 0.08 * float(result % 5))
	if _is_tea(result):
		if was_bitter:
			steep["%d,%d" % [to.x, to.y]] = BITTER_TIME
		popup(Vector2(base_w() / 2, origin.y + cell * ROWS + 26),
			"%s ready%s!" % [str(kind_names[result]),
				" (bitter)" if was_bitter else ""], accent())
		sfx("success", 1.05)
		_say("Tap the tea to serve it")
	elif result == BREW:
		# Patch 12: no merge score — brew/flavour/sink farmed +15s
		_say("Brewing - flavour it or let it steep")
	else:
		# Patch 12: no merge score — brew/flavour/sink farmed +15s
		_say("%s - steeping" % str(kind_names[result]))

func _serve(cpos: Vector2i) -> void:
	var kind: int = grid[cpos.y][cpos.x]
	# the most impatient matching guest is served first
	var best := -1
	var best_patience := 1.0e9
	for i in SEATS:
		var g: Dictionary = guests[i]
		if g.is_empty():
			continue
		if int(g["kind"]) == kind and float(g["patience"]) < best_patience:
			best_patience = float(g["patience"])
			best = i
	if best < 0:
		sfx("tap", 0.9)
		popup(_center(cpos), "No order yet", Color(1, 1, 1, 0.9))
		_say("No guest wants that yet")
		return
	var guest: Dictionary = guests[best]
	var frac := clampf(float(guest["patience"])
		/ float(guest["max_patience"]), 0.0, 1.0)
	var bitter := _steep_of(cpos) >= BITTER_TIME
	var value := int(tea_values[kind])
	var tip := int(60.0 * frac)
	if bitter:
		value = value / 2
		tip = 0
	grid[cpos.y][cpos.x] = EMPTY
	steep.erase("%d,%d" % [cpos.x, cpos.y])
	served += 1
	busy = 0.14
	burst(_center(cpos), accent(), 22, 280.0)
	add_score(value + tip, _center(cpos), accent())
	popup(Vector2(base_w() / 2, origin.y + cell * ROWS + 26),
		"%s served! Tip +%d" % [str(guest["name"]), tip]
		if not bitter else "%s served (bitter)" % str(guest["name"]),
		Color(0.55, 1.0, 0.65))
	sfx("collect", 1.1)
	buzz(25)
	guests[best] = {}
	arrival_t = minf(arrival_t, 3.5)
	_say("Served %d of %d" % [served, serve_goal])
	_check_end()

func _check_end() -> void:
	if state == ST_OVER or ended:
		return
	if served >= serve_goal:
		ended = true
		add_score(int(time_left) * 5, Vector2(base_w() / 2, origin.y + cell * ROWS + 26),
			accent())
		game_over(true, "Closing time, happy house! %d teas served with %d seconds to spare."
			% [served, int(time_left)])
	elif strikes >= 3:
		ended = true
		game_over(false, "Three guests left unserved. The tea house closes early today.")
	elif time_left <= 0.0:
		ended = true
		game_over(false, "Closing time. You served %d of %d teas - start the most impatient guest's brew first."
			% [served, serve_goal])

func tick_game(delta: float) -> void:
	busy = maxf(0.0, busy - delta)
	msg_t = maxf(0.0, msg_t - delta)
	time_left = maxf(0.0, time_left - delta)
	# brews steep in real time, wherever they sit
	for k in steep.keys():
		steep[k] = float(steep[k]) + delta
	# guests arrive while there is a free seat
	arrival_t -= delta
	if arrival_t <= 0.0 and not ended:
		arrival_t = _arrival_gap()
		for i in SEATS:
			if (guests[i] as Dictionary).is_empty():
				_seat_guest(i)
				sfx("bounce", 1.2)
				_say("%s sat down - %s" % [str(guests[i]["name"]),
					str(kind_names[int(guests[i]["kind"])])])
				break
	for i in SEATS:
		var g: Dictionary = guests[i]
		if g.is_empty():
			continue
		g["patience"] = float(g["patience"]) - delta
		if float(g["patience"]) <= 0.0 and not ended:
			strikes += 1
			sfx("fail", 0.85)
			buzz(45)
			popup(Vector2(base_w() / 2, origin.y + cell * ROWS + 26),
				"%s left! %d/3" % [str(g["name"]), strikes],
				Color(1.0, 0.55, 0.5))
			_say("A guest left unserved - strike %d" % strikes)
			guests[i] = {}
			_check_end()
	var done: Array = []
	for k2 in anim.keys():
		anim[k2] = float(anim[k2]) + delta * 3.2
		if float(anim[k2]) >= 1.0:
			done.append(k2)
	for k3 in done:
		anim.erase(k3)
	if time_left <= 0.0:
		_check_end()

func hud_text() -> String:
	var t := int(ceil(time_left))
	return "Lv %d - %d:%02d" % [level, t / 60, t % 60]

func _draw_tile(c: Control, ctr: Vector2, kind: int, s: float) -> void:
	# s = half-size of the tile art
	match kind:
		LEAF:
			# pile of tea leaves
			for i in 5:
				var a := float(i) * TAU / 5.0 - PI / 2.0
				var p := ctr + Vector2(cos(a), sin(a)) * s * 0.42 \
					+ Vector2(0, s * 0.10)
				_draw_leaf(c, p, s * 0.42, Color(0.30, 0.72, 0.34)
					if i % 2 == 0 else Color(0.42, 0.84, 0.40))
			_draw_leaf(c, ctr + Vector2(0, -s * 0.18), s * 0.46,
				Color(0.36, 0.80, 0.38))
		WATER:
			# jug of water
			var pts := PackedVector2Array([ctr + Vector2(-s * 0.52, -s * 0.30),
				ctr + Vector2(s * 0.52, -s * 0.30),
				ctr + Vector2(s * 0.68, s * 0.55),
				ctr + Vector2(s * 0.40, s * 0.82),
				ctr + Vector2(-s * 0.40, s * 0.82),
				ctr + Vector2(-s * 0.68, s * 0.55)])
			c.draw_polygon(pts, PackedColorArray([Color(0.75, 0.88, 0.95)]))
			var wpts := PackedVector2Array([ctr + Vector2(-s * 0.58, s * 0.02),
				ctr + Vector2(s * 0.58, s * 0.02),
				ctr + Vector2(s * 0.68, s * 0.55),
				ctr + Vector2(s * 0.40, s * 0.82),
				ctr + Vector2(-s * 0.40, s * 0.82),
				ctr + Vector2(-s * 0.68, s * 0.55)])
			c.draw_polygon(wpts, PackedColorArray([Color(0.30, 0.65, 0.95)]))
			c.draw_arc(ctr + Vector2(s * 0.72, s * 0.05), s * 0.34,
				-PI * 0.55, PI * 0.55, 20, Color(0.55, 0.72, 0.85), 7.0, true)
			c.draw_circle(ctr + Vector2(-s * 0.25, s * 0.38), s * 0.10,
				Color(1, 1, 1, 0.65))
			c.draw_circle(ctr + Vector2(s * 0.18, s * 0.58), s * 0.08,
				Color(1, 1, 1, 0.55))
		CUP:
			_draw_cup(c, ctr, s, Color(0.92, 0.95, 0.97), false)
		MINT:
			# mint sprig
			c.draw_line(ctr + Vector2(0, s * 0.85),
				ctr + Vector2(0, -s * 0.55), Color(0.25, 0.60, 0.30), 6.0, true)
			for i in 3:
				var yy := s * (0.45 - float(i) * 0.42)
				_draw_leaf(c, ctr + Vector2(-s * 0.42, yy), s * 0.40,
					Color(0.45, 0.90, 0.55))
				_draw_leaf(c, ctr + Vector2(s * 0.42, yy - s * 0.18),
					s * 0.40, Color(0.35, 0.82, 0.48))
			_draw_leaf(c, ctr + Vector2(0, -s * 0.72), s * 0.38,
				Color(0.55, 0.95, 0.62))
		HONEY:
			# honey dipper over a pot
			var pot := PackedVector2Array([ctr + Vector2(-s * 0.62, s * 0.05),
				ctr + Vector2(s * 0.62, s * 0.05),
				ctr + Vector2(s * 0.48, s * 0.82),
				ctr + Vector2(-s * 0.48, s * 0.82)])
			c.draw_polygon(pot, PackedColorArray([Color(0.72, 0.42, 0.20)]))
			c.draw_circle(ctr + Vector2(0, s * 0.05), s * 0.60,
				Color(0.98, 0.72, 0.22))
			c.draw_line(ctr + Vector2(s * 0.30, -s * 0.95),
				ctr + Vector2(s * 0.05, -s * 0.30),
				Color(0.85, 0.62, 0.34), 9.0, true)
			for i in 3:
				var dp := ctr + Vector2(s * (0.02 - float(i) * 0.015),
					-s * (0.34 - float(i) * 0.14))
				c.draw_circle(dp, s * (0.24 - float(i) * 0.04),
					Color(0.98, 0.72, 0.22))
			c.draw_circle(ctr + Vector2(-s * 0.05, s * 0.30), s * 0.09,
				Color(1.0, 0.88, 0.45))
		BREW, BREW_MINT, BREW_HONEY, BREW_MH:
			_draw_pot(c, ctr, s, kind)
		TEA, TEA_MINT, TEA_HONEY, TEA_MH:
			_draw_cup(c, ctr, s, Color(0.98, 0.96, 0.90), true)
			if kind == TEA_MINT or kind == TEA_MH:
				_draw_leaf(c, ctr + Vector2(s * 0.30, -s * 0.34),
					s * 0.26, Color(0.45, 0.90, 0.55))
			if kind == TEA_HONEY or kind == TEA_MH:
				c.draw_circle(ctr + Vector2(-s * 0.34, -s * 0.30),
					s * 0.16, Color(0.98, 0.72, 0.22))
				c.draw_circle(ctr + Vector2(-s * 0.34, -s * 0.30),
					s * 0.07, Color(1.0, 0.88, 0.45))

func _draw_leaf(c: Control, ctr: Vector2, s: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 13:
		var t := float(i) / 12.0
		var wdt := sin(t * PI) * s * 0.55
		pts.append(ctr + Vector2(-s * 0.7 + t * s * 1.4 - wdt * 0.45,
			s * 0.7 - t * s * 1.4 - wdt * 0.45))
	for i in range(12, -1, -1):
		var t2 := float(i) / 12.0
		var wdt2 := sin(t2 * PI) * s * 0.55
		pts.append(ctr + Vector2(-s * 0.7 + t2 * s * 1.4 + wdt2 * 0.45,
			s * 0.7 - t2 * s * 1.4 + wdt2 * 0.45))
	c.draw_polygon(pts, PackedColorArray([colr]))
	c.draw_line(ctr + Vector2(-s * 0.62, s * 0.62),
		ctr + Vector2(s * 0.62, -s * 0.62), colr.lightened(0.4), 3.0, true)

func _draw_cup(c: Control, ctr: Vector2, s: float, colr: Color,
		filled: bool) -> void:
	# saucer
	c.draw_circle(ctr + Vector2(0, s * 0.72), s * 0.78,
		Color(0.82, 0.86, 0.88))
	c.draw_circle(ctr + Vector2(0, s * 0.70), s * 0.60, colr)
	# cup body
	var pts := PackedVector2Array([ctr + Vector2(-s * 0.72, -s * 0.28),
		ctr + Vector2(s * 0.72, -s * 0.28),
		ctr + Vector2(s * 0.50, s * 0.58),
		ctr + Vector2(-s * 0.50, s * 0.58)])
	c.draw_polygon(pts, PackedColorArray([colr]))
	c.draw_arc(ctr + Vector2(s * 0.80, s * 0.12), s * 0.30,
		-PI * 0.55, PI * 0.55, 20, colr.darkened(0.18), 8.0, true)
	# rim and tea surface
	c.draw_circle(ctr + Vector2(0, -s * 0.28), s * 0.72,
		colr.darkened(0.08))
	if filled:
		c.draw_circle(ctr + Vector2(0, -s * 0.28), s * 0.60,
			Color(0.78, 0.48, 0.20))
		c.draw_arc(ctr + Vector2(0, -s * 0.28), s * 0.38,
			PI * 1.05, PI * 1.7, 18, Color(0.95, 0.72, 0.38), 4.0, true)
		# steam curls
		for i in 2:
			var sx := ctr.x + (float(i) - 0.5) * s * 0.55
			var sway := sin(time_alive * 2.8 + float(i) * 1.9) * s * 0.08
			c.draw_arc(Vector2(sx + sway, ctr.y - s * 0.72), s * 0.17,
				PI * 0.15, PI * 1.25, 16, Color(1, 1, 1, 0.70), 5.0, true)
	else:
		c.draw_circle(ctr + Vector2(0, -s * 0.28), s * 0.58,
			Color(0.78, 0.84, 0.88))

func _draw_pot(c: Control, ctr: Vector2, s: float, kind: int) -> void:
	# teapot with the brew inside; flavour badges on the belly
	c.draw_circle(ctr + Vector2(0, s * 0.28), s * 0.72,
		Color(0.36, 0.55, 0.48))
	c.draw_circle(ctr + Vector2(-s * 0.22, s * 0.05), s * 0.34,
		Color(0.46, 0.66, 0.58))
	# spout and handle
	var spout := PackedVector2Array([ctr + Vector2(-s * 0.55, s * 0.05),
		ctr + Vector2(-s * 0.98, -s * 0.42),
		ctr + Vector2(-s * 0.78, -s * 0.52),
		ctr + Vector2(-s * 0.38, -s * 0.18)])
	c.draw_polygon(spout, PackedColorArray([Color(0.32, 0.50, 0.44)]))
	c.draw_arc(ctr + Vector2(s * 0.78, s * 0.22), s * 0.34,
		-PI * 0.6, PI * 0.6, 20, Color(0.30, 0.47, 0.41), 9.0, true)
	# lid and knob, steam while steeping
	c.draw_circle(ctr + Vector2(0, -s * 0.38), s * 0.42,
		Color(0.42, 0.62, 0.54))
	c.draw_circle(ctr + Vector2(0, -s * 0.72), s * 0.16, accent())
	for i in 2:
		var sx := ctr.x + (float(i) - 0.5) * s * 0.50
		var sway := sin(time_alive * 3.0 + float(i) * 2.2) * s * 0.08
		c.draw_arc(Vector2(sx + sway, ctr.y - s * 0.95), s * 0.15,
			PI * 0.15, PI * 1.25, 16, Color(1, 1, 1, 0.65), 5.0, true)
	if kind == BREW_MINT or kind == BREW_MH:
		_draw_leaf(c, ctr + Vector2(-s * 0.28, s * 0.38), s * 0.24,
			Color(0.55, 0.95, 0.62))
	if kind == BREW_HONEY or kind == BREW_MH:
		c.draw_circle(ctr + Vector2(s * 0.30, s * 0.38), s * 0.15,
			Color(0.98, 0.72, 0.22))

func _draw_guest(c: Control, ctr: Vector2, look: int, urgent: bool) -> void:
	var skins := [Color(0.96, 0.80, 0.66), Color(0.85, 0.62, 0.45),
		Color(0.66, 0.45, 0.32), Color(0.98, 0.86, 0.72),
		Color(0.78, 0.55, 0.40), Color(0.58, 0.38, 0.28)]
	var hairs := [Color(0.25, 0.16, 0.10), Color(0.10, 0.10, 0.12),
		Color(0.55, 0.36, 0.18), Color(0.80, 0.62, 0.30),
		Color(0.45, 0.20, 0.12), Color(0.70, 0.70, 0.72)]
	var clothes := [Color(0.85, 0.40, 0.45), Color(0.35, 0.55, 0.85),
		Color(0.40, 0.75, 0.50), Color(0.90, 0.65, 0.30),
		Color(0.65, 0.50, 0.85), Color(0.45, 0.75, 0.75)]
	# shoulders, head, hair cap
	c.draw_circle(ctr + Vector2(0, 44), 34.0, clothes[look % 6])
	c.draw_circle(ctr, 30.0, skins[look % 6])
	c.draw_arc(ctr + Vector2(0, -4), 30.0, PI * 1.02, PI * 1.98, 24,
		hairs[look % 6], 15.0, true)
	if look % 3 == 2:
		c.draw_circle(ctr + Vector2(0, -34), 13.0, hairs[look % 6])
	# eyes and mouth: smile, or a flat line when patience runs low
	c.draw_circle(ctr + Vector2(-11, 2), 3.5, Color(0.16, 0.12, 0.10))
	c.draw_circle(ctr + Vector2(11, 2), 3.5, Color(0.16, 0.12, 0.10))
	if urgent:
		c.draw_line(ctr + Vector2(-9, 16), ctr + Vector2(9, 16),
			Color(0.55, 0.25, 0.20), 4.0, true)
		c.draw_line(ctr + Vector2(-16, -8), ctr + Vector2(-6, -4),
			Color(0.30, 0.20, 0.14), 4.0, true)
		c.draw_line(ctr + Vector2(16, -8), ctr + Vector2(6, -4),
			Color(0.30, 0.20, 0.14), 4.0, true)
	else:
		c.draw_arc(ctr + Vector2(0, 8), 11.0, PI * 0.15, PI * 0.85, 16,
			Color(0.55, 0.30, 0.22), 4.0, true)

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release subtract
# it, burst/popup positions (scene coords) gain it here, and scene
# layout width is pinned to base_w(). Strict no-op at base size, where
# ox() == oy() == 0 and base_w() == W(). Core gradient/deco already
# fills the screen edges behind the centred scene.
func _scene_off() -> Vector2:
	return Vector2(ox(), oy())
func burst(pos: Vector2, color: Color, count: int = 18,
		speed: float = 260.0) -> void:
	super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
		color: Color = Color(1, 0.9, 0.4)) -> void:
	super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	_layout()
	# guest seats: face, name, order, patience meter
	var tw := (base_w() - 56.0 - 36.0) / 4.0
	var impatient := _most_impatient()
	for i in SEATS:
		var rect := Rect2(28.0 + float(i) * (tw + 12.0), 96.0, tw, 188.0)
		var g: Dictionary = guests[i]
		if g.is_empty():
			rrect(c, rect, 22, Color(0.10, 0.22, 0.17, 0.75),
				Color(1, 1, 1, 0.18), 2)
			# empty chair
			rrect(c, Rect2(rect.position + Vector2(tw / 2 - 30, 52),
				Vector2(60, 66)), 12, Color(0.45, 0.32, 0.20))
			rrect(c, Rect2(rect.position + Vector2(tw / 2 - 36, 112),
				Vector2(72, 16)), 7, Color(0.55, 0.40, 0.25))
			dtext(c, "empty seat", rect.position + Vector2(tw / 2, 158),
				25, Color(1, 1, 1, 0.80), false)
			continue
		var frac := clampf(float(g["patience"])
			/ float(g["max_patience"]), 0.0, 1.0)
		var urgent := frac < 0.28
		rrect(c, rect, 22, Color(0.99, 0.96, 0.88),
			Color(0.92, 0.32, 0.30) if urgent else Color(0.55, 0.42, 0.26),
			4 if i == impatient else 3)
		if i == impatient:
			var pulse := 0.55 + sin(time_alive * 6.0) * 0.35
			rrect(c, rect.grow(5), 26, Color(0, 0, 0, 0),
				Color(0.95, 0.35, 0.30, pulse), 4)
			c.draw_circle(rect.position + Vector2(tw - 16, 16), 15.0,
				Color(0.92, 0.32, 0.30))
			dtext(c, "!", rect.position + Vector2(tw - 16, 17), 26,
				Color.WHITE)
		_draw_guest(c, rect.position + Vector2(42, 58),
			int(g["look"]), urgent)
		_draw_tile(c, rect.position + Vector2(tw - 42, 58),
			int(g["kind"]), 34.0)
		dtext(c, str(g["name"]), rect.position + Vector2(tw / 2, 122),
			27, Color(0.30, 0.22, 0.14))
		dtext(c, str(kind_names[int(g["kind"])]),
			rect.position + Vector2(tw / 2, 148), 24,
			Color(0.38, 0.26, 0.13))
		var bar := Rect2(rect.position + Vector2(12, 164),
			Vector2(tw - 24, 14))
		rrect(c, bar, 7, Color(0, 0, 0, 0.22))
		if frac > 0.0:
			rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, 14)),
				7, Color(0.92, 0.32, 0.30) if urgent
				else Color(0.98, 0.72, 0.28) if frac < 0.55
				else Color(0.35, 0.78, 0.42))
	# shift timer bar
	var tfrac := clampf(time_left / shift_len, 0.0, 1.0)
	rrect(c, Rect2(28, 287, base_w() - 56, 6), 3, Color(0, 0, 0, 0.40))
	if tfrac > 0.0:
		rrect(c, Rect2(28, 287, (base_w() - 56) * tfrac, 6), 3,
			Color(0.92, 0.40, 0.35) if time_left < 25.0 else accent())
	# counter board
	rrect(c, Rect2(origin - Vector2(14, 14),
		Vector2(cell * COLS + 28, cell * ROWS + 28)), 28,
		Color(0.42, 0.30, 0.18, 0.92), Color(1, 1, 1, 0.20), 2)
	for y in ROWS:
		for x in COLS:
			var p := Vector2i(x, y)
			var ctr := _center(p)
			var tile_rect := Rect2(origin + Vector2(x * cell + 5, y * cell + 5),
				Vector2(cell - 10, cell - 10))
			rrect(c, tile_rect, 20, Color(0.97, 0.93, 0.84)
				if (x + y) % 2 == 0 else Color(0.93, 0.88, 0.77))
			var kind: int = grid[y][x]
			if kind == EMPTY:
				c.draw_arc(ctr, cell * 0.20, 0, TAU, 28,
					Color(0.60, 0.48, 0.34, 0.45), 3.0, true)
				continue
			if selected == p:
				var pulse2 := 1.0 + sin(time_alive * 7.0) * 0.03
				rrect(c, Rect2(ctr - Vector2(cell, cell) * 0.49 * pulse2,
					Vector2(cell, cell) * 0.98 * pulse2), 20,
					Color(1, 0.85, 0.35, 0.35), Color(1, 0.85, 0.35), 4)
			if _is_tea(kind) and _order_wants(kind):
				var glow := 0.55 + sin(time_alive * 5.0) * 0.25
				rrect(c, tile_rect, 20, Color(0.45, 1.0, 0.60, 0.16),
					Color(0.45, 1.0, 0.60, glow), 4)
			var pop := float(anim.get("%d,%d" % [x, y], 1.0))
			var scale := 0.55 + 0.45 * pop \
				+ (0.14 * sin(pop * PI) if pop < 1.0 else 0.0)
			var draw_ctr := ctr - Vector2(0, cell * 0.14)
			if dragging and selected == p:
				draw_ctr = drag_pos - Vector2(0, cell * 0.14)
			_draw_tile(c, draw_ctr, kind, cell * 0.34 * scale)
			var label := str(kind_short[kind])
			if _is_bitter(p):
				label = "Bitter brew"
			dtext(c, label, ctr + Vector2(0, cell * 0.41), 22,
				Color(0.60, 0.32, 0.10) if _is_bitter(p)
				else Color(0.36, 0.26, 0.13))
			# steep ring: fills while brewing, gold when ready,
			# brown once the brew has turned bitter
			if _is_brew(kind):
				var st := _steep_of(p)
				var ring_ctr := ctr + Vector2(cell * 0.36, -cell * 0.36)
				c.draw_circle(ring_ctr, 17.0, Color(0.16, 0.26, 0.20, 0.92))
				if st >= BITTER_TIME:
					c.draw_arc(ring_ctr, 13.0, 0, TAU, 24,
						Color(0.72, 0.45, 0.20), 5.0, true)
					dtext(c, "!", ring_ctr + Vector2(0, 1), 22,
						Color(1.0, 0.80, 0.50))
				elif st >= STEEP_TIME:
					c.draw_arc(ring_ctr, 13.0, 0, TAU, 24,
						Color(0.55, 1.0, 0.62), 5.0, true)
					dtext(c, "OK", ring_ctr + Vector2(0, 1), 19,
						Color(0.75, 1.0, 0.80))
				else:
					c.draw_arc(ring_ctr, 13.0, -PI / 2.0,
						-PI / 2.0 + TAU * st / STEEP_TIME, 24,
						accent(), 5.0, true)
	# message / hint line under the tray
	var line := msg if msg_t > 0.0 else "Leaves + water, steep, then cup"
	dtext(c, line, Vector2(base_w() / 2, tray_y + 176.0), 27,
		Color(1, 1, 1, 0.92), false)
	# pantry tray
	for i in 6:
		var rect2 := _tray_rect(i)
		var is_sink := i == 5
		var active := is_sink and sink_mode
		rrect(c, rect2, 20, Color(0.35, 0.62, 0.85) if active
			else panel_col(),
			Color(1, 1, 1, 0.55) if active else Color(1, 1, 1, 0.25), 3)
		if is_sink:
			var bc := rect2.position + Vector2(rect2.size.x / 2.0, 42.0)
			rrect(c, Rect2(bc + Vector2(-34, -16), Vector2(68, 40)), 10,
				Color(0.78, 0.84, 0.88), Color(0.50, 0.58, 0.64), 3)
			c.draw_arc(bc + Vector2(0, -16), 16.0, PI, TAU, 18,
				Color(0.55, 0.62, 0.68), 7.0, true)
			c.draw_circle(bc + Vector2(0, 4), 9.0, Color(0.35, 0.65, 0.95))
			dtext(c, "Sink", rect2.position
				+ Vector2(rect2.size.x / 2.0, 86.0), 25, ink())
		else:
			_draw_tile(c, rect2.position + Vector2(rect2.size.x / 2.0, 38.0),
				int(tray_kinds[i]), 30.0)
			dtext(c, str(kind_short[int(tray_kinds[i])]),
				rect2.position + Vector2(rect2.size.x / 2.0, 86.0), 25, ink())
	# served progress + strikes under the tray
	var py := tray_y + 132.0
	dtext(c, "Served %d / %d" % [served, serve_goal], Vector2(150, py), 28, ink())
	var pfrac := clampf(float(served) / float(serve_goal), 0.0, 1.0)
	rrect(c, Rect2(262, py - 13, base_w() - 262 - 170, 26), 13,
		Color(0, 0, 0, 0.45))
	if pfrac > 0.0:
		rrect(c, Rect2(262, py - 13, (base_w() - 262 - 170) * pfrac, 26), 13,
			accent())
	for i in 3:
		var hp := Vector2(base_w() - 118 + float(i) * 42.0, py)
		c.draw_polygon(heart_points(hp, 20.0),
			PackedColorArray([Color(0.95, 0.35, 0.45) if i >= strikes
				else Color(0.35, 0.30, 0.32)]))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _order_wants(kind: int) -> bool:
	for g in guests:
		var gd: Dictionary = g
		if not gd.is_empty() and int(gd["kind"]) == kind:
			return true
	return false

func selftest_step(i: int) -> void:
	if i % 4 != 0 or busy > 0.0:
		return
	_layout()
	# bot: serve anything finished that a guest wants
	for y in ROWS:
		for x in COLS:
			var kind: int = grid[y][x]
			if _is_tea(kind) and _order_wants(kind):
				selected = Vector2i(-1, -1)
				press(_scene_off() + (_center(Vector2i(x, y))))
				return
	if sink_mode:
		press(_scene_off() + (_tray_rect(5).get_center()))
		return
	# work guests in patience order: cup a ready brew, flavour a
	# steeping one, otherwise start the next brew so steeping time
	# overlaps instead of blocking the queue
	var seats: Array = []
	for s_i in SEATS:
		if not (guests[s_i] as Dictionary).is_empty():
			seats.append(s_i)
	seats.sort_custom(func(p: int, q: int) -> bool:
		return float(guests[p]["patience"]) < float(guests[q]["patience"]))
	for s_i in seats:
		var tea_kind: int = int(guests[s_i]["kind"])
		var brew_kind: int = int(tea_brew[tea_kind])
		var brew_pos := _find_kind(brew_kind)
		if brew_pos.x >= 0:
			if _steep_of(brew_pos) >= STEEP_TIME:
				if _bot_merge(brew_pos, CUP):
					return
			else:
				# steeping: get a cup ready, then start another brew
				if _find_kind(CUP).x < 0 and _bot_spawn(CUP):
					return
				continue
		# a plainer brew can still be flavoured up to this order
		var base_pos := _bot_flavourable_brew(brew_kind)
		if base_pos.x >= 0:
			var need := HONEY
			if brew_kind == BREW_MINT:
				need = MINT
			elif brew_kind == BREW_MH:
				need = HONEY if int(grid[base_pos.y][base_pos.x]) \
					== BREW_MINT else MINT
			if _bot_merge(base_pos, need):
				return
			continue
		# no brew for this guest yet: leaves + water
		var leaf_pos := _find_kind(LEAF)
		var water_pos := _find_kind(WATER)
		if leaf_pos.x >= 0 and water_pos.x >= 0:
			selected = Vector2i(-1, -1)
			press(_scene_off() + (_center(leaf_pos)))
			press(_scene_off() + (_center(water_pos)))
			return
		if leaf_pos.x < 0 and _bot_spawn(LEAF):
			return
		if water_pos.x < 0 and _bot_spawn(WATER):
			return
	# nothing to do for seated guests: pre-brew for the next arrival
	if _find_kind(BREW).x < 0 and _empty_cells().size() >= 3:
		if _find_kind(LEAF).x >= 0 and _find_kind(WATER).x >= 0:
			selected = Vector2i(-1, -1)
			press(_scene_off() + (_center(_find_kind(LEAF))))
			press(_scene_off() + (_center(_find_kind(WATER))))
		elif _find_kind(LEAF).x < 0:
			_bot_spawn(LEAF)
		elif _find_kind(WATER).x < 0:
			_bot_spawn(WATER)

# A brew that one flavour step turns into the wanted brew kind.
func _bot_flavourable_brew(brew_kind: int) -> Vector2i:
	match brew_kind:
		BREW_MINT, BREW_HONEY:
			return _find_kind(BREW)
		BREW_MH:
			var p := _find_kind(BREW_MINT)
			if p.x >= 0:
				return p
			p = _find_kind(BREW_HONEY)
			# Patch 12: fall back to a plain brew (first flavour
			# step) — without it the bot filled the counter with
			# 15 plain brews for mint-honey guests and stalled.
			return p if p.x >= 0 else _find_kind(BREW)
		_:
			return Vector2i(-1, -1)

func _bot_spawn(kind: int) -> bool:
	if _empty_cells().is_empty():
		_bot_clear_space()
		return true
	press(_scene_off() + (_tray_rect(tray_kinds.find(kind)).get_center()))
	return true

func _bot_merge(brew_pos: Vector2i, need: int) -> bool:
	var need_pos := _find_kind(need)
	if need_pos.x < 0:
		return _bot_spawn(need)
	selected = Vector2i(-1, -1)
	press(_scene_off() + (_center(brew_pos)))
	press(_scene_off() + (_center(need_pos)))
	return true

func _bot_clear_space() -> void:
	# counter full: rinse a raw ingredient nobody is waiting on
	for kind in [HONEY, MINT, CUP, WATER, LEAF]:
		if _find_kind(kind).x >= 0:
			press(_scene_off() + (_tray_rect(5).get_center()))
			press(_scene_off() + (_center(_find_kind(kind))))
			return

# Menu motif (extracted verbatim from core draw_menu_art, "teahouse" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# a teapot pouring for a waiting cup under paper
	# lanterns, steam curling, leaves on the counter
	var teh_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, teh_panel, 30, Color(0.93, 0.90, 0.80))
	for teh_k in 3:
		var teh_lx: float = -128.0 + float(teh_k) * 128.0
		var teh_sway: float = sin(time_alive * 1.8
			+ float(teh_k) * 2.1) * 5.0
		c.draw_line(center + Vector2(teh_lx, -152),
			center + Vector2(teh_lx + teh_sway, -104),
			Color(0.45, 0.32, 0.18), 4.0, true)
		var teh_lant: Vector2 = center + Vector2(
			teh_lx + teh_sway, -76)
		var teh_lcol := Color(0.95, 0.55, 0.40) if teh_k == 1 \
			else Color(1.0, 0.80, 0.45)
		c.draw_circle(teh_lant, 30.0, teh_lcol)
		for teh_rib in 3:
			c.draw_arc(teh_lant, 30.0 - float(teh_rib) * 8.0,
				PI * 0.08, PI * 0.92, 20,
				teh_lcol.darkened(0.22), 3.0, true)
		rrect(c, Rect2(teh_lant + Vector2(-13, -36),
			Vector2(26, 10)), 4, Color(0.45, 0.32, 0.18))
		rrect(c, Rect2(teh_lant + Vector2(-13, 26),
			Vector2(26, 10)), 4, Color(0.45, 0.32, 0.18))
	# counter
	rrect(c, Rect2(center + Vector2(-196, 96), Vector2(392, 56)),
		18, Color(0.48, 0.34, 0.20))
	c.draw_line(center + Vector2(-196, 96),
		center + Vector2(196, 96), Color(0.36, 0.24, 0.14), 6.0, true)
	# teapot, tilted toward the cup
	var teh_pot: Vector2 = center + Vector2(-70, 8)
	c.draw_circle(teh_pot + Vector2(0, 26), 74.0,
		Color(0.36, 0.55, 0.48))
	c.draw_circle(teh_pot + Vector2(-24, 2), 36.0,
		Color(0.46, 0.66, 0.58))
	c.draw_polygon(PackedVector2Array([
		teh_pot + Vector2(52, -6), teh_pot + Vector2(118, -52),
		teh_pot + Vector2(128, -38), teh_pot + Vector2(66, 16)]),
		PackedColorArray([Color(0.32, 0.50, 0.44)]))
	c.draw_arc(teh_pot + Vector2(-76, 22), 34.0,
		PI * 0.45, PI * 1.55, 24, Color(0.30, 0.47, 0.41), 10.0, true)
	c.draw_circle(teh_pot + Vector2(0, -40), 44.0,
		Color(0.42, 0.62, 0.54))
	c.draw_circle(teh_pot + Vector2(0, -76), 16.0, accent())
	# mint badge on the pot belly
	var teh_leaf: Vector2 = teh_pot + Vector2(0, 40)
	var teh_lpts := PackedVector2Array()
	for teh_i in 13:
		var teh_t: float = float(teh_i) / 12.0
		var teh_w: float = sin(teh_t * PI) * 15.0
		teh_lpts.append(teh_leaf + Vector2(
			-19.0 + teh_t * 38.0 - teh_w * 0.45,
			19.0 - teh_t * 38.0 - teh_w * 0.45))
	for teh_i in range(12, -1, -1):
		var teh_t2: float = float(teh_i) / 12.0
		var teh_w2: float = sin(teh_t2 * PI) * 15.0
		teh_lpts.append(teh_leaf + Vector2(
			-19.0 + teh_t2 * 38.0 + teh_w2 * 0.45,
			19.0 - teh_t2 * 38.0 + teh_w2 * 0.45))
	c.draw_polygon(teh_lpts,
		PackedColorArray([Color(0.55, 0.95, 0.62)]))
	# the pour: a wobbling stream from spout to cup
	var teh_spout: Vector2 = teh_pot + Vector2(124, -44)
	var teh_cup: Vector2 = center + Vector2(104, 46)
	for teh_k in 6:
		var teh_pt: float = float(teh_k) / 5.0
		var teh_px: float = lerpf(teh_spout.x, teh_cup.x, teh_pt) \
			+ sin(time_alive * 6.0 + teh_pt * 9.0) * 3.0
		var teh_py: float = lerpf(teh_spout.y, teh_cup.y - 26.0,
			teh_pt * teh_pt)
		c.draw_circle(Vector2(teh_px, teh_py), 5.5 - teh_pt * 1.5,
			Color(0.85, 0.60, 0.28))
	# waiting cup with tea and steam
	c.draw_circle(teh_cup + Vector2(0, 40), 58.0,
		Color(0.82, 0.86, 0.88))
	c.draw_circle(teh_cup + Vector2(0, 38), 44.0,
		Color(0.98, 0.96, 0.90))
	c.draw_polygon(PackedVector2Array([
		teh_cup + Vector2(-52, -20), teh_cup + Vector2(52, -20),
		teh_cup + Vector2(36, 34), teh_cup + Vector2(-36, 34)]),
		PackedColorArray([Color(0.98, 0.96, 0.90)]))
	c.draw_arc(teh_cup + Vector2(58, 6), 22.0,
		-PI * 0.55, PI * 0.55, 20, Color(0.80, 0.82, 0.84), 8.0, true)
	c.draw_circle(teh_cup + Vector2(0, -20), 52.0,
		Color(0.90, 0.88, 0.84))
	c.draw_circle(teh_cup + Vector2(0, -20), 43.0,
		Color(0.78, 0.48, 0.20))
	for teh_k in 2:
		var teh_sx: float = teh_cup.x \
			+ (float(teh_k) - 0.5) * 44.0 \
			+ sin(time_alive * 2.8 + float(teh_k) * 1.9) * 5.0
		c.draw_arc(Vector2(teh_sx, teh_cup.y - 66.0), 15.0,
			PI * 0.15, PI * 1.25, 18, Color(0.45, 0.60, 0.52, 0.75),
			6.0, true)
	# scattered leaves and a honey pot on the counter
	for teh_k in 4:
		var teh_lp: Vector2 = center + Vector2(
			-150.0 + float(teh_k) * 44.0, 122.0)
		c.draw_circle(teh_lp, 13.0, Color(0.36, 0.80, 0.38)
			if teh_k % 2 == 0 else Color(0.45, 0.90, 0.55))
		c.draw_line(teh_lp + Vector2(-8, 8), teh_lp + Vector2(8, -8),
			Color(0.25, 0.60, 0.30), 3.0, true)
	var teh_honey: Vector2 = center + Vector2(158, 108)
	c.draw_polygon(PackedVector2Array([
		teh_honey + Vector2(-26, -14), teh_honey + Vector2(26, -14),
		teh_honey + Vector2(20, 24), teh_honey + Vector2(-20, 24)]),
		PackedColorArray([Color(0.72, 0.42, 0.20)]))
	c.draw_circle(teh_honey + Vector2(0, -14), 24.0,
		Color(0.98, 0.72, 0.22))
	rrect(c, teh_panel, 30, Color(0, 0, 0, 0),
		Color(0.16, 0.36, 0.28), 8)
