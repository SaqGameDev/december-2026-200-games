# Hidden Word Hunt — find the listed words hiding in a letter
# grid. Twist: words BEND. Every hidden word is planted along a
# path that turns corners, so a straight-line scan will miss it:
# trace with your finger through neighbouring tiles (diagonals
# count), follow the bends, and lift to claim the word. Bend
# bonuses reward traces that turn often. Distinct from the
# anagram, crossword, spelling, synonym, rhyme and word-ladder
# predecessors: the skill is spotting a turning path in noise.
extends "res://scripts/core.gd"

# Themed word pools. Words are 4-7 letters; a level draws its
# list from one theme and plants each word on a bending path.
var themes: Array = [
    ["Garden", ["SEED", "PETAL", "TULIP", "LEAF", "ROOT",
        "BLOOM", "HERB", "VINE", "SOIL", "ROSE"]],
    ["Ocean", ["WAVE", "CORAL", "SHELL", "TIDE", "PEARL",
        "REEF", "SAND", "CRAB", "KELP", "SURF"]],
    ["Space", ["STAR", "MOON", "ORBIT", "COMET", "MARS",
        "NOVA", "ROCKET", "LUNAR", "SOLAR", "VOID"]],
    ["Kitchen", ["OVEN", "SPOON", "HERB", "CAKE", "SOUP",
        "PAN", "FORK", "BAKE", "STEW", "PLATE"]],
    ["Jungle", ["VINE", "FERN", "TIGER", "LEAF", "MOSS",
        "PARROT", "RIVER", "CANOPY", "ROOT", "RAIN"]],
    ["Winter", ["SNOW", "FROST", "ICE", "SCARF", "COCOA",
        "PINE", "SLED", "WIND", "FLAKE", "COLD"]],
    ["Music", ["DRUM", "PIANO", "FLUTE", "SONG", "BEAT",
        "HARP", "TUNE", "CHORD", "VIOLA", "ECHO"]],
    ["Harbour", ["BOAT", "TIDE", "DOCK", "SAIL", "ANCHOR",
        "CRANE", "PIER", "WAVE", "ROPE", "LAMP"]],
    ["Meadow", ["BEE", "DAISY", "GRASS", "LAMB", "HONEY",
        "POND", "FENCE", "CLOVER", "SKY", "DEW"]],
    ["Castle", ["TOWER", "MOAT", "CROWN", "GATE", "STONE",
        "BANNER", "HALL", "KEY", "TORCH", "WALL"]],
]
const FILLER: String = "ETAOINSHRDLUCMFWYPVBGKXJQZ"
const WORD_COLS: Array = [
    Color(1.0, 0.62, 0.25), Color(0.32, 0.85, 0.77),
    Color(0.98, 0.45, 0.62), Color(0.55, 0.85, 0.40),
    Color(0.62, 0.62, 1.0), Color(1.0, 0.82, 0.30),
    Color(0.45, 0.75, 1.0), Color(0.90, 0.55, 0.95)]

var grid_n: int = 6
var letters: Array = []        # flat String cells, row-major
var words: Array = []          # {word, path:Array[Vector2i], found}
var trace: Array = []          # Array[Vector2i] being traced
var tracing: bool = false
var theme_name: String = "Garden"
var hearts: int = 3
var hints_left: int = 3
var hint_cell: Vector2i = Vector2i(-1, -1)
var hint_word: int = -1
var hint_t: float = 0.0
var time_left: float = 180.0
var time_total: float = 180.0
var finished: bool = false
var phase: String = "play"     # play | celebrate
var fb_t: float = 0.0
var msg: String = ""
var msg_t: float = 0.0
var shake_t: float = 0.0
var popup_row: int = 0
var found_count: int = 0
var bends_total: int = 0
var last_sec: int = -1
var bot_wait: int = 34
var bot_word: int = 0
var bot_cell: int = 0

