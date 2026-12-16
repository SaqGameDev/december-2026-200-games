# Rhyme Time Quiz — finish the couplet: pick the word that rhymes
# with the end of the first line to complete the verse. Streaks make
# the verses faster (shorter timer, bigger points) and every fifth
# streak verse is a double-point bonus verse. Wrong picks and verses
# that time out cost strikes. Distinct from orchard letter apples,
# crossword grids, anagram tiles and synonym meanings: sound, not
# spelling or meaning, is the skill.
extends "res://scripts/core.gd"

# [line 1 (ends on the rhyme word), line 2 prefix, rhyming word,
#  wrong, wrong, wrong]
# Ordered easy -> hard; higher levels unlock deeper into the bank.
# Every correct word is a true rhyme of line 1's last word; every
# wrong word fits the sense but does not rhyme.
var bank: Array = [
	["We set out early in the day,", "and found a shortcut on our", "way", "road", "path", "hill"],
	["The stars came out to greet the night,", "and filled the sky with silver", "light", "dark", "cloud", "wind"],
	["The little boat sailed out to sea,", "where waves could roll and winds blow", "free", "far", "wide", "calm"],
	["We played outside beneath the sun,", "and laughed all day and had such", "fun", "joy", "games", "shade"],
	["We heard a rumble through the rain,", "then saw the lights of the late", "train", "bus", "storm", "road"],
	["A paper kite rose to the sky,", "and taught the sparrows how to", "fly", "sing", "nest", "soar"],
	["The owl sang softly to the moon,", "a slow and sleepy midnight", "tune", "song", "call", "cry"],
	["The lantern shone across the snow,", "and gave the path a golden", "glow", "shine", "light", "spark"],
	["An apple fell beside the tree,", "and startled one small honey", "bee", "ant", "bird", "worm"],
	["Our neighbour's ginger, sleepy cat,", "wore a tiny purple", "hat", "coat", "scarf", "bell"],
	["We followed home our faithful dog,", "through lanes all wrapped in silver", "fog", "mist", "rain", "dark"],
	["We packed a picnic, bread and cake,", "and ate beside the shining", "lake", "river", "pond", "hill"],
	["I wished upon the brightest star,", "though it was shining from so", "far", "high", "bright", "above"],
	["She rowed across in a wooden boat,", "wearing her father's yellow", "coat", "hat", "scarf", "gloves"],
	["A storybook and a teddy bear,", "were waiting on the reading", "chair", "shelf", "table", "rug"],
	["The farmer counted every hen,", "then shut the gate of the wire", "pen", "coop", "yard", "barn"],
	["The muddiest, happiest little pig,", "wore a curly orange", "wig", "hat", "bow", "scarf"],
	["A speckled, croaking, jumping frog,", "sat singing on a floating", "log", "stone", "leaf", "bank"],
	["The cat dreamed of a silver fish,", "served up upon a china", "dish", "plate", "bowl", "tray"],
	["A tiny, timid, whiskered mouse,", "lived underneath the garden", "house", "shed", "wall", "gate"],
	["The crown belonged to the old king,", "who also wore a ruby", "ring", "jewel", "robe", "crown"],
	["The garden party met the queen,", "beneath the trees of emerald", "green", "gold", "shade", "leaves"],
	["The circus brought a juggling clown,", "to entertain the sleepy", "town", "crowd", "fair", "square"],
	["The stream ran down the grassy hill,", "to turn the wheel of the old", "mill", "barn", "bridge", "farm"],
	["We gathered shells along the shore,", "then hurried back to gather", "more", "some", "few", "lots"],
	["She built a castle in the sand,", "and shaped the towers with her", "hand", "spade", "bucket", "spoon"],
	["The tide rolled in with every wave,", "and splashed inside the rocky", "cave", "pool", "cliff", "rocks"],
	["We ate our lunch upon the beach,", "a sandwich, crisps, and one ripe", "peach", "plum", "pear", "apple"],
	["He held and listened to a shell,", "that chimed just like a tiny", "bell", "drum", "song", "chime"],
	["A gentle, salty ocean breeze,", "was rustling through the harbour", "trees", "sails", "flags", "grass"],
	["Thunder rumbled from a cloud,", "and every crash was twice as", "loud", "strong", "deep", "near"],
	["The harbour flags snapped in the gale,", "as boats came in with lowered", "sail", "mast", "rope", "flag"],
	["The morning air was sharp and cold,", "the sunrise turned the fields to", "gold", "amber", "light", "flame"],
	["The buds came out to welcome spring,", "and every bird began to", "sing", "chirp", "call", "nest"],
	["She picked a bright and fragrant flower,", "just moments after the spring", "shower", "rain", "storm", "breeze"],
	["He bent to smell a crimson rose,", "and got a petal on his", "nose", "cheek", "chin", "hat"],
	["She planted every tiny seed,", "and pulled out every stubborn", "weed", "stone", "root", "leaf"],
	["The acorns tumbled to the ground,", "with a soft and rattling", "sound", "thud", "tap", "crash"],
	["The cottage stood beside the wood,", "where berries grew and tasted", "good", "sweet", "ripe", "fresh"],
	["We slowed our bikes along the road,", "to let pass one small speckled", "toad", "frog", "snail", "duck"],
	["The dancers twirled along the street,", "with ribbons tied around their", "feet", "shoes", "arms", "hats"],
	["We bought some marbles at the shop,", "and spun them on the table", "top", "floor", "shelf", "box"],
	["The tower showed a giant clock,", "built high above the harbour", "rock", "wall", "hill", "roof"],
	["She left her boots beside the door,", "and tiptoed on the wooden", "floor", "stairs", "rug", "hall"],
	["The quilt was folded on the bed,", "in stripes of gold and berry", "red", "blue", "green", "pink"],
	["Fresh lilies perfumed all the room,", "each stem in perfect, snowy", "bloom", "white", "scent", "vase"],
	["She opened up her picture book,", "and settled down to have a", "look", "read", "peek", "rest"],
	["The actors read the final page,", "then bowed together on the", "stage", "floor", "boards", "lights"],
	["The choir sang a cheerful song,", "that lasted all the evening", "long", "night", "day", "while"],
	["He tapped a rhythm on the drum,", "while bees around the hive would", "hum", "buzz", "fly", "dance"],
	["She spun and twirled in a joyful dance,", "then took a bow and seized her", "chance", "turn", "moment", "prize"],
	["He greeted us with a cheerful smile,", "and stayed to chat a little", "while", "bit", "moment", "hour"],
	["She wrote a letter to her friend,", "and signed her name at the very", "end", "bottom", "close", "start"],
	["She placed her hand upon her heart,", "and waited for the race to", "start", "begin", "open", "finish"],
	["He woke up smiling from a dream,", "of floating down a silver", "stream", "river", "lake", "sea"],
	["The farmyard settled down to sleep,", "except one wide-awake young", "sheep", "lamb", "goat", "hen"],
	["We ate our soup at half past noon,", "with a shiny silver", "spoon", "fork", "bowl", "cup"],
	["At breakfast he ate buttered toast,", "and told a tale about a", "ghost", "dragon", "pirate", "king"],
	["The garden hummed with honey bees,", "among the flowers round our", "knees", "feet", "shoes", "path"],
	["The kitten lapped a bowl of milk,", "her fur as soft as woven", "silk", "wool", "velvet", "cotton"],
	["The pond was covered with thin ice,", "the skaters thought it looked quite", "nice", "smooth", "shiny", "cold"],
	["The candle flickered with a flame,", "while we all played a guessing", "game", "quiz", "round", "match"],
	["We walked home slowly through the dark,", "past the gates of the sleeping", "park", "town", "street", "garden"],
	["Her favourite colour was sky blue,", "and every promise she made was", "true", "kind", "kept", "honest"],
	["The sunset sky turned rosy pink,", "the first star gave a tiny", "wink", "glow", "shine", "spark"],
	["The sail was striped in red and white,", "above it soared a diamond", "kite", "flag", "bird", "cloud"],
	["The cat was glossy, sleek, and black,", "with one white stripe along its", "back", "tail", "paws", "side"],
	["A slow and shiny garden snail,", "left silver ribbons on its", "trail", "path", "shell", "leaf"],
	["At dawn we heard a singing bird,", "but could not catch a single", "word", "note", "song", "tune"],
	["The robin built a cosy nest,", "then settled down to take a", "rest", "nap", "break", "sleep"],
	["The chick hatched from a speckled egg,", "and stretched one tiny, wobbly", "leg", "wing", "foot", "beak"],
	["We fed the pond's one noisy duck,", "and wished each other lots of", "luck", "joy", "cheer", "fun"],
	["She rode a gentle, dappled horse,", "around the jumps of the riding", "course", "ring", "track", "field"],
	["He polished up his rusty bike,", "the kind of ride that children", "like", "love", "ride", "want"],
	["We waved goodbye to the tall ship,", "as it set out on a long", "trip", "voyage", "journey", "sail"],
	["The treasure hunt began with a map,", "and a feather in the captain's", "cap", "hat", "coat", "boot"],
	["The lighthouse stood on weathered stone,", "its keeper living there", "alone", "quietly", "happily", "safely"],
]

