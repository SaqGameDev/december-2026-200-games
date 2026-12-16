# Synonym Safari Quiz — pick the closest synonym and the safari jeep
# drives one checkpoint closer to the waterhole (or lodge). A wrong
# answer attracts curious meerkats that block the track: the next
# correct answer only scatters one meerkat instead of moving the jeep,
# and wrong answers also burn safari time. Distinct from orchard
# free-form words (#30), crossword grids (#56) and anagram tiles
# (#82): multiple-choice meaning, with the jeep as the progress meter.
extends "res://scripts/core.gd"

# [word, closest synonym, wrong, wrong, wrong, context sentence]
# Ordered easy -> hard; higher levels unlock deeper into the bank.
# Every item has exactly one defensible answer in its context.
var bank: Array = [
	["HAPPY", "joyful", "sad", "angry", "tired", "She felt happy all day."],
	["FAST", "swift", "slow", "weak", "quiet", "A fast cheetah sprinted past."],
	["BIG", "large", "tiny", "narrow", "short", "A big elephant blocked the track."],
	["BRAVE", "bold", "timid", "gentle", "polite", "The brave guide crossed first."],
	["BEGIN", "start", "end", "wait", "close", "We begin the drive at dawn."],
	["QUIET", "silent", "loud", "bright", "rough", "The quiet camp slept early."],
	["STRONG", "powerful", "weak", "soft", "small", "A strong rope held the gate."],
	["SMART", "clever", "lazy", "clumsy", "rude", "A smart tracker read the prints."],
	["EASY", "simple", "hard", "heavy", "late", "An easy trail led to the river."],
	["GLAD", "pleased", "sorry", "worried", "cross", "I am glad you came along."],
	["RICH", "wealthy", "poor", "empty", "narrow", "A rich lodge owner funded it."],
	["ANCIENT", "very old", "brand new", "young", "modern", "Ancient stones ringed the hill."],
	["BRIEF", "short", "long", "wide", "loud", "A brief shower cooled the dust."],
	["CALM", "peaceful", "noisy", "angry", "rough", "Calm water mirrored the sky."],
	["EAGER", "keen", "bored", "afraid", "tired", "Eager tourists grabbed cameras."],
	["FIERCE", "savage", "tame", "mild", "gentle", "A fierce storm shook the tents."],
	["FRAGILE", "delicate", "sturdy", "heavy", "rough", "Fragile eggs hid in the grass."],
	["GENEROUS", "giving", "selfish", "greedy", "rude", "A generous host shared dinner."],
	["HONEST", "truthful", "sneaky", "proud", "silent", "An honest guide admitted the error."],
	["JOURNEY", "trip", "rest", "home", "map", "Our journey took three days."],
	["LEAP", "jump", "crawl", "sit", "stand", "The antelope made a huge leap."],
	["MASSIVE", "huge", "tiny", "slight", "narrow", "A massive baobab shaded us."],
	["PECULIAR", "strange", "ordinary", "plain", "usual", "A peculiar smell drifted over."],
	["POLITE", "courteous", "rude", "loud", "shy", "A polite ranger greeted us."],
	["SCARCE", "rare", "common", "plenty", "usual", "Water was scarce that season."],
	["STILL", "motionless", "moving", "noisy", "bright", "The still pond held its breath."],
	["ABUNDANT", "plentiful", "scarce", "empty", "rare", "Abundant grass fed the herds."],
	["ACCURATE", "precise", "vague", "rough", "careless", "An accurate map saved us."],
	["ADAPT", "adjust", "refuse", "freeze", "ignore", "Animals adapt to the dry season."],
	["ANXIOUS", "worried", "calm", "confident", "relaxed", "Anxious parents watched the cubs."],
	["APPARENT", "obvious", "hidden", "unclear", "secret", "The reason was apparent to all."],
	["APPROXIMATE", "estimated", "exact", "precise", "certain", "An approximate count was 40."],
	["AWKWARD", "uncomfortable", "relaxed", "cheerful", "confident", "An awkward silence followed."],
	["BENEFICIAL", "helpful", "harmful", "useless", "costly", "Rain is beneficial to crops."],
	["CAUTIOUS", "careful", "reckless", "hasty", "bold", "A cautious driver slowed down."],
	["CLARIFY", "explain", "confuse", "hide", "forget", "Please clarify the route."],
	["COMPEL", "force", "allow", "invite", "prevent", "Floods compel herds to move."],
	["CONCEAL", "hide", "reveal", "show", "find", "Grass can conceal a lion."],
	["CONFIDENT", "assured", "unsure", "shy", "doubtful", "A confident guide led the way."],
	["CURIOUS", "inquisitive", "bored", "careless", "indifferent", "Curious meerkats peeked out."],
	["DECLINE", "refuse", "accept", "offer", "improve", "He had to decline the invitation."],
	["DELIBERATE", "intentional", "accidental", "random", "hasty", "It was a deliberate choice."],
	["ELABORATE", "detailed", "simple", "plain", "brief", "An elaborate plan covered everything."],
	["ELIMINATE", "remove", "add", "keep", "create", "Eliminate plastic from the camp."],
	["ESSENTIAL", "necessary", "optional", "extra", "useless", "Water is essential out here."],
	["FLEXIBLE", "adaptable", "rigid", "stiff", "fixed", "A flexible plan suits safaris."],
	["GENUINE", "real", "fake", "false", "pretend", "Genuine leather lasts for years."],
	["HESITATE", "waver", "rush", "decide", "continue", "Do not hesitate at the ford."],
	["IMMENSE", "vast", "tiny", "narrow", "slight", "An immense plain stretched ahead."],
	["INFER", "deduce", "ignore", "state", "forget", "From prints, infer the animal."],
	["INQUIRE", "ask", "answer", "reply", "shout", "Inquire at the lodge desk."],
	["INTENSE", "extreme", "mild", "weak", "gentle", "Intense heat shimmered at noon."],
	["LOGICAL", "reasonable", "random", "absurd", "emotional", "A logical route saves fuel."],
	["MODEST", "humble", "boastful", "proud", "loud", "A modest hero credited the team."],
	["OBSTACLE", "barrier", "path", "bridge", "opening", "A fallen tree was an obstacle."],
	["OBTAIN", "get", "lose", "give", "miss", "Obtain a permit before entering."],
	["ORDINARY", "typical", "unusual", "special", "rare", "An ordinary day on the savanna."],
	["PERSISTENT", "determined", "lazy", "hesitant", "careless", "A persistent tracker found them."],
	["PERSUADE", "convince", "discourage", "force", "ignore", "Persuade him with good reasons."],
	["PRECISE", "exact", "vague", "rough", "approximate", "Precise directions reached camp."],
	["PREVENT", "stop", "allow", "cause", "help", "Fences prevent escapes at night."],
	["RELUCTANT", "unwilling", "eager", "ready", "keen", "A reluctant swimmer dipped a toe."],
	["REMARKABLE", "notable", "ordinary", "plain", "usual", "A remarkable sunset ended the day."],
	["RESIST", "oppose", "accept", "allow", "welcome", "Resist the urge to feed wildlife."],
	["RIGID", "stiff", "flexible", "soft", "bendy", "A rigid frame held the canvas."],
	["SENSIBLE", "practical", "foolish", "risky", "absurd", "Wear sensible shoes for walking."],
	["SINCERE", "genuine", "fake", "cheerful", "polite", "A sincere apology mended things."],
	["SUFFICIENT", "enough", "lacking", "extra", "empty", "We had sufficient water for two days."],
	["TEDIOUS", "boring", "exciting", "brief", "easy", "A tedious wait at the gate."],
	["URGENT", "pressing", "minor", "delayed", "optional", "An urgent message arrived by radio."],
	["VACANT", "empty", "occupied", "full", "busy", "A vacant tent stood by the river."],
	["VIVID", "bright", "dull", "pale", "faint", "Vivid colours painted the sky."],
	["WITTY", "humorous", "dull", "serious", "clumsy", "A witty guide kept us laughing."],
	["YEARN", "crave", "dislike", "forget", "avoid", "They yearn for the rains to return."],
]

