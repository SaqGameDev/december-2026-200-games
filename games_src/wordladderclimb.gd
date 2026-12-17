# Word Ladder Climb — change exactly ONE letter at a time to climb
# from the start word to the summit word. Every rung must be a real
# word from the climber's dictionary and cannot repeat. Par, hints,
# undo and a dusk timer. Distinct from anagram/crossword/spelling/
# synonym/rhyme predecessors: the skill is planning a chain of
# one-letter steps.
extends "res://scripts/core.gd"

# Each puzzle is a verified solution ladder (every step differs by
# exactly one letter). Players may take any valid route through the
# dictionary; par is the solution length minus one.
var puzzles: Array = [
	["CAT", "COT", "COG", "DOG"],
	["PIG", "PIN", "PEN", "HEN"],
	["CUP", "CAP", "CAT", "HAT"],
	["FOX", "BOX", "BOG", "DOG"],
	["MAP", "MOP", "TOP"],
	["PIG", "DIG", "DOG"],
	["NET", "WET", "WEB"],
	["BUS", "BUT", "BAT", "CAT", "CAR"],
	["BED", "BET", "BOT", "TOT", "TOP"],
	["COW", "COP", "POP", "PIP", "PIG"],
	["RED", "ROD", "SOD", "SOY", "SKY"],
	["SIT", "SAT", "RAT", "RUT", "RUN"],
	["SUN", "RUN", "RAN", "RAY", "DAY"],
	["BUS", "BUT", "BOT", "BOX", "FOX"],
	["COLD", "CORD", "CARD", "WARD", "WARM"],
	["GOLD", "GOAD", "LOAD", "LEAD"],
	["MILK", "MILE", "WILE", "WINE"],
	["LOVE", "LAVE", "HAVE", "HATE"],
	["FIRE", "FARE", "WARE", "WARM"],
	["KING", "PING", "PANG", "PANT", "PAST", "PASS", "PAWS", "PAWN"],
	["FARM", "FORM", "FOAM", "FOAL", "FOIL", "SOIL"],
	["WIND", "MIND", "MILD", "MOLD", "COLD"],
	["CAKE", "CARE", "CORE", "CORD", "COLD"],
	["FISH", "FIST", "LIST", "LINT", "LINE", "LANE"],
	["MOON", "MOAN", "MEAN", "BEAN", "BEAR"],
	["BOOK", "BOON", "BOOR", "DOOR"],
	["HEAD", "HEAL", "HELL", "HILL"],
	["HAND", "BAND", "BEND", "BEAD", "HEAD"],
	["SHIP", "SHOP", "CHOP", "CHIP"],
	["STAR", "SOAR", "ROAR", "ROAD"],
	["DARK", "DARN", "BARN", "BORN"],
	["PINK", "PINE", "LINE", "LANE"],
	["GOLD", "GOLF", "WOLF"],
	["RAIN", "RAID", "SAID", "SAND"],
	["SNOW", "SLOW", "FLOW", "FLEW"],
	["BEAR", "BEER", "PEER", "PIER"],
	["WOLF", "GOLF", "GOLD", "GOOD", "FOOD", "FOOL", "POOL"],
	["FOOT", "FOOL", "POOL"],
	["LOVE", "LIVE", "LIFE"],
	["FIRE", "FIRM", "FARM"],
]
# Extra real words that open alternate routes.
var extra_words: Array = [
	"CAB", "CAN", "CAP", "CAR", "COB", "COD", "CON", "COP",
	"COW", "DAB", "DAM", "DAY", "DEN", "DEW", "DID", "DIE",
	"DIG", "DIM", "DIP", "DOE", "DOT", "FAN", "FAR", "FAT",
	"FED", "FEE", "FEN", "FEW", "FIG", "FIN", "FIR", "FIT",
	"FIX", "FOG", "FOE", "FUN", "GAP", "GAS", "GEM", "GET",
	"GIN", "GOT", "GUM", "GUN", "GUY", "HAD", "HAM", "HAS",
	"HAT", "HAY", "HEN", "HER", "HEW", "HEX", "HID", "HIM",
	"HIP", "HIS", "HIT", "HOG", "HOP", "HOT", "HOW", "HUB",
	"HUG", "HUM", "HUT", "ICE", "ILL", "INK", "INN", "ION",
	"JAM", "JAR", "JAW", "JET", "JOB", "JOY", "JUG", "KEG",
	"KEN", "KEY", "KID", "KIN", "KIT", "LAB", "LAD", "LAG",
	"LAP", "LAW", "LAY", "LED", "LEG", "LET", "LID", "LIE",
	"LIP", "LIT", "LOG", "LOT", "LOW", "MAD", "MAN", "MAP",
	"MAR", "MAT", "MAY", "MEN", "MET", "MEW", "MIX", "MOB",
	"MOP", "MOW", "MUD", "MUG", "NAP", "NET", "NEW", "NOD",
	"NOR", "NOT", "NOW", "NUT", "OAK", "OAT", "ODD", "OIL",
	"OLD", "ONE", "OPT", "ORB", "ORE", "OUR", "OUT", "OWL",
	"OWN", "PAD", "PAL", "PAN", "PAP", "PAR", "PAT", "PAW",
	"PAY", "PEA", "PEG", "PEN", "PEP", "PER", "PET", "PEW",
	"PIE", "PIG", "PIN", "PIP", "PIT", "POD", "POP", "POT",
	"POW", "PUB", "PUN", "PUP", "PUT", "RAG", "RAM", "RAN",
	"RAP", "RAT", "RAW", "RAY", "RED", "REF", "RIB", "RID",
	"RIG", "RIM", "RIP", "ROB", "ROD", "ROE", "ROT", "ROW",
	"RUB", "RUE", "RUG", "RUM", "RUN", "RUT", "RYE", "SAD",
	"SAG", "SAP", "SAT", "SAW", "SAY", "SEA", "SEE", "SET",
	"SEW", "SHE", "SHY", "SIN", "SIP", "SIR", "SIT", "SIX",
	"SKI", "SKY", "SLY", "SOB", "SOD", "SON", "SOP", "SOT",
	"SOW", "SOY", "SPA", "SPY", "STY", "SUB", "SUE", "SUM",
	"SUN", "TAB", "TAD", "TAG", "TAM", "TAN", "TAP", "TAR",
	"TAX", "TEA", "TEN", "THE", "THY", "TIC", "TIE", "TIN",
	"TIP", "TOE", "TOG", "TOM", "TON", "TOO", "TOP", "TOT",
	"TOW", "TOY", "TRY", "TUB", "TUG", "TWO", "USE", "VAN",
	"VAT", "VET", "VIA", "VOW", "WAD", "WAG", "WAN", "WAR",
	"WAS", "WAX", "WAY", "WEB", "WED", "WEE", "WET", "WHO",
	"WHY", "WIG", "WIN", "WIT", "WOE", "WOK", "WON", "YAK",
	"YAM", "YAP", "YAW", "YEA", "YEN", "YEP", "YES", "YET",
	"YEW", "YOU", "ZAP", "ZEN", "ZIP", "ZOO", "BALE", "BALL",
	"BAND", "BANK", "BARE", "BARK", "BARN", "BASE", "BASH", "BATH",
	"BEAD", "BEAK", "BEAM", "BEAN", "BEAR", "BEAT", "BELL", "BELT",
	"BEND", "BENT", "BEST", "BILL", "BIND", "BIRD", "BITE", "BLOW",
	"BLUE", "BOAT", "BOLD", "BOLT", "BOND", "BONE", "BOOK", "BOON",
	"BOOR", "BOOT", "BORN", "BOSS", "BOWL", "BULK", "BULL", "BUMP",
	"BURN", "BUSH", "BUSY", "CAGE", "CAKE", "CALL", "CALM", "CAME",
	"CAMP", "CANE", "CARD", "CARE", "CARP", "CART", "CASE", "CASH",
	"CAST", "CAVE", "CELL", "CHAP", "CHAT", "CHEW", "CHIN", "CHIP",
	"CHOP", "CITY", "CLAM", "CLAP", "CLAW", "CLAY", "CLIP", "CLUB",
	"CLUE", "COAL", "COAT", "CODE", "COIL", "COIN", "COLD", "COLT",
	"COMB", "COME", "CONE", "COOK", "COOL", "COPE", "COPY", "CORD",
	"CORE", "CORK", "CORN", "COST", "COVE", "CRAB", "CREW", "CRIB",
	"CROP", "CROW", "CUBE", "CURE", "CURL", "CUTE", "DALE", "DAME",
	"DAMP", "DANE", "DARE", "DARK", "DARN", "DART", "DASH", "DATE",
	"DAWN", "DAYS", "DEAD", "DEAF", "DEAL", "DEAN", "DEAR", "DEBT",
	"DECK", "DEED", "DEEM", "DEEP", "DEER", "DELL", "DENT", "DESK",
	"DIAL", "DICE", "DIED", "DIET", "DIME", "DINE", "DIRE", "DIRT",
	"DISH", "DISK", "DIVE", "DOCK", "DOES", "DOLL", "DOME", "DONE",
	"DOOR", "DOSE", "DOVE", "DOWN", "DRAG", "DRAW", "DROP", "DRUM",
	"DUCK", "DUDE", "DUEL", "DULL", "DUNE", "DUSK", "DUST", "DUTY",
	"EACH", "EARL", "EARN", "EASE", "EAST", "EASY", "ECHO", "EDGE",
	"EDIT", "ELK", "ELM", "ELSE", "EMIT", "ENDS", "EPIC", "EVEN",
	"EVER", "EVIL", "EXAM", "EXIT", "EYES", "FACE", "FACT", "FADE",
	"FAIL", "FAIN", "FAIR", "FAKE", "FALL", "FAME", "FANG", "FARM",
	"FAST", "FATE", "FAWN", "FEAR", "FEAT", "FEED", "FEEL", "FEET",
	"FELL", "FELT", "FEND", "FERN", "FEST", "FILE", "FILL", "FILM",
	"FIND", "FINE", "FINN", "FIRE", "FIRM", "FISH", "FIST", "FIVE",
	"FLAG", "FLAP", "FLAT", "FLAW", "FLAX", "FLEA", "FLED", "FLEE",
	"FLEW", "FLIP", "FLOG", "FLOP", "FLOW", "FOAL", "FOAM", "FOIL",
	"FOLD", "FOLK", "FOND", "FONT", "FOOD", "FOOL", "FOOT", "FORD",
	"FORE", "FORK", "FORM", "FORT", "FOUL", "FOUR", "FOWL", "FREE",
	"FROG", "FROM", "FUEL", "FULL", "FUME", "FUND", "FUNK", "FURL",
	"FURY", "FUSE", "FUSS", "GAIN", "GALE", "GAME", "GANG", "GAPE",
	"GARB", "GASH", "GASP", "GATE", "GAVE", "GAZE", "GEAR", "GENE",
	"GENT", "GIFT", "GILD", "GILL", "GILT", "GIRD", "GIRL", "GIST",
	"GIVE", "GLAD", "GLEN", "GLIB", "GLUE", "GLUM", "GLUT", "GOAD",
	"GOAL", "GOAT", "GOLD", "GOLF", "GONE", "GONG", "GOOD", "GORE",
	"GOWN", "GRAB", "GRAY", "GREW", "GREY", "GRID", "GRIM", "GRIN",
	"GRIP", "GRIT", "GROW", "GRUB", "GULF", "GULL", "GULP", "GUST",
	"HAIL", "HAIR", "HALE", "HALF", "HALL", "HALT", "HAND", "HANG",
	"HARD", "HARE", "HARK", "HARM", "HARP", "HASH", "HAST", "HATE",
	"HAUL", "HAVE", "HAWK", "HAZE", "HEAD", "HEAL", "HEAP", "HEAR",
	"HEAT", "HEED", "HEEL", "HEIR", "HELD", "HELL", "HELM", "HELP",
	"HERB", "HERD", "HERE", "HERO", "HIDE", "HIGH", "HIKE", "HILL",
	"HILT", "HIND", "HINT", "HIRE", "HISS", "HIVE", "HOAR", "HOBO",
	"HOED", "HOGS", "HOLD", "HOLE", "HOLY", "HOME", "HONE", "HOOD",
	"HOOF", "HOOK", "HOOP", "HOOT", "HOPE", "HORN", "HOSE", "HOST",
	"HOUR", "HOWL", "HUGE", "HULL", "HUMP", "HUNG", "HUNT", "HURL",
	"HURT", "HUSH", "HUSK", "HUTS", "ICON", "IDEA", "IDLE", "IDOL",
	"INCH", "INNS", "INTO", "IRON", "ISLE", "ITEM", "JAIL", "JAKE",
	"JANE", "JARS", "JAZZ", "JEAN", "JEEP", "JEER", "JELL", "JERK",
	"JEST", "JETS", "JILL", "JILT", "JINX", "JOBS", "JOGS", "JOIN",
	"JOKE", "JOLT", "JOTS", "JOYS", "JUMP", "JUNE", "JUNK", "JURY",
	"JUST", "KEEL", "KEEN", "KEEP", "KELP", "KEPT", "KICK", "KILL",
	"KILN", "KIND", "KING", "KISS", "KITE", "KNEE", "KNEW", "KNIT",
	"KNOB", "KNOT", "KNOW", "LACE", "LACK", "LACY", "LADY", "LAID",
	"LAIN", "LAIR", "LAKE", "LAMB", "LAME", "LAMP", "LAND", "LANE",
	"LARK", "LASH", "LASS", "LAST", "LATE", "LATH", "LAUD", "LAVA",
	"LAWN", "LAWS", "LAYS", "LAZY", "LEAD", "LEAF", "LEAK", "LEAN",
	"LEAP", "LEFT", "LEND", "LENS", "LENT", "LESS", "LEST", "LETS",
	"LIAR", "LICE", "LICK", "LIDS", "LIED", "LIEN", "LIFE", "LIFT",
	"LIKE", "LILY", "LIMB", "LIME", "LIMP", "LINE", "LINK", "LINT",
	"LION", "LIPS", "LIST", "LIVE", "LOAD", "LOAF", "LOAM", "LOAN",
	"LOBE", "LOCK", "LOFT", "LOGO", "LONE", "LONG", "LOOK", "LOOM",
	"LOOP", "LOOT", "LOPE", "LORE", "LOSE", "LOSS", "LOST", "LOTS",
	"LOUD", "LOVE", "LUCK", "LULL", "LUMP", "LUNG", "LURE", "LURK",
	"LUSH", "LUST", "LUTE", "LYNX", "LYRE", "MACE", "MADE", "MAID",
	"MAIL", "MAIN", "MAKE", "MALE", "MALL", "MALT", "MANE", "MANY",
	"MARE", "MARK", "MARS", "MART", "MASH", "MASK", "MASS", "MAST",
	"MATE", "MATH", "MAZE", "MEAD", "MEAL", "MEAN", "MEAT", "MEET",
	"MELD", "MELT", "MEMO", "MEND", "MENU", "MERE", "MESH", "MESS",
	"MICE", "MILD", "MILE", "MILK", "MILL", "MILT", "MIME", "MIND",
	"MINE", "MINT", "MIRE", "MISS", "MIST", "MITE", "MOAN", "MOAT",
	"MOCK", "MODE", "MOLD", "MOLE", "MOLL", "MOLT", "MOMO", "MONK",
	"MOOD", "MOON", "MOOR", "MOOT", "MORE", "MORN", "MOSS", "MOST",
	"MOTH", "MOVE", "MUCH", "MULE", "MULL", "MUSE", "MUSH", "MUST",
	"MUTE", "MYTH", "NAIL", "NAME", "NAPE", "NAVY", "NEAR", "NEAT",
	"NECK", "NEED", "NEST", "NEWS", "NEXT", "NICE", "NICK", "NINE",
	"NOAH", "NODE", "NONE", "NOON", "NORM", "NOSE", "NOTE", "NOUN",
	"NOVA", "NUDE", "NULL", "NUMB", "NUNS", "NUTS", "OAKS", "OARS",
	"OATH", "OATS", "OBEY", "ODDS", "ODES", "OILS", "OILY", "OKAY",
	"OMEN", "OMIT", "ONCE", "ONES", "ONLY", "ONTO", "ONYX", "OPAL",
	"OPEN", "ORAL", "ORCA", "OREO", "OVAL", "OVEN", "OVER", "OWED",
	"OWES", "OWLS", "OWNS", "PACE", "PACK", "PACT", "PAGE", "PAID",
	"PAIL", "PAIN", "PAIR", "PALE", "PALM", "PANE", "PANG", "PANT",
	"PAPA", "PARE", "PARK", "PART", "PASS", "PAST", "PATH", "PAWN",
	"PAWS", "PAYS", "PEAK", "PEAL", "PEAR", "PEAT", "PECK", "PEEL",
	"PEEP", "PEER", "PEGS", "PELT", "PEND", "PENS", "PEON", "PEPS",
	"PERK", "PEST", "PETS", "PICK", "PIED", "PIER", "PIES", "PIGS",
	"PIKE", "PILE", "PILL", "PINE", "PING", "PINK", "PINS", "PINT",
	"PIPE", "PITA", "PITS", "PITY", "PLAN", "PLAY", "PLEA", "PLOD",
	"PLOP", "PLOT", "PLOW", "PLOY", "PLUG", "PLUM", "PLUS", "POCK",
	"POEM", "POET", "POKE", "POLE", "POLL", "POLO", "POND", "PONY",
	"POOL", "POOR", "POPE", "PORE", "PORK", "PORT", "POSE", "POSH",
	"POST", "POTS", "POUR", "POUT", "PRAY", "PREP", "PREY", "PUSH",
	"PUTS", "QUAD", "RACE", "RACK", "RAFT", "RAGE", "RAID", "RAIL",
	"RAIN", "RAKE", "RAMP", "RANG", "RANK", "RANT", "RARE", "RASH",
	"RASP", "RATE", "RAVE", "RAYS", "READ", "REAL", "REAM", "REAP",
	"REAR", "REED", "REEF", "REEL", "REIN", "RELY", "REND", "RENT",
	"REST", "RICE", "RICH", "RIDE", "RIFE", "RIFT", "RIGS", "RILE",
	"RILL", "RIME", "RIND", "RING", "RINK", "RIOT", "RIPE", "RISE",
	"RISK", "RITE", "ROAD", "ROAM", "ROAN", "ROAR", "ROBE", "ROCK",
	"RODE", "RODS", "ROES", "ROLE", "ROLL", "ROOF", "ROOK", "ROOM",
	"ROOT", "ROPE", "ROSE", "ROSY", "ROTE", "ROTS", "ROVE", "ROWS",
	"RUBE", "RUBY", "RUDE", "RUES", "RUFF", "RUGS", "RUIN", "RULE",
	"RUMP", "RUNS", "RUNT", "RUSE", "RUSH", "RUSK", "RUST", "RUTH",
	"RUTS", "SACK", "SAFE", "SAGE", "SAGO", "SAID", "SAIL", "SAKE",
	"SALE", "SALT", "SAME", "SAND", "SANE", "SANG", "SANK", "SARI",
	"SASH", "SASS", "SATE", "SAVE", "SAWN", "SAWS", "SAYS", "SCAB",
	"SCAN", "SCAR", "SCAT", "SEAL", "SEAM", "SEAR", "SEAS", "SEAT",
	"SECT", "SEED", "SEEK", "SEEL", "SEEM", "SEEN", "SEEP", "SEER",
	"SEES", "SELF", "SELL", "SEND", "SENT", "SETS", "SEWN", "SEWS",
	"SHAG", "SHED", "SHOD", "SHOE", "SICK", "SIDE", "SIDS", "SILK",
	"SILL", "SIMS", "SING", "SKEW", "SLAB", "SLIM", "SLIT", "SLOE",
	"SLOG", "SLOT", "SLOW", "SLUG", "SLUM", "SLUR", "SLUT", "SMOG",
	"SMUG", "SMUT", "SNAG", "SNAP", "SNIP", "SNIT", "SNOB", "SNOT",
	"SNOW", "SNUB", "SOAK", "SOAP", "SOAR", "SODA", "SODS", "SOFA",
	"SOFT", "SOIL", "SOLD", "SOLE", "SOLO", "SOME", "SONG", "SONS",
	"SOON", "SOOT", "SOPH", "SOPS", "SORE", "SORT", "SOUL", "SOUP",
	"SOUR", "SOWN", "SOWS", "SOYA", "SPAG", "SPAN", "SPAY", "SPED",
	"SPEK", "SPEW", "SPIN", "SPIT", "SPIV", "SPOT", "SPRY", "SPUD",
	"SPUE", "SPUG", "SPUN", "SPUR", "STAB", "STAG", "STAR", "STAY",
	"STEM", "STEP", "STET", "STEW", "STID", "STIE", "STIR", "STOB",
]