func game_config() -> Dictionary:
    return {
        "title": "Hidden Word Hunt",
        "subtitle": "Words bend around corners.",
        "howto": "The listed words are hiding in the letter grid, but none of them runs in a straight line: each one bends around corners. Press a tile and drag through neighbouring tiles (diagonals count) to trace a word, following its turns, then lift your finger to claim it.\n\nLonger words and traces with more bends score more. A wrong trace of four or more letters costs a heart, and the clock is running. Spend a HINT to make the first letter of a missing word glow. Find every word before time runs out; bigger grids hide more, longer words.",
        "hint": "Drag through tiles. Words bend!",
        "motif": "hiddenword", "has_levels": true,
        "bg_top": Color(0.055, 0.184, 0.220),
        "bg_bot": Color(0.180, 0.490, 0.420),
        "accent": Color(0.949, 0.710, 0.267),
        "accent2": Color(0.325, 0.847, 0.769),
        "panel": Color(0.055, 0.200, 0.235, 0.94), }

# ---------------------------------------------------------------- setup
func reset_game() -> void:
    hearts = 3
    hints_left = 3
    finished = false
    phase = "play"
    trace.clear()
    tracing = false
    hint_cell = Vector2i(-1, -1)
    hint_word = -1
    hint_t = 0.0
    found_count = 0
    bends_total = 0
    popup_row = 0
    last_sec = -1
    bot_wait = 34
    bot_word = 0
    bot_cell = 0
    var lv: int = mini(level, 12)
    grid_n = 6 if lv <= 1 else (7 if lv <= 3 else 8)
    var n_words: int = mini(8, 4 + lv)
    time_total = maxf(150.0, 60.0 + float(n_words) * 26.0
        - float(lv - 1) * 6.0)
    time_left = time_total
    var theme: Array = themes[(level - 1) % themes.size()]
    theme_name = str(theme[0])
    var pool: Array = (theme[1] as Array).duplicate()
    # keep only words that fit the grid, shuffle, take the list
    var usable: Array = []
    for w in pool:
        var ws: String = str(w)
        if ws.length() >= 4 and ws.length() <= grid_n:
            usable.append(ws)
    usable.shuffle()
    var chosen: Array = usable.slice(0, mini(n_words, usable.size()))
    _plant(chosen)
    msg = "Find %d %s words — they bend!" % [words.size(), theme_name]
    msg_t = 3.0

func _plant(chosen: Array) -> void:
    # Plant every word on a bending path (orthogonal steps, at
    # least one turn for words of 5+ when possible), retrying the
    # whole board until all words fit, then fill the gaps.
    for board_try in 60:
        letters.clear()
        for i in grid_n * grid_n:
            letters.append("")
        words.clear()
        var ok: bool = true
        for w in chosen:
            var path: Array = _try_path(str(w))
            if path.is_empty():
                ok = false
                break
            for k in path.size():
                var cell: Vector2i = path[k]
                letters[cell.y * grid_n + cell.x] = str(w)[k]
            words.append({"word": str(w), "path": path,
                "found": false})
        if ok:
            break
    # if planting somehow failed, words holds what fit; the
    # level is still completable with that shorter list.
    for i in letters.size():
        if str(letters[i]) == "":
            var fi: int = rng.randi_range(0, FILLER.length() - 1)
            letters[i] = FILLER[fi]

func _try_path(word: String) -> Array:
    var dirs: Array = [Vector2i(1, 0), Vector2i(-1, 0),
        Vector2i(0, 1), Vector2i(0, -1)]
    for attempt in 240:
        var start := Vector2i(rng.randi_range(0, grid_n - 1),
            rng.randi_range(0, grid_n - 1))
        if not _cell_free(start, word[0]):
            continue
        var path: Array = [start]
        var last_dir := Vector2i.ZERO
        var bends: int = 0
        var good: bool = true
        for k in range(1, word.length()):
            var opts: Array = []
            for d in dirs:
                var dir: Vector2i = d
                var nxt: Vector2i = path[path.size() - 1] + dir
                if nxt.x < 0 or nxt.y < 0 or nxt.x >= grid_n \
                        or nxt.y >= grid_n:
                    continue
                if path.has(nxt):
                    continue
                if not _cell_free(nxt, word[k]):
                    continue
                opts.append(dir)
            if opts.is_empty():
                good = false
                break
            # bias toward turning so paths visibly bend
            var pick: Vector2i = opts[rng.randi_range(0,
                opts.size() - 1)]
            if last_dir != Vector2i.ZERO and opts.size() > 1 \
                    and rng.randf() < 0.72:
                var turns: Array = []
                for d in opts:
                    var dir2: Vector2i = d
                    if dir2 != last_dir and dir2 != -last_dir:
                        turns.append(dir2)
                if not turns.is_empty():
                    pick = turns[rng.randi_range(0,
                        turns.size() - 1)]
            if last_dir != Vector2i.ZERO and pick != last_dir:
                bends += 1
            last_dir = pick
            path.append(path[path.size() - 1] + pick)
        if not good:
            continue
        if bends == 0:
            continue  # every planted word bends, as promised
        return path
    return []

