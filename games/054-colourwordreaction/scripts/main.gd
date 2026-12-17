# Colour Word Reaction — Stroop reaction game. Twist: tap the INK
# colour, not the word. A big colour word is printed in mismatched ink
# (RED written in blue) and you must tap the button matching the ink
# before the timer bar empties. Rounds speed up as your streak and level
# rise; wrong taps and timeouts cost a heart. Buttons also carry a
# distinct shape and label, so the game stays playable colourblind.
# Distinct from Traffic Light Reaction (#28): no waiting/fakes — every
# round is an active read-and-tap decision against a shrinking timer.
extends "res://scripts/core.gd"

const PH_WORD := 0      # word shown, timer running
const PH_RESULT := 1    # brief correct / wrong feedback

# name, ink colour, shape id (0 circle, 1 square, 2 triangle, 3 star)
const COLOUR_NAMES: Array = ["RED", "BLUE", "GREEN", "YELLOW"]
const COLOUR_INKS: Array = [
	Color(1.0, 0.28, 0.34), Color(0.25, 0.66, 0.96),
	Color(0.18, 0.84, 0.45), Color(1.0, 0.83, 0.16),
]

var phase: int = PH_WORD
var phase_t: float = 0.0
var word_idx: int = 0        # what the word SAYS
var ink_idx: int = 1         # what colour it is PRINTED in (the answer)
var button_order: Array = [0, 1, 2, 3]  # colour idx per button slot
var time_limit: float = 2.45
var time_left: float = 2.45
var round_no: int = 0
var rounds_max: int = 18
var correct: int = 0
var lives: int = 3
var streak: int = 0
var best_streak: int = 0
var target_score: int = 1500
var last_pick: int = -1      # button slot tapped, -1 = timeout / none
var last_correct: bool = false
var result_text: String = ""
var flash_t: float = 0.0
var flash_col: Color = Color(1, 1, 1, 0)
var popup_flip: bool = false
var bot_wait: float = 0.0
var bot_round: int = -1

func game_config() -> Dictionary:
	return {
		"title": "Colour Word Reaction",
		"subtitle": "Tap the ink colour — not the word!",
		"howto": "A colour word appears printed in the WRONG ink — RED written in blue, GREEN written in yellow. Tap the button that matches the INK colour, never what the word says.\n\nThe timer bar shrinks every round, and faster as your streak grows. Quick correct taps score more; a wrong tap or an empty timer costs a heart. Reach the score target before your hearts or rounds run out.\n\nEvery button also has its own shape and label to help you find it fast. Occasional honest words match their ink — stay sharp.",
		"hint": "Tap the INK colour, not the word!",
		"motif": "colourword",
		"has_levels": true,
		"bg_top": Color(0.078, 0.086, 0.161), "bg_bot": Color(0.137, 0.110, 0.227),
		"accent": Color(1.0, 0.28, 0.34), "accent2": Color(0.25, 0.66, 0.96),
		"panel": Color(0.09, 0.10, 0.20, 0.94),
	}

func reset_game() -> void:
	# Patch Pass 8: cap target growth — rounds cap at 24 and max score is
	# ~6030, so the old unbounded target was unwinnable from level 12.
	target_score = 1500 + mini(level - 1, 5) * 450
	rounds_max = 18 + mini(level, 6)
	round_no = 0
	correct = 0
	lives = 3
	streak = 0
	best_streak = 0
	flash_t = 0.0
	popup_flip = false
	bot_round = -1
	_next_round()

func _round_limit() -> float:
	# Shrinks every round, with level, and a little with your streak.
	var base: float = 2.45 - float(level - 1) * 0.16
	var limit: float = base - float(round_no - 1) * 0.06 - float(mini(streak, 8)) * 0.02
	return clampf(limit, 0.82, 2.45)

func _next_round() -> void:
	round_no += 1
	var prev_word: int = word_idx
	var prev_ink: int = ink_idx
	# ~18% honest (congruent) words; otherwise word and ink always differ.
	# Avoid repeating the exact same pairing twice in a row.
	for attempt in 8:
		word_idx = rng.randi() % 4
		if rng.randf() < 0.18:
			ink_idx = word_idx
		else:
			ink_idx = rng.randi() % 4
			if ink_idx == word_idx:
				ink_idx = (ink_idx + 1 + rng.randi() % 3) % 4
		if word_idx != prev_word or ink_idx != prev_ink or round_no <= 1:
			break
	# shuffle button positions so position memory does not help
	button_order = [0, 1, 2, 3]
	for i in range(3, 0, -1):
		var j: int = rng.randi() % (i + 1)
		var tmp: int = int(button_order[i])
		button_order[i] = button_order[j]
		button_order[j] = tmp
	time_limit = _round_limit()
	time_left = time_limit
	phase = PH_WORD
	last_pick = -1
	result_text = ""
	sfx("tap", 1.15)