var dict_words: Dictionary = {}
var deck: Array = []
var deck_i: int = 0
var solution: Array = []
var start_word: String = ""
var target_word: String = ""
var current_word: String = ""
var pending_word: String = ""
var path: Array = []
var selected_slot: int = 0
var moves: int = 0
var par: int = 3
var climbs_done: int = 0
var climbs_target: int = 4
var hints_left: int = 3
var time_left: float = 240.0
var time_total: float = 240.0
var finished: bool = false
var phase: String = "play"  # play | celebrate
var fb_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var altitude: int = 0
var scored_words: Dictionary = {}
var bot_wait: int = 40
var bot_stage: int = 0
var last_sec: int = -1
var shake_t: float = 0.0

const KEYS: Array = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]

func game_config() -> Dictionary:
	return {
		"title": "Word Ladder Climb",
		"subtitle": "One letter at a time. Reach the summit word.",
		"howto": "Climb from the start word to the summit word by changing exactly ONE letter on every rung. Tap a letter tile, tap a keyboard letter to change it, then press CLIMB. Every rung must be a real word in the climber's dictionary, and you cannot repeat a word on the same climb.\n\nBeat par for bonus points, use UNDO to step back down, and spend your three HINTs wisely — a hint shows the next rung of a known route. A rejected rung costs 3 seconds. Finish the target number of climbs before dusk falls. Higher levels bring four-letter words and less time.",
		"hint": "Change one letter, then CLIMB",
		"motif": "wordladder",
		"has_levels": true,
		"bg_top": Color(0.10, 0.16, 0.34), "bg_bot": Color(0.36, 0.22, 0.42),
		"accent": Color(1.0, 0.72, 0.28), "accent2": Color(0.45, 0.90, 0.72),
		"panel": Color(0.10, 0.14, 0.30, 0.94),
	}

