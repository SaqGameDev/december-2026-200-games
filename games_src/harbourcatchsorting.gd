# Harbour Catch Sorting — the boats are in and the catch must be sorted
# before the market opens. Fish arrive one by one on the measuring board:
# sort each into its species crate, but only if it reaches the red
# minimum-size line on the ruler. Undersized fish must be thrown back to
# sea — keeping one is a strike and a fine from the harbour inspector,
# while throwing back a legal fish wastes its value. Each fish flops
# impatiently on the board and the market clock is ticking; higher levels
# add species and land fish ever closer to the size line.
extends "res://scripts/core.gd"

# species: 0 cod, 1 mackerel, 2 plaice, 3 haddock, 4 red mullet
const SP_NAMES := ["COD", "MACKEREL", "PLAICE", "HADDOCK", "RED MULLET"]
const SP_MIN := [35.0, 30.0, 27.0, 32.0, 22.0]   # minimum legal length, cm
const SP_VALUE := [60, 45, 50, 55, 70]           # base value when kept
const SP_HEIGHT := [0.30, 0.20, 0.34, 0.27, 0.24]  # body height / length
const PX_PER_CM := 10.2
const STOP_X := 118.0                            # measuring stop (nose here)

var species_count: int = 3
var queue: Array = []        # {sp, len} fish still to sort, current first
var quota: int = 16
var processed: int = 0
var kept: Array = [0, 0, 0, 0, 0]
var thrown: int = 0
var strikes: int = 0
var combo: int = 0
var best_combo: int = 0
var patience: float = 11.0
var patience_total: float = 11.0
var time_left: float = 100.0
var time_total: float = 100.0
var dragging: bool = false
var drag_pos := Vector2.ZERO
var crate_flash: Array = [0.0, 0.0, 0.0, 0.0, 0.0]
var sea_flash: float = 0.0
var board_bad: float = 0.0
var hint_dest: int = -2      # -2 none, -1 sea, >=0 crate index
var hint_t: float = 0.0
var fly: Dictionary = {}     # {sp, len, from, to, t} fish flying to a crate/sea
var msg: String = ""
var msg_t: float = 0.0
var bot_t: int = 0

var sp_cols: Array[Color] = [Color(0.45, 0.58, 0.62), Color(0.16, 0.62, 0.62),
	Color(0.62, 0.52, 0.36), Color(0.62, 0.60, 0.72), Color(0.88, 0.36, 0.32)]

func game_config() -> Dictionary:
	return {
		"title": "Harbour Catch Sorting",
		"subtitle": "Sort the catch. Mind the size line.",
		"howto": "The boats are in! Fish land on the measuring board one by one. Tap the crate that matches the fish — cod, mackerel, plaice and friends — or drag the fish there.\n\nBut check the ruler first: the red line is the minimum legal size for that species. A fish whose tail falls short of the line is undersized and MUST be thrown back to sea. Keeping an undersized fish earns a strike and a fine; throwing back a legal fish wastes good catch. Three strikes and the harbour inspector shuts your stall.\n\nSort the whole quota correctly before the market opens: only a legal fish crated or an undersized fish thrown back counts. A wasted, wrongly kept or escaped fish is replaced and does not count, so do not let a fish flop off the board. Stuck on a close call? HINT lights the right destination for 30 points.",
		"hint": "Undersized fish go back to sea",
		"motif": "harbourcatch",
		"has_levels": true,
		"bg_top": Color(0.051, 0.161, 0.239), "bg_bot": Color(0.031, 0.090, 0.161),
		"accent": Color(1.0, 0.722, 0.302), "accent2": Color(0.251, 0.851, 0.749),
		"panel": Color(0.043, 0.122, 0.188, 0.94),
	}

# ---------------------------------------------------------------- layout
func _board_rect() -> Rect2:
	return Rect2(36, 178, 720.0 - 72, 300)

func _info_rect() -> Rect2:
	return Rect2(36, 492, 720.0 - 72, 56)

func _hint_rect() -> Rect2:
	var r := _info_rect()
	return Rect2(r.end.x - 148, r.position.y + 4, 140, 48)

func _crate_cols() -> int:
	if species_count <= 3:
		return species_count
	return 2 if species_count == 4 else 3

func _crate_rect(i: int) -> Rect2:
	var area := Rect2(36, 562, 720.0 - 72, 390)
	var cols := _crate_cols()
	var rows := int(ceil(float(species_count) / float(cols)))
	var cw := area.size.x / float(cols)
	var ch := area.size.y / float(rows)
	var gx := i % cols
	var gy := i / cols
	# centre a short last row (5 species: 3 + 2)
	var in_row := mini(cols, species_count - gy * cols)
	var xoff := (area.size.x - cw * float(in_row)) / 2.0
	return Rect2(area.position.x + xoff + float(gx) * cw + 7,
		area.position.y + float(gy) * ch + 7, cw - 14, ch - 14)

func _sea_rect() -> Rect2:
	return Rect2(36, 966, 720.0 - 72, 94)

func _fish_center() -> Vector2:
	return Vector2(STOP_X, 330)

func _say(text: String) -> void:
	msg = text
	msg_t = 2.8