var verses_target: int = 11
var verses_done: int = 0
var lives: int = 3
var streak: int = 0
var best_streak: int = 0
var answered: int = 0
var correct_count: int = 0
var finished: bool = false
var phase: String = "ask"      # ask | feedback
var fb_t: float = 0.0
var verse_time: float = 14.0   # time allowed for this verse
var time_left: float = 14.0
var bonus_verse: bool = false
var deck: Array = []
var deck_i: int = 0
var cur: Array = []
var options: Array = []
var correct_idx: int = 0
var chosen_idx: int = -1
var was_correct: bool = false
var msg: String = ""
var msg_t: float = 0.0
var popup_side: int = 1
var bot_wait: int = 0
var last_sec: int = -1

func game_config() -> Dictionary:
	return {
		"title": "Rhyme Time Quiz",
		"subtitle": "Finish the verse. Find the rhyme.",
		"howto": "Every verse is a couplet with its last word missing. Tap the word that rhymes with the end of the first line to finish the verse.\n\nThe wrong words fit the sense of the line — only one of them rhymes, so listen to the sounds, not just the meaning. A wrong pick, or letting the verse timer run out, costs a strike; three strikes close the book.\n\nFinish the target number of verses to clear the level. A streak makes the verses faster — less time, but more points — and every fifth verse of a streak is a double-point bonus verse. Higher levels ask for more verses with less time.",
		"hint": "Tap the word that rhymes",
		"motif": "rhymetime",
		"has_levels": true,
		"bg_top": Color(0.24, 0.14, 0.38), "bg_bot": Color(0.42, 0.22, 0.48),
		"accent": Color(1.0, 0.72, 0.30), "accent2": Color(0.55, 0.85, 0.95),
		"panel": Color(0.20, 0.12, 0.34, 0.94),
	}

