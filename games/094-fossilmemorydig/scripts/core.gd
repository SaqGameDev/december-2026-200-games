# MSP casual-game core framework (Godot 4.7). Shared by all 200 games.
# Each game extends this file and implements the virtual hooks at the bottom.
# Provides: menu / how-to / settings / pause / game-over flow, save data,
# audio (SFX pool + looping music), particles, score popups, screen shake,
# back-button handling, save-on-background, self-test and screenshot modes.
# Patch Pass 6: menu motifs split per-game — each game overrides
# draw_motif_art() in its own file (or draw_menu_art()); new motifs go
# in the game file, NOT here, so every APK ships only its own motif.
extends Control

const ST_MENU := 0
const ST_HOWTO := 1
const ST_SETTINGS := 2
const ST_PLAYING := 3
const ST_PAUSED := 4
const ST_OVER := 5
const ST_QUIT := 6

var cfg: Dictionary = {}
var state: int = ST_MENU
var prev_state: int = ST_MENU
var score: int = 0
var level: int = 1
var best_score: int = 0
var unlocked_level: int = 1
var total_plays: int = 0
var total_wins: int = 0
var music_on: bool = true
var sfx_on: bool = true
var vibrate_on: bool = true
var time_alive: float = 0.0
var shake: float = 0.0
var rng := RandomNumberGenerator.new()
var over_win: bool = false
var over_msg: String = ""
var first_play_hint: bool = true

var canvas: Control
var ui: Control
var hud_score: Label
var hud_extra_label: Label
var font_bold: Font
var font_reg: Font
var sfx_streams: Dictionary = {}
var sfx_players: Array = []
var music_player: AudioStreamPlayer
var particles: Array = []
var popups: Array = []
var deco: Array = []
var _sb_cache: Dictionary = {}
# Patch Pass 5 perf: HUD label caches (see _update_hud)
var _hud_score_cache: String = "\u0001"
var _hud_extra_cache: String = "\u0001"
var _hud_fs_cache: int = -1
var _star_unit: PackedVector2Array = PackedVector2Array()
var _heart_unit: PackedVector2Array = PackedVector2Array()
var _test_mode: bool = false
var _manual_tick: bool = false

class GameCanvas:
	extends Control
	var game = null
	func _draw() -> void:
		if game != null:
			game._draw_all(self)
	func _gui_input(event: InputEvent) -> void:
		if game != null:
			game._canvas_input(event)

# ---------------------------------------------------------------- setup
func _ready() -> void:
	cfg = game_config()
	rng.randomize()
	font_bold = load("res://assets/font_bold.ttf")
	font_reg = load("res://assets/font_reg.ttf")
	if font_bold == null:
		font_bold = ThemeDB.fallback_font
	if font_reg == null:
		font_reg = font_bold
	_load_save()
	_load_audio()
	_make_deco()
	canvas = GameCanvas.new()
	canvas.game = self
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(canvas)
	ui = Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ui)
	_show_menu()
	_play_music()
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--self-test" or a.begins_with("--shots="):
			_manual_tick = true
	if "--self-test" in args:
		_test_mode = true
		_run_self_test()
	for a in args:
		if a.begins_with("--shots="):
			_run_shots(a.trim_prefix("--shots="))

func W() -> float: return get_viewport_rect().size.x
func H() -> float: return get_viewport_rect().size.y
func is_portrait() -> bool: return H() >= W()
# Patch Pass 3 viewport: base size is 720x1280 portrait / 1280x720
# landscape; stretch=expand only ever adds logical space beyond it.
# ox()/oy() are half that expansion, so a fixed base-size scene drawn
# at +(ox,oy) (and press coords shifted by -(ox,oy)) sits centred on
# tall/wide/tablet screens and is a strict no-op at base size.
func base_w() -> float: return 720.0 if is_portrait() else 1280.0
func base_h() -> float: return 1280.0 if is_portrait() else 720.0
func ox() -> float: return maxf(0.0, (W() - base_w()) / 2.0)
func oy() -> float: return maxf(0.0, (H() - base_h()) / 2.0)
# Draw-transform offset for fixed-scene games: centring + screen shake
# (draw_game replacing the core transform would otherwise lose shake).
func scene_off() -> Vector2:
	var off := Vector2(ox(), oy())
	if shake > 0.2:
		off += Vector2(rng.randf_range(-shake, shake),
			rng.randf_range(-shake, shake))
	return off
func col(key: String, fallback: Color) -> Color:
	return cfg.get(key, fallback)
func bg_top() -> Color: return col("bg_top", Color(0.08, 0.10, 0.28))
func bg_bot() -> Color: return col("bg_bot", Color(0.20, 0.08, 0.38))
func accent() -> Color: return col("accent", Color(1.0, 0.75, 0.25))
func accent2() -> Color: return col("accent2", Color(0.30, 0.90, 0.75))
func ink() -> Color: return col("ink", Color(1, 1, 1))
func panel_col() -> Color: return col("panel", Color(0.10, 0.12, 0.30, 0.92))
# Patch Pass 8: core accent text (menu subtitle, HUD extra, panel
# headings) washed out where accent ~= background (55/200 subtitles
# below WCAG 4.5, worst ~1.0; outline alone left muddy text, e.g.
# #136 red-on-green, #49 accent CR ~1.1). readable() nudges the
# colour toward black or white — whichever reaches the target with
# the smaller move, hue preserved as far as possible — and returns
# the colour unchanged when it already passes, so unaffected games
# render identically.
func _rel_lum(c: Color) -> float:
	var r := c.r / 12.92 if c.r <= 0.04045 else pow((c.r + 0.055) / 1.055, 2.4)
	var g := c.g / 12.92 if c.g <= 0.04045 else pow((c.g + 0.055) / 1.055, 2.4)
	var b := c.b / 12.92 if c.b <= 0.04045 else pow((c.b + 0.055) / 1.055, 2.4)
	return 0.2126 * r + 0.7152 * g + 0.0722 * b
func _contrast(a: Color, b: Color) -> float:
	var la := _rel_lum(a)
	var lb := _rel_lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)
