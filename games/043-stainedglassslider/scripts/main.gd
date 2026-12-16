# Stained Glass Slider — sliding-pane puzzle: restore a stained-glass
# window picture. A pane glows warmly when it sits in its correct row
# and shines bright when exactly placed, so the window itself gives
# partial hints. Every level is scrambled backwards from the solved
# window with legal slides, so it is always solvable; par is the
# scramble length. Boards grow 3x3 -> 4x4 -> 5x5 across six window
# designs (sun, rainbow arch, flower, moon, sea, rose window).
extends "res://scripts/core.gd"

const DESIGN_NAMES: Array[String] = ["Sunrise Window", "Rainbow Arch",
	"Garden Flower", "Moon and Stars", "Sea and Sail", "Rose Window"]
const DIRS: Array = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var n: int = 3                    # board is n x n
var design: int = 0
var board: Array = []             # n*n ints: home index of pane, -1 = gap
var gap: int = 8                  # index of the empty cell
var moves: int = 0
var move_limit: int = 60
var par: int = 26
var history: Array = []           # past moves {from, to} for undo
var solution: Array = []          # stack of moves back to solved (top = back)
var row_bonus_paid: Dictionary = {}   # home index -> true
var exact_bonus_paid: Dictionary = {}
var anim: Dictionary = {}         # {home, from, to, t} sliding pane
var cell: float = 190.0
var origin := Vector2.ZERO
var undo_rect := Rect2()
var peek_rect := Rect2()
var hint_rect := Rect2()
var peeking: bool = false
var hints_left: int = 3
var hint_cell: int = -1
var hint_timer: float = 0.0
var press_idx: int = -1
var press_pos := Vector2.ZERO
var swipe_done: bool = false

func game_config() -> Dictionary:
	return {
		"title": "Stained Glass Slider",
		"subtitle": "Slide the panes. Restore the window.",
		"howto": "Tap a glass pane next to the empty gap to slide it in. Restore the whole stained-glass picture before your moves run out.\n\nThe glass hints as you play: a pane glows warmly when it is in its correct ROW, and shines bright with a gold frame when it is exactly home.\n\nWindows grow from 3x3 to 4x4 to 5x5 across six designs — sunrise, rainbow, flower, moon, sea and a rose window. Undo refunds a move (score -5), Peek shows the finished window, and Hint x3 lights the next pane to slide (score -25). Beating par earns a bonus.",
		"hint": "Tap a pane by the gap — row glow means close",
		"motif": "stainedglass",
		"has_levels": true,
		"bg_top": Color(0.141, 0.078, 0.247), "bg_bot": Color(0.071, 0.039, 0.141),
		"accent": Color(0.949, 0.702, 0.239), "accent2": Color(0.180, 0.769, 0.714),
		"panel": Color(0.110, 0.063, 0.196, 0.94),
	}

func _layout() -> void:
	var board_px: float = minf(W() - 96.0, 604.0)
	cell = board_px / float(n)
	origin = Vector2((W() - board_px) / 2.0, 248.0)
	var by: float = origin.y + board_px + 34.0
	undo_rect = Rect2(36.0, by, 196.0, 86.0)
	peek_rect = Rect2(W() / 2.0 - 98.0, by, 196.0, 86.0)
	hint_rect = Rect2(W() - 232.0, by, 196.0, 86.0)

func _idx(p: Vector2i) -> int:
	return p.y * n + p.x

func _pos_of(i: int) -> Vector2i:
	return Vector2i(i % n, i / n)

func _cell_rect(i: int) -> Rect2:
	var p: Vector2i = _pos_of(i)
	return Rect2(origin + Vector2(float(p.x) * cell, float(p.y) * cell), Vector2(cell, cell))

func _center(i: int) -> Vector2:
	return _cell_rect(i).get_center()