func _button_rect(slot: int) -> Rect2:
	var margin: float = 36.0
	var gap: float = 20.0
	var bw: float = (W() - margin * 2.0 - gap) / 2.0
	var bh: float = 168.0
	var x: float = margin + float(slot % 2) * (bw + gap)
	var y: float = 692.0 + float(slot / 2) * (bh + gap)
	return Rect2(x, y, bw, bh)

func _popup_below(text: String, col: Color) -> void:
	# Below the button grid, alternating sides so popups never stack
	# over the word card or each other.
	popup_flip = not popup_flip
	var px: float = W() / 2.0 + (132.0 if popup_flip else -132.0)
	popup(Vector2(px, 1196.0), text, col)

func _finish_check() -> bool:
	# Returns true if the game just ended.
	if score >= target_score:
		add_score(200 + lives * 60)
		game_over(true, "Target reached! %d correct, best streak x%d, %d hearts left." % [
			correct, best_streak, lives])
		return true
	if lives <= 0:
		game_over(false, "Out of hearts at %d of %d points. Best streak x%d." % [
			score, target_score, best_streak])
		return true
	if round_no >= rounds_max:
		game_over(false, "Rounds over: %d of %d points. %d correct, best streak x%d." % [
			score, target_score, correct, best_streak])
		return true
	return false

func _resolve(pick_slot: int) -> void:
	# pick_slot -1 means the timer ran out.
	last_pick = pick_slot
	var picked_colour: int = int(button_order[pick_slot]) if pick_slot >= 0 else -1
	last_correct = pick_slot >= 0 and picked_colour == ink_idx
	phase = PH_RESULT
	phase_t = 0.48
	if last_correct:
		correct += 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		var speed_frac: float = clampf(time_left / time_limit, 0.0, 1.0)
		var pts: int = 60 + int(round(140.0 * speed_frac)) + mini(streak - 1, 6) * 10
		add_score(pts)
		_popup_below("+%d" % pts, COLOUR_INKS[ink_idx])
		var label: String = "Correct!"
		if speed_frac > 0.78:
			label = "★ Lightning!"
		elif speed_frac > 0.55:
			label = "Sharp!"
		result_text = "%s  Ink was %s%s" % [label, str(COLOUR_NAMES[ink_idx]),
			"  ♨x%d" % streak if streak >= 3 else ""]
		burst(Vector2(W() / 2.0, 470.0), COLOUR_INKS[ink_idx], 24, 330.0)
		sfx("success", 1.0 + clampf(float(streak), 0.0, 8.0) * 0.05)
		buzz(24)
		flash_t = 0.20
		var fc: Color = COLOUR_INKS[ink_idx]
		fc.a = 0.22
		flash_col = fc
	else:
		lives -= 1
		streak = 0
		if pick_slot < 0:
			result_text = "Too slow! Ink was %s" % str(COLOUR_NAMES[ink_idx])
		else:
			result_text = ("That was the word! Ink: %s" if picked_colour == word_idx else "Wrong colour! Ink: %s") % str(COLOUR_NAMES[ink_idx])
		_popup_below("♥ %d left" % maxi(lives, 0), Color(1.0, 0.55, 0.50))
		do_shake(9.0)
		sfx("fail", 0.9)
		buzz(80)
		flash_t = 0.28
		flash_col = Color(0.95, 0.25, 0.22, 0.30)
	_update_hud()

func press(pos: Vector2) -> void:
	if phase != PH_WORD:
		return
	for slot in 4:
		if _button_rect(slot).has_point(pos):
			_resolve(slot)
			return
	# taps outside the buttons are ignored (no cheap fouls)

func tick_game(delta: float) -> void:
	flash_t = maxf(0.0, flash_t - delta)
	match phase:
		PH_WORD:
			time_left -= delta
			if time_left <= 0.0:
				time_left = 0.0
				_resolve(-1)
		PH_RESULT:
			phase_t -= delta
			if phase_t <= 0.0:
				if not _finish_check():
					_next_round()

func hud_text() -> String:
	return "Lv %d ❤%d ♨x%d" % [level, maxi(lives, 0), streak]