func _cell_free(cell: Vector2i, ch: String) -> bool:
    var cur: String = str(letters[cell.y * grid_n + cell.x])
    return cur == "" or cur == ch

# ---------------------------------------------------------------- layout
func _grid_rect() -> Rect2:
    var size: float = 600.0
    return Rect2((W() - size) * 0.5, 272.0, size, size)

func _cell_size() -> float:
    return _grid_rect().size.x / float(grid_n)

func _cell_center(cell: Vector2i) -> Vector2:
    var r: Rect2 = _grid_rect()
    var cs: float = _cell_size()
    return r.position + Vector2((float(cell.x) + 0.5) * cs,
        (float(cell.y) + 0.5) * cs)

func _cell_at(pos: Vector2) -> Vector2i:
    var r: Rect2 = _grid_rect()
    if not r.has_point(pos):
        return Vector2i(-1, -1)
    var cs: float = _cell_size()
    var cx: int = clampi(int((pos.x - r.position.x) / cs),
        0, grid_n - 1)
    var cy: int = clampi(int((pos.y - r.position.y) / cs),
        0, grid_n - 1)
    return Vector2i(cx, cy)

func _hint_rect() -> Rect2:
    return Rect2(60.0, 1032.0, 280.0, 84.0)

func _clear_rect() -> Rect2:
    return Rect2(W() - 340.0, 1032.0, 280.0, 84.0)

func _next_popup_pos() -> Vector2:
    # two centre rows over the grid, 62px apart, clear of the
    # header, trace pill, word chips and buttons
    popup_row = 1 - popup_row
    return Vector2(W() * 0.5, 548.0 + float(popup_row) * 62.0)

# ---------------------------------------------------------------- input
func press(pos: Vector2) -> void:
    pos -= _scene_off()  # Patch Pass 4 viewport
    if finished or phase != "play":
        return
    if _hint_rect().has_point(pos):
        _use_hint()
        return
    if _clear_rect().has_point(pos):
        trace.clear()
        tracing = false
        sfx("tap", 0.9)
        return
    var cell: Vector2i = _cell_at(pos)
    if cell.x >= 0:
        trace = [cell]
        tracing = true
        sfx("tap", 1.15)

func drag(pos: Vector2, _rel: Vector2) -> void:
    pos -= _scene_off()  # Patch Pass 4 viewport
    if finished or phase != "play" or not tracing:
        return
    var cell: Vector2i = _cell_at(pos)
    if cell.x < 0 or trace.is_empty():
        return
    var last: Vector2i = trace[trace.size() - 1]
    if cell == last:
        return
    # dragging back over the previous tile undoes one step
    if trace.size() >= 2:
        var prev: Vector2i = trace[trace.size() - 2]
        if cell == prev:
            trace.pop_back()
            sfx("tap", 0.95)
            return
    if trace.has(cell):
        return
    if absi(cell.x - last.x) <= 1 and absi(cell.y - last.y) <= 1:
        trace.append(cell)
        sfx("tap", 1.0 + float(mini(trace.size(), 8)) * 0.05)
        burst(_cell_center(cell), accent2(), 4, 120.0)

func release(_pos: Vector2) -> void:
    if not tracing:
        return
    tracing = false
    if finished or phase != "play":
        trace.clear()
        return
    if trace.size() < 3:
        trace.clear()
        return
    _judge_trace()

func _trace_word() -> String:
    var s: String = ""
    for cell_v in trace:
        var cell: Vector2i = cell_v
        s += str(letters[cell.y * grid_n + cell.x])
    return s

func _trace_bends(path: Array) -> int:
    var bends: int = 0
    var last_dir := Vector2i.ZERO
    for k in range(1, path.size()):
        var a: Vector2i = path[k - 1]
        var b: Vector2i = path[k]
        var dir: Vector2i = b - a
        if last_dir != Vector2i.ZERO and dir != last_dir:
            bends += 1
        last_dir = dir
    return bends