func _build_dict() -> void:
	if not dict_words.is_empty():
		return
	for p in puzzles:
		for w in p:
			dict_words[str(w)] = true
	for w in extra_words:
		dict_words[str(w)] = true

func reset_game() -> void:
	_build_dict()
	climbs_target = mini(8, 3 + level)
	climbs_done = 0
	hints_left = 3
	altitude = 0
	finished = false
	time_total = maxf(150.0, 270.0 - float(level - 1) * 15.0)
	time_left = time_total
	last_sec = -1
	# deck: level 1-2 three-letter ladders, then four-letter, then all
	deck.clear()
	for i in puzzles.size():
		var wlen: int = str(puzzles[i][0]).length()
		if level <= 2 and wlen == 3:
			deck.append(i)
		elif level >= 3 and level <= 4 and wlen == 4:
			deck.append(i)
		elif level >= 5:
			deck.append(i)
	if deck.is_empty():
		for i in puzzles.size():
			deck.append(i)
	deck.shuffle()
	deck_i = 0
	_next_climb()
	msg = "Climb %d ladders before dusk!" % climbs_target
	msg_t = 2.6

func _next_climb() -> void:
	if deck_i >= deck.size():
		deck.shuffle()
		deck_i = 0
	solution = puzzles[int(deck[deck_i])].duplicate()
	deck_i += 1
	start_word = str(solution[0])
	target_word = str(solution[solution.size() - 1])
	current_word = start_word
	pending_word = current_word
	path = [start_word]
	moves = 0
	scored_words = {start_word: true}
	par = solution.size() - 1
	selected_slot = 0
	phase = "play"
	bot_wait = 40
	bot_stage = 0