# ---------------------------------------------------------------- drawing
func _draw_shape(c: Control, colour_idx: int, center: Vector2, s: float, col: Color) -> void:
	match colour_idx:
		0:  # RED = circle
			c.draw_circle(center, s * 0.52, col)
			c.draw_circle(center + Vector2(-s * 0.17, -s * 0.19), s * 0.16, Color(1, 1, 1, 0.55))
		1:  # BLUE = square
			rrect(c, Rect2(center - Vector2(s * 0.48, s * 0.48), Vector2(s * 0.96, s * 0.96)),
				int(s * 0.16), col)
			rrect(c, Rect2(center + Vector2(-s * 0.34, -s * 0.34), Vector2(s * 0.30, s * 0.30)),
				int(s * 0.10), Color(1, 1, 1, 0.45))
		2:  # GREEN = triangle
			c.draw_polygon(PackedVector2Array([
				center + Vector2(0, -s * 0.58), center + Vector2(s * 0.56, s * 0.46),
				center + Vector2(-s * 0.56, s * 0.46)]), PackedColorArray([col]))
			c.draw_circle(center + Vector2(-s * 0.13, -s * 0.12), s * 0.11, Color(1, 1, 1, 0.55))
		3:  # YELLOW = star
			c.draw_polygon(star_points(center, s * 0.62, s * 0.29), PackedColorArray([col]))
			c.draw_circle(center, s * 0.13, Color(1, 1, 1, 0.65))

func draw_game(c: Control) -> void:
	var w: float = W()
	# prompt banner
	var banner := Rect2(w / 2.0 - 300.0, 112.0, 600, 80)
	rrect(c, banner, 26, Color(0.06, 0.07, 0.14, 0.92), Color(1, 1, 1, 0.35), 2)
	dtext(c, "Tap the INK colour!", banner.get_center(), 42, Color.WHITE)
	# hearts, streak, target progress
	for i in 3:
		var hp := Vector2(50.0 + float(i) * 48.0, 240.0)
		var hcol: Color = Color(0.96, 0.36, 0.44) if i < lives else Color(0.40, 0.42, 0.52, 0.55)
		c.draw_polygon(heart_points(hp, 22.0), PackedColorArray([hcol]))
	if streak >= 2:
		dtext(c, "♨ x%d" % streak, Vector2(w - 86.0, 240.0), 36, Color(1.0, 0.66, 0.30))
	dtext(c, "Round %d/%d" % [mini(round_no, rounds_max), rounds_max],
		Vector2(w - 86.0, 286.0), 26, Color(1, 1, 1, 0.85), false)
	var prog := Rect2(w / 2.0 - 160.0, 222.0, 360.0, 34.0)
	rrect(c, prog, 17, Color(0.06, 0.07, 0.14, 0.92), Color(1, 1, 1, 0.35), 2)
	var pfrac: float = clampf(float(score) / float(maxi(target_score, 1)), 0.0, 1.0)
	if pfrac > 0.02:
		rrect(c, Rect2(prog.position + Vector2(3, 3), Vector2((prog.size.x - 6.0) * pfrac, prog.size.y - 6.0)),
			14, Color(0.10, 0.48, 0.25))
	dtext(c, "Target %d / %d" % [score, target_score], prog.get_center(), 27, Color.WHITE)
	# timer bar above the word card
	var tbar := Rect2(w / 2.0 - 300.0, 306.0, 600.0, 26.0)
	rrect(c, tbar, 13, Color(0.06, 0.07, 0.14, 0.92), Color(1, 1, 1, 0.30), 2)
	var tfrac: float = clampf(time_left / maxf(time_limit, 0.01), 0.0, 1.0)
	if phase == PH_RESULT:
		tfrac = clampf(time_left / maxf(time_limit, 0.01), 0.0, 1.0)
	var tcol: Color = Color(0.30, 0.90, 0.55) if tfrac > 0.45 else (
		Color(1.0, 0.72, 0.25) if tfrac > 0.22 else Color(1.0, 0.36, 0.32))
	if tfrac > 0.015:
		rrect(c, Rect2(tbar.position + Vector2(3, 3), Vector2((tbar.size.x - 6.0) * tfrac, tbar.size.y - 6.0)),
			10, tcol)
	# the word card: dark slate so every ink colour reads clearly
	var card := Rect2(w / 2.0 - 310.0, 352.0, 620.0, 252.0)
	var ink_col: Color = COLOUR_INKS[ink_idx]
	var pop: float = 1.0
	if phase == PH_WORD:
		pop = 1.0 + 0.02 * sin(time_alive * 6.0)
	rrect(c, card, 34, Color(0.10, 0.11, 0.20, 0.97), Color(ink_col, 0.85), 4)
	var word: String = str(COLOUR_NAMES[word_idx])
	var fsize: int = int(118.0 * pop) if word.length() <= 5 else int(98.0 * pop)
	dtext(c, word, card.get_center() + Vector2(0, 6), fsize, ink_col)
	if phase == PH_RESULT:
		dtext(c, result_text, Vector2(w / 2.0, 646.0), 34,
			Color(0.45, 1.0, 0.62) if last_correct else Color(1.0, 0.60, 0.55))
	else:
		dtext(c, "…not what it says!", Vector2(w / 2.0, 646.0), 30, Color(1, 1, 1, 0.72), false)
	# answer buttons: vivid fill, white shape, colour name label
	for slot in 4:
		var colour_idx: int = int(button_order[slot])
		var rect: Rect2 = _button_rect(slot)
		var fill: Color = COLOUR_INKS[colour_idx]
		var is_answer: bool = colour_idx == ink_idx
		if phase == PH_RESULT and not is_answer:
			fill = fill.darkened(0.45)
		rrect(c, rect, 30, fill, Color(1, 1, 1, 0.65), 3)
		var label_col: Color = Color.WHITE if (phase == PH_RESULT and not is_answer) else Color(0.16, 0.13, 0.02)
		var shape_col: Color = Color(1, 1, 1, 0.95) if (phase == PH_RESULT and not is_answer) else Color(0.16, 0.13, 0.02, 0.85)
		_draw_shape(c, colour_idx, rect.get_center() + Vector2(0, -26), 76.0, shape_col)
		dtext(c, str(COLOUR_NAMES[colour_idx]), rect.get_center() + Vector2(0, 54), 36, label_col)
		if phase == PH_RESULT and is_answer:
			# ring the correct button so the lesson lands
			var ring: Rect2 = rect.grow(7.0)
			rrect(c, ring, 36, Color(0, 0, 0, 0), Color(0.45, 1.0, 0.62), 6)
			dtext(c, "✓", rect.position + Vector2(rect.size.x - 34.0, 36.0), 44, Color(0.45, 1.0, 0.62))
		if phase == PH_RESULT and slot == last_pick and not last_correct:
			dtext(c, "✗", rect.position + Vector2(rect.size.x - 34.0, 36.0), 44, Color.WHITE)
	# footer strip below the grid (popups land here too, de-stacked)
	dtext(c, "Correct %d   •   Best streak x%d" % [correct, best_streak],
		Vector2(w / 2.0, 1086.0), 28, Color(1, 1, 1, 0.88))
	dtext(c, "Shapes: ● RED   ■ BLUE   ▲ GREEN   ★ YELLOW",
		Vector2(w / 2.0, 1130.0), 27, Color(1, 1, 1, 0.90), false)
	if flash_t > 0.0:
		var fc: Color = flash_col
		fc.a = flash_col.a * clampf(flash_t / 0.28, 0.0, 1.0)
		c.draw_rect(Rect2(0, 0, w, H()), fc)

