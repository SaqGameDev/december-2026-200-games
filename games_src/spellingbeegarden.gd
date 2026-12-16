# Spelling Bee Garden — a clue names the word, and you spell it letter
# by letter by tapping letter flowers in the garden beds, decoys and
# all. A bee works the beds as you play, pollinating flowers; tap a
# correct letter while the bee is on it, or just after it leaves, and
# the pollen earns bonus points. Wrong letters wilt their flower and
# break your streak. Distinct from orchard letter apples, crossword
# grids, anagram tiles, synonym meanings and rhyme sounds: here the
# clue, the spelling order and the bee's timing are the game.
extends "res://scripts/core.gd"

# [word, category, clue] — four graded tiers, easy to hard.
# Clues never contain the word itself.
var tiers: Array = [
	[ # tier 0: 4-5 letters
		["APPLE", "Fruit", "Crunchy orchard fruit, red or green"],
		["BREAD", "Food", "Baked loaf you slice for toast"],
		["HORSE", "Animal", "It gallops and neighs in the field"],
		["RIVER", "Nature", "Water flowing down to the sea"],
		["CLOUD", "Weather", "White puffs drifting across the sky"],
		["PIANO", "Music", "Keys you press to play a tune"],
		["TIGER", "Animal", "Striped big cat of the jungle"],
		["LEMON", "Fruit", "Sour yellow citrus for a fizzy drink"],
		["HOUSE", "Places", "Home with a roof and front door"],
		["TRAIN", "Travel", "It runs on rails between stations"],
		["GRAPE", "Fruit", "Small round fruit in a bunch"],
		["SHEEP", "Animal", "Woolly farm animal that says baa"],
		["MOUSE", "Animal", "Tiny grey rodent that squeaks"],
		["FROG", "Animal", "Green jumper that croaks by ponds"],
		["BIRD", "Animal", "Feathered creature that can fly"],
		["SNOW", "Weather", "White flakes falling in winter"],
		["LEAF", "Nature", "Green part that grows on a tree"],
		["CAKE", "Food", "Sweet bake with candles on birthdays"],
	],
	[ # tier 1: 5-6 letters
		["GARDEN", "Places", "Where flowers and vegetables grow"],
		["ROCKET", "Travel", "It blasts astronauts into space"],
		["TURTLE", "Animal", "Slow reptile carrying its shell"],
		["BANANA", "Fruit", "Long yellow fruit monkeys love"],
		["CASTLE", "Places", "Stone fortress with tall towers"],
		["DOCTOR", "People", "They check your health when ill"],
		["FOREST", "Nature", "Thick woodland of many trees"],
		["GUITAR", "Music", "Six strings you strum and fret"],
		["ISLAND", "Places", "Land with water all around it"],
		["JACKET", "Clothes", "Coat you wear over a shirt"],
		["KITTEN", "Animal", "A baby cat, small and playful"],
		["LADDER", "Tools", "Rungs you climb to reach high"],
		["MAGNET", "Science", "It pulls iron and steel toward it"],
		["ORANGE", "Fruit", "Round citrus, also a colour"],
		["PUPPET", "Toys", "Doll moved by strings or a hand"],
		["RABBIT", "Animal", "Long-eared hopper that eats carrots"],
		["SAILOR", "People", "Crew member working on a ship"],
		["TEMPLE", "Places", "Building for worship and prayer"],
	],
	[ # tier 2: 6-7 letters
		["BALLOON", "Toys", "Inflated rubber that floats up"],
		["CAPTAIN", "People", "Leader in charge of a ship"],
		["DIAMOND", "Gems", "Hardest sparkling jewel of all"],
		["FIREFLY", "Animal", "Beetle that glows on summer nights"],
		["HARVEST", "Farming", "Gathering ripe crops from fields"],
		["JOURNEY", "Travel", "A long trip from place to place"],
		["LANTERN", "Tools", "Portable lamp with a handle"],
		["OCTOPUS", "Animal", "Sea creature with eight arms"],
		["PUMPKIN", "Food", "Big orange gourd carved in autumn"],
		["RAINBOW", "Weather", "Colourful arc after the rain"],
		["VOLCANO", "Nature", "Mountain that erupts with lava"],
		["DOLPHIN", "Animal", "Clever sea mammal that leaps"],
		["PYRAMID", "Places", "Ancient triangular tomb in Egypt"],
		["BICYCLE", "Travel", "Two wheels powered by pedals"],
		["COTTAGE", "Places", "Small cosy house in the country"],
		["FEATHER", "Nature", "Light plume from a bird's wing"],
		["GLACIER", "Nature", "Slow river of solid ice"],
		["HARMONY", "Music", "Notes that sound sweet together"],
	],
	[ # tier 3: 7-9 letters
		["BUTTERFLY", "Animal", "Winged insect from a caterpillar"],
		["CHOCOLATE", "Food", "Sweet treat made from cacao beans"],
		["ADVENTURE", "Stories", "Exciting quest full of surprises"],
		["TELESCOPE", "Science", "Tube for viewing distant stars"],
		["SNOWFLAKE", "Weather", "One tiny crystal of falling snow"],
		["KANGAROO", "Animal", "Australian hopper with a pouch"],
		["SUNFLOWER", "Plants", "Tall bloom that faces the sun"],
		["DRAGONFLY", "Animal", "Fast insect with glassy wings"],
		["FIREWORKS", "Events", "Sky bursts of colour and bangs"],
		["JELLYFISH", "Animal", "Stinging drifter with tentacles"],
		["LEMONADE", "Drinks", "Fizzy sweet and sour citrus drink"],
		["PEACOCK", "Animal", "Bird fanning a jewelled tail"],
		["QUICKSAND", "Nature", "Wet sand that swallows boots"],
		["RASPBERRY", "Fruit", "Soft red berry on thorny canes"],
		["SNOWBOARD", "Sport", "Board you ride down snowy slopes"],
		["TANGERINE", "Fruit", "Small easy-peel citrus fruit"],
		["VEGETABLE", "Food", "Carrot, cabbage or pea, for example"],
		["XYLOPHONE", "Music", "Bars you strike with two mallets"],
	],
]