func reset_game() -> void:
	if level <= 2:
		n = 3
	elif level <= 5:
		n = 4
	else:
		n = 5
	design = (level - 1) % DESIGN_NAMES.size()
	_layout()
	var base_len: int = 26 if n == 3 else (44 if n == 4 else 64)
	var target_len: int = base_len + mini(level, 10)
	# Try a few deterministic scrambles, keep the most displaced window.
	var best: Dictionary = {}
	var best_rank: int = -1
	for attempt in 16:
		var result: Dictionary = _scramble(target_len, attempt)
		var rank: int = int(result["rank"])
		if rank > best_rank:
			best_rank = rank
			best = result
		if rank >= n * n - 2:
			break
	board = best["board"]
	gap = int(best["gap"])
	solution = best["solution"]
	par = solution.size()
	move_limit = par + maxi(20, par / 2)
	moves = 0
	history.clear()
	row_bonus_paid.clear()
	exact_bonus_paid.clear()
	anim.clear()
	peeking = false
	hints_left = 3
	hint_cell = -1
	hint_timer = 0.0
	press_idx = -1

# Build the solved window, then slide panes legally target_len times.
# Reverse-scrambling guarantees a solution exists.
func _scramble(target_len: int, attempt: int) -> Dictionary:
	var b: Array = []
	for i in n * n:
		b.append(i)
	var g: int = n * n - 1
	b[g] = -1
	var r := RandomNumberGenerator.new()
	r.seed = 4343 + level * 1319 + attempt * 7919
	var scramble_moves: Array = []
	var last_from: int = -1
	var guard: int = 0
	while scramble_moves.size() < target_len and guard < 600:
		guard += 1
		var gp: Vector2i = _pos_of(g)
		var cand: Array = []
		for d in DIRS:
			var p: Vector2i = gp + d
			if p.x < 0 or p.y < 0 or p.x >= n or p.y >= n:
				continue
			var ci: int = _idx(p)
			if ci == last_from:
				continue  # avoid immediately undoing the last slide
			cand.append(ci)
		if cand.is_empty():
			break
		var from: int = int(cand[r.randi_range(0, cand.size() - 1)])
		b[g] = b[from]
		b[from] = -1
		scramble_moves.append({"from": from, "to": g})
		last_from = g
		g = from
	# If the scramble wandered back to solved (or nearly), it ranks low
	# and another attempt wins; rank = panes away from home.
	var displaced: int = 0
	for i in n * n:
		if int(b[i]) >= 0 and int(b[i]) != i:
			displaced += 1
	if displaced == 0:
		# Force one legal slide so the window never starts solved.
		var gp2: Vector2i = _pos_of(g)
		for d in DIRS:
			var p2: Vector2i = gp2 + d
			if p2.x >= 0 and p2.y >= 0 and p2.x < n and p2.y < n:
				var from2: int = _idx(p2)
				b[g] = b[from2]
				b[from2] = -1
				scramble_moves.append({"from": from2, "to": g})
				g = from2
				displaced = 1
				break
	var sol: Array = []
	for m in scramble_moves:
		sol.append({"from": m["to"], "to": m["from"]})
	return {"board": b, "gap": g, "solution": sol, "rank": displaced}

func _exact_count() -> int:
	var count: int = 0
	for i in n * n:
		if int(board[i]) == i:
			count += 1
	return count

func _row_count() -> int:
	var count: int = 0
	for i in n * n:
		var home: int = int(board[i])
		if home >= 0 and home / n == i / n:
			count += 1
	return count

func _is_solved() -> bool:
	for i in n * n:
		if i == n * n - 1:
			if int(board[i]) != -1:
				return false
		elif int(board[i]) != i:
			return false
	return true