func _option_rect(i: int) -> Rect2:
	var col := i % 2
	var row := i / 2
	return Rect2(36.0 + float(col) * 336.0, 640.0 + float(row) * 156.0, 312.0, 140.0)

func _base_time() -> float:
	return maxf(8.0, 15.0 - float(level - 1) * 0.8)

func reset_game() -> void:
	verses_target = mini(16, 10 + level)
	verses_done = 0
	lives = 3
	streak = 0
	best_streak = 0
	answered = 0
	correct_count = 0
	finished = false
	bot_wait = 55
	last_sec = -1
	msg = "Finish %d verses!" % verses_target
	msg_t = 2.4
	var pool := mini(bank.size(), 40 + level * 6)
	deck.clear()
	for i in pool:
		deck.append(i)
	deck.shuffle()
	deck_i = 0
	_next_verse()

func _next_verse() -> void:
	if deck_i >= deck.size():
		var last: int = int(deck[deck.size() - 1]) if deck.size() > 0 else -1
		deck.shuffle()
		if deck.size() > 1 and int(deck[0]) == last:
			var tmp: int = int(deck[0])
			deck[0] = deck[1]
			deck[1] = tmp
		deck_i = 0
	cur = bank[int(deck[deck_i])]
	deck_i += 1
	options = [str(cur[2]), str(cur[3]), str(cur[4]), str(cur[5])]
	options.shuffle()
	correct_idx = options.find(str(cur[2]))
	chosen_idx = -1
	was_correct = false
	phase = "ask"
	# streaks unlock faster verses; every 5th streak verse is a bonus
	bonus_verse = streak > 0 and (streak + 1) % 5 == 0
	var speed_cut := float(mini(streak, 8)) * 0.55
	verse_time = maxf(5.0, _base_time() - speed_cut - (2.0 if bonus_verse else 0.0))
	time_left = verse_time
	last_sec = -1
	bot_wait = 55
	if bonus_verse:
		msg = "★ Bonus verse — double points!"
		msg_t = 2.2

