# Orchard Word Harvest — tap letter apples to build words in the basket.
# Longer words ripen golden fruit (bonus points + double next word),
# streaks add points, used letters regrow as fresh apples.
extends "res://scripts/core.gd"

# Letter sets seeded from long fruit/orchard words, so every board can
# always form several real words. 12 apples, vowels guaranteed.
var seed_sets: Array = [
	"STRAWBERRYAE", "BLACKBERRYEA", "PINEAPPLESRT", "WATERMELONSA",
	"SUNFLOWERSAT", "BUTTERFLIESA", "GARDENINGSTE", "HARVESTMOONA",
	"ORCHARDPEARS", "PEACHBLOSSOM", "APPLECIDERST", "GRAPEVINESAT",
	"LEMONGRASSTE", "BLUEBERRIESA", "RASPBERRIESA", "CHERRYPICKSA",
]
var regrow_pool := "AAAAAAAAEEEEEEEEIIIIIIOOOOOUUUURRRRRSSSSSTTTTLLLLNNNNDDDGGGBBCCMMPPFFHHVVWWYYKJXQZ"
var fallback_words: Array = ["APPLE", "PEAR", "GRAPE", "LEMON", "MELON", "BERRY", "PEACH", "PLUMS", "CIDER", "HONEY"]

var apples: Array = []         # {letter, selected, grow, phase, kind}
var selected: Array = []       # apple indices, in tap order
var used_words: Array = []
var words_found: int = 0
var streak: int = 0
var best_word: String = ""
var time_left: float = 90.0
var time_total: float = 90.0
var target_score: int = 900
var golden_active: bool = false
var golden_pos := Vector2.ZERO
var golden_t: float = 0.0
var golden_side: int = 0
var multiplier: int = 1        # golden fruit doubles the next word
var msg: String = ""
var msg_t: float = 0.0
var dict_words: Dictionary = {}   # word -> true
var bot_plan: Array = []          # self-test tap queue

func game_config() -> Dictionary:
	return {
		"title": "Orchard Word Harvest",
		"subtitle": "Pick letters. Grow words. Fill the basket.",
		"howto": "Tap letter apples to build a word,\nthen press Harvest! Words need\n3+ letters and must be in the\ndictionary. Tap a picked apple\nagain to put it back. No repeats.\n\nLonger words score far more. A\n6+ letter word ripens a golden\napple: tap it for points and double\non your next word.\n\nClear resets your picks, Shuffle\nmixes the letters. Hit the target\nbefore the sun sets!",
		"hint": "Tap apples to spell a word",
		"motif": "appleword",
		"has_levels": true,
		"bg_top": Color(0.23, 0.60, 0.85), "bg_bot": Color(0.48, 0.78, 0.31),
		"accent": Color(0.92, 0.30, 0.28), "accent2": Color(1.0, 0.85, 0.24),
		"panel": Color(0.10, 0.35, 0.22, 0.94),
	}