# ---------------------------------------------------------------- setup
func reset_game() -> void:
	species_count = mini(3 + (level - 1) / 2, 5)
	quota = mini(14 + level * 2, 28)
	processed = 0
	kept = [0, 0, 0, 0, 0]
	thrown = 0
	strikes = 0
	combo = 0
	best_combo = 0
	dragging = false
	crate_flash = [0.0, 0.0, 0.0, 0.0, 0.0]
	sea_flash = 0.0
	board_bad = 0.0
	hint_dest = -2
	hint_t = 0.0
	fly = {}
	msg = ""
	msg_t = 0.0
	bot_t = 0
	patience_total = clampf(11.5 - float(level) * 0.55, 6.5, 11.0)
	patience = patience_total
	time_total = float(quota) * clampf(6.6 - float(level) * 0.3, 4.4, 6.3)
	time_left = time_total
	# The day's catch. About two in five fish are undersized; the size
	# margin either side of the legal line shrinks as levels rise, so
	# close calls get harder to judge by eye against the ruler.
	queue.clear()
	for k in quota:
		queue.append(_make_fish())

func _make_fish() -> Dictionary:
	var margin_lo := maxf(0.6, 2.4 - float(level) * 0.28)
	var margin_hi := maxf(3.2, 9.0 - float(level) * 0.75)
	var sp := rng.randi_range(0, species_count - 1)
	var undersized := rng.randf() < 0.40
	var margin := rng.randf_range(margin_lo, margin_hi)
	var length := float(SP_MIN[sp]) + (-margin if undersized else margin)
	length = clampf(length, 15.0, 48.0)
	return {"sp": sp, "len": length}

func _current() -> Dictionary:
	return queue[0] if not queue.is_empty() else {}

func _is_legal(fish: Dictionary) -> bool:
	return float(fish["len"]) >= float(SP_MIN[int(fish["sp"])])

# ---------------------------------------------------------------- play
func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if _hint_rect().grow_individual(8, 14, 8, 14).has_point(pos):  # Patch5 D: hit area enlarged, visual unchanged
		_use_hint()
		return
	for i in species_count:
		if _crate_rect(i).grow(4.0).has_point(pos):
			_sort_to(i)
			return
	if _sea_rect().grow(4.0).has_point(pos):
		_sort_to(-1)
		return
	if _board_rect().has_point(pos) and not queue.is_empty():
		dragging = true
		drag_pos = pos
		sfx("tap", 1.2)