func draw_menu_art(c: Control) -> void:
	var center := Vector2(W() * 0.5, H() * 0.365)
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	# mini word card: RED printed in blue ink, shape buttons beneath
	rrect(c, Rect2(center + Vector2(-104, -104), Vector2(208, 104)), 22,
		Color(0.10, 0.11, 0.20, 0.97), Color(accent2(), 0.9), 4)
	dtext(c, "RED", center + Vector2(0, -52), 62, accent2())
	for i in 4:
		var p: Vector2 = center + Vector2(-84.0 + float(i) * 56.0, 52.0)
		var fill: Color = COLOUR_INKS[i]
		rrect(c, Rect2(p - Vector2(25, 25), Vector2(50, 50)), 14, fill, Color(1, 1, 1, 0.65), 2)
		var shape_col: Color = Color(0.16, 0.13, 0.02, 0.85) if i == 3 else Color(1, 1, 1, 0.95)
		_draw_shape(c, i, p, 34.0, shape_col)
	dtext(c, "INK ≠ WORD", center + Vector2(0, 104), 30, Color.WHITE)

func selftest_step(i: int) -> void:
	# Bot: reads the ink colour and taps its button after a human-like
	# delay that varies per round, so speed bonuses stay realistic.
	if phase != PH_WORD:
		return
	if bot_round != round_no:
		bot_round = round_no
		bot_wait = 0.30 + float((round_no * 7 + i) % 5) * 0.045
	var elapsed_round: float = time_limit - time_left
	if elapsed_round >= bot_wait:
		for slot in 4:
			if int(button_order[slot]) == ink_idx:
				press(_button_rect(slot).get_center())
				return