# ------------------------------------------------------------- dictionary
func _build_dict() -> void:
	if not dict_words.is_empty():
		return
	var chunks: Array = [
		# 3 letters
		"cat dog sun run fun hat map top cup bed red big cow hen egg ant bee sky sea tea eat jam jar joy key leg log net nut owl pan pen pie pig rat rug sad sit six ten toe toy try two van web wet win yes zip zoo arm art ash ask bad bag bar bat bay bib bin bit bow box boy bus buy cab can cap car cry cub cut day den dew did dig dim dip dry ear eel elf elm end fan far fat fed fee few fig fin fir fit fix fog for fox fry gap gas gem get gum gun gut guy ham has hay her hid hip his hit hog hop hot how hug hut ice ink inn ion its ivy jaw jet job jog jot jug keg ken kid kin kit lab lad lag lap law lay led lee let lid lie lip lit lob lot low mad man mat may men met mix mob mod mom mop mud mug nap new nod nor not now oak oat odd off oil old one orb ore our out own pad pal par pat paw pay pea peg pep per pet pin pit ply pod pop pot pro pry pub pug pun pup put rag ram ran rap raw ray rib rid rig rim rip rob rod rot row rub rum rut sag sap sat saw say see set sew she shy sin sip sir ski sly sob sod son sop sow soy spa spy sty sub sue sum tab tad tag tam tan tap tar tax the thy tic tie til tin tip tog tom ton too tot tow tub tug use vat vow wad wag wan war was wax way wed wee who why wig wit wok won woo yak yam yap yaw yea yep yet yew yin yip you zap zen zig",
		# 4 letters
		"able acid acre aged also area army atom aunt auto away baby back bake bald ball band bank bare bark barn base bath bear beat beef beer bell belt bend bent best bird bite blow blue boat bold bolt bond bone book boot bore born boss both bowl bulk bull bump burn bury bush busy cake calf call calm camp cane cape card care carp cart case cash cast cave cell cent chap chip chop city clam clan clap claw clay clip club clue coal coat code coil coin cold colt comb come cook cool cope copy cord core corn cost crab crew crop crow cube cure curl cute dark darn dart dash data date dawn dead deaf deal dear debt deck deed deep deer desk dial dice diet dime dine ding dirt dish disk dive dock does doll dome done door dose dove down drag draw drip drop drum dual duck dude dull dump dune dusk dust duty each earn east easy echo edge edit else emit empty end epic even ever evil exam exit face fact fade fail fair fake fall fame fancy farm fast fate fear feat feed feel feet fell felt fern fest few file fill film find fine fir fire firm fish fist fits five flag flat flaw flee flew flex flip flow foam foil fold folk fond food fool foot ford fork form fort foul four free frog from fuel full fund fuss gain gala game gate gave gaze gear gene gift girl give glad glow glue goal goat goes gold golf gone good gore grab gram gray grew grid grin grip grit grow grub gust hail hair half hall halt hand hang hard harm harp hash hate have hawk haze head heal heap hear heat heel held hell helm help herb herd here hero hide high hill hint hip hire hiss hits hive hold hole holy home hone hood hoof hook hoop hope horn hose host hour howl huge hull hunt hurt hush icon idea idle inch into iron item jazz jeep jest join joke jolt jump junk just keen keep kept kick kind king kiss kite knee knew knit knot know lace lack lady laid lake lamb lamp land lane lap large lark lash last late lava lawn lazy lead leaf leak lean leap left lend lens lent less liar lick life lift like limb lime line link lion lips list live load loaf loan lock loft lone long look loom loop lord lore lose loss lost loud love luck lump lung lure lush lynx made mage maid mail main make male mall malt mane many map march mare mark mask mass mast mate math maze meal mean meat meek meet melt memo mend menu mere mesh mess mice mild mile milk mill mime mind mine mint mire miss mist mite mitt moan mock mode mold mole molt monk mood moon moor moss most moth move much mule muse mush must mute myth nail name nap near neat neck need nest news next nice nick nine node none noon norm nose note noun null numb nuts obey octa odd offer often ogre oily okay old olive omit once only onto open oral orca orchard order organ other otter ought ounce ours oven over owls owns pace pack page paid pail pain pair pale palm pane pant park part pass past path pats pave pawn pays peak pear peas peck peel peer pelt pens perk pest pets pick pies pigs pile pill pine ping pink pins pipe pits plan play plea plod plot plow ploy plug plum plus poem poet pole poll pond pony pool poor pope pore pork port pose posh post pots pour pout pray prey prim print prod prop prow pull pulp pump pure purr push puts quack quail quake queen quest quick quiet quilt quit quiz race rack raft rage raid rail rain rake ramp ranch rang rank rant rare rash rate rats rave rays read real reap rear reed reef reel rein rent rest ribs rice rich ride rift rigs rill rims rind ring riot ripe rise risk road roam roar robe rock rode roil role roll roof rook room root rope rose rosy rote rots rout rows rubs rude rugs ruin rule rump runs ruse rush rust ruth sack safe sage said sail sake sale salt same sand sane sang sank sash sate save saws says scar seal seam sear seat seed seek seem seen seep seer sell send sent sets sewn shed shim shin ship shoe shop shot show shut sick side sift sigh sign silk sill silo sing sink sips sire site sits size skew skid skim skin skip slab slam slap sled slim slip slot slow slug smug snag snap snip snow snug soak soap soar sock soda sofa soft soil sold sole solo some song soon soot sore sort soul soup sour span spar spin spit spot sprig spur stab stag star stay stem step stew stir stop stub stud stun sty such suit sulk sum sun sung sunk sure surf swan swap sway swim swing tag tail take tale talk tall tame tank tape tare tarn tart task taxi teak team tear teas teem teen tell temp tend tent term tern test text than that thaw them then they thin this thorn those thou tick tide tidy tied tier ties tile till tilt time tine ting tint tiny tire toad toed toes toff tofu toil told toll tomb tone tong tons took tool toot tops tore torn tort toss tour town toys tram trap tray tree trek trim trio trip trot true tube tuck tuft tug tuna tune turf turn tusk twig twin type ugly undo unit upon urge used user uses vain vale vamp vane vans vary vase vast veal vein vent verb very vest veto vial vice view vine vino viol visa vise void vole volt vote vows wade wage wagon waif wail wait wake walk wall wand want ward ware warm warn warp wars wart wary wash wasp wave wavy wax weak weal wean wear web weed week weep weir weld well went were west wet wham what wheat wheel when where whim whip whirl whisk white whoa whole whom whose wide wife wild will wilt wily wind wine wing wink wins wipe wire wise wish wisp with woke wolf womb women won wood wool word wore work worm worn wrap wren yard yarn yawl yawn year yell yelp yoga yoke yolk yore your yowl yule zany zeal zero zest zinc zone zoom",
		# 5 letters
		"apple apron arrow atlas bacon badge bagel baker balmy banjo barge baron basic basil basin basis batch bathe baton beach beard beast beech beep beer beetle began begin being belly below bench berry berth beset betel bevel bewail bewig bezel bible bicep biddy bidet bield bigot bilge billy bimbo binge bingo biome biped birch bird birth bison bitty bivvy black blade blame bland blank blare blast blaze bleak bleat bleed bleep blend bless blimp blind blink bliss blitz bloat block bloke blond blood bloom blossom blot blow blue bluff blunt blur blurt blush board boast bobby bode body bogey bogus boil bold bolt bomb bond bone bongo bonus booby book boost boot booth booty booze borax bore born borrow boss botch both bother bottle bottom bounce bound bowel bowl boxer brace braid brain brake brand brass brave bravo brawl brawn bread break breed breeze briar bribe brick bride brief brine bring brink briny brisk bristle brittle broad broil broke brood brook broom broth brow brown bruise brunch brush brute bubble buck bucket buddy budge buff bugle build bulb bulk bull bully bum bump bunch bunk bunt buoy burden burg burn burp burrow burst bury bush bushel busk bust busy butcher butter button buxom buyer bylaw byway cabal cabby cabin cable cacao cache cacti caddy cadet cage cagey cairn cajole cake calve calyx camel cameo camp canal candy cane canny canoe canon cant cape caper capital capon capri caput carat carbo card care cargo carib carol carom carpe carry carse cart carve casaba casbah case cash cask cast caste castle casual cat catty caudex caudal cauldron caulk cause cave cavern cavil caw cease cedar ceil ceiling cell cello cement census cent centavo center centime central century cereal cerise certain certify cervix cess chafe chaff chain chair chalk champ chance change chant chaos chap chapel char chard charge charm chart chase chasm chaste chat cheap cheat check cheek cheer cheese chef chem chenille cherish cherry chess chest chewy chic chick chide chief child chili chill chime chin china chine chink chino chip chirp chisel chit chive chivy chock choice choir choke choline choose chop chord chore chose chuck chug chum chunk church churn chute cider cigar cilia cinch cinder cinema cion cipher circa cirri cirrus cisco cist cistern citadel cite city civic civil civvy clack clad claim clair clam clamp clan clang clank clap claque clarion clash clasp class clause clavicle claw clay clean clear cleat cleave clef cleft clem clepe clerk clew click client cliff climb clime clinch cline cling clink clint clip clique cloak clock clod clog clomb clomp clone clonk clop close closet cloth cloud clout clove cloven clover clown cloy club cluck clue clump clung clunk cluster clutch clutter",
	]
	for chunk in chunks:
		for w in str(chunk).split(" "):
			if w.length() >= 3 and w.length() <= 12:
				dict_words[w.to_upper()] = true
	# 6-12 letter common words, incl. every seed-set long word
	var long_words := "orchard orchards harvest harvests harvesting strawberry strawberries blackberry blackberries pineapple pineapples watermelon watermelons sunflower sunflowers butterfly butterflies gardening garden gardens gardener blossom blossoms peach peaches cherry cherries picking pickers grape grapes grapevine grapevines lemon lemons lemongrass blueberry blueberries raspberry raspberries apple apples cider ciders basket baskets branch branches leaf leaves flower flowers petal petals meadow meadows honey honeybee beeswax pollen nectar clover clovers willow willows maple maples birch birches acorn acorns walnut walnuts chestnut chestnuts hazelnut hazelnuts almond almonds pecan pecans plum plums prune prunes melon melons cantaloupe mango mangoes papaya papayas kiwi kiwis fig figs date dates olive olives apricot apricots nectarine nectarines pear pears quince quinces berry berries currant currants gooseberry elderberry mulberry mulberries huckleberry boysenberry loganberry cranberry cranberries barberry bayberry cloudberry dewberry salmonberry thimbleberry wineberry winterberry bearberry crowberry bilberry whortleberry serviceberry chokeberry buffaloberry juneberry shadberry sugarberry hackberry nettleberry"
	for w in long_words.split(" "):
		if w.length() >= 3:
			dict_words[w.to_upper()] = true
	# everyday 6-8 letter words
	var everyday := "abroad absent absorb absurd accent accept access accord accuse across action active actor actress actual acute adapt add address adept adhere adjust admire admit adopt adore adorn advance advice advise affair affect afford afraid after again agency agenda agent agile aging aglow agree ahead aided aimless airy alarm album alert algae alias alien align alike alive alley allot allow alloy ally alone along aloud alpha altar alter always amber ambush amend amino amiss among ample amply amuse anchor ancient anger angle angry animal ankle annals annex annoy annual answer anthem antique anxiety anxious apart apathy ape apex aplomb apology appeal appear apple apply appoint appose appraise approach approve apricot apron aptly aqua archer archly ardent ardor area arena argue arise arisen arisen ark armada armed armor armory aroma around arouse arrange array arrest arrive arrow arson artful artist ascend ascent ashore aside askance asleep aspect aspire assail assault assay asset assign assist assume assure asthma astir astound astray astute asylum atlas atoll atom atomic atone atop attach attack attain attempt attend attic attract auction audial audio audit augur auntie aura aural aurora author auto autumn avail avert avian avid avoid await awake award aware awash away awe awful awheel awhile awhirl awing awl awn awning awoke awoken axel axial axiom axis axle axon azure babble babe babel baboon baby bachelor back bacon badge badly baffle bagel baggy bail bait bake baker balalaika balance balcony bald bale balk ball ballad ballet balloon ballot balm balmy baloney balsam bamboo banal banana band bandage bandana bandit bandy bane bang bangle banish banister banjo bank banner banquet banshee bantam banyan baobab baptism baptize bar barb barbed barber barbet"
	for w in everyday.split(" "):
		if w.length() >= 3 and w.length() <= 12:
			dict_words[w.to_upper()] = true
	var extra := "price prices school schools picker pickers vines grass grasses water waters straw straws tear tears rate rates stare stares planet planets plane planes flies butter butters cream creams milkshake milkshakes smoothie smoothies jam jams jelly jellies marmalade marmalades preserve preserves compote compotes sauce sauces syrup syrups nectar nectars pollen pollens"
	for w in extra.split(" "):
		dict_words[w.to_upper()] = true
	# explicit common plurals / verb forms (no generated forms, so no
	# fake words are ever accepted)
	var forms := "cats dogs apples pears grapes lemons melons berries cherries peaches plums words letters baskets branches flowers leaves trees gardens orchards harvests seeds roots stems petals bees birds nests eggs hens cows pigs goats sheep horses farms fields hills rivers lakes ponds clouds rains snows winds storms suns moons stars skies days nights years times ways things hands eyes feet teeth children people men women friends families houses rooms doors windows tables chairs books pages songs games balls toys cakes pies breads cheeses milks waters juices teas coffees sugars salts peppers herbs spices onions carrots potatoes tomatoes peppers cucumbers cabbages lettuces spinaches beans peas corns wheats rices oats barleys ryes millets sorghums quinoas pastas noodles pizzas burgers sandwiches salads soups stews curries sauces desserts candies chocolates cookies crackers muffins pancakes waffles omelettes sausages bacons hams turkeys chickens ducks geese fishes shrimps crabs lobsters oysters clams mussels squids octopuses snails frogs toads snakes lizards turtles rabbits mice rats squirrels foxes wolves bears lions tigers elephants monkeys gorillas zebras giraffes hippos rhinos kangaroos koalas pandas penguins owls eagles hawks falcons sparrows robins finches wrens crows ravens pigeons doves swans geese ducks herons storks cranes flamingos peacocks turkeys chickens roosters hens chicks lambs calves foals kids piglets puppies kittens cubs pups"
	for w in forms.split(" "):
		if w.length() >= 3:
			dict_words[w.to_upper()] = true