# Apply one legal slide (pane at `from` into the gap at `to`).
func _slide(from: int, to: int, is_undo: bool = false) -> bool:
	if not anim.is_empty() or peeking:
		return false
	if from < 0 or from >= n * n or to != gap or int(board[from]) < 0:
		return false
	var fp: Vector2i = _pos_of(from)
	var tp: Vector2i = _pos_of(to)
	if absi(fp.x - tp.x) + absi(fp.y - tp.y) != 1:
		return false
	var home: int = int(board[from])
	board[to] = home
	board[from] = -1
	gap = from
	anim = {"home": home, "from": from, "to": to, "t": 0.0}
	hint_cell = -1
	# Keep the recorded solution valid whatever the player does: playing
	# the solution's next move pops it, any other move pushes its inverse.
	if not solution.is_empty():
		var top: Dictionary = solution[solution.size() - 1]
		if int(top["from"]) == from and int(top["to"]) == to:
			solution.pop_back()
		else:
			solution.append({"from": to, "to": from})
	if is_undo:
		moves = maxi(0, moves - 1)
		score = maxi(0, score - 5)
		_update_hud()
		sfx("tap", 0.85)
	else:
		moves += 1
		history.append({"from": from, "to": to})
		add_score(5, _center(to) + Vector2(0, -cell * 0.40), Color(1.0, 0.90, 0.60))
		sfx("bounce", 1.15)
		buzz(12)
		# Glow bonuses, paid once per pane so they cannot be farmed.
		if home == to and not exact_bonus_paid.has(home):
			exact_bonus_paid[home] = true
			row_bonus_paid[home] = true
			add_score(60, _center(to) + Vector2(0, -cell * 0.58), accent())
			popup(_center(to) + Vector2(0, -cell * 0.82), "Pane home!", accent())
			burst(_center(to), accent(), 20, 270.0)
			sfx("success", 1.05)
		elif home / n == to / n and not row_bonus_paid.has(home):
			row_bonus_paid[home] = true
			add_score(20, _center(to) + Vector2(0, -cell * 0.58), Color(1.0, 0.78, 0.42))
			popup(_center(to) + Vector2(0, -cell * 0.82), "Right row!", Color(1.0, 0.82, 0.48))
			burst(_center(to), Color(1.0, 0.78, 0.42), 12, 210.0)
			sfx("collect", 1.1)
	return true

func _undo() -> void:
	if history.is_empty() or not anim.is_empty():
		sfx("tap", 0.6)
		return
	var m: Dictionary = history[history.size() - 1]
	history.pop_back()
	if not _slide(int(m["to"]), int(m["from"]), true):
		history.append(m)

func _use_hint() -> void:
	if hints_left <= 0 or solution.is_empty() or not anim.is_empty():
		sfx("tap", 0.6)
		return
	hints_left -= 1
	var top: Dictionary = solution[solution.size() - 1]
	hint_cell = int(top["from"])
	hint_timer = 1.6
	score = maxi(0, score - 25)
	_update_hud()
	popup(_center(hint_cell) + Vector2(0, -cell * 0.55), "Slide this pane", accent2())
	sfx("select", 1.1)
	buzz(18)

func press(pos: Vector2) -> void:
	_layout()
	press_pos = pos
	swipe_done = false
	press_idx = -1
	if undo_rect.has_point(pos):
		peeking = false
		_undo()
		return
	if peek_rect.has_point(pos):
		peeking = not peeking
		sfx("tap", 1.0)
		return
	if hint_rect.has_point(pos):
		peeking = false
		_use_hint()
		return
	if peeking:
		peeking = false
		sfx("tap", 0.9)
		return
	var gx: int = int(floor((pos.x - origin.x) / cell))
	var gy: int = int(floor((pos.y - origin.y) / cell))
	if gx < 0 or gy < 0 or gx >= n or gy >= n:
		return
	press_idx = gy * n + gx
	if int(board[press_idx]) >= 0:
		var pp: Vector2i = _pos_of(press_idx)
		var gp: Vector2i = _pos_of(gap)
		if absi(pp.x - gp.x) + absi(pp.y - gp.y) == 1:
			_slide(press_idx, gap)
			swipe_done = true
		else:
			sfx("tap", 0.65)
			do_shake(2.0)

func drag(pos: Vector2, _rel: Vector2) -> void:
	if swipe_done or press_idx < 0 or int(board[press_idx]) < 0:
		return
	var d: Vector2 = pos - press_pos
	if d.length() < 40.0:
		return
	var dir := Vector2i(1, 0) if absf(d.x) > absf(d.y) else Vector2i(0, 1)
	if (absf(d.x) > absf(d.y) and d.x < 0.0) or (absf(d.x) <= absf(d.y) and d.y < 0.0):
		dir = -dir
	var target: Vector2i = _pos_of(press_idx) + dir
	if target.x >= 0 and target.y >= 0 and target.x < n and target.y < n:
		_slide(press_idx, _idx(target))
	swipe_done = true

func release(_pos: Vector2) -> void:
	press_idx = -1