func drag(pos: Vector2, _rel: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if dragging:
		drag_pos = pos

func release(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 4 viewport
	if not dragging:
		return
	dragging = false
	for i in species_count:
		if _crate_rect(i).grow(10.0).has_point(pos):
			_sort_to(i)
			return
	if _sea_rect().grow(10.0).has_point(pos):
		_sort_to(-1)

func _sort_to(dest: int) -> void:
	if queue.is_empty() or state != ST_PLAYING:
		return
	var fish: Dictionary = queue[0]
	var sp := int(fish["sp"])
	var legal := _is_legal(fish)
	hint_dest = -2
	hint_t = 0.0
	if dest >= 0 and dest != sp:
		# wrong crate: the fish stays on the board to be re-sorted
		combo = 0
		crate_flash[dest] = -0.6
		add_score(-15, _crate_rect(dest).get_center(), Color(1.0, 0.55, 0.45))
		_say("That crate is for %s!" % SP_NAMES[dest].to_lower())
		sfx("fail", 1.25)
		do_shake(4.0)
		buzz(40)
		return
	queue.pop_front()
	# Patch 12: only a correct decision counts toward the quota.
	# Throwing every fish to sea (or an escape) used to fill the
	# quota and win; a wrong call is replaced by a fresh fish.
	var correct := (dest >= 0 and legal) or (dest < 0 and not legal)
	if correct:
		processed += 1
	else:
		queue.append(_make_fish())
	patience = patience_total
	var from := Vector2(STOP_X + float(fish["len"]) * PX_PER_CM * 0.5, 330)
	if dest >= 0:
		fly = {"sp": sp, "len": float(fish["len"]), "from": from,
			"to": _crate_rect(dest).get_center(), "t": 0.0}
		crate_flash[dest] = 0.6
		if legal:
			kept[sp] += 1
			combo += 1
			best_combo = maxi(best_combo, combo)
			var value := int(SP_VALUE[sp]) \
				+ int((float(fish["len"]) - float(SP_MIN[sp])) * 3.0) \
				+ mini(combo - 1, 10) * 4
			add_score(value, _crate_rect(dest).get_center(), accent())
			burst(_crate_rect(dest).get_center(), sp_cols[sp], 12, 210.0)
			sfx("collect", 0.95 + mini(combo, 10) * 0.04)
			buzz(14)
			if combo > 0 and combo % 8 == 0:
				_say("Combo x%d — the stall is humming!" % combo)
				sfx("success", 1.15)
		else:
			# kept an undersized fish: strike and a fine
			strikes += 1
			combo = 0
			board_bad = 0.8
			add_score(-60, _crate_rect(dest).get_center(),
				Color(1.0, 0.45, 0.40))
			_say("Undersized %s kept — strike %d/3 and a fine!"
				% [SP_NAMES[sp].to_lower(), strikes])
			sfx("fail", 0.9)
			do_shake(9.0)
			buzz(80)
	else:
		fly = {"sp": sp, "len": float(fish["len"]), "from": from,
			"to": _sea_rect().get_center(), "t": 0.0}
		sea_flash = 0.6
		thrown += 1
		if legal:
			combo = 0
			popup(_sea_rect().get_center(), "LOST", Color(1.0, 0.72, 0.55))
			_say("That %s was legal — good catch wasted."
				% SP_NAMES[sp].to_lower())
			sfx("fail", 1.1)
			buzz(45)
		else:
			combo += 1
			best_combo = maxi(best_combo, combo)
			add_score(30 + mini(combo - 1, 10) * 3,
				_sea_rect().get_center(), accent2())
			burst(_sea_rect().get_center(), accent2(), 16, 240.0)
			sfx("pop", 1.05 + mini(combo, 10) * 0.04)
			buzz(14)
			if combo > 0 and combo % 8 == 0:
				_say("Combo x%d — back they go, to grow!" % combo)
				sfx("success", 1.15)
	_check_end()

func _check_end() -> void:
	if state != ST_PLAYING:
		return
	if strikes >= 3:
		game_over(false, "Three strikes — the inspector shuts your stall. Sorted %d of %d."
			% [processed, quota])
	elif processed >= quota:
		var bonus := int(time_left) * 4 + (3 - strikes) * 100 + best_combo * 5
		add_score(bonus)
		game_over(true, "Quota sorted with %ds to spare, best combo x%d. Bonus +%d."
			% [int(time_left), best_combo, bonus])

func _use_hint() -> void:
	if queue.is_empty() or state != ST_PLAYING:
		return
	var fish: Dictionary = queue[0]
	hint_dest = int(fish["sp"]) if _is_legal(fish) else -1
	hint_t = 2.5
	add_score(-30, Vector2(_hint_rect().get_center().x,
		_info_rect().position.y - 34), accent2())
	sfx("select", 1.3)
	_say("It reaches the line — crate it." if hint_dest >= 0
		else "Short of the line — throw it back.")

func tick_game(delta: float) -> void:
	if msg_t > 0.0:
		msg_t -= delta
	hint_t = maxf(0.0, hint_t - delta)
	sea_flash = maxf(0.0, sea_flash - delta)
	board_bad = maxf(0.0, board_bad - delta)
	for i in crate_flash.size():
		var f := float(crate_flash[i])
		crate_flash[i] = move_toward(f, 0.0, delta)
	if not fly.is_empty():
		fly["t"] = float(fly["t"]) + delta * 3.4
		if float(fly["t"]) >= 1.0:
			fly = {}
	if state != ST_PLAYING:
		return
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		sfx("gameover", 0.9)
		game_over(false, "The market opened with %d fish unsorted." % queue.size())
		return
	if not queue.is_empty():
		patience -= delta
		if patience <= 0.0:
			# the fish flops off the board and escapes
			var fish: Dictionary = queue.pop_front()
			queue.append(_make_fish())  # escaped: replaced, not counted
			combo = 0
			patience = patience_total
			popup(Vector2(720.0 / 2.0, 252), "ESCAPED!",
				Color(1.0, 0.72, 0.55))
			_say("The %s flopped away!" % SP_NAMES[int(fish["sp"])].to_lower())
			sfx("bounce", 0.8)
			buzz(50)
			_check_end()

func hud_text() -> String:
	return "Lv%d %d/%d ✕%d/3" % [level, processed, quota, strikes]

# ---------------------------------------------------------------- drawing
func _draw_fish(c: Control, sp: int, nose: Vector2, length_px: float,
		wiggle: float) -> void:
	var hgt := length_px * float(SP_HEIGHT[sp])
	length_px *= 0.87  # body; the tail fin reaches the measured length
	var base := sp_cols[sp]
	var dark := base.darkened(0.35)
	var lite := base.lightened(0.30)
	# body profile: nose at left, tail at right, wiggle grows to the tail
	var top := PackedVector2Array()
	var bot := PackedVector2Array()
	for k in 13:
		var f := float(k) / 12.0
		var prof := sin(PI * clampf(f * 1.12, 0.0, 1.0))
		prof = pow(prof, 0.65)
		if sp == 2:
			prof = pow(sin(PI * clampf(f * 1.05, 0.0, 1.0)), 0.45)
		var wob := sin(time_alive * 7.0 + f * 4.0) * wiggle * f
		top.append(nose + Vector2(f * length_px, -hgt * 0.5 * prof + wob))
		bot.append(nose + Vector2(f * length_px, hgt * 0.5 * prof + wob))
	var body := top.duplicate()
	for k in range(bot.size() - 2, 0, -1):
		body.append(bot[k])
	# tail fin
	var tail := nose + Vector2(length_px, sin(time_alive * 7.0 + 4.0) * wiggle)
	var fork := 0.16 if sp == 1 else 0.07
	c.draw_polygon(PackedVector2Array([tail + Vector2(-length_px * 0.04, -hgt * 0.16),
		tail + Vector2(length_px * 0.15, -hgt * (0.42 + fork)),
		tail + Vector2(length_px * (0.15 - fork), 0),
		tail + Vector2(length_px * 0.15, hgt * (0.42 + fork)),
		tail + Vector2(-length_px * 0.04, hgt * 0.16)]),
		PackedColorArray([dark]))
	# dorsal fin
	c.draw_polygon(PackedVector2Array([
		nose + Vector2(length_px * 0.38, -hgt * 0.42),
		nose + Vector2(length_px * 0.52, -hgt * 0.72),
		nose + Vector2(length_px * 0.68, -hgt * 0.36)]),
		PackedColorArray([dark]))
	c.draw_polygon(body, PackedColorArray([base]))
	# pale belly
	var belly := PackedVector2Array()
	for k in range(1, 12):
		var f2 := float(k) / 12.0
		var prof2 := pow(sin(PI * clampf(f2 * 1.12, 0.0, 1.0)), 0.65)
		belly.append(nose + Vector2(f2 * length_px,
			hgt * (0.5 * prof2 - 0.16 * prof2)))
	for k in range(11, 0, -1):
		var f3 := float(k) / 12.0
		var prof3 := pow(sin(PI * clampf(f3 * 1.12, 0.0, 1.0)), 0.65)
		belly.append(nose + Vector2(f3 * length_px, hgt * 0.5 * prof3))
	c.draw_polygon(belly, PackedColorArray([lite.lightened(0.25)]))
	# species marks
	match sp:
		0:  # cod: pale lateral line, chin barbel
			c.draw_line(nose + Vector2(length_px * 0.10, -hgt * 0.05),
				nose + Vector2(length_px * 0.94, -hgt * 0.02),
				Color(0.92, 0.94, 0.88, 0.85), maxf(2.5, hgt * 0.05), true)
			c.draw_line(nose + Vector2(length_px * 0.06, hgt * 0.34),
				nose + Vector2(length_px * 0.10, hgt * 0.62), dark, 4.0, true)
		1:  # mackerel: dark wavy stripes over the back
			for k in 6:
				var sx := length_px * (0.22 + float(k) * 0.12)
				var pts := PackedVector2Array()
				for s in 5:
					var fy := -0.44 + float(s) * 0.20
					pts.append(nose + Vector2(sx + sin(float(s) * 1.6) * length_px * 0.02,
						hgt * fy))
				c.draw_polyline(pts, Color(0.05, 0.24, 0.30, 0.9),
					maxf(3.0, hgt * 0.07), true)
		2:  # plaice: orange spots on a flat oval
			for off in [Vector2(0.30, -0.22), Vector2(0.48, 0.10),
					Vector2(0.62, -0.26), Vector2(0.74, 0.16),
					Vector2(0.40, 0.30), Vector2(0.84, -0.08)]:
				var o: Vector2 = off
				c.draw_circle(nose + Vector2(o.x * length_px, o.y * hgt),
					hgt * 0.11, Color(0.95, 0.52, 0.20))
		3:  # haddock: black thumbprint behind the gill, dark line
			c.draw_circle(nose + Vector2(length_px * 0.30, -hgt * 0.08),
				hgt * 0.17, Color(0.16, 0.14, 0.22, 0.92))
			c.draw_line(nose + Vector2(length_px * 0.10, hgt * 0.02),
				nose + Vector2(length_px * 0.94, hgt * 0.02),
				Color(0.20, 0.18, 0.28, 0.8), maxf(2.5, hgt * 0.05), true)
		4:  # red mullet: golden stripes, twin chin barbels
			for fy in [-0.18, 0.02, 0.22]:
				c.draw_line(nose + Vector2(length_px * 0.14, hgt * fy),
					nose + Vector2(length_px * 0.92, hgt * fy),
					Color(1.0, 0.80, 0.38, 0.9), maxf(2.5, hgt * 0.055), true)
			c.draw_line(nose + Vector2(length_px * 0.05, hgt * 0.32),
				nose + Vector2(length_px * 0.14, hgt * 0.66), dark, 4.0, true)
			c.draw_line(nose + Vector2(length_px * 0.09, hgt * 0.36),
				nose + Vector2(length_px * 0.20, hgt * 0.64), dark, 4.0, true)
	# pectoral fin, gill curve, eye
	c.draw_polygon(PackedVector2Array([
		nose + Vector2(length_px * 0.26, hgt * 0.10),
		nose + Vector2(length_px * 0.40, hgt * 0.46),
		nose + Vector2(length_px * 0.44, hgt * 0.08)]),
		PackedColorArray([dark]))
	c.draw_arc(nose + Vector2(length_px * 0.20, 0), hgt * 0.34,
		-PI * 0.42, PI * 0.42, 18, dark, maxf(2.5, hgt * 0.045), true)
	var eye := nose + Vector2(length_px * 0.11, -hgt * 0.16)
	c.draw_circle(eye, maxf(4.0, hgt * 0.10), Color.WHITE)
	c.draw_circle(eye, maxf(2.2, hgt * 0.055), Color(0.06, 0.10, 0.14))
	c.draw_circle(eye + Vector2(-hgt * 0.03, -hgt * 0.03),
		maxf(1.2, hgt * 0.025), Color.WHITE)

func _draw_board(c: Control) -> void:
	var rect := _board_rect()
	# wooden measuring board
	rrect(c, rect, 20, Color(0.55, 0.42, 0.28), Color(0.34, 0.25, 0.15), 4)
	for k in 4:
		var y := rect.position.y + 56.0 + float(k) * 62.0
		c.draw_line(Vector2(rect.position.x + 14, y),
			Vector2(rect.end.x - 14, y), Color(0.44, 0.33, 0.21, 0.8), 3.0, true)
	rrect(c, Rect2(rect.position + Vector2(10, 10),
		Vector2(rect.size.x - 20, rect.size.y - 86)), 14,
		Color(0.66, 0.52, 0.36))
	# measuring stop the nose rests against
	rrect(c, Rect2(STOP_X - 22, rect.position.y + 44, 20, 190), 8,
		Color(0.38, 0.28, 0.17), Color(0.24, 0.17, 0.10), 3)
	# ruler strip along the bottom of the board
	var ruler := Rect2(STOP_X - 26, rect.end.y - 62, 52.0 * PX_PER_CM + 26, 48)
	rrect(c, ruler, 10, Color(0.96, 0.92, 0.80), Color(0.55, 0.46, 0.30), 3)
	var fish := _current()
	var min_cm := float(SP_MIN[int(fish["sp"])]) if not fish.is_empty() else 30.0
	var line_x := STOP_X + min_cm * PX_PER_CM
	# undersized zone tinted red on the ruler, legal zone green
	c.draw_rect(Rect2(ruler.position + Vector2(26, 4),
		Vector2(min_cm * PX_PER_CM, ruler.size.y - 8)),
		Color(0.92, 0.36, 0.30, 0.30))
	c.draw_rect(Rect2(Vector2(line_x, ruler.position.y + 4),
		Vector2(ruler.end.x - line_x - 4, ruler.size.y - 8)),
		Color(0.30, 0.80, 0.42, 0.30))
	for cm in range(0, 51, 5):
		var x := STOP_X + float(cm) * PX_PER_CM
		c.draw_line(Vector2(x, ruler.position.y + 4),
			Vector2(x, ruler.position.y + 20), Color(0.30, 0.26, 0.18), 3.0, true)
		dtext(c, str(cm), Vector2(x, ruler.position.y + 36), 22,
			Color(0.22, 0.18, 0.12))
	# red minimum-size line rising through the fish
	if not fish.is_empty():
		var yy := rect.position.y + 40.0
		while yy < ruler.position.y:
			c.draw_line(Vector2(line_x, yy), Vector2(line_x, yy + 16),
				Color(0.95, 0.25, 0.22), 5.0, true)
			yy += 26.0
		var pill := Rect2(line_x - 86, rect.position.y + 8, 172, 38)
		var pill_max := rect.end.x - (356.0 if queue.size() > 1 else 180.0)
		pill.position.x = clampf(pill.position.x, rect.position.x + 8,
			pill_max)
		rrect(c, pill, 19, Color(0.72, 0.16, 0.14, 0.96),
			Color(1, 1, 1, 0.65), 2)
		dtext(c, "MIN %dcm" % int(min_cm), pill.get_center(), 27, Color.WHITE)
	# next fish waiting in the net, top-right of the board
	if queue.size() > 1:
		rrect(c, Rect2(rect.end.x - 164, rect.position.y + 9, 92, 34), 16,
			Color(0.04, 0.10, 0.16, 0.88))
		dtext(c, "NEXT", Vector2(rect.end.x - 118, rect.position.y + 26), 24,
			Color(1, 1, 1, 0.97))
		for k in mini(2, queue.size() - 1):
			var nf: Dictionary = queue[k + 1]
			var np := Vector2(rect.end.x - 196 + float(k) * 96.0,
				rect.position.y + 58)
			c.draw_arc(np + Vector2(34, 0), 40.0, 0, TAU, 28,
				Color(1, 1, 1, 0.45), 3.0, true)
			_draw_fish(c, int(nf["sp"]), np, 68.0, 1.5)
	# the fish itself (or the drag ghost)
	if not fish.is_empty():
		var len_px := float(fish["len"]) * PX_PER_CM
		if dragging:
			_draw_fish(c, int(fish["sp"]),
				drag_pos - Vector2(len_px * 0.5, 30), len_px, 5.0)
		else:
			var flop := sin(time_alive * 5.2) * 3.0
			_draw_fish(c, int(fish["sp"]),
				Vector2(STOP_X, 330 + flop), len_px, 4.0)
			# tail marker so the size judgement reads clearly
			var tail_x := STOP_X + len_px
			c.draw_line(Vector2(tail_x, 262), Vector2(tail_x, 398),
				Color(1, 1, 1, 0.55), 3.0, true)
	if board_bad > 0.0:
		rrect(c, rect, 20, Color(0.95, 0.25, 0.20, board_bad * 0.40))

func _draw_info(c: Control) -> void:
	var rect := _info_rect()
	rrect(c, rect, 16, Color(0, 0, 0, 0.32), Color(1, 1, 1, 0.20), 2)
	var kept_total := 0
	for k in kept:
		kept_total += int(k)
	dtext(c, "Kept %d • Back %d • x%d" % [kept_total, thrown, combo],
		Vector2(rect.position.x + 138, rect.get_center().y), 23, Color.WHITE)
	# patience bar for the current fish
	var bar := Rect2(rect.position.x + 272, rect.position.y + 14, 150, 28)
	rrect(c, bar, 14, Color(0, 0, 0, 0.40))
	var frac := clampf(patience / maxf(patience_total, 0.1), 0.0, 1.0)
	if frac > 0.02:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)),
			14, accent2() if patience > 3.0 else Color(0.98, 0.42, 0.36))
	rrect(c, Rect2(bar.get_center() - Vector2(42, 12), Vector2(84, 24)),
		12, Color(0.99, 0.95, 0.86, 0.94))
	dtext(c, "flop!", bar.get_center(), 22, Color(0.05, 0.16, 0.20))
	var hr := _hint_rect()
	rrect(c, hr, 16, Color(0.72, 0.52, 0.14), Color(1, 1, 1, 0.55), 3)
	dtext(c, "HINT −30", hr.get_center(), 26, Color.WHITE)