func _is_vowel(ch: String) -> bool:
	return ch in ["A", "E", "I", "O", "U"]

func _is_word(word: String) -> bool:
	return dict_words.has(word.to_upper())

# ------------------------------------------------------------- layout
func _apple_pos(i: int) -> Vector2:
	var col_i := i % 3
	var row_i := i / 3
	return Vector2(W() * (0.20 + 0.30 * float(col_i)), H() * (0.195 + 0.125 * float(row_i)))

func _apple_r() -> float:
	return minf(W(), H()) * 0.086

func _tray_rect() -> Rect2:
	return Rect2(30, H() * 0.655, W() - 60, 96)

func _clear_rect() -> Rect2:
	return Rect2(36, H() * 0.75, 170, 86)

func _shuffle_rect() -> Rect2:
	return Rect2(222, H() * 0.75, 190, 86)

func _submit_rect() -> Rect2:
	return Rect2(428, H() * 0.75, W() - 428 - 36, 86)

func _current_word() -> String:
	var s := ""
	for idx in selected:
		s += str(apples[int(idx)]["letter"])
	return s

func reset_game() -> void:
	_build_dict()
	var set_str := str(seed_sets[rng.randi_range(0, seed_sets.size() - 1)])
	# shuffle the seed letters so the long word is not spelled out in order
	var letters: Array = []
	for i in set_str.length():
		letters.append(set_str.substr(i, 1))
	letters.shuffle()
	apples.clear()
	for i in 12:
		apples.append({"letter": str(letters[i]), "selected": false,
			"grow": 1.0, "phase": rng.randf() * TAU, "kind": rng.randi_range(0, 2)})
	selected.clear()
	used_words.clear()
	words_found = 0
	streak = 0
	best_word = ""
	time_total = maxf(65.0, 95.0 - float(level - 1) * 3.0)
	time_left = time_total
	target_score = 800 + mini(level, 6) * 120  # cap 1520: time floors at 65s; 3800 at L25 needed a 6+ letter word every ~4s incl. tapping (Pass 10)
	golden_active = false
	golden_t = 0.0
	multiplier = 1
	msg = "Reach %d points before sunset!" % target_score
	msg_t = 3.0
	bot_plan.clear()