func tick_game(delta: float) -> void:
	if hint_timer > 0.0:
		hint_timer -= delta
		if hint_timer <= 0.0:
			hint_cell = -1
	if anim.is_empty():
		return
	anim["t"] = float(anim["t"]) + delta / 0.16
	if float(anim["t"]) >= 1.0:
		anim.clear()
		_check_end()

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if _is_solved():
		var left: int = maxi(0, move_limit - moves)
		var par_bonus: int = mini(500, maxi(0, par - moves) * 20)
		add_score(400 + left * 10 + par_bonus, Vector2(W() / 2.0, origin.y + cell), accent())
		burst(Vector2(W() / 2.0, origin.y + cell * float(n) * 0.5), accent(), 40, 380.0)
		game_over(true, "%s restored in %d moves (par %d)." % [DESIGN_NAMES[design], moves, par])
	elif moves >= move_limit:
		game_over(false, "Out of moves — %d of %d panes home. Undo and Peek are free, try again!" % [_exact_count(), n * n - 1])

func hud_text() -> String:
	return "Lv %d Home %d/%d" % [level, _exact_count(), n * n - 1]

# ------------------------------------------------------------ pane art
# Colour of the pane whose home is (hx, hy), from the design picture
# sampled at that cell. Assembled, the panes form the full window.
func _pane_color(home: int) -> Color:
	var hx: int = home % n
	var hy: int = home / n
	var u: float = (float(hx) + 0.5) / float(n)   # 0..1 across window
	var v: float = (float(hy) + 0.5) / float(n)   # 0..1 down window
	var ctr := Vector2(0.5, 0.44)
	var dist: float = Vector2(u, v).distance_to(ctr)
	match design:
		0:  # Sunrise: gold sun, rays, blue sky, green hills
			if dist < 0.17:
				return Color(1.0, 0.72, 0.22)
			if dist < 0.27:
				return Color(1.0, 0.85, 0.35)
			if v > 0.80 + 0.05 * sin(u * 9.0):
				return Color(0.25, 0.72, 0.38)
			if dist < 0.50:
				var sector: int = int(floor((atan2(v - ctr.y, u - ctr.x) + PI) / (PI / 6.0)))
				if sector % 2 == 0:
					return Color(0.98, 0.62, 0.28)
			return Color(0.30, 0.62, 0.95).lerp(Color(0.62, 0.85, 1.0), v)
		1:  # Rainbow arch over a meadow
			if v > 0.82:
				return Color(0.32, 0.78, 0.40)
			var rd: float = Vector2(u, v).distance_to(Vector2(0.5, 0.86))
			var bands: Array[Color] = [Color(0.95, 0.32, 0.36), Color(0.98, 0.60, 0.24),
				Color(1.0, 0.85, 0.30), Color(0.38, 0.85, 0.48), Color(0.30, 0.62, 0.98),
				Color(0.62, 0.45, 0.95)]
			if rd < 0.78 and rd > 0.30:
				var bi: int = clampi(int((0.78 - rd) / 0.08), 0, 5)
				return bands[bi]
			if (u < 0.24 or u > 0.76) and v < 0.34:
				return Color(0.97, 0.98, 1.0)
			return Color(0.55, 0.82, 1.0).lerp(Color(0.85, 0.95, 1.0), v)
		2:  # Garden flower: petals, gold heart, stem and leaves
			if dist < 0.15:
				return Color(1.0, 0.80, 0.28)
			for k in 6:
				var a: float = float(k) * TAU / 6.0 - PI / 2.0
				var pc: Vector2 = ctr + Vector2(cos(a), sin(a)) * 0.27
				if Vector2(u, v).distance_to(pc) < 0.19:
					return Color(0.96, 0.42, 0.66) if k % 2 == 0 else Color(0.85, 0.35, 0.85)
			if absf(u - 0.5) < 0.07 and v > 0.55:
				return Color(0.22, 0.68, 0.34)
			if v > 0.68 and absf(u - 0.5) < 0.34 and absf(v - 0.78) < 0.10:
				return Color(0.35, 0.82, 0.42)
			return Color(0.16, 0.55, 0.62) if (hx + hy) % 2 == 0 else Color(0.20, 0.62, 0.70)
		3:  # Moon and stars over rooftops
			if v > 0.84:
				return Color(0.30, 0.20, 0.48)
			var moon_d: float = Vector2(u, v).distance_to(Vector2(0.64, 0.30))
			var bite_d: float = Vector2(u, v).distance_to(Vector2(0.74, 0.24))
			if moon_d < 0.24 and bite_d >= 0.20:
				return Color(0.98, 0.92, 0.70)
			if (hx * 7 + hy * 13 + design) % 4 == 0:
				return Color(0.45, 0.55, 0.95)
			return Color(0.10, 0.16, 0.45).lerp(Color(0.20, 0.26, 0.62), v)
		4:  # Sea and sail
			if v < 0.30:
				if Vector2(u, v).distance_to(Vector2(0.78, 0.16)) < 0.15:
					return Color(1.0, 0.82, 0.32)
				return Color(0.98, 0.70, 0.42).lerp(Color(0.65, 0.80, 1.0), u)
			# sail triangle + hull
			if u > 0.40 and u < 0.62 and v > 0.34 and v < 0.66 and u < 0.62 - (v - 0.34) * 0.55:
				return Color(0.98, 0.97, 0.92)
			if v > 0.66 and v < 0.76 and u > 0.34 and u < 0.70:
				return Color(0.72, 0.38, 0.22)
			var wave_band: int = int(floor((v + 0.04 * sin(u * 14.0)) * 9.0))
			return Color(0.10, 0.55, 0.80) if wave_band % 2 == 0 else Color(0.16, 0.68, 0.88)
		_:  # Rose window: radial jewel sectors
			if dist < 0.15:
				return Color(1.0, 0.80, 0.30)
			var ring: int = int(dist * 5.0)
			var sector2: int = int(floor((atan2(v - ctr.y, u - ctr.x) + PI) / (PI / 5.0)))
			var jewels: Array[Color] = [Color(0.88, 0.22, 0.36), Color(0.55, 0.32, 0.92),
				Color(0.16, 0.72, 0.78), Color(0.95, 0.55, 0.22), Color(0.30, 0.45, 0.98)]
			return jewels[(sector2 + ring) % jewels.size()]