func _diff_count(a: String, b: String) -> int:
	if a.length() != b.length():
		return 99
	var d := 0
	for i in a.length():
		if a[i] != b[i]:
			d += 1
	return d

func _tile_rect(i: int) -> Rect2:
	var n := current_word.length()
	var tw := 104.0
	var gap := 16.0
	var total := float(n) * tw + float(n - 1) * gap
	var x0 := (W() - total) * 0.5
	return Rect2(x0 + float(i) * (tw + gap), 300.0, tw, 118.0)

func _key_rect(row: int, col: int) -> Rect2:
	var letters: String = KEYS[row]
	var kw := 62.0
	var gap := 7.0
	var total := float(letters.length()) * kw + float(letters.length() - 1) * gap
	var x0 := (W() - total) * 0.5
	return Rect2(x0 + float(col) * (kw + gap), 852.0 + float(row) * 96.0, kw, 84.0)

func _btn_rect(i: int) -> Rect2:
	# 0 UNDO, 1 HINT, 2 CLIMB
	return Rect2(36.0 + float(i) * 224.0, 716.0, 208.0, 92.0)

func press(pos: Vector2) -> void:
	if finished or phase != "play":
		return
	for i in current_word.length():
		if _tile_rect(i).has_point(pos):
			selected_slot = i
			sfx("tap", 1.1)
			return
	for r in KEYS.size():
		var letters: String = KEYS[r]
		for c in letters.length():
			if _key_rect(r, c).has_point(pos):
				_set_letter(letters[c])
				return
	for i in 3:
		if _btn_rect(i).has_point(pos):
			if i == 0:
				_undo()
			elif i == 1:
				_hint()
			else:
				_submit()
			return