func _vowel_count() -> int:
	var n := 0
	for a in apples:
		if _is_vowel(str(a["letter"])):
			n += 1
	return n

func _formable(word: String) -> bool:
	var avail: Dictionary = {}
	for a in apples:
		var ch := str(a["letter"])
		avail[ch] = int(avail.get(ch, 0)) + 1
	for i in word.length():
		var ch := word.substr(i, 1)
		if int(avail.get(ch, 0)) <= 0:
			return false
		avail[ch] = int(avail[ch]) - 1
	return true

func _any_word_left() -> bool:
	for w in dict_words.keys():
		var word := str(w)
		if word.length() >= 3 and word.length() <= 7 and not (word in used_words) and _formable(word):
			return true
	return false

func _regrow(indices: Array) -> void:
	for idx in indices:
		var a: Dictionary = apples[int(idx)]
		a["letter"] = regrow_pool.substr(rng.randi_range(0, regrow_pool.length() - 1), 1)
		a["selected"] = false
		a["grow"] = 0.0
		a["kind"] = rng.randi_range(0, 2)
	# keep at least three vowels on the tree
	var guard := 0
	while _vowel_count() < 3 and guard < 12:
		guard += 1
		var a2: Dictionary = apples[rng.randi_range(0, 11)]
		if not _is_vowel(str(a2["letter"])):
			a2["letter"] = "AEIOU".substr(rng.randi_range(0, 4), 1)
			a2["grow"] = 0.0
	# guarantee the board can still form a fresh word
	if not _any_word_left():
		var fw := str(fallback_words[rng.randi_range(0, fallback_words.size() - 1)])
		var spots: Array = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
		spots.shuffle()
		for i in fw.length():
			var a3: Dictionary = apples[int(spots[i])]
			a3["letter"] = fw.substr(i, 1)
			a3["grow"] = 0.0