func readable(c: Color, bg: Color, target: float = 4.5) -> Color:
	if _contrast(c, bg) >= target:
		return c
	var best := c
	var best_t := 2.0
	for dest in [Color(0, 0, 0, c.a), Color(1, 1, 1, c.a)]:
		var lo := 0.0
		var hi := 1.0
		if _contrast(dest, bg) < target:
			continue
		for i in 24:
			var mid := (lo + hi) / 2.0
			if _contrast(c.lerp(dest, mid), bg) >= target:
				hi = mid
			else:
				lo = mid
		if hi < best_t:
			best_t = hi
			best = c.lerp(dest, hi)
	return best
func accent_on(bg: Color) -> Color:
	return readable(accent(), bg)
func readable_range(c: Color, bgs: Array, target: float) -> Color:
	# Patch Pass 9 (core-screen sweep): menu title/subtitle sit on a
	# gradient; readable() against one gradient point left the far end
	# of the text below target in 42 games (title worst CR 2.72 vs 3.0,
	# subtitle worst 3.89 vs 4.5). Nudge until every sampled point of
	# the gradient the text spans passes.
	var worst := func(col: Color) -> float:
		var m := 99.0
		for bg in bgs:
			m = minf(m, _contrast(col, bg))
		return m
	if worst.call(c) >= target:
		return c
	var best := c
	var best_t := 2.0
	for dest in [Color(0, 0, 0, c.a), Color(1, 1, 1, c.a)]:
		if worst.call(dest) < target:
			continue
		var lo := 0.0
		var hi := 1.0
		for i in 24:
			var mid := (lo + hi) / 2.0
			if worst.call(c.lerp(dest, mid)) >= target:
				hi = mid
			else:
				lo = mid
		if hi < best_t:
			best_t = hi
			best = c.lerp(dest, hi)
	if best_t > 1.0:
		# No colour passes against the whole span (gradient crosses
		# from dark to light under the text): maximise the worst
		# point instead of returning the colour unchanged.
		var best_worst: float = worst.call(c)
		for dest in [Color(0, 0, 0, c.a), Color(1, 1, 1, c.a)]:
			for i in range(1, 41):
				var cand := c.lerp(dest, i / 40.0)
				var w: float = worst.call(cand)
				if w > best_worst:
					best_worst = w
					best = cand
	return best
func panel_bg() -> Color:
	# panel colour composited over the menu gradient midpoint
	var p := panel_col()
	var under := bg_top().lerp(bg_bot(), 0.5)
	return Color(under.lerp(Color(p.r, p.g, p.b), p.a), 1.0)
func ink_on_panel() -> Color:
	# Patch Pass 8: ink vs panel was CR ~1.3 in 8 games (dark-on-dark
	# or white-on-cream panel body text near-invisible).
	return readable(ink(), panel_bg())

# ---------------------------------------------------------------- save
func _save_path() -> String: return "user://save.cfg"
func _load_save() -> void:
	var cf := ConfigFile.new()
	if cf.load(_save_path()) == OK:
		best_score = int(cf.get_value("progress", "best_score", 0))
		unlocked_level = maxi(1, int(cf.get_value("progress", "unlocked_level", 1)))
		total_plays = int(cf.get_value("progress", "total_plays", 0))
		total_wins = int(cf.get_value("progress", "total_wins", 0))
		music_on = bool(cf.get_value("settings", "music", true))
		sfx_on = bool(cf.get_value("settings", "sfx", true))
		vibrate_on = bool(cf.get_value("settings", "vibrate", true))
		first_play_hint = bool(cf.get_value("progress", "first_play_hint", true))
	level = unlocked_level
func save_game() -> void:
	var cf := ConfigFile.new()
	cf.set_value("progress", "best_score", best_score)
	cf.set_value("progress", "unlocked_level", unlocked_level)
	cf.set_value("progress", "total_plays", total_plays)
	cf.set_value("progress", "total_wins", total_wins)
	cf.set_value("progress", "first_play_hint", first_play_hint)
	cf.set_value("settings", "music", music_on)
	cf.set_value("settings", "sfx", sfx_on)
	cf.set_value("settings", "vibrate", vibrate_on)
	cf.save(_save_path())

# ---------------------------------------------------------------- audio
func _load_audio() -> void:
	for name in ["tap", "select", "success", "fail", "collect", "pop", "levelup", "gameover", "hit", "shoot", "bounce", "merge"]:
		var p := "res://audio/%s.wav" % name
		if ResourceLoader.exists(p):
			sfx_streams[name] = load(p)
	for i in 8:
		var pl := AudioStreamPlayer.new()
		pl.bus = "Master"
		add_child(pl)
		sfx_players.append(pl)
	music_player = AudioStreamPlayer.new()
	music_player.volume_db = -14.0
	add_child(music_player)
	if ResourceLoader.exists("res://audio/music.wav"):
		var stream: AudioStreamWAV = load("res://audio/music.wav")
		if stream != null:
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_begin = 0
			stream.loop_end = int(stream.get_length() * float(stream.mix_rate))
			music_player.stream = stream
func _play_music() -> void:
	if music_on and music_player.stream != null and not music_player.playing:
		music_player.play()
	elif not music_on and music_player.playing:
		music_player.stop()
func sfx(name: String, pitch: float = 1.0) -> void:
	if not sfx_on or not sfx_streams.has(name):
		return
	for pl in sfx_players:
		if not pl.playing:
			pl.stream = sfx_streams[name]
			pl.pitch_scale = pitch
			pl.volume_db = -4.0
			pl.play()
			return
func buzz(ms: int = 25) -> void:
	if vibrate_on:
		Input.vibrate_handheld(ms)

# ---------------------------------------------------------------- deco / fx
func _make_deco() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = int(hash(str(cfg.get("title", "game"))))
	for i in 42:
		deco.append({
			"x": r.randf(), "y": r.randf(),
			"r": r.randf_range(2.0, 7.0),
			"s": r.randf_range(0.004, 0.016),
			"a": r.randf_range(0.10, 0.38),
		})
func burst(pos: Vector2, color: Color, count: int = 18, speed: float = 260.0) -> void:
	_burst_at(pos, color, count, speed)
# Screen-coord burst, bypassing game overrides that shift scene coords
# by the viewport centring offset (Patch Pass 3 fixed-scene games).
func _burst_at(pos: Vector2, color: Color, count: int = 18, speed: float = 260.0) -> void:
	for i in count:
		var ang := rng.randf() * TAU
		var sp := speed * rng.randf_range(0.35, 1.0)
		particles.append({
			"p": pos, "v": Vector2(cos(ang), sin(ang)) * sp,
			"life": rng.randf_range(0.35, 0.8), "t": 0.0,
			"c": color, "r": rng.randf_range(3.0, 7.0),
		})
	if particles.size() > 420:
		particles = particles.slice(particles.size() - 420)