const PH_SPELL := 0
const PH_FEEDBACK := 1

var clock: float = 0.0
var phase: int = PH_SPELL
var fb_t: float = 0.0
var finished: bool = false
var words_target: int = 6
var words_done: int = 0
var lives: int = 3
var streak: int = 0
var best_streak: int = 0
var deck: Array = []
var deck_i: int = 0
var word: String = ""
var category: String = ""
var clue: String = ""
var typed: int = 0           # letters correctly placed so far
var wrong_count: int = 0
var word_time: float = 40.0
var time_left: float = 40.0
var last_sec: int = -1
var flowers: Array = []      # {letter, pos, state 0 fresh 1 used 2 wilted, col, poll_until, ph}
var msg: String = ""
var msg_t: float = 0.0
var bot_wait: int = 40
var bot_wronged: bool = false
var srng := RandomNumberGenerator.new()
# the bee: flies bed to bed, pollinating as it goes
var bee_pos := Vector2(360, 600)
var bee_from := Vector2(360, 600)
var bee_to := Vector2(360, 600)
var bee_t: float = 1.0
var bee_dur: float = 1.0
var bee_target: int = -1
var bee_poll_t: float = 0.0  # >0 while pollinating the target flower
var bee_spark_t: float = 0.0
var bee_trail: Array = []

var petal_cols: Array[Color] = [Color(1.0, 0.49, 0.69), Color(1.0, 0.62, 0.30),
	Color(0.62, 0.55, 1.0), Color(0.45, 0.85, 0.95), Color(1.0, 0.85, 0.35),
	Color(0.98, 0.55, 0.55)]

func game_config() -> Dictionary:
	return {
		"title": "Spelling Bee Garden",
		"subtitle": "Spell it. Mind the bee.",
		"howto": "A clue and category name the word — spell it letter by letter by tapping the letter flowers in the garden beds. Decoy flowers grow among the true letters, so choose with care.\n\nA bee works the beds while you spell, pollinating one flower at a time. Tap a correct letter while the bee is on it, or just after it leaves while the pollen still sparkles, for bonus points. A wrong letter wilts its flower and breaks your streak; three wrong letters, or letting the timer run out, fails the word and costs a heart.\n\nSpell the target number of words to clear the level. Higher levels bring longer words, more decoys and less time — and the first letter stops being given away.",
		"hint": "Tap letters to spell the word",
		"motif": "spellingbee",
		"has_levels": true,
		"bg_top": Color(0.043, 0.310, 0.263), "bg_bot": Color(0.090, 0.420, 0.208),
		"accent": Color(1.0, 0.824, 0.243), "accent2": Color(1.0, 0.494, 0.690),
		"panel": Color(0.05, 0.22, 0.14, 0.95),
	}

func _pool_tiers() -> Array:
	if level <= 1:
		return [0]
	if level == 2:
		return [0, 1]
	if level == 3:
		return [1, 2]
	if level == 4:
		return [2, 3]
	return [3, 2]