# Draw one pane (home index) inside rect. glow: 0 none, 1 right row,
# 2 exactly home. Lead lines, a jewel dot and a ray line pointing away
# from the window centre give the assembled picture its leading.
func _draw_pane(c: Control, rect: Rect2, home: int, glow: int) -> void:
	var base: Color = _pane_color(home)
	var r: Rect2 = rect.grow(-3.0)
	var lead := Color(0.13, 0.10, 0.18)
	if glow == 1:
		var pulse: float = 0.5 + 0.5 * sin(time_alive * 4.2 + float(home))
		c.draw_rect(rect.grow(1.0), Color(1.0, 0.72, 0.30, 0.30 + 0.22 * pulse))
		base = base.lerp(Color(1.0, 0.80, 0.42), 0.30 + 0.14 * pulse)
	elif glow == 2:
		var pulse2: float = 0.5 + 0.5 * sin(time_alive * 5.0 + float(home) * 0.7)
		c.draw_rect(rect.grow(2.0), Color(1.0, 0.84, 0.38, 0.55 + 0.30 * pulse2))
		base = base.lerp(Color(1.0, 0.92, 0.60), 0.38)
	rrect(c, r, 10, base, lead, 5)
	# glass sheen: pale diagonal band
	var sheen := PackedVector2Array([
		r.position + Vector2(r.size.x * 0.08, r.size.y),
		r.position + Vector2(r.size.x * 0.42, 0),
		r.position + Vector2(r.size.x * 0.66, 0),
		r.position + Vector2(r.size.x * 0.32, r.size.y)])
	c.draw_polygon(sheen, PackedColorArray([Color(1, 1, 1, 0.14)]))
	# lead ray from pane centre away from window centre
	var hp: Vector2i = _pos_of(home)
	var home_uv := Vector2((float(hp.x) + 0.5) / float(n), (float(hp.y) + 0.5) / float(n))
	var away: Vector2 = home_uv - Vector2(0.5, 0.44)
	if away.length() > 0.08:
		away = away.normalized()
		var ctr2: Vector2 = r.get_center()
		c.draw_line(ctr2 - away * r.size.x * 0.30, ctr2 + away * r.size.x * 0.30,
			Color(lead, 0.55), 4.0, true)
	# corner leading + jewel dot
	c.draw_line(r.position + Vector2(6, r.size.y * 0.34), r.position + Vector2(r.size.x * 0.34, 6),
		Color(lead, 0.45), 3.5, true)
	c.draw_circle(r.get_center(), maxf(5.0, r.size.x * 0.055), Color(1, 1, 1, 0.55))
	c.draw_arc(r.get_center(), maxf(8.0, r.size.x * 0.09), 0, TAU, 20, Color(lead, 0.5), 2.5, true)
	if glow == 2:
		rrect(c, r.grow(-2.0), 9, Color(0, 0, 0, 0), Color(1.0, 0.86, 0.40), 4)
		var sp: Vector2 = r.position + Vector2(r.size.x - 20.0, 20.0)
		c.draw_polygon(star_points(sp, 13.0, 6.0, time_alive * 1.5),
			PackedColorArray([Color(1.0, 0.90, 0.50)]))
	elif glow == 1:
		rrect(c, r.grow(-2.0), 9, Color(0, 0, 0, 0), Color(1.0, 0.74, 0.34, 0.85), 3)