func _set_letter(ch: String) -> void:
	var w := pending_word
	if selected_slot < 0 or selected_slot >= w.length():
		return
	pending_word = w.substr(0, selected_slot) + ch + w.substr(selected_slot + 1)
	sfx("tap", 1.25)
	if selected_slot < pending_word.length() - 1:
		pass  # stay on the slot; one change per rung

func _reject(why: String) -> void:
	msg = why
	msg_t = 2.4
	shake_t = 0.35
	sfx("fail", 0.85)
	buzz(45)
	do_shake(4.0)
	time_left = maxf(0.0, time_left - 3.0)

func _submit() -> void:
	var w := pending_word
	if w == current_word:
		_reject("Change one letter first!")
		return
	if _diff_count(w, current_word) != 1:
		_reject("Only ONE letter may change!")
		return
	if path.has(w):
		_reject("Already stood on %s!" % w)
		return
	if not dict_words.has(w):
		_reject("%s is not in the dictionary." % w)
		return
	current_word = w
	pending_word = w
	path.append(w)
	moves += 1
	# each rung scores once per climb: undoing and re-climbing
	# the same word cannot farm points or altitude
	if not scored_words.has(w):
		scored_words[w] = true
		altitude += 120
		add_score(40)
	popup(Vector2(W() * 0.5, 470), "+40  %s" % w, accent2())
	sfx("collect", 1.0 + float(mini(moves, 6)) * 0.05)
	buzz(16)
	burst(Vector2(W() * 0.5, 360), accent(), 14, 240.0)
	if w == target_word:
		var par_bonus := maxi(0, (par + 2 - moves)) * 60
		var pts := 250 + par_bonus
		add_score(pts)
		climbs_done += 1
		phase = "celebrate"
		fb_t = 1.4
		msg = "Summit! %s in %d moves (par %d) +%d" % [w, moves, par, pts]
		msg_t = 3.0
		sfx("levelup", 1.0)
		burst(Vector2(W() * 0.5, 240), accent(), 34, 340.0)
	else:
		msg = "%s — %d move%s, par %d" % [w, moves, "" if moves == 1 else "s", par]
		msg_t = 2.0