func popup(pos: Vector2, text: String, color: Color = Color(1, 0.9, 0.4)) -> void:
	# Patch Pass 1: clamp popups on-screen and de-stack simultaneous ones
	# (audit found stacked/clipped floating labels across many games).
	var p := pos
	var tw := 0.0
	if font_bold != null:
		tw = font_bold.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
		p.x = clampf(p.x, tw / 2.0 + 14.0, maxf(tw / 2.0 + 14.0, W() - tw / 2.0 - 14.0))
	p.y = clampf(p.y, 104.0, maxf(104.0, H() - 56.0))
	for attempt in 6:
		var clash := false
		for q in popups:
			var qp: Vector2 = q["p"]
			if absf(qp.y - p.y) < 54.0 and absf(qp.x - p.x) < 260.0:
				clash = true
				break
		if not clash:
			break
		p.y -= 56.0
		if p.y < 104.0:
			p.y = 104.0 + float(attempt) * 8.0
			break
	# Patch Pass 5 perf: cache measured width for _draw_all
	popups.append({"p": p, "text": text, "c": color, "t": 0.0, "tw": tw})
	if popups.size() > 24:
		popups.pop_front()
func add_score(n: int, pos: Vector2 = Vector2(-1, -1), color: Color = Color(1, 0.9, 0.4)) -> void:
	score += n
	if pos.x >= 0.0:
		popup(pos, ("+" if n >= 0 else "") + str(n), color)
	_update_hud()
func do_shake(amount: float = 8.0) -> void:
	shake = maxf(shake, amount)

# ---------------------------------------------------------------- UI helpers
func _clear_ui() -> void:
	for ch in ui.get_children():
		ch.queue_free()
	hud_score = null
	hud_extra_label = null
	_hud_score_cache = "\u0001"
	_hud_extra_cache = "\u0001"
	_hud_fs_cache = -1
func _label(text: String, pos: Vector2, size: Vector2, fsize: int, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER, bold: bool = true) -> Label:
	var l := Label.new()
	# Patch Pass 8 (fresh-eyes critical): autowrap + font BEFORE text/size.
	# The old order let the label's minimum size expand to the longest
	# unwrapped paragraph — every How-to-Play text ran off the panel edge
	# in all 200 games (measured 1268px label in a 532px text area).
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# Patch Pass 9 (core-screen sweep): shrink-to-fit the label box.
	# Fixed-size labels whose text outgrew the box expanded their
	# minimum size and overlapped the next element: game-over win
	# title "★ Level Complete! ★" wrapped its trailing star onto a
	# second line over the message in all 195 level games, and
	# 3+-line game-over messages overlapped Score/Best in 65 games.
	# Only overflowing labels shrink; everything else is unchanged.
	var font := font_bold if bold else font_reg
	var fs := fsize
	while fs > 16:
		var ms := font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, size.x, fs)
		if ms.y <= size.y + 1.0 and ms.x <= size.x + 1.0:
			break
		fs -= 1
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", fs)
	l.text = text
	l.position = pos
	l.size = size
	l.horizontal_alignment = align
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 3)
	# Patch Pass 1: dark outline keeps HUD/menu text readable on pale art
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("outline_size", 6 if fsize >= 28 else 4)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(l)
	l.size = size  # re-assert: minimum-size expansion must not widen it
	return l
func _style(color: Color, radius: int, border: Color = Color(0, 0, 0, 0), bw: int = 0, shadow: bool = true) -> StyleBoxFlat:
	# Patch Pass 5 perf: array key, not string formatting (measured
	# 5.1us -> 0.55us per call; rrect runs 30-200x per frame)
	var key := [color, radius, border, bw, shadow]
	if _sb_cache.has(key):
		return _sb_cache[key]
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	if bw > 0:
		sb.border_color = border
		sb.border_width_left = bw
		sb.border_width_right = bw
		sb.border_width_top = bw
		sb.border_width_bottom = bw
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 6 if shadow else 0
	sb.shadow_offset = Vector2(0, 4)
	_sb_cache[key] = sb
	return sb
func _button_ink(bg: Color) -> Color:
	# Patch Pass 9 (core-screen sweep): button text was always white,
	# including on pale per-game accent/accent2 backgrounds — PLAY
	# white-text contrast < 3.0 in 165/200 games (worst 1.45), How to
	# Play < 3.0 in 130/200. White when it passes 4.5, else black;
	# the better of black/white is >= ~4.58 on any background, so
	# every button state passes without changing accent colours.
	return Color(1, 1, 1) if _contrast(Color(1, 1, 1), bg) >= 4.5 else Color(0, 0, 0)
func _fit_button(b: Button, size: Vector2, fsize: int) -> void:
	# Restore creation size (minimum-size expansion grows the button
	# when longer text is set after creation, e.g. the per-game
	# "▶  RESUME WAVE n" menu override overlapped the level arrows)
	# and shrink the font until the text fits with margin.
	if not is_instance_valid(b) or not b.is_inside_tree():
		return
	b.size = size
	var fs := fsize
	while fs > 18 and font_bold.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > size.x - 24.0:
		fs -= 1
	b.add_theme_font_size_override("font_size", fs)
func _button(text: String, pos: Vector2, size: Vector2, color: Color, fsize: int = 34) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.clip_text = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", fsize)
	b.add_theme_color_override("font_color", _button_ink(color))
	b.add_theme_color_override("font_hover_color", _button_ink(color.lightened(0.12)))
	b.add_theme_color_override("font_pressed_color", _button_ink(color.darkened(0.15)))
	b.add_theme_stylebox_override("normal", _style(color, 26, Color(1, 1, 1, 0.35), 2))
	b.add_theme_stylebox_override("hover", _style(color.lightened(0.12), 26, Color(1, 1, 1, 0.6), 2))
	b.add_theme_stylebox_override("pressed", _style(color.darkened(0.15), 26, Color(1, 1, 1, 0.6), 2))
	ui.add_child(b)
	_fit_button(b, size, fsize)
	# Text may be replaced after creation (RESUME override runs after
	# super._show_menu()); refit once the frame settles.
	call_deferred("_fit_button", b, size, fsize)
	return b