func _judge_trace() -> void:
    var got: String = _trace_word()
    var hit: int = -1
    for i in words.size():
        var wd: Dictionary = words[i]
        if str(wd["word"]) == got and not bool(wd["found"]):
            hit = i
            break
    if hit >= 0:
        var wd2: Dictionary = words[hit]
        wd2["found"] = true
        wd2["path"] = trace.duplicate()
        words[hit] = wd2
        found_count += 1
        var bends: int = _trace_bends(trace)
        bends_total += bends
        var pts: int = got.length() * 20 + bends * 15
        add_score(pts)
        var label: String = "+%d %s" % [pts, got]
        if bends > 0:
            label += " bend x%d" % bends
        popup(_next_popup_pos(), label,
            WORD_COLS[hit % WORD_COLS.size()])
        sfx("collect", 1.0 + float(mini(found_count, 6)) * 0.06)
        buzz(18)
        for cell_v in trace:
            var cell: Vector2i = cell_v
            burst(_cell_center(cell),
                WORD_COLS[hit % WORD_COLS.size()], 7, 190.0)
        if hint_word == hit:
            hint_word = -1
            hint_cell = Vector2i(-1, -1)
            hint_t = 0.0
        trace.clear()
        if found_count >= words.size():
            phase = "celebrate"
            fb_t = 1.5
            msg = "Every word found!"
            msg_t = 2.5
            sfx("levelup", 1.0)
        else:
            msg = "%s found — %d to go." % [got,
                words.size() - found_count]
            msg_t = 2.2
        return
    # wrong trace: four or more letters costs a heart
    var already: bool = false
    for i in words.size():
        var wd3: Dictionary = words[i]
        if str(wd3["word"]) == got and bool(wd3["found"]):
            already = true
    trace.clear()
    shake_t = 0.35
    sfx("fail", 0.85)
    buzz(45)
    do_shake(4.0)
    if already:
        msg = "%s is already found." % got
        msg_t = 2.2
        return
    if got.length() >= 4:
        hearts -= 1
        msg = "%s is not hiding here. -1 heart" % got
        msg_t = 2.6
        popup(_next_popup_pos(), "NOT A WORD",
            Color(1.0, 0.55, 0.50))
        if hearts <= 0:
            finished = true
            game_over(false,
                "Out of hearts with %d of %d words found." % [
                found_count, words.size()])
    else:
        msg = "%s is not on the list." % got
        msg_t = 2.0

func _use_hint() -> void:
    if hints_left <= 0:
        msg = "No hints left — follow the bends!"
        msg_t = 2.2
        sfx("fail", 0.9)
        return
    var missing: Array = []
    for i in words.size():
        var wd: Dictionary = words[i]
        if not bool(wd["found"]):
            missing.append(i)
    if missing.is_empty():
        return
    var pick: int = int(missing[rng.randi_range(0,
        missing.size() - 1)])
    var wd2: Dictionary = words[pick]
    var path: Array = wd2["path"]
    hints_left -= 1
    hint_word = pick
    hint_cell = path[0]
    hint_t = 6.0
    msg = "Hint: %s starts at the glow." % str(wd2["word"])
    msg_t = 2.8
    sfx("collect", 1.3)
    burst(_cell_center(hint_cell), accent(), 16, 220.0)

# ---------------------------------------------------------------- tick
func tick_game(delta: float) -> void:
    if finished:
        return
    msg_t = maxf(0.0, msg_t - delta)
    shake_t = maxf(0.0, shake_t - delta)
    hint_t = maxf(0.0, hint_t - delta)
    if hint_t <= 0.0:
        hint_cell = Vector2i(-1, -1)
        hint_word = -1
    if phase == "celebrate":
        fb_t -= delta
        if fb_t <= 0.0:
            finished = true
            var bonus: int = int(time_left) * 2 + hearts * 50 \
                + hints_left * 30
            add_score(bonus)
            game_over(true,
                "All %d %s words found, %d bends traced! Bonus +%d."
                % [words.size(), theme_name, bends_total, bonus])
        return
    time_left -= delta
    var sec: int = int(ceil(time_left))
    if sec != last_sec:
        last_sec = sec
        if sec <= 10 and sec > 0:
            sfx("tap", 1.4)
    if time_left <= 0.0:
        time_left = 0.0
        finished = true
        game_over(false,
            "Time up — %d of %d %s words found." % [
            found_count, words.size(), theme_name])