func draw_game(c: Control) -> void:
	_layout()
	var board_px: float = cell * float(n)
	# goal card under the HUD
	var bar := Rect2(28.0, 108.0, W() - 56.0, 64.0)
	rrect(c, bar, 20, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, DESIGN_NAMES[design], Vector2(300.0, bar.get_center().y - 15.0), 31, accent())
	dtext(c, "%dx%d  •  Moves %d/%d  •  Par %d" % [n, n, moves, move_limit, par],
		Vector2(300.0, bar.get_center().y + 19.0), 25, ink(), false)
	# mini preview of the solved window in the goal card
	var mini_cell: float = 52.0 / float(n)
	var mini_org := Vector2(W() - 118.0, bar.get_center().y - 26.0)
	for i in n * n:
		var p: Vector2i = _pos_of(i)
		var mr := Rect2(mini_org + Vector2(float(p.x) * mini_cell, float(p.y) * mini_cell),
			Vector2(mini_cell, mini_cell))
		if i == n * n - 1:
			c.draw_rect(mr, Color(0.08, 0.06, 0.14))
		else:
			c.draw_rect(mr.grow(-0.7), _pane_color(i))
	rrect(c, Rect2(mini_org - Vector2(4, 4), Vector2(60, 60)), 8, Color(0, 0, 0, 0),
		Color(1, 1, 1, 0.45), 2)
	dtext(c, "goal", mini_org + Vector2(26.0, 76.0), 20, Color(1, 1, 1, 0.75), false)
	# stone arch frame around the window
	var frame := Rect2(origin - Vector2(26, 26), Vector2(board_px + 52, board_px + 52))
	rrect(c, frame, 30, Color(0.24, 0.19, 0.34), Color(0.55, 0.46, 0.72), 3)
	# arch keystone + side pillars
	c.draw_polygon(PackedVector2Array([
		Vector2(W() / 2.0 - 34, frame.position.y - 6), Vector2(W() / 2.0 + 34, frame.position.y - 6),
		Vector2(W() / 2.0 + 20, frame.position.y + 30), Vector2(W() / 2.0 - 20, frame.position.y + 30)]),
		PackedColorArray([Color(0.38, 0.30, 0.54)]))
	c.draw_polygon(star_points(Vector2(W() / 2.0, frame.position.y + 11), 13.0, 6.0),
		PackedColorArray([accent()]))
	for side in [-1.0, 1.0]:
		var px: float = W() / 2.0 + side * (board_px / 2.0 + 26.0)
		rrect(c, Rect2(px - 13, frame.position.y + 26, 26, board_px), 10,
			Color(0.30, 0.24, 0.44), Color(1, 1, 1, 0.18), 2)
		c.draw_circle(Vector2(px, frame.position.y + 18), 15.0, Color(0.42, 0.34, 0.60))
	# dark recess behind the panes (light through the gap)
	rrect(c, Rect2(origin - Vector2(6, 6), Vector2(board_px + 12, board_px + 12)), 16,
		Color(0.07, 0.05, 0.13))
	var anim_to: int = int(anim["to"]) if not anim.is_empty() else -1
	for i in n * n:
		var home: int = int(board[i])
		if home < 0:
			# the gap: faint ghost of the missing pane + moonlight pool
			var gr: Rect2 = _cell_rect(i).grow(-3.0)
			rrect(c, gr, 10, Color(0.10, 0.09, 0.20), Color(1, 1, 1, 0.20), 2)
			if i != n * n - 1:
				c.draw_rect(gr.grow(-8.0), Color(_pane_color(i), 0.20))
			var pulse: float = 0.5 + 0.5 * sin(time_alive * 3.0)
			dtext(c, "GAP", _center(i) + Vector2(0, cell * 0.30), 22, Color(1, 1, 1, 0.75), false)
			c.draw_arc(_center(i), cell * (0.20 + 0.05 * pulse), 0, TAU, 28,
				Color(1.0, 0.92, 0.70, 0.35 + 0.30 * pulse), 3.5, true)
			continue
		if i == anim_to:
			continue
		var glow: int = 2 if home == i else (1 if home / n == i / n else 0)
		_draw_pane(c, _cell_rect(i), home, glow)
		# movable panes get a soft white edge
		if anim.is_empty() and not peeking:
			var pp: Vector2i = _pos_of(i)
			var gp: Vector2i = _pos_of(gap)
			if absi(pp.x - gp.x) + absi(pp.y - gp.y) == 1:
				var a: float = 0.35 + 0.25 * sin(time_alive * 4.0)
				rrect(c, _cell_rect(i).grow(-4.0), 12, Color(1, 1, 1, 0.05),
					Color(1, 1, 1, a), 3)
		if i == hint_cell and hint_timer > 0.0:
			var ha: float = 0.55 + 0.45 * sin(time_alive * 9.0)
			rrect(c, _cell_rect(i).grow(-2.0), 13, Color(accent2(), 0.18),
				Color(accent2(), ha), 6)
	# sliding pane on top, interpolated
	if not anim.is_empty():
		var t: float = clampf(float(anim["t"]), 0.0, 1.0)
		var eased: float = t * t * (3.0 - 2.0 * t)
		var pos: Vector2 = _center(int(anim["from"])).lerp(_center(int(anim["to"])), eased)
		var home2: int = int(anim["home"])
		var to_i: int = int(anim["to"])
		var glow2: int = 2 if home2 == to_i else (1 if home2 / n == to_i / n else 0)
		_draw_pane(c, Rect2(pos - Vector2(cell, cell) / 2.0, Vector2(cell, cell)), home2, glow2)
	# peek overlay: the finished window
	if peeking:
		rrect(c, Rect2(origin - Vector2(6, 6), Vector2(board_px + 12, board_px + 12)), 16,
			Color(0.05, 0.04, 0.10, 0.92))
		for i in n * n:
			if i == n * n - 1:
				rrect(c, _cell_rect(i).grow(-3.0), 10, Color(0.10, 0.09, 0.20),
					Color(1, 1, 1, 0.25), 2)
			else:
				_draw_pane(c, _cell_rect(i), i, 2)
		var tag := Rect2(W() / 2.0 - 190.0, origin.y + board_px - 58.0, 380.0, 48.0)
		rrect(c, tag, 18, Color(0, 0, 0, 0.68), accent(), 2)
		dtext(c, "Finished window — tap to return", tag.get_center(), 25, ink())
	# buttons
	var can_undo: bool = not history.is_empty()
	rrect(c, undo_rect, 24, Color(0.30, 0.24, 0.52) if can_undo else Color(0.24, 0.22, 0.34),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "↩ Undo", undo_rect.get_center(), 34, Color(1, 1, 1, 1.0 if can_undo else 0.55))
	rrect(c, peek_rect, 24, accent2().darkened(0.30) if peeking else Color(0.16, 0.42, 0.48),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "◉ Peek", peek_rect.get_center(), 34, ink())
	var can_hint: bool = hints_left > 0
	rrect(c, hint_rect, 24, Color(0.52, 0.36, 0.14) if can_hint else Color(0.24, 0.22, 0.34),
		Color(1, 1, 1, 0.55), 2)
	dtext(c, "Hint ×%d" % hints_left, hint_rect.get_center(), 34,
		Color(1, 1, 1, 1.0 if can_hint else 0.55))
	# legend + status under the buttons
	var ly: float = undo_rect.position.y + 118.0
	dtext(c, "Warm glow = right row   •   Gold frame = home",
		Vector2(W() / 2.0, ly), 27, Color(1.0, 0.86, 0.58), false)
	dtext(c, "Panes home %d/%d  •  Right row %d/%d" % [_exact_count(), n * n - 1,
		_row_count(), n * n - 1], Vector2(W() / 2.0, ly + 40.0), 26, accent2(), false)
	if move_limit - moves <= 6 and state == ST_PLAYING:
		dtext(c, "%d moves left!" % (move_limit - moves), Vector2(W() / 2.0, ly + 80.0),
			28, Color(1.0, 0.62, 0.55))