func press(pos: Vector2) -> void:
	if finished or phase != "ask":
		return
	for i in 4:
		if _option_rect(i).has_point(pos):
			_answer(i)
			return

func _strike(why: String) -> void:
	lives -= 1
	streak = 0
	msg = why
	msg_t = 2.8
	sfx("fail", 0.85)
	buzz(60)
	do_shake(5.0)

func _answer(i: int) -> void:
	chosen_idx = i
	answered += 1
	phase = "feedback"
	fb_t = 0.95
	popup_side = -popup_side
	var px := 180.0 if popup_side > 0 else 540.0
	if i == correct_idx:
		was_correct = true
		correct_count += 1
		verses_done += 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		var time_bonus := int(clampf(time_left / verse_time, 0.0, 1.0) * 50.0)
		var pts := 100 + mini(60, streak * 10) + time_bonus
		if bonus_verse:
			pts *= 2
		add_score(pts)
		popup(Vector2(px, 1112), "+%d" % pts, accent() if bonus_verse else accent2())
		msg = "♪ \"%s\" — verse %d of %d!" % [str(cur[2]), verses_done, verses_target]
		msg_t = 2.6
		sfx("collect", 1.0 + float(mini(streak, 6)) * 0.05)
		buzz(18)
		burst(Vector2(W() * 0.5, 300), accent(), 16, 260.0)
	else:
		was_correct = false
		popup(Vector2(px, 1112), "✗", Color(1.0, 0.55, 0.5))
		_strike("No rhyme — it needed \"%s\". %s" % [str(cur[2]), "♥".repeat(maxi(lives, 0))])

func tick_game(delta: float) -> void:
	if finished:
		return
	msg_t = maxf(0.0, msg_t - delta)
	if phase == "ask":
		time_left -= delta
		var sec := int(ceil(time_left))
		if sec != last_sec:
			last_sec = sec
			if sec <= 3 and sec > 0:
				sfx("tap", 1.35)
		if time_left <= 0.0:
			time_left = 0.0
			chosen_idx = -1
			was_correct = false
			answered += 1
			phase = "feedback"
			fb_t = 0.95
			popup_side = -popup_side
			popup(Vector2(180.0 if popup_side > 0 else 540.0, 1112),
				"Too slow!", Color(1.0, 0.55, 0.5))
			_strike("Out of time — it needed \"%s\". %s" % [str(cur[2]), "♥".repeat(maxi(lives, 0))])
	else:
		fb_t -= delta
		if fb_t <= 0.0:
			if verses_done >= verses_target:
				finished = true
				var bonus := lives * 100 + best_streak * 25
				add_score(bonus)
				game_over(true, "The book is finished! %d of %d verses right, best streak %d, bonus +%d." % [
					correct_count, answered, best_streak, bonus])
			elif lives <= 0:
				finished = true
				game_over(false, "The book closed at verse %d of %d. Best streak %d." % [
					verses_done, verses_target, best_streak])
			else:
				_next_verse()

func hud_text() -> String:
	return "Lv%d %d/%d %s" % [level, verses_done, verses_target,
		"♥".repeat(maxi(lives, 0))]