func _draw_crate(c: Control, i: int) -> void:
	var rect := _crate_rect(i)
	var flash := float(crate_flash[i])
	# crate body with slats
	rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 16,
		Color(0, 0, 0, 0.30))
	rrect(c, rect, 16, Color(0.60, 0.44, 0.27), Color(0.38, 0.27, 0.15), 4)
	rrect(c, Rect2(rect.position + Vector2(10, 10),
		Vector2(rect.size.x - 20, rect.size.y - 20)), 12,
		Color(0.70, 0.54, 0.35))
	for k in 3:
		var y := rect.position.y + rect.size.y * (0.34 + float(k) * 0.24)
		c.draw_line(Vector2(rect.position.x + 14, y),
			Vector2(rect.end.x - 14, y), Color(0.50, 0.37, 0.22, 0.85), 5.0, true)
	# ice bed
	c.draw_polygon(PackedVector2Array([
		rect.position + Vector2(16, rect.size.y - 44),
		rect.position + Vector2(rect.size.x * 0.35, rect.size.y - 62),
		rect.position + Vector2(rect.size.x * 0.65, rect.size.y - 48),
		rect.position + Vector2(rect.size.x - 16, rect.size.y - 60),
		rect.position + Vector2(rect.size.x - 16, rect.size.y - 14),
		rect.position + Vector2(16, rect.size.y - 14)]),
		PackedColorArray([Color(0.88, 0.95, 1.0, 0.92)]))
	# species fish on the crate, kept fish peeking over the ice
	var mini_len := minf(rect.size.x * 0.62, 190.0)
	_draw_fish(c, i, Vector2(rect.get_center().x - mini_len * 0.5,
		rect.position.y + rect.size.y * 0.52), mini_len, 2.0)
	for k in mini(int(kept[i]), 3):
		_draw_fish(c, i, Vector2(rect.position.x + 18 + float(k) * 48.0,
			rect.end.y - 46), 64.0, 1.0)
	# label pill with name, minimum size and count (two lines so it
	# fits a narrow crate)
	var pill_w := rect.size.x - 20
	var pill := Rect2(rect.get_center().x - pill_w / 2.0,
		rect.position.y + 10, pill_w, 66)
	rrect(c, pill, 20, sp_cols[i].darkened(0.30), Color(1, 1, 1, 0.60), 2)
	dtext(c, SP_NAMES[i], pill.get_center() + Vector2(0, -15), 27,
		Color.WHITE)
	dtext(c, "min %dcm  ×%d" % [int(SP_MIN[i]), int(kept[i])],
		pill.get_center() + Vector2(0, 17), 23, Color(1, 1, 1, 0.92))
	if flash > 0.0:
		rrect(c, rect, 16, Color(0.50, 1.0, 0.58, flash * 0.55))
	elif flash < 0.0:
		rrect(c, rect, 16, Color(0.95, 0.25, 0.20, -flash * 0.55))
		dtext(c, "✕", rect.get_center(), 54, Color.WHITE)
	if hint_t > 0.0 and hint_dest == i:
		var pulse := 6.0 + sin(time_alive * 7.0) * 3.0
		rrect(c, rect.grow(pulse), 20, Color(0, 0, 0, 0),
			Color(1.0, 0.86, 0.40, 0.95), 6)