func _undo() -> void:
	if path.size() <= 1:
		msg = "Already at the foot of the ladder."
		msg_t = 2.0
		sfx("tap", 0.8)
		return
	path.pop_back()
	current_word = str(path[path.size() - 1])
	pending_word = current_word
	moves = maxi(0, moves - 1)
	msg = "Stepped back down to %s." % current_word
	msg_t = 2.0
	sfx("tap", 0.9)

func _hint() -> void:
	if hints_left <= 0:
		msg = "No hints left — trust your boots!"
		msg_t = 2.2
		sfx("fail", 0.9)
		return
	# next rung on the known route from the furthest solution word
	# the player has reached; else from the start of the solution.
	var idx := solution.find(current_word)
	var nxt := ""
	if idx >= 0 and idx < solution.size() - 1:
		nxt = str(solution[idx + 1])
	else:
		# find a solution word one step away, else reveal solution[1]
		for w in solution:
			if _diff_count(str(w), current_word) == 1 and not path.has(str(w)):
				nxt = str(w)
				break
		if nxt == "":
			msg = "Hint: undo toward %s." % str(solution[0])
			msg_t = 2.6
			hints_left -= 1
			sfx("tap", 1.2)
			return
	hints_left -= 1
	pending_word = nxt
	for i in nxt.length():
		if nxt[i] != current_word[i]:
			selected_slot = i
	msg = "Hint rung: %s — press CLIMB!" % nxt
	msg_t = 2.8
	sfx("collect", 1.3)
	burst(Vector2(W() * 0.5, 360), accent2(), 12, 200.0)

func tick_game(delta: float) -> void:
	if finished:
		return
	msg_t = maxf(0.0, msg_t - delta)
	shake_t = maxf(0.0, shake_t - delta)
	if phase == "celebrate":
		fb_t -= delta
		if fb_t <= 0.0:
			if climbs_done >= climbs_target:
				finished = true
				var bonus := int(time_left) * 2 + hints_left * 50
				add_score(bonus)
				game_over(true, "All %d summits reached at %d m! Dusk bonus +%d." % [climbs_target, altitude, bonus])
			else:
				_next_climb()
				msg = "Next climb: %s to %s (par %d)" % [start_word, target_word, par]
				msg_t = 2.6
		return
	time_left -= delta
	var sec := int(ceil(time_left))
	if sec != last_sec:
		last_sec = sec
		if sec <= 10 and sec > 0:
			sfx("tap", 1.4)
	if time_left <= 0.0:
		time_left = 0.0
		finished = true
		game_over(false, "Dusk fell at %d m — %d of %d climbs done." % [altitude, climbs_done, climbs_target])

func hud_text() -> String:
	return "Lv%d %d/%d %dm" % [level, climbs_done, climbs_target, altitude]

func _draw_mountain(c: Control) -> void:
	var w := W()
	# dusk sky sun + layered peaks
	c.draw_circle(Vector2(w - 110, 150), 44, Color(1.0, 0.78, 0.42, 0.9))
	c.draw_circle(Vector2(w - 110, 150), 62, Color(1.0, 0.72, 0.35, 0.25))
	var far := PackedVector2Array([Vector2(0, 470), Vector2(150, 250),
		Vector2(300, 470), Vector2(450, 230), Vector2(600, 470),
		Vector2(w, 300), Vector2(w, 520), Vector2(0, 520)])
	c.draw_polygon(far, PackedColorArray([Color(0.22, 0.26, 0.48, 0.85)]))
	var near := PackedVector2Array([Vector2(0, 560), Vector2(210, 330),
		Vector2(430, 560), Vector2(580, 380), Vector2(w, 560),
		Vector2(w, 700), Vector2(0, 700)])
	c.draw_polygon(near, PackedColorArray([Color(0.16, 0.30, 0.36, 0.95)]))
	# snow caps
	for peak in [Vector2(150, 250), Vector2(450, 230), Vector2(210, 330)]:
		var cap := PackedVector2Array([peak + Vector2(-34, 42),
			peak, peak + Vector2(34, 42), peak + Vector2(14, 30),
			peak + Vector2(0, 44), peak + Vector2(-14, 30)])
		c.draw_polygon(cap, PackedColorArray([Color(0.96, 0.97, 1.0, 0.95)]))
	# pine silhouettes
	for i in 9:
		var px := 40.0 + float(i) * 80.0
		var py := 668.0 + float(i % 3) * 10.0
		c.draw_rect(Rect2(px - 4, py - 26, 8, 28), Color(0.10, 0.16, 0.14))
		var tri := PackedVector2Array([Vector2(px - 24, py - 20),
			Vector2(px, py - 78), Vector2(px + 24, py - 20)])
		c.draw_polygon(tri, PackedColorArray([Color(0.08, 0.28, 0.24)]))