var goal_steps: int = 8
var steps_done: int = 0
var jeep_anim: float = 0.0     # animated checkpoint position
var blockers: int = 0          # meerkats on the track (max 3)
var time_left: float = 90.0
var time_total: float = 90.0
var streak: int = 0
var best_streak: int = 0
var answered: int = 0
var correct_count: int = 0
var finished: bool = false
var phase: String = "ask"      # ask | feedback
var fb_t: float = 0.0
var q_time: float = 0.0
var deck: Array = []
var deck_i: int = 0
var cur: Array = []            # current bank entry
var options: Array = []        # shuffled option strings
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
		"title": "Synonym Safari Quiz",
		"subtitle": "Right words drive the jeep.",
		"howto": "Each signpost shows a word in a sentence. Tap the option that is its closest synonym and the safari jeep drives one checkpoint closer to the waterhole — or the lodge on even levels.\n\nA wrong answer attracts curious meerkats that block the track, and burns 5 seconds of safari time. While meerkats block the way, a correct answer only scatters one of them instead of moving the jeep, so mistakes cost extra questions.\n\nReach the destination before time runs out. Fast answers and long streaks earn bonus points; higher levels drive further, with less time and trickier words.",
		"hint": "Tap the closest synonym",
		"motif": "synonymsafari",
		"has_levels": true,
		"bg_top": Color(0.98, 0.62, 0.30), "bg_bot": Color(0.55, 0.32, 0.16),
		"accent": Color(0.98, 0.72, 0.25), "accent2": Color(0.30, 0.72, 0.45),
		"panel": Color(0.30, 0.18, 0.10, 0.94),
	}

# ---------------------------------------------------------------- layout
func _option_rect(i: int) -> Rect2:
	var col := i % 2
	var row := i / 2
	return Rect2(36.0 + float(col) * 336.0, 640.0 + float(row) * 156.0, 312.0, 140.0)

func _dest() -> String:
	return "Waterhole" if level % 2 == 1 else "Lodge"

func _track_pos(t: float) -> Vector2:
	# t 0..1 along a gentle arc from camp (left) to destination (right)
	var x := lerpf(96.0, 596.0, t)
	var y := 392.0 - sin(t * PI) * 44.0
	return Vector2(x, y)