func _panel(rect: Rect2) -> void:
	var p := Panel.new()
	p.position = rect.position
	p.size = rect.size
	p.add_theme_stylebox_override("panel", _style(panel_col(), 34, Color(1, 1, 1, 0.22), 2))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(p)
# Patch Pass 7: menu best/footer text sits on a measured dark backing
# pill — white text washed out on pale bg_bot gradients (CR ~1.1-1.3
# worst). Pill alpha 0.58 composites to CR >= ~4.6 for white text even
# over a pure-white background; on dark menus it reads as a subtle
# glass pill. Width measured from the actual string, capped at max_w.
func _menu_pill_label(text: String, cx: float, y: float, max_w: float, fsize: int, alpha: float) -> void:
	var tw := font_reg.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var pw := minf(max_w, tw + 64.0)
	var ph := float(fsize) + 22.0
	var p := Panel.new()
	p.position = Vector2(cx - pw / 2.0, y - 11.0)
	p.size = Vector2(pw, ph)
	p.add_theme_stylebox_override("panel", _style(Color(0.04, 0.05, 0.12, 0.58), int(ph / 2.0), Color(1, 1, 1, 0.25), 1, false))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(p)
	_label(text, Vector2(cx - pw / 2.0, y), Vector2(pw, ph - 22.0), fsize, Color(1, 1, 1, alpha), HORIZONTAL_ALIGNMENT_CENTER, false)

# ---------------------------------------------------------------- screens
func _show_menu() -> void:
	state = ST_MENU
	_clear_ui()
	var w := W(); var h := H()
	var cx := w * (0.5 if is_portrait() else 0.74)
	# Patch Pass 3 viewport: lay the menu out in a base-height block
	# centred in h (oy() shift) instead of spreading by h-fractions,
	# so tall/tablet menus have no dead band above the footer. Footer
	# stays pinned to the bottom. No-op at base size (oy() == 0).
	var bh := base_h()
	var oyv := oy()
	var title_y := oyv + bh * (0.10 if is_portrait() else 0.07)
	# Patch Pass 9: contrast against the whole gradient span the text
	# covers, not one point (see readable_range).
	# Sample the span densely: endpoints alone miss gradients that
	# cross the text luminance mid-span (#74 subtitle CR 1.03).
	var title_col := readable_range(ink(), [bg_top().lerp(bg_bot(), 0.05), bg_top().lerp(bg_bot(), 0.12), bg_top().lerp(bg_bot(), 0.20), bg_top().lerp(bg_bot(), 0.28)], 3.0)
	var sub_col := readable_range(accent(), [bg_top().lerp(bg_bot(), 0.18), bg_top().lerp(bg_bot(), 0.24), bg_top().lerp(bg_bot(), 0.30), bg_top().lerp(bg_bot(), 0.36)], 4.5)
	if is_portrait():
		_label(str(cfg.get("title", "Game")), Vector2(30, title_y), Vector2(w - 60, 150), 64, title_col)
		_label(str(cfg.get("subtitle", "")), Vector2(40, title_y + 146), Vector2(w - 80, 64), 28, sub_col, HORIZONTAL_ALIGNMENT_CENTER, false)
	else:
		# cap title width so wide menus do not hollow out; 600 also
		# keeps title glyphs clear of the level-arrow column (x >= 648
		# at base width — 640-wide title touched it in 2 games, Pass 9)
		_label(str(cfg.get("title", "Game")), Vector2(30, title_y), Vector2(minf(600.0, w * 0.50), 130), 56, title_col)
		_label(str(cfg.get("subtitle", "")), Vector2(40, title_y + 132), Vector2(minf(580.0, w * 0.50 - 20), 64), 27, sub_col, HORIZONTAL_ALIGNMENT_CENTER, false)
	var bw := minf(430.0, w - 110.0)
	var by := oyv + bh * (0.52 if is_portrait() else 0.24)
	var gap1 := 122.0 if is_portrait() else 118.0
	var gap2 := 226.0 if is_portrait() else 222.0
	var btn_h := 92.0  # Patch Pass 5 touch: 46dp at base (was 82px/41dp)
	var play_text := "▶  PLAY"
	if bool(cfg.get("has_levels", false)):
		play_text = "▶  PLAY  LEVEL %d" % level
	var play := _button(play_text, Vector2(cx - bw / 2, by), Vector2(bw, 96), accent().darkened(0.05), 40)
	play.pressed.connect(func() -> void: sfx("select"); start_game())
	if bool(cfg.get("has_levels", false)) and unlocked_level > 1:
		var prev := _button("‹", Vector2(cx - bw / 2 - 84, by), Vector2(72, 96), accent2().darkened(0.15), 44)
		prev.pressed.connect(func() -> void:
			level = maxi(1, level - 1); sfx("tap"); _show_menu())
		var nxt := _button("›", Vector2(cx + bw / 2 + 12, by), Vector2(72, 96), accent2().darkened(0.15), 44)
		nxt.pressed.connect(func() -> void:
			level = mini(unlocked_level, level + 1); sfx("tap"); _show_menu())
	var how := _button("How to Play", Vector2(cx - bw / 2, by + gap1), Vector2(bw, btn_h), accent2().darkened(0.18), 34)
	how.pressed.connect(func() -> void: sfx("tap"); _show_howto())
	var setb := _button("Settings", Vector2(cx - bw / 2, by + gap2), Vector2(bw, btn_h), Color(0.32, 0.36, 0.62), 34)
	setb.pressed.connect(func() -> void: sfx("tap"); prev_state = ST_MENU; _show_settings())
	var info := "Best score: %d" % best_score
	if bool(cfg.get("has_levels", false)):
		info += "    •    Levels unlocked: %d" % unlocked_level
	if is_portrait():
		_menu_pill_label(info, w / 2.0, by + gap2 + btn_h + 14, w - 60, 27, 1.0)
		_menu_pill_label("Premium game • No ads • No tracking • Works offline", w / 2.0, h - 58, w - 24, 24, 0.92)
	else:
		_menu_pill_label(info, cx, by + gap2 + btn_h + 16, 660, 26, 1.0)
		# Patch Pass 1: footer on one line with bottom padding (was wrapping flush)
		_menu_pill_label("Premium game • No ads • No tracking • Works offline", cx, h - 54, 640, 22, 0.92)
	canvas.queue_redraw()