func reset_game() -> void:
	clock = 0.0
	finished = false
	lives = 3
	streak = 0
	best_streak = 0
	words_done = 0
	words_target = 6 + mini(4, level - 1)
	srng.seed = 16001 + level * 733
	deck.clear()
	for t in _pool_tiers():
		for entry in tiers[int(t)]:
			deck.append(entry)
	# seeded shuffle: same level, same garden order every run
	for i in range(deck.size() - 1, 0, -1):
		var j := srng.randi_range(0, i)
		var tmp = deck[i]
		deck[i] = deck[j]
		deck[j] = tmp
	deck_i = 0
	bee_pos = Vector2(360, 600)
	bee_from = bee_pos
	bee_to = bee_pos
	bee_t = 1.0
	bee_target = -1
	bee_poll_t = 0.0
	bee_trail.clear()
	msg = "Spell %d words!" % words_target
	msg_t = 2.4
	_next_word()

func _slot_pos(slot: int) -> Vector2:
	var col := slot % 5
	var row := slot / 5
	return Vector2(96.0 + float(col) * 132.0, 662.0 + float(row) * 155.0)

func _next_word() -> void:
	var entry: Array = deck[deck_i % deck.size()]
	deck_i += 1
	word = str(entry[0])
	category = str(entry[1])
	clue = str(entry[2])
	typed = 0
	wrong_count = 0
	bot_wronged = false
	bot_wait = 42
	word_time = maxf(24.0, 44.0 - float(level) * 2.0 - float(word.length()))
	time_left = word_time
	last_sec = -1
	phase = PH_SPELL
	# letters of the word plus decoys that appear nowhere in it
	var letters: Array = []
	for i in word.length():
		letters.append(word[i])
	var decoys := mini(6, 3 + (level - 1) + words_done / 3)
	var guard := 0
	while decoys > 0 and guard < 200:
		guard += 1
		var ch := char(65 + srng.randi_range(0, 25))
		if word.contains(ch) or letters.has(ch):
			continue
		letters.append(ch)
		decoys -= 1
	for i in range(letters.size() - 1, 0, -1):
		var j := srng.randi_range(0, i)
		var tmp = letters[i]
		letters[i] = letters[j]
		letters[j] = tmp
	var slots: Array = []
	for s in 15:
		slots.append(s)
	for i in range(slots.size() - 1, 0, -1):
		var j2 := srng.randi_range(0, i)
		var tmp2 = slots[i]
		slots[i] = slots[j2]
		slots[j2] = tmp2
	flowers.clear()
	for i in letters.size():
		flowers.append({"letter": str(letters[i]),
			"pos": _slot_pos(int(slots[i])), "state": 0,
			"col": srng.randi_range(0, petal_cols.size() - 1),
			"poll_until": -1.0, "ph": srng.randf() * TAU})
	bee_target = -1
	bee_poll_t = 0.0
	bee_t = 1.0
	_bee_pick()

func _needed() -> String:
	if typed >= word.length():
		return ""
	return word[typed]

func _bee_pick() -> void:
	var fresh: Array = []
	var correct: Array = []
	for i in flowers.size():
		if int(flowers[i]["state"]) == 0:
			fresh.append(i)
			if str(flowers[i]["letter"]) == _needed():
				correct.append(i)
	if fresh.is_empty():
		bee_target = -1
		bee_from = bee_pos
		bee_to = Vector2(360, 596)
		bee_t = 0.0
		bee_dur = maxf(0.3, bee_pos.distance_to(bee_to) / 360.0)
		return
	# the bee favours the next true letter, but not always
	var pick := -1
	if not correct.is_empty() and srng.randf() < 0.55:
		pick = int(correct[srng.randi_range(0, correct.size() - 1)])
	else:
		pick = int(fresh[srng.randi_range(0, fresh.size() - 1)])
		if pick == bee_target and fresh.size() > 1:
			pick = int(fresh[(fresh.find(pick) + 1) % fresh.size()])
	bee_target = pick
	bee_from = bee_pos
	bee_to = (flowers[pick]["pos"] as Vector2) + Vector2(0, -34)
	bee_t = 0.0
	bee_dur = maxf(0.35, bee_pos.distance_to(bee_to) / 380.0)