func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _draw_book(c: Control) -> void:
	# open poetry book: cover, two pages, spine, ruled lines, quill
	var w := W()
	rrect(c, Rect2(28, 108, w - 56, 344), 30, Color(0.48, 0.20, 0.34),
		Color(0.30, 0.12, 0.22), 5)
	rrect(c, Rect2(48, 126, w - 96, 308), 22, Color(0.99, 0.95, 0.86))
	c.draw_line(Vector2(w * 0.5, 132), Vector2(w * 0.5, 428),
		Color(0.85, 0.78, 0.64), 5.0, true)
	for k in 6:
		var ly := 168.0 + float(k) * 42.0
		c.draw_line(Vector2(76, ly), Vector2(w * 0.5 - 34, ly),
			Color(0.88, 0.82, 0.68), 3.0, true)
		c.draw_line(Vector2(w * 0.5 + 34, ly), Vector2(w - 76, ly),
			Color(0.88, 0.82, 0.68), 3.0, true)
	# gold corner stars + ribbon bookmark
	for sx in [76.0, w - 76.0]:
		c.draw_polygon(star_points(Vector2(sx, 158), 17, 8),
			PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([Vector2(w - 116, 126), Vector2(w - 84, 126),
		Vector2(w - 84, 236), Vector2(w - 100, 216), Vector2(w - 116, 236)]),
		PackedColorArray([Color(0.86, 0.30, 0.34)]))
	# quill resting on the right page
	var qp := Vector2(w - 150, 398)
	c.draw_line(qp, qp + Vector2(74, -96), Color(0.55, 0.42, 0.30), 6.0, true)
	for k in 7:
		var t := float(k) / 6.0
		var base := qp + Vector2(74, -96) * (0.25 + t * 0.72)
		var fl := 44.0 * sin(PI * (0.15 + t * 0.8))
		c.draw_line(base, base + Vector2(fl * 0.55, -fl * 0.75),
			Color(0.97, 0.95, 0.92, 0.95), 7.0, true)
		c.draw_line(base, base + Vector2(-fl * 0.45, -fl * 0.55),
			Color(0.92, 0.90, 0.88, 0.85), 6.0, true)
	# ink pot
	rrect(c, Rect2(66, 384, 52, 44), 10, Color(0.22, 0.18, 0.34),
		Color(0.12, 0.10, 0.20), 3)
	_ellipse(c, Vector2(92, 390), 20, 7, Color(0.35, 0.30, 0.62))