func _show_howto() -> void:
	state = ST_HOWTO
	_clear_ui()
	var w := W(); var h := H()
	# Patch Pass 8: wider/taller panel + measured auto-fit font so the
	# longest how-to (987 chars) fits portrait AND landscape without
	# clipping (was 620x760/550, 30px fixed, text unwrapped — see _label).
	var pw := minf(900.0, w - 60.0) if not is_portrait() else minf(650.0, w - 60.0)
	var ph := minf(540.0, h - 150.0) if not is_portrait() else minf(840.0, h - 240.0)
	var rect := Rect2((w - pw) / 2, (h - ph) / 2 - 30, pw, ph)
	_panel(rect)
	_label("How to Play", rect.position + Vector2(20, 26), Vector2(pw - 40, 70), 44, accent_on(panel_bg()))
	var howto_text := str(cfg.get("howto", ""))
	var text_w := pw - 88.0
	var text_h := ph - 150.0
	var fsize := 20
	for cand in range(30, 19, -1):
		# Pass 9: get_multiline_string_size underestimates rendered line
		# pitch by ~1 line at 30px (fresh-eyes D/E: last line spilled
		# below panel in 5/10 sampled games) — fit with 40px margin.
		if font_reg.get_multiline_string_size(howto_text, HORIZONTAL_ALIGNMENT_LEFT, text_w, cand).y <= text_h - 40.0:
			fsize = cand
			break
	var body := _label(howto_text, rect.position + Vector2(44, 112), Vector2(text_w, text_h), fsize, ink_on_panel(), HORIZONTAL_ALIGNMENT_LEFT, false)
	body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	var back := _button("Back", Vector2(w / 2 - 160, rect.position.y + ph + 26), Vector2(320, 82), accent2().darkened(0.18), 34)
	back.pressed.connect(func() -> void: sfx("tap"); _show_menu())
	canvas.queue_redraw()

func _toggle_row(text: String, value: bool, y: float, cb: Callable) -> void:
	var w := W()
	var pw := minf(560.0, w - 90.0)
	_label(text, Vector2((w - pw) / 2 + 10, y), Vector2(pw - 190, 88), 34, ink_on_panel(), HORIZONTAL_ALIGNMENT_LEFT)
	var b := _button("ON" if value else "OFF", Vector2((w + pw) / 2 - 170, y), Vector2(160, 88),
		Color(0.16, 0.65, 0.38) if value else Color(0.55, 0.30, 0.32), 32)
	b.pressed.connect(cb)

func _show_settings() -> void:
	state = ST_SETTINGS
	_clear_ui()
	var w := W(); var h := H()
	var pw := minf(620.0, w - 70.0)
	var ph := 560.0
	var rect := Rect2((w - pw) / 2, (h - ph) / 2 - 40, pw, ph)
	_panel(rect)
	_label("Settings", rect.position + Vector2(20, 24), Vector2(pw - 40, 70), 44, accent_on(panel_bg()))
	_toggle_row("Music", music_on, rect.position.y + 130, func() -> void:
		music_on = not music_on; save_game(); _play_music(); sfx("tap"); _show_settings())
	_toggle_row("Sound effects", sfx_on, rect.position.y + 228, func() -> void:
		sfx_on = not sfx_on; save_game(); sfx("tap"); _show_settings())
	_toggle_row("Vibration", vibrate_on, rect.position.y + 326, func() -> void:
		vibrate_on = not vibrate_on; save_game(); buzz(30); sfx("tap"); _show_settings())
	# Patch Pass 8 (fresh-eyes major): reset was one tap, no confirmation,
	# directly under the toggles — two-tap confirm now.
	var reset := _button("Reset progress", Vector2(w / 2 - 190, rect.position.y + 430), Vector2(380, 88), Color(0.62, 0.28, 0.30), 30)
	reset.pressed.connect(func() -> void:
		if reset.text != "Tap again to confirm":
			reset.text = "Tap again to confirm"
			sfx("tap")
			return
		best_score = 0; unlocked_level = 1; level = 1; total_plays = 0; total_wins = 0
		first_play_hint = true; save_game(); sfx("fail"); _show_settings())
	var back := _button("Back", Vector2(w / 2 - 160, rect.position.y + ph + 26), Vector2(320, 82), accent2().darkened(0.18), 34)
	back.pressed.connect(func() -> void:
		sfx("tap")
		if prev_state == ST_PAUSED:
			_show_pause()
		else:
			_show_menu())
	canvas.queue_redraw()

func _build_hud() -> void:
	_clear_ui()
	var w := W()
	hud_score = _label("Score 0", Vector2(24, 18), Vector2(252, 56), 34, readable(ink(), bg_top()), HORIZONTAL_ALIGNMENT_LEFT)
	# Patch Pass 3 viewport: beyond base width, cap the extra label at
	# 430 wide centred on w/2 instead of stretching to the pause button
	# (its centred text drifted right as w grew). Base size unchanged.
	var extra_x := 272.0
	var extra_w := w - 272.0 - 118.0
	if w > base_w():
		extra_w = minf(430.0, extra_w)
		extra_x = maxf(272.0, w / 2.0 - extra_w / 2.0)
	hud_extra_label = _label("", Vector2(extra_x, 18), Vector2(extra_w, 56), 31, accent_on(bg_top()))
	var pause := _button("❚❚", Vector2(w - 112, 12), Vector2(88, 84), Color(0.16, 0.18, 0.38, 0.92), 32)
	pause.pressed.connect(func() -> void: sfx("tap"); pause_game())
	_update_hud()
func _update_hud() -> void:
	# Patch Pass 5 perf: _process calls this every frame. Setting label
	# text + theme font-size override forces text reshaping each time
	# (~17us typical, ~4ms when the HUD string contains a glyph missing
	# from the bundled font, e.g. U+2653/U+26A1 fallback scan). Only
	# touch the labels when the displayed value actually changed.
	if hud_score != null:
		var st := "Score %d" % score
		if st != _hud_score_cache:
			_hud_score_cache = st
			hud_score.text = st
			# Patch Pass 9: refit on growth — a 7+-digit score wraps
			# the fixed 252px HUD label over gameplay otherwise.
			var sfs := 34
			while sfs > 18 and font_bold.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, sfs).x > 248.0:
				sfs -= 1
			hud_score.add_theme_font_size_override("font_size", sfs)
	if hud_extra_label != null:
		var t := hud_text()
		# Patch Pass 1: shrink long HUD strings instead of wrapping over gameplay
		var fs := 31
		if t.length() > 36:
			fs = 21
		elif t.length() > 28:
			fs = 24
		elif t.length() > 22:
			fs = 27
		if t != _hud_extra_cache:
			_hud_extra_cache = t
			hud_extra_label.text = t
		if fs != _hud_fs_cache:
			_hud_fs_cache = fs
			hud_extra_label.add_theme_font_size_override("font_size", fs)