func press(pos: Vector2) -> void:
	if finished or phase != PH_SPELL:
		return
	var hit := -1
	var best := 1e9
	for i in flowers.size():
		if int(flowers[i]["state"]) != 0:
			continue
		var d := pos.distance_to(flowers[i]["pos"])
		if d < 72.0 and d < best:
			best = d
			hit = i
	if hit < 0:
		return
	var fl: Dictionary = flowers[hit]
	var fp: Vector2 = fl["pos"]
	if str(fl["letter"]) == _needed():
		fl["state"] = 1
		typed += 1
		streak += 1
		best_streak = maxi(best_streak, streak)
		var pts := 25 + mini(20, streak * 2)
		var pollinated := clock <= float(fl["poll_until"]) \
			or (bee_poll_t > 0.0 and bee_target == hit)
		add_score(pts, fp + Vector2(0, 96), accent2())
		if pollinated:
			add_score(40)
			popup(Vector2(clampf(fp.x, 130.0, 590.0), fp.y - 96.0),
				"Pollinated +40", accent())
			burst(fp, accent(), 22, 300.0)
			sfx("collect", 1.15 + float(mini(streak, 8)) * 0.04)
		else:
			popup(Vector2(clampf(fp.x, 130.0, 590.0), fp.y - 96.0),
				str(fl["letter"]) + " ✓", Color(1, 1, 1, 0.95))
			burst(fp, petal_cols[int(fl["col"])], 12, 220.0)
			sfx("pop", 0.8 + float(typed) * 0.07)
		buzz(14)
		if typed >= word.length():
			_word_done(true)
	else:
		fl["state"] = 2
		wrong_count += 1
		streak = 0
		time_left = maxf(0.5, time_left - 3.0)
		popup(Vector2(clampf(fp.x, 130.0, 590.0), fp.y - 96.0),
			"Wilted ✗", Color(1.0, 0.60, 0.52))
		burst(fp, Color(0.55, 0.45, 0.35), 10, 170.0)
		sfx("fail", 0.85)
		buzz(55)
		do_shake(4.0)
		msg = "\"%s\" is not next — %d wrong" % [str(fl["letter"]), wrong_count]
		msg_t = 1.8
		if wrong_count >= 3:
			_word_done(false)

func _word_done(ok: bool) -> void:
	phase = PH_FEEDBACK
	fb_t = 1.15
	if ok:
		words_done += 1
		var bonus := 80 + mini(40, int(time_left))
		add_score(bonus)
		popup(Vector2(W() * 0.5, 548.0), "+%d" % bonus, accent())
		msg = "✿ \"%s\" spelled — %d of %d!" % [word, words_done, words_target]
		msg_t = 2.4
		sfx("success", 1.0 + float(words_done) * 0.04)
		burst(Vector2(W() * 0.5, 420), accent(), 24, 320.0)
	else:
		lives -= 1
		streak = 0
		msg = "The word was \"%s\". %s" % [word, "♥".repeat(maxi(lives, 0))]
		msg_t = 2.6
		sfx("gameover", 0.8)
		buzz(70)

func tick_game(delta: float) -> void:
	if finished:
		return
	clock += delta
	msg_t = maxf(0.0, msg_t - delta)
	_tick_bee(delta)
	if phase == PH_SPELL:
		time_left -= delta
		var sec := int(ceil(time_left))
		if sec != last_sec:
			last_sec = sec
			if sec <= 3 and sec > 0:
				sfx("tap", 1.35)
		if time_left <= 0.0:
			time_left = 0.0
			_word_done(false)
	else:
		fb_t -= delta
		if fb_t <= 0.0:
			if words_done >= words_target:
				finished = true
				var bonus := lives * 100 + best_streak * 10
				add_score(bonus)
				game_over(true, "The garden is in full bloom! Best streak %d, bonus +%d." % [
					best_streak, bonus])
			elif lives <= 0:
				finished = true
				game_over(false, "The beds wilted at word %d of %d. Best streak %d." % [
					words_done, words_target, best_streak])
			else:
				_next_word()

func _tick_bee(delta: float) -> void:
	bee_trail.append(bee_pos)
	if bee_trail.size() > 14:
		bee_trail.pop_front()
	if bee_poll_t > 0.0:
		bee_poll_t -= delta
		bee_pos = bee_to + Vector2(sin(clock * 9.0) * 5.0,
			sin(clock * 13.0) * 4.0)
		bee_spark_t -= delta
		if bee_spark_t <= 0.0 and bee_target >= 0:
			bee_spark_t = 0.28
			burst(flowers[bee_target]["pos"], accent(), 5, 120.0)
		if bee_poll_t <= 0.0:
			_bee_pick()
		return
	if bee_t < 1.0:
		bee_t = minf(1.0, bee_t + delta / bee_dur)
		var t := bee_t
		var ease := t * t * (3.0 - 2.0 * t)
		bee_pos = bee_from.lerp(bee_to, ease) \
			+ Vector2(0, -sin(t * PI) * 46.0 + sin(clock * 11.0) * 3.0)
		if bee_t >= 1.0 and bee_target >= 0:
			if int(flowers[bee_target]["state"]) == 0:
				bee_poll_t = 1.0
				flowers[bee_target]["poll_until"] = clock + 2.7
				bee_spark_t = 0.0
				sfx("tap", 1.6)
			else:
				_bee_pick()
	elif bee_target < 0 and phase == PH_SPELL:
		_bee_pick()

func hud_text() -> String:
	return "Lv%d ✿%d/%d %s" % [level, words_done, words_target,
		"♥".repeat(maxi(lives, 0))]