func draw_game(c: Control) -> void:
	var w := W()
	_draw_book(c)
	# couplet on the pages; the missing word is a blank until answered
	var ink_col := Color(0.30, 0.20, 0.34)
	dtext(c, "♪  Finish the verse  ♪", Vector2(w * 0.5, 176), 30,
		Color(0.58, 0.32, 0.52))
	var fs1: int = 33 if str(cur[0]).length() <= 32 else (
		28 if str(cur[0]).length() <= 36 else 25)
	dtext(c, str(cur[0]), Vector2(w * 0.5, 252), fs1, ink_col)
	var line2 := str(cur[1]) + " "
	if phase == "feedback":
		line2 += str(cur[2]) + "."
		var fs2: int = 33 if line2.length() <= 32 else (
			28 if line2.length() <= 36 else 25)
		dtext(c, line2, Vector2(w * 0.5, 312), fs2,
			Color(0.20, 0.55, 0.30) if was_correct else Color(0.72, 0.28, 0.24))
	else:
		var shown2 := line2 + "______."
		var fs3: int = 33 if shown2.length() <= 32 else (
			28 if shown2.length() <= 36 else 25)
		dtext(c, shown2, Vector2(w * 0.5, 312), fs3, ink_col)
	if bonus_verse and phase == "ask":
		rrect(c, Rect2(w / 2 - 150, 338, 300, 48), 24, Color(0.85, 0.58, 0.10, 0.95),
			Color(1, 1, 1, 0.45), 2)
		dtext(c, "★ BONUS ×2 ★", Vector2(w * 0.5, 362), 28, Color(1, 1, 1))
	# verse progress: quill ticks along the book's foot
	for i in verses_target:
		var dx := w / 2 + (float(i) - float(verses_target - 1) / 2.0) * 38.0
		c.draw_circle(Vector2(dx, 420), 10,
			accent() if i < verses_done else Color(0.80, 0.74, 0.62))
		if i == verses_done and phase == "ask":
			c.draw_arc(Vector2(dx, 420), 15.0 + sin(time_alive * 8.0) * 2.5,
				0, TAU, 24, Color(0.58, 0.32, 0.52), 4.0, true)
	# info bar: streak flame + verse timer
	rrect(c, Rect2(24, 466, w - 48, 56), 24, panel_col(), Color(1, 1, 1, 0.25), 2)
	var flame := "★" if streak >= 3 else "♪"
	dtext(c, "%s Streak %d" % [flame, streak], Vector2(132, 494), 29,
		accent() if streak >= 3 else ink())
	dtext(c, "%ds" % int(ceil(time_left)), Vector2(w - 76, 494), 29,
		Color(1.0, 0.55, 0.5) if time_left < 4.0 else ink())
	rrect(c, Rect2(250, 482, w - 420, 24), 12, Color(0, 0, 0, 0.45))
	var tf := clampf(time_left / verse_time, 0.0, 1.0)
	if tf > 0.01:
		rrect(c, Rect2(250, 482, (w - 420.0) * tf, 24), 12,
			Color(1.0, 0.45, 0.38) if time_left < 4.0 else accent2())
	dtext(c, "Which word rhymes?", Vector2(w * 0.5, 578), 32, ink())
	# options 2x2
	var letters: Array = ["A", "B", "C", "D"]
	for i in 4:
		var r := _option_rect(i)
		var fill := Color(0.99, 0.95, 0.86)
		var edge := Color(0.58, 0.36, 0.52)
		var tcol := Color(0.30, 0.20, 0.34)
		if phase == "feedback":
			if i == correct_idx:
				fill = Color(0.55, 0.88, 0.55)
				edge = Color(0.25, 0.60, 0.30)
			elif i == chosen_idx:
				fill = Color(0.96, 0.60, 0.52)
				edge = Color(0.75, 0.28, 0.22)
		rrect(c, Rect2(r.position + Vector2(0, 6), r.size), 28,
			Color(0, 0, 0, 0.22))
		rrect(c, r, 28, fill, edge, 4)
		c.draw_circle(r.position + Vector2(42, 42), 26, accent())
		dtext(c, str(letters[i]), r.position + Vector2(42, 42), 30,
			Color(0.35, 0.22, 0.10))
		dtext(c, str(options[i]), r.get_center() + Vector2(0, 16),
			34 if str(options[i]).length() > 8 else 42, tcol)
		if phase == "feedback" and i == correct_idx:
			dtext(c, "✓", r.position + Vector2(r.size.x - 40, 42), 40,
				Color(0.18, 0.50, 0.24))
		elif phase == "feedback" and i == chosen_idx:
			dtext(c, "✗", r.position + Vector2(r.size.x - 40, 42), 40,
				Color(0.70, 0.20, 0.16))
	# message pill below the options
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(36, 966, w - 72, 60), 26, Color(0, 0, 0, 0.48))
		dtext(c, msg, Vector2(w * 0.5, 996), 28, ink())

func selftest_step(_i: int) -> void:
	# answer correctly after a think, like a good player; every sixth
	# verse the bot picks a wrong word, as a human sometimes would
	if finished or phase != "ask":
		return
	bot_wait -= 1
	if bot_wait <= 0:
		if answered % 6 == 5:
			press(_option_rect((correct_idx + 1) % 4).get_center())
		else:
			press(_option_rect(correct_idx).get_center())