func _word_points(n: int) -> int:
	var table: Array = [0, 0, 0, 30, 60, 100, 150, 210, 280, 360, 450, 550, 660]
	return int(table[mini(n, 12)])

func _submit() -> void:
	var word := _current_word()
	if word.length() < 3:
		msg = "Words need at least 3 letters."
		msg_t = 2.0
		sfx("fail", 1.3)
		return
	if word in used_words:
		msg = "“%s” is already in the basket!" % word
		msg_t = 2.2
		sfx("fail", 1.15)
		do_shake(4.0)
		return
	if not _is_word(word):
		streak = 0
		msg = "“%s” is not in the orchard dictionary." % word
		msg_t = 2.4
		sfx("fail", 0.95)
		buzz(50)
		do_shake(6.0)
		return
	used_words.append(word)
	words_found += 1
	streak += 1
	if word.length() > best_word.length():
		best_word = word
	var pts := _word_points(word.length()) * multiplier
	pts += mini(streak - 1, 6) * 10
	var was_double := multiplier > 1
	multiplier = 1
	add_score(pts, Vector2(W() / 2, _tray_rect().position.y - 26), accent2())
	popup(Vector2(W() / 2, _tray_rect().position.y - 84),
		"%s!%s" % [word, "  x2" if was_double else ""], accent2())
	burst(Vector2(W() / 2, _tray_rect().get_center().y), accent(), 22, 300.0)
	sfx("success", 0.95 + mini(word.length(), 10) * 0.045)
	buzz(30)
	var spent: Array = selected.duplicate()
	selected.clear()
	_regrow(spent)
	if word.length() >= 6 and not golden_active:
		golden_active = true
		golden_t = 14.0
		golden_side = 1 - golden_side
		golden_pos = Vector2(W() * (0.13 if golden_side == 0 else 0.87), H() * 0.145)
		msg = "★ A golden apple ripened — tap it!"
		msg_t = 3.0
		sfx("collect", 1.2)
	elif streak >= 3:
		msg = "Streak x%d — keep picking!" % streak
		msg_t = 2.0
	else:
		msg = "“%s” harvested!" % word
		msg_t = 2.0
	if score >= target_score:
		game_over(true, "%d words picked. Best: %s. The basket overflows!" % [words_found, best_word])

func _clear_selection() -> void:
	for idx in selected:
		apples[int(idx)]["selected"] = false
	selected.clear()
	sfx("tap", 0.8)

func press(pos: Vector2) -> void:
	if golden_active and pos.distance_to(golden_pos) <= 62.0:
		golden_active = false
		multiplier = 2
		add_score(120, golden_pos, accent2())
		popup(golden_pos + Vector2(0, 96), "Golden! Next word x2", accent2())
		burst(golden_pos, accent2(), 26, 320.0)
		sfx("collect", 1.35)
		buzz(35)
		return
	if _submit_rect().has_point(pos):
		_submit()
		return
	if _clear_rect().has_point(pos):
		_clear_selection()
		return
	if _shuffle_rect().has_point(pos):
		var letters: Array = []
		for a in apples:
			letters.append(str(a["letter"]))
		letters.shuffle()
		for i in apples.size():
			apples[i]["letter"] = str(letters[i])
			apples[i]["selected"] = false
		selected.clear()
		sfx("pop", 1.1)
		msg = "The branches shake — letters shuffled."
		msg_t = 1.6
		return
	for i in apples.size():
		if pos.distance_to(_apple_pos(i)) <= _apple_r() + 16.0:
			var a: Dictionary = apples[i]
			if bool(a["selected"]):
				a["selected"] = false
				selected.erase(i)
				sfx("tap", 0.85)
			else:
				a["selected"] = true
				selected.append(i)
				sfx("pop", 0.95 + float(selected.size()) * 0.06)
				burst(_apple_pos(i), Color(1, 1, 1, 0.9), 5, 130.0)
			return