func reset_game() -> void:
	goal_steps = mini(14, 7 + level)
	steps_done = 0
	jeep_anim = 0.0
	blockers = 0
	time_total = maxf(55.0, 62.0 + float(goal_steps) * 5.0 - float(level) * 2.0)
	time_left = time_total
	streak = 0
	best_streak = 0
	answered = 0
	correct_count = 0
	finished = false
	bot_wait = 16
	last_sec = -1
	msg = "Drive to the %s!" % _dest().to_lower()
	msg_t = 2.4
	# deck from the level's slice of the bank, shuffled, no repeats
	var pool := mini(bank.size(), 34 + level * 6)
	deck.clear()
	for i in pool:
		deck.append(i)
	deck.shuffle()
	deck_i = 0
	_next_question()

func _next_question() -> void:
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
	options = [str(cur[1]), str(cur[2]), str(cur[3]), str(cur[4])]
	options.shuffle()
	correct_idx = options.find(str(cur[1]))
	chosen_idx = -1
	was_correct = false
	phase = "ask"
	q_time = 0.0
	bot_wait = 16

func press(pos: Vector2) -> void:
	pos -= _scene_off()  # Patch Pass 3 viewport
	if finished or phase != "ask":
		return
	for i in 4:
		if _option_rect(i).has_point(pos):
			_answer(i)
			return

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
		streak += 1
		best_streak = maxi(best_streak, streak)
		var speed_bonus := int(clampf(40.0 - q_time * 6.0, 0.0, 40.0))
		if blockers > 0:
			blockers -= 1
			var pts := 60 + speed_bonus
			add_score(pts)
			popup(Vector2(px, 1136), "SCATTER! +%d" % pts, accent2())
			msg = "Meerkats scatter — %d still blocking!" % blockers if blockers > 0 \
				else "Track clear — drive on!"
			sfx("collect", 0.9)
		else:
			steps_done += 1
			var pts2 := 100 + mini(50, streak * 10) + speed_bonus
			add_score(pts2)
			popup(Vector2(px, 1136), "+%d" % pts2, accent2())
			msg = "%s = %s. Checkpoint %d of %d!" % [
				str(cur[0]).to_lower(), str(cur[1]), steps_done, goal_steps]
			sfx("collect", 1.0 + float(mini(streak, 6)) * 0.05)
		buzz(18)
		var jp := _track_pos(clampf(float(steps_done) / float(goal_steps), 0.0, 1.0))
		burst(jp + Vector2(0, -46), accent(), 14, 220.0)
	else:
		was_correct = false
		streak = 0
		blockers = mini(3, blockers + 1)
		time_left -= 5.0
		msg = "%s = %s — meerkats block!" % [
			str(cur[0]).to_lower(), str(cur[1])]
		popup(Vector2(px, 1136), "-5s", Color(1.0, 0.55, 0.5))
		sfx("fail", 0.85)
		buzz(60)
		do_shake(5.0)
	msg_t = 2.6

func tick_game(delta: float) -> void:
	if finished:
		return
	msg_t = maxf(0.0, msg_t - delta)
	jeep_anim = move_toward(jeep_anim, float(steps_done), delta * 2.2)
	time_left -= delta
	var sec := int(ceil(time_left))
	if sec != last_sec:
		last_sec = sec
		if sec <= 10 and sec > 0:
			sfx("tap", 1.3)
	if time_left <= 0.0:
		time_left = 0.0
		finished = true
		game_over(false, "Time ran out %d checkpoints from the %s. Best streak %d." % [
			goal_steps - steps_done, _dest().to_lower(), best_streak])
		return
	if phase == "ask":
		q_time += delta
	else:
		fb_t -= delta
		if fb_t <= 0.0:
			if steps_done >= goal_steps:
				finished = true
				var bonus := int(time_left) * 10 + best_streak * 25
				add_score(bonus)
				game_over(true, "Reached the %s! %d of %d right, best streak %d, time bonus +%d." % [
					_dest().to_lower(), correct_count, answered, best_streak, bonus])
			else:
				_next_question()

func hud_text() -> String:
	return "Lv%d %d/%d·%ds" % [level, steps_done, goal_steps, int(ceil(time_left))]

func release(_pos: Vector2) -> void:
	pass

func drag(_pos: Vector2, _rel: Vector2) -> void:
	pass

# ---------------------------------------------------------------- drawing
func _ellipse(c: Control, center: Vector2, rx: float, ry: float, colr: Color) -> void:
	var pts := PackedVector2Array()
	for i in 36:
		var a := float(i) / 36.0 * TAU
		pts.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	c.draw_polygon(pts, PackedColorArray([colr]))