func _draw_sea(c: Control) -> void:
	var rect := _sea_rect()
	rrect(c, Rect2(rect.position + Vector2(0, 6), rect.size), 20,
		Color(0, 0, 0, 0.30))
	rrect(c, rect, 20, Color(0.08, 0.42, 0.58), Color(0.45, 0.85, 0.95, 0.8), 3)
	for row in 2:
		for k in 9:
			var wx := rect.position.x + 44.0 + float(k) * 74.0 \
				+ sin(time_alive * 2.2 + float(k + row * 3)) * 8.0
			var wy := rect.position.y + 30.0 + float(row) * 36.0
			c.draw_arc(Vector2(wx, wy), 22.0, PI * 1.08, PI * 1.92, 16,
				Color(1, 1, 1, 0.55), 4.0, true)
	var pill := Rect2(rect.get_center() + Vector2(-210, -24), Vector2(420, 48))
	rrect(c, pill, 24, Color(0.04, 0.24, 0.36, 0.94), Color(1, 1, 1, 0.55), 2)
	dtext(c, "THROW BACK TO SEA  ×%d" % thrown, pill.get_center(), 29,
		Color.WHITE)
	if sea_flash > 0.0:
		rrect(c, rect, 20, Color(0.45, 0.95, 1.0, sea_flash * 0.45))
	if hint_t > 0.0 and hint_dest == -1:
		var pulse := 6.0 + sin(time_alive * 7.0) * 3.0
		rrect(c, rect.grow(pulse), 24, Color(0, 0, 0, 0),
			Color(1.0, 0.86, 0.40, 0.95), 6)