func hud_text() -> String:
    var hearts_s: String = ""
    for i in 3:
        hearts_s += "♥" if i < hearts else "♡"
    return "Lv%d %d/%d %s" % [level, found_count, words.size(),
        hearts_s]

# ---------------------------------------------------------------- draw
# Patch Pass 4 viewport: scene block centred vertically on tall
# screens (oy() = half the height beyond the 1280/720 base);
# draw_game draws at +_scene_off() after the backdrop, press/drag
# subtract it, burst/popup positions (scene coords) gain it here.
# Strict no-op at base size, where oy() == 0.
func _scene_off() -> Vector2:
    return Vector2(0.0, oy())
func burst(pos: Vector2, color: Color, count: int = 18,
        speed: float = 260.0) -> void:
    super.burst(pos + _scene_off(), color, count, speed)
func popup(pos: Vector2, text: String,
        color: Color = Color(1, 0.9, 0.4)) -> void:
    super.popup(pos + _scene_off(), text, color)

func draw_game(c: Control) -> void:
    var w: float = W()
    _draw_backdrop(c)
    c.draw_set_transform(scene_off() - Vector2(ox(), 0.0), 0.0, Vector2.ONE)  # Patch Pass 4 viewport
    # header panel: theme, progress, clock
    rrect(c, Rect2(36, 108, w - 72, 92), 26, panel_col(),
        Color(1, 1, 1, 0.30), 2)
    dtext(c, "%s hunt" % theme_name, Vector2(w * 0.5, 140), 38,
        ink())
    var tf: float = clampf(time_left / time_total, 0.0, 1.0)
    rrect(c, Rect2(70, 164, w - 140, 22), 11,
        Color(0, 0, 0, 0.45))
    if tf > 0.01:
        rrect(c, Rect2(70, 164, (w - 140.0) * tf, 22), 11,
            Color(1.0, 0.45, 0.38) if time_left < 30.0
            else accent2())
    dtext(c, "%ds" % int(ceil(time_left)), Vector2(w * 0.5, 175),
        24, Color.WHITE)
    # trace pill: the letters gathered so far, or the message
    rrect(c, Rect2(36, 212, w - 72, 50), 24, Color(0, 0, 0, 0.48))
    if not trace.is_empty():
        dtext(c, _trace_word(), Vector2(w * 0.5, 237), 34, accent())
    elif msg != "" and msg_t > 0.0:
        var mfs: int = 29 if msg.length() <= 40 else 25
        dtext(c, msg, Vector2(w * 0.5, 237), mfs, ink())
    else:
        dtext(c, "Drag a bending path", Vector2(w * 0.5, 237), 30,
            Color(1, 1, 1, 0.75))
    _draw_grid(c)
    _draw_chips(c)
    _draw_buttons(c)
    c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)  # Patch Pass 4 viewport

func _draw_backdrop(c: Control) -> void:
    var w: float = W()
    var h: float = H()
    # soft hill silhouettes and a low sun behind the board
    c.draw_circle(Vector2(w - 96, 128), 40,
        Color(1.0, 0.80, 0.45, 0.85))
    c.draw_circle(Vector2(w - 96, 128), 58,
        Color(1.0, 0.75, 0.40, 0.22))
    var hills := PackedVector2Array()
    hills.append(Vector2(0, h))
    for i in 13:
        var hx: float = float(i) / 12.0 * w
        var hy: float = h - 120.0 - sin(float(i) * 1.35) * 46.0 \
            - float(i % 3) * 14.0
        hills.append(Vector2(hx, hy))
    hills.append(Vector2(w, h))
    c.draw_polygon(hills,
        PackedColorArray([Color(0.05, 0.28, 0.24, 0.55)]))
    # drifting leaves / motes
    for i in 14:
        var lx: float = fmod(float(i) * 137.0
            + time_alive * (14.0 + float(i % 4) * 5.0), w + 40.0) \
            - 20.0
        var ly: float = 150.0 + fmod(float(i) * 211.0
            + time_alive * 22.0, h - 260.0)
        c.draw_circle(Vector2(lx, ly), 4.0 + float(i % 3) * 1.6,
            Color(1.0, 0.90, 0.60, 0.35))