func draw_game(c: Control) -> void:
	var w := W()
	_draw_mountain(c)
	# summit banner: start -> target
	rrect(c, Rect2(36, 116, w - 72, 84), 26, panel_col(), Color(1, 1, 1, 0.30), 2)
	dtext(c, "%s  →  %s" % [start_word, target_word], Vector2(w * 0.5, 148), 40, ink())
	dtext(c, "par %d · moves %d · hints %d" % [par, moves, hints_left],
		Vector2(w * 0.5, 184), 27, accent2())
	# ladder rails behind the tiles
	var top_y := 268.0
	var bot_y := 470.0
	for sx in [w * 0.5 - 150.0, w * 0.5 + 150.0]:
		c.draw_line(Vector2(sx, top_y), Vector2(sx, bot_y), Color(0.55, 0.38, 0.22), 10.0, true)
	for i in 5:
		var ry := top_y + 24.0 + float(i) * 44.0
		c.draw_line(Vector2(w * 0.5 - 150, ry), Vector2(w * 0.5 + 150, ry),
			Color(0.72, 0.52, 0.30), 8.0, true)
	# climber dot rides the ladder by progress
	var prog := clampf(float(moves) / float(maxi(par, 1)), 0.0, 1.0)
	var cy := bot_y - prog * (bot_y - top_y - 30.0)
	c.draw_circle(Vector2(w * 0.5 + 186, cy), 17, accent())
	c.draw_circle(Vector2(w * 0.5 + 186, cy - 24), 11, Color(0.98, 0.80, 0.62))
	c.draw_arc(Vector2(w * 0.5 + 186, cy - 28), 12.0, PI, TAU, 16,
		Color(0.85, 0.30, 0.28), 7.0, true)
	# letter tiles (pending word; changed letter highlighted)
	var shake_x := sin(time_alive * 60.0) * 7.0 if shake_t > 0.0 else 0.0
	for i in pending_word.length():
		var r := _tile_rect(i)
		r.position.x += shake_x
		var changed := pending_word[i] != current_word[i]
		var fill := Color(1.0, 0.86, 0.45) if changed else Color(0.97, 0.94, 0.86)
		var edge := accent() if i == selected_slot else Color(0.45, 0.32, 0.20)
		rrect(c, Rect2(r.position + Vector2(0, 6), r.size), 24, Color(0, 0, 0, 0.25))
		rrect(c, r, 24, fill, edge, 5 if i == selected_slot else 3)
		dtext(c, pending_word[i], r.get_center() + Vector2(0, 4), 62,
			Color(0.24, 0.16, 0.30))
		if i == selected_slot:
			var bob := sin(time_alive * 6.0) * 4.0
			var tri := PackedVector2Array([
				Vector2(r.get_center().x - 14, r.position.y - 26 + bob),
				Vector2(r.get_center().x + 14, r.position.y - 26 + bob),
				Vector2(r.get_center().x, r.position.y - 8 + bob)])
			c.draw_polygon(tri, PackedColorArray([accent()]))
	# path trail pill
	rrect(c, Rect2(36, 500, w - 72, 64), 24, Color(0, 0, 0, 0.45))
	var trail := " → ".join(path)
	if path.size() > 5:
		trail = "… → " + " → ".join(path.slice(path.size() - 4))
	var fs := 30
	while fs > 26 and font_bold.get_string_size(trail,
			HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > 620.0:
		fs -= 1
	dtext(c, trail, Vector2(w * 0.5, 532), fs, ink())
	# dusk timer bar
	rrect(c, Rect2(36, 584, w - 72, 34), 17, Color(0, 0, 0, 0.45))
	var tf := clampf(time_left / time_total, 0.0, 1.0)
	if tf > 0.01:
		rrect(c, Rect2(36, 584, (w - 72.0) * tf, 34), 17,
			Color(1.0, 0.45, 0.38) if time_left < 30.0 else accent2())
	rrect(c, Rect2(w * 0.5 - 104, 586, 208, 30), 15, Color(0, 0, 0, 0.62))
	dtext(c, "dusk in %ds" % int(ceil(time_left)), Vector2(w * 0.5, 601), 26,
		Color(1, 1, 1))
	# message pill
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(36, 634, w - 72, 58), 24, Color(0, 0, 0, 0.52))
		var mfs := 29
		while mfs > 24 and font_bold.get_string_size(msg,
				HORIZONTAL_ALIGNMENT_LEFT, -1, mfs).x > 624.0:
			mfs -= 1
		dtext(c, msg, Vector2(w * 0.5, 663), mfs, ink())
	# buttons
	var labels: Array = ["↩ UNDO", "✦ HINT %d" % hints_left, "CLIMB ▲"]
	for i in 3:
		var r := _btn_rect(i)
		var fill := accent() if i == 2 else panel_col()
		var tcol := Color(0.30, 0.18, 0.05) if i == 2 else ink()
		if i == 1 and hints_left <= 0:
			fill = Color(0.30, 0.30, 0.36, 0.9)
			tcol = Color(0.75, 0.75, 0.80)
		rrect(c, Rect2(r.position + Vector2(0, 5), r.size), 26, Color(0, 0, 0, 0.25))
		rrect(c, r, 26, fill, Color(1, 1, 1, 0.35), 2)
		dtext(c, str(labels[i]), r.get_center() + Vector2(0, 2), 34, tcol)
	# keyboard
	for r in KEYS.size():
		var letters: String = KEYS[r]
		for col_i in letters.length():
			var kr := _key_rect(r, col_i)
			var is_pending := selected_slot < pending_word.length() \
				and pending_word[selected_slot] == letters[col_i] \
				and pending_word != current_word
			rrect(c, kr, 16, Color(1.0, 0.86, 0.45) if is_pending \
				else Color(0.97, 0.94, 0.86), Color(0.45, 0.32, 0.20), 2)
			dtext(c, letters[col_i], kr.get_center() + Vector2(0, 2), 36,
				Color(0.24, 0.16, 0.30))