# Menu motif (extracted verbatim from core draw_menu_art, "rhymetime" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# open poetry book: couplet lines with a blank to fill,
	# ribbon bookmark, quill and ink pot, floating notes
	center.y += 30
	var rtq_panel := Rect2(center + Vector2(-196, -168),
		Vector2(392, 320))
	rrect(c, rtq_panel, 30, Color(0.24, 0.14, 0.38))
	for rtq_k in 5:
		var rtq_sx: float = -160.0 + float(rtq_k) * 80.0
		var rtq_tw: float = 0.5 + 0.5 * absf(sin(time_alive * 1.9
			+ float(rtq_k) * 1.4))
		c.draw_polygon(star_points(center + Vector2(rtq_sx, -138),
			10.0 + rtq_tw * 5.0, 5.0),
			PackedColorArray([Color(1.0, 0.85, 0.45,
				0.45 + rtq_tw * 0.5)]))
	# book cover and pages
	rrect(c, Rect2(center + Vector2(-172, -104), Vector2(344, 252)),
		26, Color(0.48, 0.20, 0.34), Color(0.30, 0.12, 0.22), 5)
	rrect(c, Rect2(center + Vector2(-154, -88), Vector2(308, 220)),
		20, Color(0.99, 0.95, 0.86))
	c.draw_line(center + Vector2(0, -82), center + Vector2(0, 126),
		Color(0.85, 0.78, 0.64), 5.0, true)
	# ruled lines; the couplet lines are darker, last one blank
	for rtq_k in 5:
		var rtq_ly: float = -52.0 + float(rtq_k) * 36.0
		c.draw_line(center + Vector2(-132, rtq_ly),
			center + Vector2(-24, rtq_ly),
			Color(0.88, 0.82, 0.68), 3.0, true)
		c.draw_line(center + Vector2(24, rtq_ly),
			center + Vector2(132, rtq_ly),
			Color(0.88, 0.82, 0.68), 3.0, true)
	var rtq_ink := Color(0.30, 0.20, 0.34)
	dtext(c, "the moon,", center + Vector2(-78, -44), 27, rtq_ink)
	dtext(c, "a tune ___", center + Vector2(78, -44), 27,
		Color(0.58, 0.32, 0.52))
	dtext(c, "the sea,", center + Vector2(-78, 28), 27, rtq_ink)
	dtext(c, "blow free", center + Vector2(78, 28), 27,
		Color(0.20, 0.55, 0.30))
	dtext(c, "♪", center + Vector2(-78, 100), 40, accent())
	dtext(c, "♪", center + Vector2(78, 100), 40, accent2())
	# gold corner stars and ribbon bookmark
	for rtq_sx2 in [-132.0, 132.0]:
		c.draw_polygon(star_points(center + Vector2(rtq_sx2, -66),
			14, 7), PackedColorArray([accent()]))
	c.draw_polygon(PackedVector2Array([center + Vector2(104, -88),
		center + Vector2(132, -88), center + Vector2(132, 8),
		center + Vector2(118, -10), center + Vector2(104, 8)]),
		PackedColorArray([Color(0.86, 0.30, 0.34)]))
	# quill resting across the foot of the book
	var rtq_qp := center + Vector2(-96, 140)
	c.draw_line(rtq_qp, rtq_qp + Vector2(150, -52),
		Color(0.55, 0.42, 0.30), 6.0, true)
	for rtq_k in 8:
		var rtq_t := float(rtq_k) / 7.0
		var rtq_base := rtq_qp + Vector2(150, -52) * (0.30 + rtq_t * 0.68)
		var rtq_fl := 46.0 * sin(PI * (0.15 + rtq_t * 0.8))
		c.draw_line(rtq_base, rtq_base + Vector2(rtq_fl * 0.45,
			-rtq_fl * 0.85), Color(0.97, 0.95, 0.92, 0.95), 7.0, true)
		c.draw_line(rtq_base, rtq_base + Vector2(-rtq_fl * 0.30,
			-rtq_fl * 0.62), Color(0.92, 0.90, 0.88, 0.85), 6.0, true)
	# ink pot
	rrect(c, Rect2(center + Vector2(116, 108), Vector2(46, 40)),
		10, Color(0.22, 0.18, 0.34), Color(0.12, 0.10, 0.20), 3)
	var rtq_pot := PackedVector2Array()
	for rtq_s in 24:
		var rtq_a := float(rtq_s) / 24.0 * TAU
		rtq_pot.append(center + Vector2(139.0 + cos(rtq_a) * 17.0,
			114.0 + sin(rtq_a) * 6.0))
	c.draw_polygon(rtq_pot, PackedColorArray([Color(0.35, 0.30, 0.62)]))
	rrect(c, rtq_panel, 30, Color(0, 0, 0, 0),
		Color(0.42, 0.28, 0.58), 8)