func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 32:
		var a := float(i) / 32.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _clue_lines() -> Array:
	var words := clue.split(" ")
	var lines: Array = [""]
	for wd in words:
		if str(lines[lines.size() - 1]).length() + wd.length() + 1 > 34 \
				and lines.size() < 2:
			lines.append(wd)
		elif str(lines[lines.size() - 1]) == "":
			lines[lines.size() - 1] = wd
		else:
			lines[lines.size() - 1] = str(lines[lines.size() - 1]) + " " + wd
	return lines

func _draw_flower(c: Control, fl: Dictionary) -> void:
	var p: Vector2 = fl["pos"]
	var state := int(fl["state"])
	var sway := sin(time_alive * 1.8 + float(fl["ph"])) * 4.0
	var head := p + Vector2(sway, 14.0 if state == 2 else 0.0)
	# stem + leaves down into the bed
	var stem_col := Color(0.16, 0.45, 0.22) if state != 2 \
		else Color(0.42, 0.36, 0.24)
	c.draw_line(Vector2(p.x, p.y + 84), head + Vector2(0, 18), stem_col, 8.0, true)
	_ellipse(c, Vector2(p.x - 20, p.y + 52), 22, 10, stem_col.lightened(0.12))
	_ellipse(c, Vector2(p.x + 20, p.y + 64), 22, 10, stem_col)
	# petals
	var petal: Color = petal_cols[int(fl["col"])]
	if state == 1:
		petal = accent()
	elif state == 2:
		petal = Color(0.52, 0.44, 0.36)
	var pr := 27.0 if state != 2 else 20.0
	var pd := 34.0 if state != 2 else 27.0
	for k in 6:
		var a := float(k) * TAU / 6.0 + float(fl["ph"]) * 0.2
		var pp := head + Vector2(cos(a), sin(a)) * pd
		if state == 2:
			pp.y += 10.0
		c.draw_circle(pp, pr, petal.darkened(0.08))
		c.draw_circle(pp + Vector2(-6, -6), pr * 0.55, petal.lightened(0.18))
	# pollinated sparkle ring while the bonus window is open
	if state == 0 and clock <= float(fl["poll_until"]):
		var fade := clampf((float(fl["poll_until"]) - clock) / 1.2, 0.25, 1.0)
		c.draw_arc(head, 66.0 + sin(time_alive * 7.0) * 4.0, 0, TAU, 40,
			Color(accent(), 0.85 * fade), 5.0, true)
		for k in 4:
			var a2 := time_alive * 2.6 + float(k) * TAU / 4.0
			c.draw_polygon(star_points(head + Vector2(cos(a2), sin(a2)) * 72.0,
				11.0, 5.0), PackedColorArray([Color(accent(), fade)]))
	# centre with the letter
	var centre := Color(1.0, 0.96, 0.85) if state == 0 else (
		Color(1.0, 0.90, 0.55) if state == 1 else Color(0.72, 0.66, 0.58))
	c.draw_circle(head, 31.0, centre)
	c.draw_arc(head, 31.0, 0, TAU, 36,
		Color(0.35, 0.22, 0.10, 0.55), 3.5, true)
	dtext(c, str(fl["letter"]), head, 38,
		Color(0.30, 0.18, 0.08) if state != 2 else Color(0.40, 0.34, 0.28))
	if state == 1:
		dtext(c, "✓", head + Vector2(38, -38), 34, Color(0.25, 0.75, 0.35))

func _draw_bee(c: Control) -> void:
	for i in bee_trail.size():
		var t := float(i) / float(maxi(bee_trail.size(), 1))
		c.draw_circle(bee_trail[i], 3.0 + t * 4.0,
			Color(1, 1, 1, 0.10 + t * 0.16))
	var p := bee_pos
	var facing := 1.0
	if bee_t < 1.0 and bee_to.x < bee_from.x:
		facing = -1.0
	# wings, fluttering
	var flap := 0.55 + 0.45 * sin(time_alive * 42.0)
	_ellipse(c, p + Vector2(-8, -24), 24.0, 11.0 * flap + 4.0,
		Color(1, 1, 1, 0.75))
	_ellipse(c, p + Vector2(12, -22), 20.0, 9.0 * flap + 4.0,
		Color(1, 1, 1, 0.55))
	# striped body
	_ellipse(c, p, 30, 22, Color(1.0, 0.78, 0.20))
	for k in 3:
		var sx := -14.0 + float(k) * 13.0
		c.draw_line(p + Vector2(sx, -18), p + Vector2(sx, 18),
			Color(0.16, 0.13, 0.10), 8.0, true)
	c.draw_arc(p, 29.0, 0, TAU, 32, Color(0.45, 0.32, 0.08, 0.6), 3.0, true)
	# head, eye, smile, stinger, pollen basket
	c.draw_circle(p + Vector2(facing * 28.0, -4), 15, Color(0.20, 0.16, 0.12))
	c.draw_circle(p + Vector2(facing * 33.0, -8), 4.5, Color(1, 1, 1))
	c.draw_arc(p + Vector2(facing * 30.0, 2), 7.0, 0.2, PI - 0.6, 12,
		Color(1, 0.9, 0.6), 3.0, true)
	c.draw_polygon(PackedVector2Array([p + Vector2(-facing * 28.0, -6),
		p + Vector2(-facing * 42.0, 0), p + Vector2(-facing * 28.0, 6)]),
		PackedColorArray([Color(0.20, 0.16, 0.12)]))
	c.draw_circle(p + Vector2(-4, 20), 8, accent())
	if bee_poll_t > 0.0:
		dtext(c, "✦", p + Vector2(0, -46), 30, accent())