func _meerkat(c: Control, p: Vector2, s: float, bob: float) -> void:
	# upright meerkat standing on the track at p (feet), height ~86*s
	var fur := Color(0.82, 0.68, 0.48)
	var dark := Color(0.42, 0.32, 0.22)
	var y := p.y + bob
	c.draw_line(p + Vector2(14, -4) * s, p + Vector2(38, 2) * s, dark, 7.0 * s, true)
	_ellipse(c, Vector2(p.x, y - 30.0 * s), 19.0 * s, 32.0 * s, fur)
	_ellipse(c, Vector2(p.x, y - 24.0 * s), 12.0 * s, 22.0 * s, fur.lightened(0.3))
	for k in 3:
		c.draw_line(Vector2(p.x - 15.0 * s, y - (44.0 - k * 10.0) * s),
			Vector2(p.x + 15.0 * s, y - (44.0 - k * 10.0) * s),
			Color(dark, 0.55), 4.0 * s, true)
	c.draw_circle(Vector2(p.x, y - 72.0 * s), 17.0 * s, fur)
	c.draw_circle(Vector2(p.x - 15.0 * s, y - 84.0 * s), 6.0 * s, dark)
	c.draw_circle(Vector2(p.x + 15.0 * s, y - 84.0 * s), 6.0 * s, dark)
	_ellipse(c, Vector2(p.x - 7.0 * s, y - 74.0 * s), 6.5 * s, 5.0 * s, dark)
	_ellipse(c, Vector2(p.x + 7.0 * s, y - 74.0 * s), 6.5 * s, 5.0 * s, dark)
	c.draw_circle(Vector2(p.x - 7.0 * s, y - 75.0 * s), 2.6 * s, Color.WHITE)
	c.draw_circle(Vector2(p.x + 7.0 * s, y - 75.0 * s), 2.6 * s, Color.WHITE)
	_ellipse(c, Vector2(p.x, y - 63.0 * s), 7.0 * s, 5.0 * s, fur.lightened(0.35))
	c.draw_circle(Vector2(p.x, y - 66.0 * s), 3.0 * s, dark)
	c.draw_line(Vector2(p.x - 12.0 * s, y - 38.0 * s),
		Vector2(p.x - 6.0 * s, y - 16.0 * s), dark, 6.0 * s, true)
	c.draw_line(Vector2(p.x + 12.0 * s, y - 38.0 * s),
		Vector2(p.x + 6.0 * s, y - 16.0 * s), dark, 6.0 * s, true)
	_ellipse(c, Vector2(p.x - 11.0 * s, p.y - 2.0 * s), 10.0 * s, 4.0 * s, dark)
	_ellipse(c, Vector2(p.x + 11.0 * s, p.y - 2.0 * s), 10.0 * s, 4.0 * s, dark)

func _jeep(c: Control, p: Vector2) -> void:
	# side-on safari jeep, wheels on p.y, facing right
	var body := Color(0.30, 0.55, 0.32)
	var dark := Color(0.16, 0.18, 0.20)
	var bounce := sin(time_alive * 9.0) * 1.6 if absf(jeep_anim - float(steps_done)) > 0.02 else 0.0
	var y := p.y + bounce
	_ellipse(c, Vector2(p.x, p.y + 4), 74, 10, Color(0, 0, 0, 0.25))
	# luggage on the back
	rrect(c, Rect2(p.x - 66, y - 92, 34, 26), 6, Color(0.85, 0.45, 0.25),
		Color(0.55, 0.28, 0.15), 3)
	# cabin frame + canvas roof
	rrect(c, Rect2(p.x - 58, y - 104, 84, 16), 8, Color(0.92, 0.85, 0.66),
		Color(0.65, 0.56, 0.40), 3)
	c.draw_rect(Rect2(p.x - 54, y - 90, 8, 34), dark)
	c.draw_rect(Rect2(p.x + 16, y - 90, 8, 34), dark)
	# driver with safari hat
	c.draw_circle(Vector2(p.x - 8, y - 72), 13, Color(0.72, 0.50, 0.34))
	_ellipse(c, Vector2(p.x - 8, y - 82), 20, 6, Color(0.85, 0.72, 0.45))
	rrect(c, Rect2(p.x - 19, y - 94, 22, 13), 6, Color(0.78, 0.64, 0.40))
	c.draw_circle(Vector2(p.x - 3, y - 73), 2.6, dark)
	rrect(c, Rect2(p.x - 22, y - 60, 28, 24), 8, Color(0.85, 0.55, 0.25))
	c.draw_line(Vector2(p.x + 2, y - 52), Vector2(p.x + 16, y - 62),
		Color(0.72, 0.50, 0.34), 7.0, true)
	c.draw_arc(Vector2(p.x + 20, y - 64), 10, 0, TAU, 20, dark, 4.0, true)
	# body
	rrect(c, Rect2(p.x - 72, y - 58, 146, 40), 12, body, body.darkened(0.35), 4)
	rrect(c, Rect2(p.x + 34, y - 66, 42, 22), 9, body.lightened(0.12),
		body.darkened(0.35), 3)
	c.draw_circle(Vector2(p.x + 70, y - 40), 7, Color(1.0, 0.90, 0.45))
	c.draw_rect(Rect2(p.x - 72, y - 34, 146, 8), body.darkened(0.25))
	dtext(c, "SAFARI", Vector2(p.x - 34, y - 40), 20, Color(1, 1, 1, 1.0))
	# spare wheel + wheels
	c.draw_circle(Vector2(p.x - 74, y - 44), 15, dark)
	c.draw_circle(Vector2(p.x - 74, y - 44), 7, Color(0.75, 0.78, 0.82))
	for wx in [-44.0, 46.0]:
		c.draw_circle(Vector2(p.x + wx, y - 12), 19, dark)
		c.draw_circle(Vector2(p.x + wx, y - 12), 10, Color(0.75, 0.78, 0.82))
		var a: float = jeep_anim * 2.4 + float(wx)
		for k in 3:
			var aa: float = a + float(k) * TAU / 3.0
			c.draw_line(Vector2(p.x + wx, y - 12),
				Vector2(p.x + wx, y - 12) + Vector2(cos(aa), sin(aa)) * 9.0, dark, 4.0, true)