func _bot_next_word() -> String:
	var idx := solution.find(current_word)
	if idx >= 0 and idx < solution.size() - 1:
		return str(solution[idx + 1])
	return ""

func selftest_step(_i: int) -> void:
	# climb the known route like a good player: tap slot, tap key,
	# press CLIMB — one action every few steps so screenshots show
	# real mid-climb play and the level is not won instantly.
	if finished or phase != "play":
		return
	bot_wait -= 1
	if bot_wait > 0:
		return
	var nxt := _bot_next_word()
	if nxt == "":
		bot_wait = 30
		return
	if bot_stage == 0:
		for i in nxt.length():
			if nxt[i] != current_word[i]:
				press(_tile_rect(i).get_center())
				break
		bot_stage = 1
		bot_wait = 6
	elif bot_stage == 1:
		var ch := ""
		for i in nxt.length():
			if nxt[i] != current_word[i]:
				ch = nxt[i]
		for r in KEYS.size():
			var letters: String = KEYS[r]
			var cidx := letters.find(ch)
			if cidx >= 0:
				press(_key_rect(r, cidx).get_center())
				break
		bot_stage = 2
		bot_wait = 6
	else:
		press(_btn_rect(2).get_center())
		bot_stage = 0
		bot_wait = 16

# Menu motif (extracted verbatim from core draw_menu_art, "wordladder" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	center.y += 26
	# dusk mountain, ladder of word rungs CAT->DOG, climber, flag
	var wlc_panel := Rect2(center + Vector2(-196, -152),
		Vector2(392, 304))
	rrect(c, wlc_panel, 30, Color(0.13, 0.20, 0.42))
	c.draw_circle(center + Vector2(128, -104), 30,
		Color(1.0, 0.78, 0.42))
	c.draw_circle(center + Vector2(128, -104), 44,
		Color(1.0, 0.72, 0.35, 0.28))
	var wlc_peak := PackedVector2Array([
		center + Vector2(-196, 152), center + Vector2(-60, -118),
		center + Vector2(30, 30), center + Vector2(110, -86),
		center + Vector2(196, 152)])
	c.draw_polygon(wlc_peak,
		PackedColorArray([Color(0.20, 0.34, 0.40)]))
	var wlc_cap := PackedVector2Array([
		center + Vector2(-88, -70), center + Vector2(-60, -118),
		center + Vector2(-32, -70), center + Vector2(-48, -84),
		center + Vector2(-60, -66), center + Vector2(-72, -84)])
	c.draw_polygon(wlc_cap,
		PackedColorArray([Color(0.96, 0.97, 1.0)]))
	# ladder rails + rungs
	for wlc_sx in [-58.0, 58.0]:
		c.draw_line(center + Vector2(wlc_sx, -118),
			center + Vector2(wlc_sx, 138),
			Color(0.55, 0.38, 0.22), 9.0, true)
	var wlc_words: Array = ["DOG", "COG", "COT", "CAT"]
	for wlc_i in 4:
		var wlc_y: float = -96.0 + float(wlc_i) * 62.0
		c.draw_line(center + Vector2(-58, wlc_y + 20),
			center + Vector2(58, wlc_y + 20),
			Color(0.72, 0.52, 0.30), 8.0, true)
		for wlc_j in 3:
			var wlc_r := Rect2(center + Vector2(
				-52.0 + float(wlc_j) * 37.0, wlc_y - 16.0),
				Vector2(32, 34))
			var wlc_fill := Color(1.0, 0.86, 0.45) \
				if wlc_i == 1 and wlc_j == 1 \
				else Color(0.97, 0.94, 0.86)
			rrect(c, wlc_r, 8, wlc_fill,
				Color(0.45, 0.32, 0.20), 2)
			dtext(c, str(wlc_words[wlc_i])[wlc_j],
				wlc_r.get_center() + Vector2(0, 1), 26,
				Color(0.24, 0.16, 0.30))
	# summit flag
	c.draw_line(center + Vector2(0, -118),
		center + Vector2(0, -152), Color(0.92, 0.92, 0.95), 5.0, true)
	var wlc_flag := PackedVector2Array([
		center + Vector2(0, -152), center + Vector2(44, -140),
		center + Vector2(0, -128)])
	c.draw_polygon(wlc_flag, PackedColorArray([accent()]))
	# climber on the second rung
	var wlc_cl := center + Vector2(88, -18)
	c.draw_circle(wlc_cl, 17, accent2())
	c.draw_circle(wlc_cl + Vector2(0, -25), 11,
		Color(0.98, 0.80, 0.62))
	c.draw_arc(wlc_cl + Vector2(0, -29), 12.0, PI, TAU, 16,
		Color(0.85, 0.30, 0.28), 7.0, true)
	c.draw_line(wlc_cl + Vector2(-8, 12),
		center + Vector2(58, 8), Color(0.30, 0.22, 0.16), 6.0, true)
	# pines at the foot
	for wlc_p in 5:
		var wlc_px: float = -168.0 + float(wlc_p) * 84.0
		var wlc_tri := PackedVector2Array([
			center + Vector2(wlc_px - 20, 148),
			center + Vector2(wlc_px, 96),
			center + Vector2(wlc_px + 20, 148)])
		c.draw_polygon(wlc_tri,
			PackedColorArray([Color(0.08, 0.28, 0.24)]))