func draw_game(c: Control) -> void:
	var w := W()
	# sun + drifting clouds behind the clue panel
	c.draw_circle(Vector2(648, 150), 34, Color(1.0, 0.88, 0.40, 0.95))
	c.draw_circle(Vector2(648, 150), 48, Color(1.0, 0.88, 0.40, 0.25))
	for k in 3:
		var cx := fmod(float(k) * 290.0 + time_alive * 12.0, w + 220.0) - 110.0
		var cy := 128.0 + float(k % 2) * 44.0
		_ellipse(c, Vector2(cx, cy), 62, 22, Color(1, 1, 1, 0.30))
		_ellipse(c, Vector2(cx + 38, cy - 12), 44, 18, Color(1, 1, 1, 0.30))
	# clue panel: category, clue, letter count, timer
	rrect(c, Rect2(28, 100, w - 56, 238), 30, Color(0.99, 0.96, 0.87),
		Color(0.55, 0.38, 0.18), 4)
	rrect(c, Rect2(52, 120, 210, 46), 23, accent2())
	dtext(c, category, Vector2(157, 143), 27, Color(1, 1, 1))
	var count_text := "%d letters" % word.length()
	if level <= 2:
		count_text = "Starts with %s • %s" % [word[0], count_text]
	dtext(c, count_text, Vector2(492, 143), 27, Color(0.42, 0.30, 0.16))
	var lines := _clue_lines()
	for i in lines.size():
		dtext(c, str(lines[i]), Vector2(w / 2, 212.0 + float(i) * 46.0), 34,
			Color(0.28, 0.20, 0.12))
	rrect(c, Rect2(64, 296, w - 190, 22), 11, Color(0, 0, 0, 0.18))
	var tf := clampf(time_left / word_time, 0.0, 1.0)
	if tf > 0.01:
		rrect(c, Rect2(64, 296, (w - 190.0) * tf, 22), 11,
			Color(1.0, 0.45, 0.38) if time_left < 6.0 else Color(0.30, 0.72, 0.38))
	dtext(c, "%ds" % int(ceil(time_left)), Vector2(w - 82, 307), 28,
		Color(0.85, 0.30, 0.24) if time_left < 6.0 else Color(0.35, 0.28, 0.16))
	# answer slots
	var n := word.length()
	var slot_w := minf(68.0, 636.0 / float(n))
	var x0 := w / 2 - slot_w * float(n) / 2.0
	for i in n:
		var r := Rect2(x0 + float(i) * slot_w + 4, 366, slot_w - 8, 72)
		var shown := i < typed or phase == PH_FEEDBACK
		var fill := Color(1.0, 0.90, 0.55) if i < typed else (
			Color(0.96, 0.72, 0.66) if phase == PH_FEEDBACK
			else Color(1, 1, 1, 0.92))
		rrect(c, r, 16, fill, Color(0.35, 0.45, 0.25), 3)
		if shown:
			dtext(c, word[i], r.get_center(), 42, Color(0.28, 0.20, 0.10))
		elif i == typed and phase == PH_SPELL:
			var pu := 0.5 + 0.5 * sin(time_alive * 6.0)
			rrect(c, r, 16, Color(0, 0, 0, 0), Color(accent(), 0.45 + pu * 0.55), 5)
			dtext(c, "?", r.get_center(), 38, Color(0.45, 0.40, 0.30))
		else:
			dtext(c, "_", r.get_center() + Vector2(0, 8), 36,
				Color(0.55, 0.52, 0.44))
	# message pill between slots and beds
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(36, 456, w - 72, 56), 26, Color(0, 0, 0, 0.45))
		dtext(c, msg, Vector2(w / 2, 484), 28, ink())
	else:
		var flame := "★" if streak >= 4 else "⚘"
		dtext(c, "%s Streak %d — follow the bee for bonus" % [flame, streak],
			Vector2(w / 2, 484), 27, Color(1, 1, 1, 0.92), false)
	# garden beds: soil, rows, picket fence along the top
	rrect(c, Rect2(16, 556, w - 32, 584), 34, Color(0.36, 0.24, 0.15),
		Color(0.22, 0.14, 0.08), 4)
	for row in 3:
		var ry := 746.0 + float(row) * 155.0
		rrect(c, Rect2(36, ry, w - 72, 34), 16, Color(0.28, 0.18, 0.11))
	for k in 13:
		var fx := 44.0 + float(k) * 52.0
		rrect(c, Rect2(fx, 528, 30, 62), 8, Color(0.94, 0.90, 0.82),
			Color(0.70, 0.62, 0.50), 2)
	rrect(c, Rect2(28, 552, w - 56, 16), 8, Color(0.88, 0.82, 0.72))
	# grass tufts in the soil gaps
	for k in 22:
		var gx := 48.0 + fmod(float(k) * 137.3, w - 96.0)
		var gy := 640.0 + fmod(float(k) * 211.7, 460.0)
		for b in 3:
			c.draw_line(Vector2(gx, gy),
				Vector2(gx + float(b - 1) * 9.0, gy - 26.0),
				Color(0.30, 0.68, 0.32, 0.8), 4.0, true)
	for fl in flowers:
		_draw_flower(c, fl)
	_draw_bee(c)