func _acacia(c: Control, p: Vector2, s: float) -> void:
	var trunk := Color(0.38, 0.26, 0.16)
	c.draw_line(p, p + Vector2(-6, -58) * s, trunk, 11.0 * s, true)
	c.draw_line(p + Vector2(-6, -52) * s, p + Vector2(-44, -84) * s, trunk, 7.0 * s, true)
	c.draw_line(p + Vector2(-6, -52) * s, p + Vector2(34, -88) * s, trunk, 7.0 * s, true)
	c.draw_line(p + Vector2(-6, -58) * s, p + Vector2(-2, -92) * s, trunk, 7.0 * s, true)
	var leaf := Color(0.30, 0.58, 0.28)
	_ellipse(c, p + Vector2(-40, -92) * s, 52.0 * s, 17.0 * s, leaf)
	_ellipse(c, p + Vector2(36, -96) * s, 56.0 * s, 18.0 * s, leaf.lightened(0.12))
	_ellipse(c, p + Vector2(-2, -106) * s, 58.0 * s, 19.0 * s, leaf.darkened(0.08))

# Patch Pass 3 viewport: fixed 720x1280 scene centred on tall/wide/
# tablet screens. draw_game draws at +_scene_off(), press/drag/release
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
	if ox() > 0.0 or oy() > 0.0:
		# stretch savanna panel + ground bands to the screen edges
		c.draw_rect(Rect2(0, 94 + oy(), W(), 362), Color(0.99, 0.78, 0.48))
		c.draw_rect(Rect2(0, 356 + oy(), W(), 100), Color(0.86, 0.66, 0.38))
	# dark backing behind the white/amber core HUD labels so the
	# savanna sky cannot swallow the Score/level text (Patch 5);
	# screen coords so it stays under the HUD on tall screens
	rrect(c, Rect2(14.0, 10.0, W() - 132.0, 64.0), 20,
		Color(0.30, 0.18, 0.10, 0.88), Color(1, 1, 1, 0.45), 2)
	c.draw_set_transform(scene_off(), 0.0, Vector2.ONE)
	var w := 720.0  # fixed scene width, Patch Pass 3
	# savanna scene panel
	rrect(c, Rect2(16, 94, w - 32, 362), 26, Color(0.99, 0.78, 0.48),
		Color(0.72, 0.45, 0.24), 4)
	c.draw_circle(Vector2(356, 148), 34, Color(1.0, 0.88, 0.45))
	c.draw_circle(Vector2(356, 148), 50, Color(1.0, 0.88, 0.45, 0.30))
	# distant hills + giraffe silhouette
	_ellipse(c, Vector2(120, 330), 190, 66, Color(0.90, 0.62, 0.36))
	_ellipse(c, Vector2(560, 338), 220, 72, Color(0.88, 0.58, 0.34))
	var sil := Color(0.55, 0.36, 0.22, 0.85)
	var gp := Vector2(150, 318)
	_ellipse(c, gp, 30, 17, sil)
	c.draw_line(gp + Vector2(24, -10), gp + Vector2(46, -58), sil, 11.0, true)
	_ellipse(c, gp + Vector2(52, -62), 13, 8, sil)
	c.draw_line(gp + Vector2(48, -68), gp + Vector2(46, -80), sil, 4.0, true)
	c.draw_line(gp + Vector2(56, -68), gp + Vector2(56, -80), sil, 4.0, true)
	for lx in [-20.0, -8.0, 14.0, 24.0]:
		c.draw_line(gp + Vector2(lx, 12), gp + Vector2(lx, 44), sil, 6.0, true)
	c.draw_line(gp + Vector2(-30, -8), gp + Vector2(-40, 22), sil, 5.0, true)
	_acacia(c, Vector2(66, 356), 0.92)
	_acacia(c, Vector2(452, 330), 0.62)
	# ground + dirt track arc
	rrect(c, Rect2(16, 356, w - 32, 100), 24, Color(0.86, 0.66, 0.38))
	var track := PackedVector2Array()
	for k in 41:
		track.append(_track_pos(float(k) / 40.0) + Vector2(0, 8))
	c.draw_polyline(track, Color(0.72, 0.52, 0.30), 30.0, true)
	c.draw_polyline(track, Color(0.96, 0.82, 0.56), 4.0, true)
	# grass tufts
	for k in 16:
		var gx := 44.0 + fmod(float(k) * 83.7, w - 88.0)
		var gy := 420.0 + fmod(float(k) * 29.3, 26.0)
		for b in 3:
			c.draw_line(Vector2(gx, gy), Vector2(gx + float(b - 1) * 7.0, gy - 17),
				Color(0.45, 0.62, 0.28), 3.5, true)
	# destination: waterhole or lodge at the track's end
	var dest_p := _track_pos(1.0)
	if level % 2 == 1:
		_ellipse(c, dest_p + Vector2(38, 14), 62, 20, Color(0.35, 0.72, 0.92))
		_ellipse(c, dest_p + Vector2(30, 10), 40, 12, Color(0.60, 0.86, 0.98))
		for k in 5:
			var rx := dest_p.x + 74.0 + float(k) * 9.0
			c.draw_line(Vector2(rx, dest_p.y + 18), Vector2(rx - 3, dest_p.y - 26),
				Color(0.35, 0.62, 0.32), 4.0, true)
	else:
		var lp := dest_p + Vector2(42, 16)
		rrect(c, Rect2(lp + Vector2(-44, -52), Vector2(88, 54)), 8,
			Color(0.92, 0.82, 0.64), Color(0.60, 0.44, 0.28), 4)
		c.draw_polygon(PackedVector2Array([lp + Vector2(-56, -50),
			lp + Vector2(56, -50), lp + Vector2(0, -88)]),
			PackedColorArray([Color(0.62, 0.38, 0.20)]))
		rrect(c, Rect2(lp + Vector2(-13, -36), Vector2(26, 38)), 6,
			Color(0.45, 0.29, 0.16))
		rrect(c, Rect2(lp + Vector2(-38, -42), Vector2(18, 18)), 4,
			Color(1.0, 0.85, 0.45), Color(0.60, 0.44, 0.28), 3)
		rrect(c, Rect2(lp + Vector2(20, -42), Vector2(18, 18)), 4,
			Color(1.0, 0.85, 0.45), Color(0.60, 0.44, 0.28), 3)
	rrect(c, Rect2(dest_p.x - 66, 150, 148, 42), 20, panel_col(),
		Color(1, 1, 1, 0.35), 2)
	dtext(c, _dest().to_upper(), Vector2(dest_p.x + 8, 171), 22, accent())
	# checkpoint flags
	for i in goal_steps + 1:
		var fp := _track_pos(float(i) / float(goal_steps))
		var done := i <= steps_done
		c.draw_line(fp + Vector2(0, 6), fp + Vector2(0, -34),
			Color(0.45, 0.32, 0.20), 4.0, true)
		c.draw_polygon(PackedVector2Array([fp + Vector2(0, -34),
			fp + Vector2(24, -27), fp + Vector2(0, -20)]),
			PackedColorArray([accent2() if done else Color(0.95, 0.45, 0.35)]))
		c.draw_circle(fp + Vector2(0, 8), 6, accent2() if done else Color(1, 1, 1, 0.85))
	# jeep + blocking meerkats in front of it
	var jeep_p := _track_pos(clampf(jeep_anim / float(goal_steps), 0.0, 1.0))
	_jeep(c, jeep_p + Vector2(0, 6))
	for i in blockers:
		var mp := jeep_p + Vector2(104.0 + float(i) * 46.0, 12.0)
		mp.x = minf(mp.x, 664.0)
		var bob := -absf(sin(time_alive * 3.4 + float(i) * 1.9)) * 5.0
		_meerkat(c, mp, 0.92, bob)
	if blockers > 0:
		rrect(c, Rect2(36, 112, 232, 46), 22, Color(0.62, 0.20, 0.16, 0.94),
			Color(1, 1, 1, 0.4), 2)
		dtext(c, "Blocked x%d" % blockers, Vector2(152, 135), 27, ink())
	# info bar: streak + timer
	rrect(c, Rect2(24, 466, w - 48, 56), 24, panel_col(), Color(1, 1, 1, 0.25), 2)
	dtext(c, "Streak %d" % streak, Vector2(118, 494), 29,
		accent() if streak >= 3 else ink())
	dtext(c, "%ds" % int(ceil(time_left)), Vector2(w - 76, 494), 29,
		Color(1.0, 0.55, 0.5) if time_left < 15.0 else ink())
	rrect(c, Rect2(216, 482, w - 380, 24), 12, Color(0, 0, 0, 0.45))
	var tf := clampf(time_left / time_total, 0.0, 1.0)
	if tf > 0.01:
		rrect(c, Rect2(216, 482, (w - 380.0) * tf, 24), 12,
			Color(1.0, 0.45, 0.38) if time_left < 15.0 else accent2())
	# question card
	rrect(c, Rect2(36, 534, w - 72, 92), 26, Color(0.99, 0.96, 0.90),
		Color(0.72, 0.50, 0.28), 4)
	dtext(c, "Closest synonym for", Vector2(w * 0.5 - 168, 566), 26,
		Color(0.45, 0.32, 0.20), false)
	dtext(c, str(cur[0]), Vector2(w * 0.5 + 128, 566), 44, Color(0.35, 0.20, 0.10))
	dtext(c, "\"%s\"" % str(cur[5]), Vector2(w * 0.5, 604), 27,
		Color(0.45, 0.36, 0.28), false)
	# options 2x2
	var letters: Array = ["A", "B", "C", "D"]
	for i in 4:
		var r := _option_rect(i)
		var fill := Color(0.99, 0.96, 0.90)
		var edge := Color(0.72, 0.50, 0.28)
		var tcol := Color(0.35, 0.20, 0.10)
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
			Color(0.35, 0.20, 0.10))
		dtext(c, str(options[i]), r.get_center() + Vector2(0, 16),
			34 if str(options[i]).length() > 11 else 40, tcol)
		if phase == "feedback" and i == correct_idx:
			dtext(c, "✓", r.position + Vector2(r.size.x - 40, 42), 40,
				Color(0.18, 0.50, 0.24))
		elif phase == "feedback" and i == chosen_idx:
			dtext(c, "✗", r.position + Vector2(r.size.x - 40, 42), 40,
				Color(0.70, 0.20, 0.16))
	# message pill below the options
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(36, 952, w - 72, 60), 26, Color(0, 0, 0, 0.48))
		dtext(c, msg, Vector2(w * 0.5, 982), 28, ink())
	# destination progress strip
	dtext(c, "Camp", Vector2(76, 1052), 26, Color(1, 1, 1, 0.95), false)
	dtext(c, _dest(), Vector2(w - 76, 1052), 26, Color(1, 1, 1, 0.95), false)
	rrect(c, Rect2(140, 1038, w - 280, 26), 13, Color(0, 0, 0, 0.40))
	var pf := clampf(float(steps_done) / float(goal_steps), 0.0, 1.0)
	if pf > 0.01:
		rrect(c, Rect2(140, 1038, (w - 280.0) * pf, 26), 13, accent2())
	for i in goal_steps + 1:
		var dx := 140.0 + (w - 280.0) * float(i) / float(goal_steps)
		c.draw_circle(Vector2(dx, 1051), 7,
			accent() if i <= steps_done else Color(1, 1, 1, 0.75))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func selftest_step(_i: int) -> void:
	# answer correctly after a short think, like a good player
	if finished or phase != "ask":
		return
	bot_wait -= 1
	if bot_wait <= 0:
		press(_scene_off() + (_option_rect(correct_idx).get_center()))