func selftest_step(i: int) -> void:
	# Bot: replay the recorded solution one slide every 6 steps, so the
	# panes visibly glow into their rows and home late in the run.
	if i % 6 != 0 or not anim.is_empty() or solution.is_empty():
		return
	peeking = false
	var m: Dictionary = solution[solution.size() - 1]
	_slide(int(m["from"]), int(m["to"]))

# Menu motif (extracted verbatim from core draw_menu_art, "stainedglass" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# arched stone frame with a sunrise in the arch
	c.draw_circle(center + Vector2(0, -58), 86, Color(0.30, 0.24, 0.44))
	rrect(c, Rect2(center + Vector2(-86, -58), Vector2(172, 162)), 14,
		Color(0.30, 0.24, 0.44))
	c.draw_circle(center + Vector2(0, -58), 72, Color(0.35, 0.62, 0.95))
	rrect(c, Rect2(center + Vector2(-72, -58), Vector2(144, 148)), 10,
		Color(0.16, 0.12, 0.28))
	for sg_ray in 7:
		var sg_a := -PI + float(sg_ray) * PI / 6.0
		c.draw_line(center + Vector2(0, -58) + Vector2(cos(sg_a), sin(sg_a)) * 34.0,
			center + Vector2(0, -58) + Vector2(cos(sg_a), sin(sg_a)) * 62.0,
			Color(0.98, 0.62, 0.28), 7.0, true)
	c.draw_circle(center + Vector2(0, -58), 30, accent())
	c.draw_circle(center + Vector2(0, -58), 21, Color(1.0, 0.85, 0.35))
	# 3x3 panes with lead lines; one pane slid out of its gap,
	# one glowing in its correct row, one home with a gold frame
	var sg_cols: Array[Color] = [Color(0.30, 0.62, 0.95), Color(0.95, 0.42, 0.66),
		Color(0.16, 0.72, 0.78), Color(0.98, 0.60, 0.24), Color(1.0, 0.82, 0.32),
		Color(0.55, 0.32, 0.92), Color(0.32, 0.78, 0.40), Color(0.88, 0.22, 0.36),
		accent2()]
	for sg_i in 9:
		var sg_rect := Rect2(center + Vector2(-70 + float(sg_i % 3) * 48.0,
			-44 + float(sg_i / 3) * 46.0), Vector2(44, 42))
		if sg_i == 8:
			rrect(c, sg_rect, 7, Color(0.08, 0.06, 0.16), Color(1, 1, 1, 0.30), 2)
			sg_rect.position += Vector2(20, 14)
		if sg_i == 4:
			c.draw_rect(sg_rect.grow(4.0), Color(1.0, 0.78, 0.36, 0.55))
		rrect(c, sg_rect, 7, sg_cols[sg_i], Color(0.13, 0.10, 0.18), 4)
		c.draw_circle(sg_rect.get_center(), 5, Color(1, 1, 1, 0.55))
		if sg_i == 4:
			rrect(c, sg_rect.grow(-2.0), 6, Color(0, 0, 0, 0),
				Color(1.0, 0.86, 0.40), 4)
			c.draw_polygon(star_points(sg_rect.position + Vector2(36, 8), 11, 5),
				PackedColorArray([Color(1.0, 0.90, 0.50)]))
	# sill + sparkles
	rrect(c, Rect2(center + Vector2(-96, 104), Vector2(192, 18)), 9,
		Color(0.38, 0.30, 0.54), Color(1, 1, 1, 0.35), 2)
	c.draw_polygon(star_points(center + Vector2(-96, -96), 17, 8),
		PackedColorArray([accent()]))
	c.draw_polygon(star_points(center + Vector2(98, -70), 13, 6),
		PackedColorArray([accent2()]))