func selftest_step(_i: int) -> void:
	# spell correctly at a gardener's pace, preferring a pollinated
	# flower when one offers the needed letter; every fifth word the
	# bot wilts one wrong flower first, as a human sometimes would
	if finished or phase != PH_SPELL:
		return
	bot_wait -= 1
	if bot_wait > 0:
		return
	if words_done % 5 == 4 and not bot_wronged and typed == 0:
		for fl in flowers:
			if int(fl["state"]) == 0 and str(fl["letter"]) != _needed():
				bot_wronged = true
				bot_wait = 30
				press(fl["pos"])
				return
	var fallback := Vector2(-1, -1)
	for fl in flowers:
		if int(fl["state"]) == 0 and str(fl["letter"]) == _needed():
			if clock <= float(fl["poll_until"]):
				bot_wait = 27
				press(fl["pos"])
				return
			if fallback.x < 0.0:
				fallback = fl["pos"]
	if fallback.x >= 0.0:
		bot_wait = 27
		press(fallback)

# Menu motif (extracted verbatim from core draw_menu_art, "spellingbee" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 30
	# garden panel: letter flowers in the beds, a bee
	# pollinating one, a wilted decoy beside them
	var sbg_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, sbg_panel, 30, Color(0.62, 0.87, 0.96))
	c.draw_circle(center + Vector2(148, -104), 30,
		Color(1.0, 0.88, 0.40))
	c.draw_circle(center + Vector2(148, -104), 44,
		Color(1.0, 0.88, 0.40, 0.30))
	for sbg_k in 3:
		var sbg_cx: float = -140.0 + float(sbg_k) * 118.0 \
			+ sin(time_alive * 0.7 + float(sbg_k) * 2.1) * 8.0
		var sbg_cy: float = -112.0 + float(sbg_k % 2) * 30.0
		c.draw_circle(center + Vector2(sbg_cx, sbg_cy), 24,
			Color(1, 1, 1, 0.9))
		c.draw_circle(center + Vector2(sbg_cx + 30, sbg_cy + 6), 18,
			Color(1, 1, 1, 0.9))
	# soil bed + picket fence
	rrect(c, Rect2(center + Vector2(-196, 18), Vector2(392, 134)),
		24, Color(0.36, 0.24, 0.15))
	rrect(c, Rect2(center + Vector2(-196, 44), Vector2(392, 26)),
		12, Color(0.28, 0.18, 0.11))
	for sbg_k2 in 8:
		rrect(c, Rect2(center + Vector2(-182.0 + float(sbg_k2) * 48.0,
			-6), Vector2(26, 48)), 7, Color(0.94, 0.90, 0.82),
			Color(0.70, 0.62, 0.50), 2)
	rrect(c, Rect2(center + Vector2(-190, 14), Vector2(380, 13)),
		6, Color(0.88, 0.82, 0.72))
	# letter flowers: B E E blooming, X wilted as a decoy
	var sbg_flowers: Array = [
		[Vector2(-132, 52), "B", Color(1.0, 0.49, 0.69), false],
		[Vector2(-44, 78), "E", Color(0.62, 0.55, 1.0), false],
		[Vector2(48, 52), "E", accent(), false],
		[Vector2(138, 82), "X", Color(0.52, 0.44, 0.36), true]]
	for sbg_f in sbg_flowers:
		var sbg_p: Vector2 = center + (sbg_f[0] as Vector2)
		var sbg_wilt: bool = bool(sbg_f[3])
		var sbg_sway: float = sin(time_alive * 1.9
			+ sbg_p.x * 0.02) * 3.0
		var sbg_head: Vector2 = sbg_p + Vector2(sbg_sway,
			12.0 if sbg_wilt else 0.0)
		c.draw_line(sbg_p + Vector2(0, 62), sbg_head + Vector2(0, 14),
			Color(0.42, 0.36, 0.24) if sbg_wilt
			else Color(0.16, 0.45, 0.22), 7.0, true)
		c.draw_circle(sbg_p + Vector2(-16, 42), 13,
			Color(0.20, 0.55, 0.26))
		c.draw_circle(sbg_p + Vector2(16, 52), 13,
			Color(0.16, 0.45, 0.22))
		var sbg_petal: Color = sbg_f[2]
		var sbg_pr: float = 20.0 if sbg_wilt else 24.0
		var sbg_pd: float = 26.0 if sbg_wilt else 31.0
		for sbg_k3 in 6:
			var sbg_a: float = float(sbg_k3) * TAU / 6.0
			var sbg_pp: Vector2 = sbg_head \
				+ Vector2(cos(sbg_a), sin(sbg_a)) * sbg_pd
			if sbg_wilt:
				sbg_pp.y += 8.0
			c.draw_circle(sbg_pp, sbg_pr, sbg_petal.darkened(0.08))
			c.draw_circle(sbg_pp + Vector2(-5, -5), sbg_pr * 0.55,
				sbg_petal.lightened(0.18))
		c.draw_circle(sbg_head, 27.0,
			Color(0.72, 0.66, 0.58) if sbg_wilt
			else Color(1.0, 0.96, 0.85))
		dtext(c, str(sbg_f[1]), sbg_head, 34, Color(0.30, 0.18, 0.08))
	# pollinated sparkle ring on the golden E
	var sbg_gold: Vector2 = center + Vector2(48, 52)
	c.draw_arc(sbg_gold, 62.0 + sin(time_alive * 7.0) * 4.0,
		0, TAU, 40, Color(accent(), 0.9), 5.0, true)
	for sbg_k4 in 4:
		var sbg_a2: float = time_alive * 2.6 + float(sbg_k4) * TAU / 4.0
		c.draw_polygon(star_points(sbg_gold
			+ Vector2(cos(sbg_a2), sin(sbg_a2)) * 68.0, 11.0, 5.0),
			PackedColorArray([accent()]))
	# the bee, hovering over the golden flower on a dotted trail
	var sbg_bee: Vector2 = center + Vector2(96.0
		+ sin(time_alive * 1.6) * 10.0,
		-28.0 + sin(time_alive * 5.2) * 6.0)
	for sbg_k5 in 7:
		var sbg_t: float = float(sbg_k5) / 6.0
		var sbg_dp: Vector2 = center + Vector2(
			lerpf(-150.0, 70.0, sbg_t),
			-66.0 + sin(sbg_t * PI) * -34.0 + sbg_t * 30.0)
		c.draw_circle(sbg_dp, 3.5, Color(1, 1, 1, 0.65))
	var sbg_flap: float = 0.55 + 0.45 * sin(time_alive * 42.0)
	c.draw_circle(sbg_bee + Vector2(-8, -22), 17.0 * sbg_flap + 5.0,
		Color(1, 1, 1, 0.75))
	c.draw_circle(sbg_bee + Vector2(12, -20), 14.0 * sbg_flap + 4.0,
		Color(1, 1, 1, 0.55))
	var sbg_body := PackedVector2Array()
	for sbg_k6 in 28:
		var sbg_a3: float = float(sbg_k6) / 28.0 * TAU
		sbg_body.append(sbg_bee
			+ Vector2(cos(sbg_a3) * 30.0, sin(sbg_a3) * 22.0))
	c.draw_polygon(sbg_body, PackedColorArray([Color(1.0, 0.78, 0.20)]))
	for sbg_k7 in 3:
		var sbg_sx2: float = -14.0 + float(sbg_k7) * 13.0
		c.draw_line(sbg_bee + Vector2(sbg_sx2, -17),
			sbg_bee + Vector2(sbg_sx2, 17),
			Color(0.16, 0.13, 0.10), 8.0, true)
	c.draw_circle(sbg_bee + Vector2(28, -4), 15,
		Color(0.20, 0.16, 0.12))
	c.draw_circle(sbg_bee + Vector2(33, -8), 4.5, Color(1, 1, 1))
	c.draw_polygon(PackedVector2Array([
		sbg_bee + Vector2(-28, -6), sbg_bee + Vector2(-42, 0),
		sbg_bee + Vector2(-28, 6)]),
		PackedColorArray([Color(0.20, 0.16, 0.12)]))
	c.draw_circle(sbg_bee + Vector2(-4, 20), 8, accent())
	rrect(c, sbg_panel, 30, Color(0, 0, 0, 0),
		Color(0.10, 0.38, 0.22), 8)