# Menu motif (extracted verbatim from core draw_menu_art, "synonymsafari" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# savanna panel: jeep on the checkpoint track, meerkats
	# blocking ahead, waterhole at the end of the drive
	rrect(c, Rect2(center + Vector2(-178, -142), Vector2(356, 284)), 30,
		Color(0.99, 0.78, 0.48), Color(0.72, 0.45, 0.24), 5)
	c.draw_circle(center + Vector2(118, -102), 30.0, Color(1.0, 0.88, 0.45))
	c.draw_circle(center + Vector2(118, -102), 44.0, Color(1.0, 0.88, 0.45, 0.30))
	# acacia tree, left
	var ssq_trunk := Color(0.38, 0.26, 0.16)
	var ssq_tp := center + Vector2(-128, 44)
	c.draw_line(ssq_tp, ssq_tp + Vector2(-5, -52), ssq_trunk, 10.0, true)
	c.draw_line(ssq_tp + Vector2(-5, -46), ssq_tp + Vector2(-40, -76),
		ssq_trunk, 6.0, true)
	c.draw_line(ssq_tp + Vector2(-5, -46), ssq_tp + Vector2(30, -80),
		ssq_trunk, 6.0, true)
	var ssq_leaf := Color(0.30, 0.58, 0.28)
	for ssq_k in 3:
		var ssq_cx: float = [-164.0, -128.0, -94.0][ssq_k]
		var ssq_cy: float = [-36.0, -50.0, -40.0][ssq_k]
		var ssq_pts := PackedVector2Array()
		for ssq_j in 25:
			var ssq_a: float = float(ssq_j) / 24.0 * TAU
			ssq_pts.append(center + Vector2(ssq_cx + cos(ssq_a) * 46.0,
				ssq_cy + sin(ssq_a) * 15.0))
		c.draw_polygon(ssq_pts, PackedColorArray([
			ssq_leaf.lightened(0.10 * float(ssq_k))]))
	# ground + dirt track
	rrect(c, Rect2(center + Vector2(-178, 44), Vector2(356, 98)), 26,
		Color(0.86, 0.66, 0.38))
	var ssq_track := PackedVector2Array()
	for ssq_k in 33:
		var ssq_t: float = float(ssq_k) / 32.0
		ssq_track.append(center + Vector2(lerpf(-150.0, 128.0, ssq_t),
			86.0 - sin(ssq_t * PI) * 26.0))
	c.draw_polyline(ssq_track, Color(0.72, 0.52, 0.30), 26.0, true)
	c.draw_polyline(ssq_track, Color(0.96, 0.82, 0.56), 4.0, true)
	# checkpoint flags along the track
	for ssq_i in 6:
		var ssq_t2: float = float(ssq_i) / 5.0
		var ssq_fp := center + Vector2(lerpf(-150.0, 128.0, ssq_t2),
			86.0 - sin(ssq_t2 * PI) * 26.0)
		c.draw_line(ssq_fp, ssq_fp + Vector2(0, -30),
			Color(0.45, 0.32, 0.20), 3.5, true)
		c.draw_polygon(PackedVector2Array([ssq_fp + Vector2(0, -30),
			ssq_fp + Vector2(20, -24), ssq_fp + Vector2(0, -18)]),
			PackedColorArray([accent2() if ssq_i < 3
				else Color(0.95, 0.45, 0.35)]))
	# waterhole at the end of the track
	var ssq_wp := center + Vector2(146, 96)
	var ssq_wpts := PackedVector2Array()
	for ssq_k in 25:
		var ssq_a2: float = float(ssq_k) / 24.0 * TAU
		ssq_wpts.append(ssq_wp + Vector2(cos(ssq_a2) * 34.0,
			sin(ssq_a2) * 13.0))
	c.draw_polygon(ssq_wpts, PackedColorArray([Color(0.35, 0.72, 0.92)]))
	for ssq_k in 4:
		var ssq_rx: float = 168.0 + float(ssq_k) * 7.0
		c.draw_line(center + Vector2(ssq_rx, 104),
			center + Vector2(ssq_rx - 3, 68), Color(0.35, 0.62, 0.32), 3.5, true)
	# signpost with a star: the next word waits here
	var ssq_sign := center + Vector2(96, -58)
	c.draw_rect(Rect2(ssq_sign + Vector2(-4, 0), Vector2(8, 74)),
		Color(0.45, 0.32, 0.20))
	rrect(c, Rect2(ssq_sign + Vector2(-52, -34), Vector2(104, 44)), 12,
		Color(0.99, 0.96, 0.90), Color(0.72, 0.50, 0.28), 4)
	c.draw_polygon(star_points(ssq_sign + Vector2(-28, -12), 15, 7),
		PackedColorArray([accent()]))
	c.draw_polygon(heart_points(ssq_sign + Vector2(16, -12), 15),
		PackedColorArray([accent2()]))
	dtext(c, "=", ssq_sign + Vector2(-6, -12), 30, Color(0.35, 0.20, 0.10))
	# the jeep, mid-track
	var ssq_jp := center + Vector2(-52, 74)
	var ssq_body := Color(0.30, 0.55, 0.32)
	var ssq_dark := Color(0.16, 0.18, 0.20)
	rrect(c, Rect2(ssq_jp + Vector2(-46, -74), Vector2(66, 13)), 7,
		Color(0.92, 0.85, 0.66), Color(0.65, 0.56, 0.40), 3)
	c.draw_rect(Rect2(ssq_jp + Vector2(-42, -62), Vector2(7, 26)), ssq_dark)
	c.draw_rect(Rect2(ssq_jp + Vector2(12, -62), Vector2(7, 26)), ssq_dark)
	c.draw_circle(ssq_jp + Vector2(-6, -50), 10.5, Color(0.72, 0.50, 0.34))
	var ssq_hat := PackedVector2Array()
	for ssq_k in 21:
		var ssq_a3: float = float(ssq_k) / 20.0 * TAU
		ssq_hat.append(ssq_jp + Vector2(-6 + cos(ssq_a3) * 16.0,
			-58 + sin(ssq_a3) * 5.0))
	c.draw_polygon(ssq_hat, PackedColorArray([Color(0.85, 0.72, 0.45)]))
	rrect(c, Rect2(ssq_jp + Vector2(-15, -68), Vector2(18, 11)), 5,
		Color(0.78, 0.64, 0.40))
	rrect(c, Rect2(ssq_jp + Vector2(-58, -42), Vector2(118, 33)), 10,
		ssq_body, ssq_body.darkened(0.35), 4)
	rrect(c, Rect2(ssq_jp + Vector2(28, -49), Vector2(34, 18)), 8,
		ssq_body.lightened(0.12), ssq_body.darkened(0.35), 3)
	c.draw_circle(ssq_jp + Vector2(57, -29), 6.0, Color(1.0, 0.90, 0.45))
	for ssq_wx in [-36.0, 38.0]:
		c.draw_circle(ssq_jp + Vector2(ssq_wx, -8), 15.5, ssq_dark)
		c.draw_circle(ssq_jp + Vector2(ssq_wx, -8), 8.0,
			Color(0.75, 0.78, 0.82))
	# two meerkats blocking the track ahead of the jeep
	for ssq_i in 2:
		var ssq_mp := center + Vector2(52.0 + float(ssq_i) * 44.0, 92.0)
		var ssq_bob: float = -absf(sin(time_alive * 3.4
			+ float(ssq_i) * 1.9)) * 4.0
		var ssq_fur := Color(0.82, 0.68, 0.48)
		var ssq_mdark := Color(0.42, 0.32, 0.22)
		c.draw_line(ssq_mp + Vector2(11, -3), ssq_mp + Vector2(30, 2),
			ssq_mdark, 6.0, true)
		var ssq_bpts := PackedVector2Array()
		for ssq_k in 25:
			var ssq_a4: float = float(ssq_k) / 24.0 * TAU
			ssq_bpts.append(ssq_mp + Vector2(cos(ssq_a4) * 15.0,
				-24.0 + ssq_bob + sin(ssq_a4) * 25.0))
		c.draw_polygon(ssq_bpts, PackedColorArray([ssq_fur]))
		c.draw_circle(ssq_mp + Vector2(0, -58 + ssq_bob), 13.5, ssq_fur)
		c.draw_circle(ssq_mp + Vector2(-12, -67 + ssq_bob), 5.0, ssq_mdark)
		c.draw_circle(ssq_mp + Vector2(12, -67 + ssq_bob), 5.0, ssq_mdark)
		c.draw_circle(ssq_mp + Vector2(-5.5, -59 + ssq_bob), 4.6, ssq_mdark)
		c.draw_circle(ssq_mp + Vector2(5.5, -59 + ssq_bob), 4.6, ssq_mdark)
		c.draw_circle(ssq_mp + Vector2(-5.5, -60 + ssq_bob), 2.0, Color.WHITE)
		c.draw_circle(ssq_mp + Vector2(5.5, -60 + ssq_bob), 2.0, Color.WHITE)
		c.draw_circle(ssq_mp + Vector2(0, -51 + ssq_bob), 2.6, ssq_mdark)
	# grass tufts
	for ssq_k in 8:
		var ssq_gx: float = -158.0 + float(ssq_k) * 44.0
		for ssq_b in 3:
			c.draw_line(center + Vector2(ssq_gx, 132),
				center + Vector2(ssq_gx + float(ssq_b - 1) * 6.0, 116),
				Color(0.45, 0.62, 0.28), 3.0, true)