# Patch Pass 4 viewport: fixed 720x1280 scene centred on tall/tablet
# screens. draw_game draws at +_scene_off(), press/drag/release
# subtract it, and burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where ox() == oy() == 0.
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
	var w := 720.0
	dtext(c, "Sort the catch before the market opens", Vector2(w / 2, 112), 26,
		Color.WHITE, false)
	# market clock bar
	var bar := Rect2(40, 130, w - 80, 34)
	rrect(c, bar, 17, Color(0, 0, 0, 0.35))
	var frac := clampf(time_left / maxf(time_total, 1.0), 0.0, 1.0)
	if frac > 0.01:
		rrect(c, Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)),
			17, accent() if time_left > 20.0 else Color(0.98, 0.42, 0.36))
	dtext(c, "Market opens in %d:%02d" % [int(time_left) / 60,
		int(time_left) % 60], bar.get_center(), 27, Color.WHITE)
	_draw_board(c)
	_draw_info(c)
	for i in species_count:
		_draw_crate(c, i)
	_draw_sea(c)
	# fish flying to its destination
	if not fly.is_empty():
		var t := clampf(float(fly["t"]), 0.0, 1.0)
		var p: Vector2 = (fly["from"] as Vector2).lerp(fly["to"], t)
		p.y -= sin(t * PI) * 140.0
		var fl := float(fly["len"]) * PX_PER_CM * (0.60 - t * 0.26)
		_draw_fish(c, int(fly["sp"]), p - Vector2(fl * 0.5, 0), fl, 6.0)
	# message / hint line
	var line := msg if msg_t > 0.0 else \
		("Combo x%d — keep sorting!" % combo if combo >= 3
		else "Tail short of the red line? Throw it back")
	var pill_w := 600.0
	rrect(c, Rect2(w / 2.0 - pill_w / 2.0, 1078, pill_w, 52), 26,
		Color(0, 0, 0, 0.42))
	dtext(c, line, Vector2(w / 2.0, 1104), 25,
		Color(1.0, 0.78, 0.62) if msg_t > 0.0 else Color.WHITE, msg_t > 0.0)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	bot_t += 1
	# Competent sorter: legal fish to their crate, undersized back to sea.
	# Paced at one fish per 14 steps — the level-1 quota of 16 takes about
	# 224 steps, so screenshots catch a half-sorted stall and a pause
	# screen, while the full self-test still finishes the quota.
	if bot_t % 14 != 0 or queue.is_empty():
		return
	var fish: Dictionary = queue[0]
	if _is_legal(fish):
		press(_scene_off() + (_crate_rect(int(fish["sp"])).get_center()))
	else:
		press(_scene_off() + (_sea_rect().get_center()))