func _draw_grid(c: Control) -> void:
    var r: Rect2 = _grid_rect()
    var cs: float = _cell_size()
    var shake_x: float = sin(time_alive * 60.0) * 6.0 \
        if shake_t > 0.0 else 0.0
    r.position.x += shake_x
    rrect(c, Rect2(r.position + Vector2(0, 8), r.size), 30,
        Color(0, 0, 0, 0.28))
    rrect(c, r, 30, Color(0.96, 0.92, 0.82),
        Color(0.45, 0.32, 0.20), 3)
    # which found word (if any) covers each cell
    var cover: Dictionary = {}
    for i in words.size():
        var wd: Dictionary = words[i]
        if bool(wd["found"]):
            var path: Array = wd["path"]
            for cell_v in path:
                var cell: Vector2i = cell_v
                cover[cell.y * grid_n + cell.x] = i
    var in_trace: Dictionary = {}
    for cell_v in trace:
        var cell2: Vector2i = cell_v
        in_trace[cell2.y * grid_n + cell2.x] = true
    var pad: float = cs * 0.055
    for y in grid_n:
        for x in grid_n:
            var idx: int = y * grid_n + x
            var tile := Rect2(r.position + Vector2(
                float(x) * cs + pad, float(y) * cs + pad),
                Vector2(cs - pad * 2.0, cs - pad * 2.0))
            var fill: Color = Color(1.0, 0.985, 0.94) \
                if (x + y) % 2 == 0 else Color(0.94, 0.90, 0.80)
            var edge: Color = Color(0.72, 0.62, 0.48)
            if cover.has(idx):
                var wc: Color = WORD_COLS[int(cover[idx])
                    % WORD_COLS.size()]
                fill = wc.lightened(0.45)
                edge = wc.darkened(0.15)
            if in_trace.has(idx):
                fill = Color(1.0, 0.86, 0.45)
                edge = accent().darkened(0.10)
            rrect(c, tile, int(cs * 0.20), fill, edge, 3)
            var fsize: int = int(cs * 0.52)
            dtext(c, str(letters[idx]),
                tile.get_center() + Vector2(0, 2), fsize,
                Color(0.20, 0.16, 0.26))
    # found-word ribbons under the letters' centres
    for i in words.size():
        var wd2: Dictionary = words[i]
        if not bool(wd2["found"]):
            continue
        var path2: Array = wd2["path"]
        var wc2: Color = WORD_COLS[i % WORD_COLS.size()]
        for k in range(1, path2.size()):
            var a: Vector2i = path2[k - 1]
            var b: Vector2i = path2[k]
            c.draw_line(_cell_center(a) + Vector2(shake_x, 0),
                _cell_center(b) + Vector2(shake_x, 0),
                Color(wc2, 0.55), cs * 0.30, true)
        for cell_v in path2:
            var cell3: Vector2i = cell_v
            c.draw_circle(_cell_center(cell3)
                + Vector2(shake_x, 0), cs * 0.15,
                Color(wc2, 0.55))
    # live trace ribbon on top
    for k in range(1, trace.size()):
        var a2: Vector2i = trace[k - 1]
        var b2: Vector2i = trace[k]
        c.draw_line(_cell_center(a2) + Vector2(shake_x, 0),
            _cell_center(b2) + Vector2(shake_x, 0),
            Color(accent(), 0.75), cs * 0.34, true)
    if not trace.is_empty():
        var head: Vector2i = trace[trace.size() - 1]
        var hp: Vector2 = _cell_center(head) + Vector2(shake_x, 0)
        c.draw_arc(hp, cs * 0.40, 0, TAU, 28,
            accent().darkened(0.05), 6.0, true)
        c.draw_circle(hp, 9.0, accent())
    # hint glow on a missing word's first letter
    if hint_cell.x >= 0 and hint_t > 0.0:
        var pulse: float = 0.5 + 0.5 * sin(time_alive * 7.0)
        var hp2: Vector2 = _cell_center(hint_cell) \
            + Vector2(shake_x, 0)
        c.draw_circle(hp2, cs * (0.42 + pulse * 0.10),
            Color(accent(), 0.30 + pulse * 0.25))
        c.draw_arc(hp2, cs * 0.44, 0, TAU, 30, accent(), 6.0, true)
        c.draw_polygon(star_points(hp2 + Vector2(cs * 0.34,
            -cs * 0.34), 15.0, 7.0),
            PackedColorArray([accent()]))