func tick_game(delta: float) -> void:
	msg_t = maxf(0.0, msg_t - delta)
	for a in apples:
		a["grow"] = minf(1.0, float(a["grow"]) + delta * 1.9)
	if golden_active:
		golden_t -= delta
		if golden_t <= 0.0:
			golden_active = false
			msg = "The golden apple fell and bruised…"
			msg_t = 2.0
	time_left -= delta
	if time_left <= 0.0:
		time_left = 0.0
		if score >= target_score:
			game_over(true, "%d words picked. Best: %s." % [words_found, best_word])
		else:
			game_over(false, "Sunset! %d of %d points, %d words. Best: %s." % [score, target_score, words_found, best_word if best_word != "" else "—"])

func hud_text() -> String:
	return "Level %d  •  %ds" % [level, int(ceil(time_left))]

# ------------------------------------------------------------- drawing
func _draw_apple(c: Control, center: Vector2, r: float, colr: Color, letter: String, ring: bool) -> void:
	c.draw_circle(center + Vector2(-r * 0.34, r * 0.14), r * 0.66, colr)
	c.draw_circle(center + Vector2(r * 0.34, r * 0.14), r * 0.66, colr)
	c.draw_circle(center + Vector2(0, r * 0.34), r * 0.62, colr)
	c.draw_circle(center + Vector2(-r * 0.36, -r * 0.22), r * 0.22, Color(1, 1, 1, 0.55))
	c.draw_line(center + Vector2(0, -r * 0.42), center + Vector2(r * 0.16, -r * 0.92), Color(0.40, 0.25, 0.12), 6.0, true)
	c.draw_circle(center + Vector2(r * 0.44, -r * 0.78), r * 0.30, Color(0.30, 0.78, 0.34))
	c.draw_circle(center + Vector2(r * 0.30, -r * 0.86), r * 0.20, Color(0.42, 0.88, 0.42))
	if ring:
		c.draw_arc(center, r * 1.06, 0, TAU, 40, accent2(), 7.0, true)
	if letter != "":
		dtext(c, letter, center + Vector2(0, r * 0.10), int(r * 0.95), Color(0.12, 0.08, 0.02))