# Menu motif (extracted verbatim from core draw_menu_art, "harbourcatch" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# measuring board with a mackerel against the red size
	# line, species crates below and the sea at the foot
	var hcs_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, hcs_panel, 30, Color(0.62, 0.82, 0.88))
	c.draw_circle(center + Vector2(142, -112), 30.0,
		Color(1.0, 0.86, 0.52))
	for hcs_g in 2:
		var hcs_gx: float = -140.0 + float(hcs_g) * 74.0
		var hcs_gy: float = -122.0 \
			+ sin(time_alive * 1.8 + float(hcs_g) * 2.0) * 4.0
		c.draw_arc(center + Vector2(hcs_gx - 12, hcs_gy), 13.0,
			PI * 1.15, PI * 1.85, 12, Color(1, 1, 1, 0.9), 3.5, true)
		c.draw_arc(center + Vector2(hcs_gx + 12, hcs_gy), 13.0,
			PI * 1.15, PI * 1.85, 12, Color(1, 1, 1, 0.9), 3.5, true)
	var hcs_board := Rect2(center + Vector2(-172, -92),
		Vector2(344, 132))
	rrect(c, hcs_board, 16, Color(0.62, 0.48, 0.32),
		Color(0.38, 0.28, 0.17), 4)
	rrect(c, Rect2(hcs_board.position + Vector2(8, 8),
		Vector2(328, 82)), 12, Color(0.72, 0.58, 0.40))
	rrect(c, Rect2(center + Vector2(-152, -82), Vector2(14, 76)),
		6, Color(0.40, 0.30, 0.18))
	# the fish, nose to the stop, tail past the line
	var hcs_nose: Vector2 = center + Vector2(-136, -44)
	var hcs_flop: float = sin(time_alive * 5.0) * 3.0
	var hcs_pts := PackedVector2Array()
	for hcs_k in 17:
		var hcs_a := float(hcs_k) / 16.0 * TAU
		hcs_pts.append(hcs_nose + Vector2(104.0 + cos(hcs_a) * 104.0,
			sin(hcs_a) * 34.0 + hcs_flop))
	c.draw_polygon(PackedVector2Array([
		hcs_nose + Vector2(196, hcs_flop),
		hcs_nose + Vector2(240, -34 + hcs_flop),
		hcs_nose + Vector2(228, hcs_flop),
		hcs_nose + Vector2(240, 34 + hcs_flop)]),
		PackedColorArray([Color(0.10, 0.42, 0.44)]))
	c.draw_polygon(hcs_pts,
		PackedColorArray([Color(0.16, 0.62, 0.62)]))
	for hcs_k in 5:
		var hcs_sx: float = 62.0 + float(hcs_k) * 30.0
		c.draw_line(hcs_nose + Vector2(hcs_sx, -26 + hcs_flop),
			hcs_nose + Vector2(hcs_sx + 10, 8 + hcs_flop),
			Color(0.05, 0.24, 0.30), 6.0, true)
	c.draw_circle(hcs_nose + Vector2(24, -10 + hcs_flop), 8.0,
		Color.WHITE)
	c.draw_circle(hcs_nose + Vector2(24, -10 + hcs_flop), 4.0,
		Color(0.06, 0.10, 0.14))
	# red minimum-size line and ruler
	var hcs_line_x: float = center.x + 52.0
	var hcs_yy: float = center.y - 84.0
	while hcs_yy < center.y + 6.0:
		c.draw_line(Vector2(hcs_line_x, hcs_yy),
			Vector2(hcs_line_x, hcs_yy + 12),
			Color(0.95, 0.25, 0.22), 5.0, true)
		hcs_yy += 20.0
	var hcs_pill := Rect2(hcs_line_x - 62, center.y - 118, 124, 34)
	rrect(c, hcs_pill, 17, Color(0.72, 0.16, 0.14),
		Color(1, 1, 1, 0.7), 2)
	dtext(c, "MIN 30cm", hcs_pill.get_center(), 23, Color.WHITE)
	var hcs_ruler := Rect2(center + Vector2(-152, 6),
		Vector2(324, 26))
	rrect(c, hcs_ruler, 8, Color(0.96, 0.92, 0.80),
		Color(0.55, 0.46, 0.30), 3)
	c.draw_rect(Rect2(hcs_line_x, hcs_ruler.position.y + 3,
		hcs_ruler.end.x - hcs_line_x - 3, 20),
		Color(0.30, 0.80, 0.42, 0.45))
	for hcs_k in 11:
		var hcs_tx: float = hcs_ruler.position.x + 16.0 \
			+ float(hcs_k) * 30.0
		c.draw_line(Vector2(hcs_tx, hcs_ruler.position.y + 3),
			Vector2(hcs_tx, hcs_ruler.position.y + 14),
			Color(0.30, 0.26, 0.18), 3.0, true)
	# two species crates on the quay
	for hcs_side in 2:
		var hcs_crate := Rect2(center + Vector2(
			-172.0 + float(hcs_side) * 178.0, 52), Vector2(166, 72))
		rrect(c, hcs_crate, 12, Color(0.60, 0.44, 0.27),
			Color(0.38, 0.27, 0.15), 4)
		rrect(c, Rect2(hcs_crate.position + Vector2(8, 8),
			Vector2(150, 56)), 9, Color(0.70, 0.54, 0.35))
		for hcs_k in 2:
			var hcs_sy: float = hcs_crate.position.y + 28.0 \
				+ float(hcs_k) * 22.0
			c.draw_line(Vector2(hcs_crate.position.x + 12, hcs_sy),
				Vector2(hcs_crate.end.x - 12, hcs_sy),
				Color(0.50, 0.37, 0.22), 5.0, true)
		var hcs_mini: Vector2 = hcs_crate.get_center() \
			+ Vector2(-52, -6)
		var hcs_mpts := PackedVector2Array()
		for hcs_k in 13:
			var hcs_ma := float(hcs_k) / 12.0 * TAU
			hcs_mpts.append(hcs_mini + Vector2(
				46.0 + cos(hcs_ma) * 46.0, sin(hcs_ma) * 15.0))
		c.draw_polygon(hcs_mpts, PackedColorArray([
			Color(0.45, 0.58, 0.62) if hcs_side == 0
			else Color(0.88, 0.36, 0.32)]))
		c.draw_polygon(PackedVector2Array([
			hcs_mini + Vector2(86, 0),
			hcs_mini + Vector2(108, -14),
			hcs_mini + Vector2(108, 14)]),
			PackedColorArray([Color(0.30, 0.38, 0.42)
				if hcs_side == 0 else Color(0.62, 0.24, 0.22)]))
	# sea along the foot of the panel
	c.draw_rect(Rect2(center + Vector2(-196, 128), Vector2(392, 24)),
		Color(0.08, 0.42, 0.58))
	for hcs_k in 6:
		var hcs_wx: float = -160.0 + float(hcs_k) * 64.0 \
			+ sin(time_alive * 2.2 + float(hcs_k)) * 6.0
		c.draw_arc(center + Vector2(hcs_wx, 140), 20.0,
			PI * 1.08, PI * 1.92, 14, Color(1, 1, 1, 0.7), 4.0, true)
	rrect(c, hcs_panel, 30, Color(0, 0, 0, 0),
		Color(0.05, 0.20, 0.28), 8)