func start_game() -> void:
	score = 0
	total_plays += 1
	state = ST_PLAYING
	particles.clear()
	popups.clear()
	reset_game()
	_build_hud()
	save_game()
	canvas.queue_redraw()

func pause_game() -> void:
	if state != ST_PLAYING:
		return
	state = ST_PAUSED
	save_game()
	_show_pause()
func _show_pause() -> void:
	state = ST_PAUSED
	_clear_ui()
	var w := W(); var h := H()
	var pw := minf(540.0, w - 80.0)
	var rect := Rect2((w - pw) / 2, h / 2 - 330, pw, 660)
	_panel(rect)
	_label("Paused", rect.position + Vector2(20, 30), Vector2(pw - 40, 80), 52, accent_on(panel_bg()))
	_label("Score %d    •    Best %d" % [score, best_score], rect.position + Vector2(20, 122), Vector2(pw - 40, 48), 30, ink_on_panel(), HORIZONTAL_ALIGNMENT_CENTER, false)
	var bw := pw - 110.0
	var resume := _button("Resume", Vector2(w / 2 - bw / 2, rect.position.y + 196), Vector2(bw, 88), Color(0.16, 0.65, 0.38), 38)
	resume.pressed.connect(func() -> void: sfx("select"); resume_game())
	var restart := _button("Restart", Vector2(w / 2 - bw / 2, rect.position.y + 304), Vector2(bw, 90), accent().darkened(0.05), 34)
	restart.pressed.connect(func() -> void: sfx("tap"); start_game())
	var setb := _button("Settings", Vector2(w / 2 - bw / 2, rect.position.y + 410), Vector2(bw, 90), Color(0.32, 0.36, 0.62), 34)
	setb.pressed.connect(func() -> void: sfx("tap"); prev_state = ST_PAUSED; _show_settings())
	var menu := _button("Main Menu", Vector2(w / 2 - bw / 2, rect.position.y + 516), Vector2(bw, 90), accent2().darkened(0.18), 34)
	menu.pressed.connect(func() -> void: sfx("tap"); save_game(); _show_menu())
	canvas.queue_redraw()
func resume_game() -> void:
	if state != ST_PAUSED:
		return
	state = ST_PLAYING
	_build_hud()
	canvas.queue_redraw()

func game_over(win: bool, msg: String = "") -> void:
	if state == ST_OVER:
		return
	over_win = win
	over_msg = msg
	state = ST_OVER
	if score > best_score:
		best_score = score
	if win:
		total_wins += 1
		if bool(cfg.get("has_levels", false)):
			unlocked_level = maxi(unlocked_level, level + 1)
	save_game()
	sfx("levelup" if win else "gameover")
	buzz(60 if win else 90)
	if win:
		for i in 3:
			_burst_at(Vector2(W() * (0.25 + 0.25 * i), H() * 0.35), accent(), 26, 340.0)
	_show_over()

func _show_over() -> void:
	_clear_ui()
	var w := W(); var h := H()
	var pw := minf(580.0, w - 80.0)
	var rect := Rect2((w - pw) / 2, h / 2 - 350, pw, 700)
	_panel(rect)
	_label(("★ Level Complete! ★" if bool(cfg.get("has_levels", false)) else "★ You Win! ★") if over_win else "Game Over", rect.position + Vector2(16, 34), Vector2(pw - 32, 84), 50,
		readable(Color(0.45, 1.0, 0.62) if over_win else Color(1.0, 0.55, 0.5), panel_bg(), 3.0))
	if over_msg != "":
		_label(over_msg, rect.position + Vector2(36, 130), Vector2(pw - 72, 92), 30, ink_on_panel(), HORIZONTAL_ALIGNMENT_CENTER, false)
	_label("Score  %d" % score, rect.position + Vector2(20, 232), Vector2(pw - 40, 64), 46, accent_on(panel_bg()))
	_label("Best  %d" % best_score, rect.position + Vector2(20, 304), Vector2(pw - 40, 48), 30, readable(Color(1, 1, 1, 0.85), panel_bg()), HORIZONTAL_ALIGNMENT_CENTER, false)
	var bw := pw - 110.0
	var y := rect.position.y + 382
	if over_win and bool(cfg.get("has_levels", false)):
		var nxt := _button("Next Level  ▶", Vector2(w / 2 - bw / 2, y), Vector2(bw, 90), Color(0.16, 0.65, 0.38), 38)
		nxt.pressed.connect(func() -> void: level += 1; sfx("select"); start_game())
		y += 112
	var retry := _button("Play Again", Vector2(w / 2 - bw / 2, y), Vector2(bw, 86), accent().darkened(0.05), 36)
	retry.pressed.connect(func() -> void: sfx("select"); start_game())
	y += 108
	var menu := _button("Main Menu", Vector2(w / 2 - bw / 2, y), Vector2(bw, 90), accent2().darkened(0.18), 34)
	menu.pressed.connect(func() -> void: sfx("tap"); _show_menu())
	canvas.queue_redraw()

func _show_quit() -> void:
	state = ST_QUIT
	_clear_ui()
	var w := W(); var h := H()
	var pw := minf(540.0, w - 80.0)
	var rect := Rect2((w - pw) / 2, h / 2 - 220, pw, 440)
	_panel(rect)
	_label("Quit game?", rect.position + Vector2(20, 36), Vector2(pw - 40, 76), 48, accent_on(panel_bg()))
	var bw := pw - 110.0
	var stay := _button("Keep Playing", Vector2(w / 2 - bw / 2, rect.position.y + 150), Vector2(bw, 88), Color(0.16, 0.65, 0.38), 36)
	stay.pressed.connect(func() -> void: sfx("tap"); _show_menu())
	var quit := _button("Quit", Vector2(w / 2 - bw / 2, rect.position.y + 258), Vector2(bw, 90), Color(0.62, 0.28, 0.30), 34)
	quit.pressed.connect(func() -> void: save_game(); get_tree().quit())
	canvas.queue_redraw()