func draw_game(c: Control) -> void:
	var w := W()
	var h := H()
	# sun + clouds
	c.draw_circle(Vector2(w * 0.86, 150), 52, Color(1.0, 0.90, 0.45))
	c.draw_circle(Vector2(w * 0.86, 150), 76, Color(1.0, 0.90, 0.45, 0.28))
	for i in 3:
		var cx := fmod(float(i) * 290.0 + time_alive * 14.0, w + 220.0) - 110.0
		var cy := 150.0 + float(i) * 66.0
		c.draw_circle(Vector2(cx, cy), 34, Color(1, 1, 1, 0.85))
		c.draw_circle(Vector2(cx + 38, cy + 6), 26, Color(1, 1, 1, 0.85))
		c.draw_circle(Vector2(cx - 38, cy + 8), 24, Color(1, 1, 1, 0.85))
	# distant orchard rows
	for i in 4:
		var tx := 60.0 + float(i) * (w - 120.0) / 3.0
		c.draw_rect(Rect2(tx - 7, h * 0.80, 14, 90), Color(0.42, 0.28, 0.16))
		c.draw_circle(Vector2(tx, h * 0.79), 52, Color(0.30, 0.66, 0.30, 0.75))
	# ground + fence
	c.draw_rect(Rect2(0, h * 0.885, w, h * 0.115), Color(0.36, 0.70, 0.28))
	for i in 9:
		var fx := 26.0 + float(i) * (w - 52.0) / 8.0
		rrect(c, Rect2(fx - 8, h * 0.888, 16, 62), 5, Color(0.96, 0.94, 0.88))
	c.draw_rect(Rect2(0, h * 0.888 + 20, w, 10), Color(0.96, 0.94, 0.88))
	# big tree: trunk + branches + canopy
	var trunk := PackedVector2Array([Vector2(w * 0.44, h * 0.90), Vector2(w * 0.56, h * 0.90),
		Vector2(w * 0.525, h * 0.50), Vector2(w * 0.475, h * 0.50)])
	c.draw_polygon(trunk, PackedColorArray([Color(0.45, 0.29, 0.17)]))
	c.draw_line(Vector2(w * 0.50, h * 0.56), Vector2(w * 0.22, h * 0.34), Color(0.45, 0.29, 0.17), 26.0, true)
	c.draw_line(Vector2(w * 0.50, h * 0.56), Vector2(w * 0.78, h * 0.34), Color(0.45, 0.29, 0.17), 26.0, true)
	c.draw_line(Vector2(w * 0.50, h * 0.52), Vector2(w * 0.50, h * 0.26), Color(0.45, 0.29, 0.17), 24.0, true)
	var canopy: Array = [
		[Vector2(w * 0.50, h * 0.30), 215.0, Color(0.24, 0.62, 0.28)],
		[Vector2(w * 0.24, h * 0.40), 165.0, Color(0.30, 0.70, 0.32)],
		[Vector2(w * 0.76, h * 0.40), 165.0, Color(0.27, 0.66, 0.30)],
		[Vector2(w * 0.50, h * 0.48), 195.0, Color(0.34, 0.74, 0.34)],
		[Vector2(w * 0.28, h * 0.56), 130.0, Color(0.30, 0.70, 0.32)],
		[Vector2(w * 0.72, h * 0.56), 130.0, Color(0.26, 0.64, 0.29)],
	]
	for blob in canopy:
		c.draw_circle(blob[0], float(blob[1]), blob[2])
	# info bar: target progress + timer
	rrect(c, Rect2(28, 104, w - 56, 62), 22, panel_col(), Color(1, 1, 1, 0.25), 2)
	dtext(c, "◎ %d / %d" % [score, target_score], Vector2(150, 135), 31, ink())
	dtext(c, "✿ %d words" % words_found, Vector2(w / 2 + 30, 135), 31, ink())
	var frac := clampf(time_left / time_total, 0.0, 1.0)
	rrect(c, Rect2(w - 196, 122, 140, 26), 13, Color(0, 0, 0, 0.4))
	if frac > 0.01:
		rrect(c, Rect2(w - 196, 122, 140.0 * frac, 26), 13,
			Color(1.0, 0.42, 0.38) if time_left < 15.0 else accent2())
	if multiplier > 1:
		rrect(c, Rect2(w / 2 - 150, 172, 300, 50), 22, Color(0, 0, 0, 0.62))
		dtext(c, "Next word x2!", Vector2(w / 2, 197), 32, accent2())
	# letter apples
	var kind_cols: Array[Color] = [accent(), Color(0.55, 0.85, 0.30), Color(1.0, 0.78, 0.25)]
	for i in apples.size():
		var a: Dictionary = apples[i]
		var p := _apple_pos(i) + Vector2(0, sin(time_alive * 2.0 + float(a["phase"])) * 4.0)
		var grow := float(a["grow"])
		var ease := 1.0 - pow(1.0 - grow, 3.0)
		var r := _apple_r() * maxf(ease, 0.05)
		if bool(a["selected"]):
			r *= 0.84
		_draw_apple(c, p, r, kind_cols[int(a["kind"])], str(a["letter"]) if grow > 0.45 else "", bool(a["selected"]))
	# golden apple
	if golden_active:
		var gp := golden_pos + Vector2(0, sin(time_alive * 3.2) * 7.0)
		c.draw_circle(gp, 78.0 + sin(time_alive * 6.0) * 8.0, Color(1.0, 0.85, 0.24, 0.30))
		_draw_apple(c, gp, 52.0, Color(1.0, 0.80, 0.18), "★", true)
		c.draw_polygon(star_points(gp + Vector2(52, -52), 20, 9), PackedColorArray([accent2()]))
	# word tray (the basket row)
	var tray := _tray_rect()
	rrect(c, tray, 26, panel_col(), Color(1, 1, 1, 0.28), 2)
	var word := _current_word()
	if word == "":
		dtext(c, "Tap apples to build a word…", tray.get_center(), 31, Color(1, 1, 1, 0.85), false)
	else:
		var chip := minf(66.0, (w - 90.0) / float(maxi(word.length(), 1)) - 6.0)
		var total_w := chip * float(word.length()) + 6.0 * float(word.length() - 1)
		for i in word.length():
			var cx := w / 2 - total_w / 2 + chip / 2 + float(i) * (chip + 6.0)
			_draw_apple(c, Vector2(cx, tray.get_center().y), chip * 0.52, accent(), word.substr(i, 1), false)
		var ok := word.length() >= 3 and _is_word(word) and not (word in used_words)
		rrect(c, Rect2(w / 2 - 104, tray.position.y - 44, 208, 40), 20, Color(0, 0, 0, 0.58))
		dtext(c, "✓ ready!" if ok else "%d letters" % word.length(),
			Vector2(w / 2, tray.position.y - 24), 28, Color(0.45, 1.0, 0.62) if ok else Color.WHITE)
	# buttons
	var cr := _clear_rect()
	rrect(c, cr, 24, Color(0.34, 0.38, 0.47), Color(1, 1, 1, 0.5), 2)
	dtext(c, "Clear", cr.get_center(), 34, Color.WHITE)
	var sr := _shuffle_rect()
	rrect(c, sr, 24, Color(0.20, 0.48, 0.28), Color(1, 1, 1, 0.5), 2)
	dtext(c, "⇄ Shuffle", sr.get_center(), 32, Color.WHITE)
	var br := _submit_rect()
	var ready := word.length() >= 3
	rrect(c, br, 24, accent().darkened(0.18) if ready else accent().darkened(0.35), Color(1, 1, 1, 0.6), 2)
	dtext(c, "Harvest!", br.get_center(), 36, Color.WHITE)
	if msg != "" and msg_t > 0.0:
		rrect(c, Rect2(12, h * 0.845 - 27, w - 24, 54), 24, Color(0, 0, 0, 0.50))
		dtext(c, msg, Vector2(w / 2, h * 0.845), 26, Color.WHITE)
	# basket of harvested fruit on the grass
	var basket := Vector2(w * 0.5, h * 0.938)
	var bw2 := 190.0
	c.draw_polygon(PackedVector2Array([basket + Vector2(-bw2 / 2, -34), basket + Vector2(bw2 / 2, -34),
		basket + Vector2(bw2 / 2 - 26, 44), basket + Vector2(-bw2 / 2 + 26, 44)]),
		PackedColorArray([Color(0.62, 0.42, 0.22)]))
	for i in 4:
		c.draw_line(basket + Vector2(-bw2 / 2 + 12 + i * 8, -14 + i * 16),
			basket + Vector2(bw2 / 2 - 12 - i * 8, -14 + i * 16), Color(0.50, 0.33, 0.17), 5.0, true)
	var shown := mini(words_found, 7)
	for i in shown:
		var fx := basket.x + (float(i) - float(shown - 1) / 2.0) * 34.0
		_draw_apple(c, Vector2(fx, basket.y - 44), 24.0, kind_cols[i % 3], "", false)
	if best_word != "":
		rrect(c, Rect2(w * 0.5 - 172, h - 40, 344, 38), 19, Color(0, 0, 0, 0.62))
		dtext(c, "Best: %s" % best_word, Vector2(w * 0.5, h - 21.0), 26, Color.WHITE)