func _draw_chips(c: Control) -> void:
    # word list, two columns under the grid
    var w: float = W()
    var chip_w: float = (w - 96.0) * 0.5
    for i in words.size():
        var wd: Dictionary = words[i]
        var col_i: int = i % 2
        var row_i: int = i / 2
        var rect := Rect2(36.0 + float(col_i) * (chip_w + 24.0),
            888.0 + float(row_i) * 36.0, chip_w, 32.0)
        var found: bool = bool(wd["found"])
        var wc: Color = WORD_COLS[i % WORD_COLS.size()]
        var fill: Color = Color(wc, 0.85) if found \
            else Color(0, 0, 0, 0.42)
        if i == hint_word and hint_t > 0.0:
            fill = Color(accent(), 0.75)
        rrect(c, rect, 16, fill,
            Color(1, 1, 1, 0.30) if not found else wc, 2)
        var label: String = ("✓ " if found else "") \
            + str(wd["word"])
        dtext(c, label, rect.get_center(), 28,
            Color(0.16, 0.12, 0.10) if found else ink())
        if found:
            var mid_y: float = rect.get_center().y
            c.draw_line(Vector2(rect.position.x + 26.0, mid_y),
                Vector2(rect.position.x + rect.size.x - 26.0,
                mid_y), Color(0.16, 0.12, 0.10, 0.55), 3.0, true)

func _draw_buttons(c: Control) -> void:
    var hr: Rect2 = _hint_rect()
    var hfill: Color = accent() if hints_left > 0 \
        else Color(0.32, 0.34, 0.38, 0.92)
    rrect(c, Rect2(hr.position + Vector2(0, 5), hr.size), 26,
        Color(0, 0, 0, 0.25))
    rrect(c, hr, 26, hfill, Color(1, 1, 1, 0.35), 2)
    dtext(c, "HINT  %d" % hints_left,
        hr.get_center() + Vector2(0, 2), 36,
        Color(0.30, 0.18, 0.05) if hints_left > 0
        else Color(0.78, 0.78, 0.82))
    var cr: Rect2 = _clear_rect()
    rrect(c, Rect2(cr.position + Vector2(0, 5), cr.size), 26,
        Color(0, 0, 0, 0.25))
    rrect(c, cr, 26, panel_col(), Color(1, 1, 1, 0.35), 2)
    dtext(c, "CLEAR", cr.get_center() + Vector2(0, 2), 36, ink())

# ---------------------------------------------------------------- bot
func selftest_step(_i: int) -> void:
    # Trace each planted word cell by cell, like a careful
    # player: press the first tile, drag along its bending
    # path, lift to claim it, then pause before the next word.
    # Paced so screenshots show mid-hunt play and the level is
    # not finished inside the shot sequence.
    if finished or phase != "play":
        return
    bot_wait -= 1
    if bot_wait > 0:
        return
    # advance to the next unfound word
    while bot_word < words.size():
        var wd: Dictionary = words[bot_word]
        if not bool(wd["found"]):
            break
        bot_word += 1
        bot_cell = 0
    if bot_word >= words.size():
        bot_wait = 40
        return
    var wd2: Dictionary = words[bot_word]
    var path: Array = wd2["path"]
    if bot_cell == 0:
        var cell: Vector2i = path[0]
        press(_scene_off() + (_cell_center(cell)))
        bot_cell = 1
        bot_wait = 6
    elif bot_cell < path.size():
        var cell2: Vector2i = path[bot_cell]
        drag(_scene_off() + (_cell_center(cell2)), Vector2.ZERO)
        bot_cell += 1
        bot_wait = 6
    else:
        var cell3: Vector2i = path[path.size() - 1]
        release(_scene_off() + (_cell_center(cell3)))
        bot_word += 1
        bot_cell = 0
        bot_wait = 30