# ---------------------------------------------------------------- input / lifecycle
func _canvas_input(event: InputEvent) -> void:
	if state != ST_PLAYING:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			press(event.position)
		else:
			release(event.position)
	elif event is InputEventScreenDrag:
		drag(event.position, event.relative)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			press(event.position)
		else:
			release(event.position)
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		drag(event.position, event.relative)
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_on_back()
func _on_back() -> void:
	match state:
		ST_PLAYING: pause_game()
		ST_PAUSED: resume_game()
		ST_HOWTO, ST_OVER, ST_QUIT: _show_menu()
		ST_SETTINGS:
			if prev_state == ST_PAUSED: _show_pause()
			else: _show_menu()
		ST_MENU: _show_quit()
func _notification(what: int) -> void:
	if ui == null:
		return
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_back()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if state == ST_PLAYING:
			pause_game()
		save_game()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_play_music()
	elif what == NOTIFICATION_RESIZED:
		match state:
			ST_MENU: _show_menu()
			ST_HOWTO: _show_howto()
			ST_SETTINGS: _show_settings()
			ST_PLAYING: _build_hud()
			ST_PAUSED: _show_pause()
			ST_OVER: _show_over()
			ST_QUIT: _show_quit()
		if canvas != null:
			canvas.queue_redraw()

func _process(delta: float) -> void:
	time_alive += delta
	if state == ST_PLAYING and not _manual_tick:
		tick_game(delta)
		_update_hud()
	# particles + popups always animate
	var i := particles.size() - 1
	while i >= 0:
		var p: Dictionary = particles[i]
		p["t"] = float(p["t"]) + delta
		p["v"] = (p["v"] as Vector2) + Vector2(0, 620.0) * delta
		p["p"] = (p["p"] as Vector2) + (p["v"] as Vector2) * delta
		if float(p["t"]) >= float(p["life"]):
			particles.remove_at(i)
		i -= 1
	i = popups.size() - 1
	while i >= 0:
		popups[i]["t"] = float(popups[i]["t"]) + delta
		if float(popups[i]["t"]) > 1.05:
			popups.remove_at(i)
		i -= 1
	shake = move_toward(shake, 0.0, delta * 46.0)
	if canvas != null:
		canvas.queue_redraw()