func selftest_step(i: int) -> void:
	if i % 2 != 0:
		return
	if golden_active:
		press(golden_pos)
		return
	if bot_plan.is_empty():
		# plan the longest fresh word the current letters can form
		var best := ""
		for w in dict_words.keys():
			var word := str(w)
			if word.length() > best.length() and word.length() <= 12 \
					and not (word in used_words) and _formable(word):
				best = word
		if best == "":
			press(_shuffle_rect().get_center())
			return
		var taken: Dictionary = {}
		for k in best.length():
			var ch := best.substr(k, 1)
			for a_i in apples.size():
				if not taken.has(a_i) and str(apples[a_i]["letter"]) == ch:
					taken[a_i] = true
					bot_plan.append(a_i)
					break
		bot_plan.append(-1)   # -1 = press Harvest
	var step := int(bot_plan[0])
	bot_plan.remove_at(0)
	if step < 0:
		press(_submit_rect().get_center())
	else:
		press(_apple_pos(step))

# Menu motif (extracted verbatim from core draw_menu_art, "appleword" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	c.draw_line(center + Vector2(-114, -84), center + Vector2(110, -102), Color(0.40, 0.26, 0.15), 14.0, true)
	for p in [Vector2(-84, -98), Vector2(-24, -110), Vector2(40, -104), Vector2(92, -94)]:
		c.draw_circle(center + p, 32, Color(0.24, 0.66, 0.35))
		c.draw_circle(center + p + Vector2(-8, -8), 20, Color(0.35, 0.78, 0.42))
	var letters: Array = [[-72.0, -16.0, "W", Color(0.92, 0.24, 0.27)], [0.0, -32.0, "O", Color(1, 0.67, 0.16)],
		[72.0, -16.0, "R", Color(0.92, 0.24, 0.27)], [36.0, 36.0, "D", Color(1, 0.80, 0.24)]]
	for lt in letters:
		var ap := center + Vector2(float(lt[0]), float(lt[1]))
		c.draw_line(ap + Vector2(0, -36), ap + Vector2(6, -54), Color(0.35, 0.24, 0.12), 5.0, true)
		c.draw_circle(ap, 35, lt[3])
		c.draw_arc(ap, 35, 0, TAU, 36, Color.WHITE, 3.0, true)
		c.draw_circle(ap + Vector2(-13, -14), 8, Color(1, 1, 1, 0.65))
		dtext(c, str(lt[2]), ap + Vector2(0, 3), 44, Color.WHITE)
	var bk := center + Vector2(-54, 80)
	c.draw_arc(bk + Vector2(0, -16), 42, PI, TAU, 28, Color(0.55, 0.36, 0.17), 7.0, true)
	c.draw_polygon(PackedVector2Array([bk + Vector2(-48, -22), bk + Vector2(48, -22),
		bk + Vector2(36, 34), bk + Vector2(-36, 34)]), PackedColorArray([Color(0.70, 0.49, 0.26)]))
	for k in 3:
		var y := bk.y - 6.0 + k * 15.0
		c.draw_line(Vector2(bk.x - 43 + k * 3, y), Vector2(bk.x + 43 - k * 3, y), Color(0.55, 0.36, 0.17), 3.0, true)
	c.draw_polygon(star_points(center + Vector2(88, 74), 24, 11), PackedColorArray([Color(1, 0.84, 0.31)]))