# Menu motif (extracted verbatim from core draw_menu_art, "hiddenword" arm;
# Patch Pass 6 motif split). Halo is drawn by core first.
func draw_motif_art(c: Control, center: Vector2, bob: float) -> void:
    center.y += 26
    # letter-grid panel: the word HUNTS bending
    # around two corners under a magnifier
    var hwh_panel := Rect2(center + Vector2(-196, -152),
        Vector2(392, 304))
    rrect(c, hwh_panel, 30, Color(0.04, 0.16, 0.20))
    for hwh_star in 6:
        var hwh_sx: float = -168.0 \
            + float(hwh_star % 3) * 158.0
        var hwh_sy: float = -128.0 \
            + float(hwh_star / 3) * 238.0
        c.draw_polygon(star_points(
            center + Vector2(hwh_sx, hwh_sy), 11.0, 5.0),
            PackedColorArray([Color(1.0, 0.90, 0.55, 0.55)]))
    var hwh_rows: Array = ["HUNXE", "PQTSA", "WORDL",
        "MAGIC"]
    var hwh_path: Array = [Vector2i(0, 0), Vector2i(1, 0),
        Vector2i(2, 0), Vector2i(2, 1), Vector2i(3, 1)]
    var hwh_cell: float = 56.0
    var hwh_origin: Vector2 = center + Vector2(-182, -122)
    for hwh_y in 4:
        var hwh_row: String = str(hwh_rows[hwh_y])
        for hwh_x in 5:
            var hwh_tile := Rect2(hwh_origin + Vector2(
                float(hwh_x) * (hwh_cell + 5.0),
                float(hwh_y) * (hwh_cell + 5.0)),
                Vector2(hwh_cell, hwh_cell))
            var hwh_on: bool = hwh_path.has(
                Vector2i(hwh_x, hwh_y))
            var hwh_fill: Color = Color(1.0, 0.86, 0.45) \
                if hwh_on else (Color(0.99, 0.97, 0.91)
                if (hwh_x + hwh_y) % 2 == 0
                else Color(0.93, 0.89, 0.79))
            rrect(c, hwh_tile, 13, hwh_fill,
                accent() if hwh_on
                else Color(0.55, 0.45, 0.34),
                4 if hwh_on else 2)
            dtext(c, hwh_row[hwh_x],
                hwh_tile.get_center() + Vector2(0, 2),
                34, Color(0.16, 0.14, 0.24))
    # the bending ribbon through H-U-N-T-S
    for hwh_k in range(1, hwh_path.size()):
        var hwh_a: Vector2i = hwh_path[hwh_k - 1]
        var hwh_b: Vector2i = hwh_path[hwh_k]
        var hwh_pa: Vector2 = hwh_origin + Vector2(
            (float(hwh_a.x) + 0.5) * (hwh_cell + 5.0) - 2.5,
            (float(hwh_a.y) + 0.5) * (hwh_cell + 5.0) - 2.5)
        var hwh_pb: Vector2 = hwh_origin + Vector2(
            (float(hwh_b.x) + 0.5) * (hwh_cell + 5.0) - 2.5,
            (float(hwh_b.y) + 0.5) * (hwh_cell + 5.0) - 2.5)
        c.draw_line(hwh_pa, hwh_pb,
            Color(accent(), 0.65), 17.0, true)
        c.draw_circle(hwh_pb, 10.0, Color(accent(), 0.65))
    # magnifier over the bend, handle to the corner
    var hwh_mag: Vector2 = center + Vector2(112, 58) \
        + Vector2(0, bob * 0.6)
    c.draw_line(hwh_mag + Vector2(38, 38),
        hwh_mag + Vector2(76, 76),
        Color(0.42, 0.27, 0.15), 19.0, true)
    c.draw_circle(hwh_mag + Vector2(76, 76), 12.0,
        Color(0.52, 0.34, 0.19))
    c.draw_circle(hwh_mag, 57.0,
        Color(0.75, 0.95, 1.0, 0.30))
    c.draw_arc(hwh_mag, 57.0, 0, TAU, 40, accent2(), 10.0, true)
    c.draw_arc(hwh_mag, 43.0, PI * 1.05, PI * 1.55, 18,
        Color(1, 1, 1, 0.85), 7.0, true)
    dtext(c, "S", hwh_mag + Vector2(0, 3), 52,
        Color(0.16, 0.14, 0.24))
    rrect(c, hwh_panel, 30, Color(0, 0, 0, 0),
        Color(0.16, 0.48, 0.44), 8)