# ---------------------------------------------------------------- drawing
func _draw_all(c: Control) -> void:
	var w := W(); var h := H()
	var off := Vector2.ZERO
	if shake > 0.2:
		off = Vector2(rng.randf_range(-shake, shake), rng.randf_range(-shake, shake))
	c.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)]),
		PackedColorArray([bg_top(), bg_top(), bg_bot(), bg_bot()]))
	for d in deco:
		var yy := fmod(float(d["y"]) - time_alive * float(d["s"]), 1.0)
		if yy < 0.0: yy += 1.0
		c.draw_circle(Vector2(float(d["x"]) * w, yy * h), float(d["r"]),
			Color(1, 1, 1, float(d["a"]) * 0.55))
	if state == ST_MENU or state == ST_HOWTO or state == ST_SETTINGS or state == ST_QUIT:
		if is_portrait():
			draw_menu_art(c)
		else:
			# landscape menu is two-column: motif art sits in the left
			# column; Patch Pass 3: same centred base-height block as
			# _show_menu (oy() shift), motif x capped so wide menus do
			# not hollow out. No-op at base size.
			var orig := Vector2(w * 0.5, oy() + 720.0 * 0.37)
			var target := Vector2(minf(380.0, w * 0.27), oy() + 720.0 * 0.65)
			var sc := 0.92
			c.draw_set_transform(target - orig * sc, 0.0, Vector2(sc, sc))
			draw_menu_art(c)
			c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		c.draw_set_transform(off, 0.0, Vector2.ONE)
		draw_game(c)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		if state == ST_PLAYING and first_play_hint and total_plays <= 1:
			var hint := str(cfg.get("hint", ""))
			if hint != "":
				# Patch Pass 3 viewport: pill capped at minf(600, w-60)
				# and the font shrinks to fit the text inside it (long
				# hints clipped both sides of the fixed 600 pill).
				var pill_w := minf(600.0, w - 60.0)
				var fs := 29
				if font_bold != null:
					while fs > 17 and font_bold.get_string_size(hint,
							HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > pill_w - 44.0:
						fs -= 1
				rrect(c, Rect2(w / 2 - pill_w / 2, h - 118, pill_w, 76), 24, Color(0, 0, 0, 0.55))
				dtext(c, hint, Vector2(w / 2, h - 80), fs, Color(1, 1, 1, 0.95))
	for p in particles:
		var t := float(p["t"]) / float(p["life"])
		var cc: Color = p["c"]
		cc.a = 1.0 - t
		c.draw_circle(p["p"], float(p["r"]) * (1.0 - t * 0.6), cc)
	for p in popups:
		var t := float(p["t"])
		var cc: Color = p["c"]
		cc.a = clampf(1.15 - t, 0.0, 1.0)
		var pp: Vector2 = (p["p"] as Vector2) + Vector2(0, -t * 74.0)
		# Patch Pass 1: dark pill behind floating labels for readability
		if font_bold != null:
			var tw := float(p.get("tw", 0.0))
			if tw <= 0.0:
				tw = font_bold.get_string_size(str(p["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
			rrect(c, Rect2(pp - Vector2(tw / 2.0 + 16.0, 30.0), Vector2(tw + 32.0, 60.0)),
				30, Color(0, 0, 0, 0.42 * cc.a))
		dtext(c, str(p["text"]), pp, 40, cc)

# drawing helpers for games
func rrect(c: Control, rect: Rect2, radius: int, color: Color, border: Color = Color(0, 0, 0, 0), bw: int = 0) -> void:
	# Patch Pass 5 perf: stylebox shadow roughly doubles draw_style_box
	# cost (measured 9.6us vs 4.7us). Small tiles/cells/dashes (the
	# 30-200-per-frame rrects) skip it -- shadow there is mostly covered
	# by neighbours; panels/buttons/cards >=72px keep the depth cue.
	var shadow := rect.size.x >= 72.0 and rect.size.y >= 72.0
	c.draw_style_box(_style(color, radius, border, bw, shadow), rect)
func dtext(c: Control, text: String, center: Vector2, fsize: int, color: Color, bold: bool = true) -> void:
	var f := font_bold if bold else font_reg
	var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var base := Vector2(center.x - tw / 2.0, center.y + fsize * 0.36)
	# Patch Pass 1: dark outline so canvas text survives pale/busy art.
	# Patch Pass 5 perf: one draw_string_outline instead of 5 offset
	# draw_string copies (measured 17.0us -> 5.5us per dtext; dtext
	# runs 10-60x per frame). Near-identical look, verified by shot diff.
	var oc := Color(0, 0, 0, 0.55 * color.a)
	c.draw_string_outline(f, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, 6, oc)
	c.draw_string(f, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, color)
func star_points(center: Vector2, r_out: float, r_in: float, rot: float = -PI / 2.0) -> PackedVector2Array:
	# Patch Pass 5 perf: cached unit star (x = cos, y = sin, z via
	# alternating radius applied below); identical points, no trig.
	if _star_unit.is_empty():
		for i in 10:
			var a := -PI / 2.0 + float(i) * PI / 5.0
			_star_unit.append(Vector2(cos(a), sin(a)))
	var pts := PackedVector2Array()
	pts.resize(10)
	var d_rot := rot + PI / 2.0
	if absf(d_rot) < 0.000001:
		for i in 10:
			pts[i] = center + _star_unit[i] * (r_out if i % 2 == 0 else r_in)
	else:
		var cs := cos(d_rot)
		var sn := sin(d_rot)
		for i in 10:
			var u := _star_unit[i] * (r_out if i % 2 == 0 else r_in)
			pts[i] = center + Vector2(u.x * cs - u.y * sn, u.x * sn + u.y * cs)
	return pts
func heart_points(center: Vector2, s: float) -> PackedVector2Array:
	# Patch Pass 5 perf: cached unit heart; identical points, no trig/pow.
	if _heart_unit.is_empty():
		for i in 28:
			var t := float(i) / 28.0 * TAU
			var x := 16.0 * pow(sin(t), 3.0)
			var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
			_heart_unit.append(Vector2(x, -y) / 17.0)
	var pts := PackedVector2Array()
	pts.resize(28)
	for i in 28:
		pts[i] = center + _heart_unit[i] * s
	return pts

# ---------------------------------------------------------------- self-test / shots
func _run_self_test() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	start_game()
	var peak_score := 0
	for i in 240:
		if state == ST_PLAYING:
			selftest_step(i)
			tick_game(1.0 / 30.0)
		peak_score = maxi(peak_score, score)
		await get_tree().process_frame
		if state == ST_OVER:
			break
	var reached_over := state == ST_OVER
	if state == ST_PLAYING:
		pause_game()
		assert(state == ST_PAUSED)
		resume_game()
		assert(state == ST_PLAYING)
		game_over(true, "self-test")
		reached_over = state == ST_OVER
	start_game()
	for i in 30:
		if state == ST_PLAYING:
			selftest_step(i)
			tick_game(1.0 / 30.0)
		await get_tree().process_frame
	save_game()
	var cf := ConfigFile.new()
	var save_ok := cf.load(_save_path()) == OK
	print("SELFTEST %s peak_score=%d level=%d over=%s save=%s plays=%d" % [
		"PASS" if (reached_over and save_ok) else "FAIL", peak_score, level, str(reached_over), str(save_ok), total_plays])
	get_tree().quit(0 if (reached_over and save_ok) else 1)

func _run_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for i in 14:
		await get_tree().process_frame
	_capture(dir + "/shot_menu.png")
	start_game()
	for i in 12:
		if state == ST_PLAYING:
			selftest_step(i)
			tick_game(1.0 / 30.0)
		await get_tree().process_frame
	_capture(dir + "/shot_game1.png")
	for i in 170:
		if state == ST_PLAYING:
			selftest_step(i + 12)
			tick_game(1.0 / 30.0)
		await get_tree().process_frame
		if state == ST_OVER:
			break
	if state == ST_OVER:
		# restart so the second shot shows gameplay, not a duplicate end screen
		start_game()
		for i in 42:
			if state == ST_PLAYING:
				selftest_step(i)
				tick_game(1.0 / 30.0)
			await get_tree().process_frame
	_capture(dir + "/shot_game2.png")
	if state == ST_PLAYING:
		pause_game()
		for i in 6:
			await get_tree().process_frame
		_capture(dir + "/shot_pause.png")
	print("SHOTS DONE")
	get_tree().quit(0)
func _capture(path: String) -> void:
	var img := get_viewport().get_texture().get_image()
	if img != null and not img.is_empty():
		img.save_png(path)
		print("SHOT ", path, " ", img.get_width(), "x", img.get_height())

# ---------------------------------------------------------------- virtual hooks
func game_config() -> Dictionary: return {}
func reset_game() -> void: pass
func tick_game(_delta: float) -> void: pass
func draw_game(_c: Control) -> void: pass
func draw_menu_art(c: Control) -> void:
	# Patch Pass 3 viewport: motif centre in the centred base-height
	# menu block (matches _show_menu / landscape transform in _draw_all)
	var center := Vector2(W() * 0.5,
		oy() + base_h() * (0.365 if is_portrait() else 0.36))
	var bob := sin(time_alive * 2.2) * 7.0
	center.y += bob
	c.draw_circle(center, 118.0, Color(accent(), 0.16))
	c.draw_circle(center, 92.0, Color(accent2(), 0.20))
	c.draw_arc(center, 118.0, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0, true)
	for i in 6:
		var a := time_alive * 0.7 + i * TAU / 6.0
		c.draw_circle(center + Vector2(cos(a), sin(a)) * 132.0, 5.0, Color(1, 1, 1, 0.65))
	draw_motif_art(c, center, bob)
func draw_motif_art(c: Control, center: Vector2, _bob: float) -> void:
	# Default motif (was the `_:` arm). Each game overrides this
	# with its own menu motif; see games_src/<xyz>.gd.
	c.draw_polygon(star_points(center, 62.0, 29.0, -PI / 2.0 + sin(time_alive * 1.4) * 0.12),
		PackedColorArray([accent()]))

func press(_pos: Vector2) -> void: pass
func release(_pos: Vector2) -> void: pass
func drag(_pos: Vector2, _rel: Vector2) -> void: pass
func hud_text() -> String: return ""
func selftest_step(_i: int) -> void: pass
