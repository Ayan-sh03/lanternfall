extends CanvasLayer
## Everything drawn over the world: the HUD, dialogue, menus and story cards.

const Art = preload("res://scripts/art.gd")
const Feel = preload("res://scripts/feel.gd")
const Story = preload("res://scripts/story.gd")
const TouchS = preload("res://scripts/touch.gd")

## Modals navigated with keyboard arrows or WASD when menu_nav is enabled.
const NAV_MODALS := ["title", "pause", "options", "depths", "town", "deeds", "death"]

const C_PARCH := Color(0.93, 0.87, 0.72)
const C_EMBER := Color(1.0, 0.72, 0.35)
const C_DIM := Color(0.62, 0.58, 0.52)
const C_TEAL := Color(0.6, 0.9, 0.94)
## Which icon each kindling shows in its niche.
const ICONS := {"edge": "i_sword", "reach": "i_hook", "crit": "i_eye", "swift": "i_boot", "heart": "heart2",
	"glean": "heart2", "flask": "oil", "siphon": "oil", "kindle": "i_flame", "burn": "i_flame", "twin": "i_fork",
	"pierce": "i_lance", "step": "i_dash", "blink": "i_dash", "sear": "i_trail", "trail": "i_trail",
	"wick": "i_lamp", "orbit": "i_motes", "wave": "i_wave", "shatter": "i_burst", "magnet": "i_magnet",
	"thorn": "i_cloak", "focus": "page"}
const SPEAKERS := {"MAREN": Color(1.0, 0.72, 0.35), "WREN": Color(0.6, 0.9, 0.94)}

var main
var game = null
var auto := false
var auto_t := 0.0
var t := 0.0

var font: Font
var font_b: Font
var font_i: Font
var font_t: Font
var showcase := false
## Touch play: an on-screen pad replaces the keys, and taps stand in for clicks.
var touch := false
var pad = null
var ui_finger := -1
var buzz_t := -1.0
var fps_lbl: Label
var cap_box: VBoxContainer
var cap_a: Label
var cap_b: Label
var cap_t := 0.0
var punch_lbl: Label
var punch_t := 9.0
var root: Control
var hud_group: Control
var hud_c: Control
var float_c: Control
var mini: TextureRect
var mini_bg: Panel
var depth_lbl: Label
## Which way this run goes down (Story.MODES), small, under the depth.
var mode_lbl: Label
var sub_lbl: Label
var prompt_lbl: Label
var hint_lbl: Label
var card_box: VBoxContainer
var card_a: Label
var card_b: Label
var card_t := 0.0
var vmat: ShaderMaterial
var vig: ColorRect
var fader: ColorRect
var fade_cb := Callable()
var hurt := 0.0
## A brief red blush over the whole screen when Wren is struck.
var hurt_wash := 0.0
## A brief white flash over the whole picture, for the heaviest blows.
var flash_w := 0.0
var flash_rect: ColorRect
## Recent full-screen flash times, keeping rapid bursts within safe bounds.
var _flash_ts: Array[float] = []
## Delayed trailing segments for bars that drain twice (oil, Warden, nemesis).
var oil_trail := 1.0
var oil_trail_wait := 0.0
var oil_last_k := 1.0
var boss_trail := 1.0
var boss_trail_wait := 0.0
var boss_last_fr := 1.0
var nem_trails: Dictionary = {}
var _trail_game: Object = null
var _boss_trail_id := 0
## Remaining jolt timers for power slots that refused an input.
var refuse_timers := {}
var refuse_count := 0
var last_refuse_id := ""
## Optional directional captions for off-screen or notable sound cues.
var sfx_captions: Array = []
## Keyboard navigation state for modal buttons and hold-to-skip for story cards.
var nav_btns: Array[Button] = []
var nav_idx := 0
var nav_dir := Vector2i.ZERO
var nav_key := 0
var nav_rep_t := 0.0
var nav_hl: Control = null
var nav_used := false
var skip_held := false
var skip_t := 0.0
var skip_bar: Control = null
var floats: Array = []
var say_q: Array = []
var sub_t := 0.0
var sub_dur := 1.0
var hint_t := 0.0
var map_w := 1
var map_h := 1

var modal := ""
var modal_root: Control = null
var modal_cb := Callable()
var choice_cb := Callable()
var choice_n := 0
## Extra height the plaques of the open choice hang to (see show_choice).
var card_extra := 0.0
## The options on show, so a bot can weigh them (see game.bot_choose).
var choice_opts: Array = []
var lines: Array = []
var line_i := -1
var type_lbl: Label = null
var name_lbl: Label = null
var blink_lbl: Label = null
var typing := false
var type_acc := 0.0
var type_last := 0
var bg_c: Control = null
var modal_t0 := 0.0
var embers: Array = []

## A lesson on the screen (see game.teach): the key or stone, its name, one line.
const LESSON_DUR := 7.0
var lesson_box: HBoxContainer
var lesson_glyph: Control
var lesson_name: Label
var lesson_text: Label
var lesson_cur := {}
var lesson_t := -9.0
## Recordings and the showcase stay clean of lessons.
var lesson_quiet := false
var key_sb: StyleBoxTexture
## The bestiary: which page is open, and where Back goes.
var codex_page := 0
var codex_back := Callable()
## Shadows of the foes not yet met, made once from the sprites' own pixels.
var sil_cache := {}


func _ready() -> void:
	layer = 10
	# Jersey 10 is drawn on a 10-pixel grid, so it is only ever used at multiples
	# of 10: at 30 its pixels are exactly the size of the world's.
	font = _load_font("Jersey10-Regular.ttf")
	font_b = font
	font_i = font
	font_t = _load_font("NewRocker-Regular.ttf")
	for i in 70:
		embers.append({"p": Vector2(randf(), randf()), "v": randf_range(0.02, 0.07), "s": randf_range(1.5, 4.0),
			"ph": randf() * TAU})

	root = Control.new()
	_full(root)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	vig = ColorRect.new()
	vig.visible = false
	_full(vig)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = "shader_type canvas_item;\nuniform float hurt = 0.0;\nuniform float wash = 0.0;\nvoid fragment() {\n\tvec2 uv = UV - 0.5;\n\tfloat v = smoothstep(0.32, 0.86, length(uv * vec2(1.0, 0.92)));\n\tCOLOR = vec4(0.65, 0.02, 0.03, max(v * hurt * 0.85, wash * 0.13));\n}\n"
	vmat = ShaderMaterial.new()
	vmat.shader = sh
	vig.material = vmat
	root.add_child(vig)

	flash_rect = ColorRect.new()
	_full(flash_rect)
	flash_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash_rect.color = Color(1.0, 0.96, 0.88, 0.0)
	flash_rect.visible = false
	root.add_child(flash_rect)

	hud_group = Control.new()
	_full(hud_group)
	hud_group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_group.visible = false
	root.add_child(hud_group)

	mini_bg = Panel.new()
	mini_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mini_bg.add_theme_stylebox_override("panel", _sb(Color(0, 0, 0, 0.45), Color(0.4, 0.3, 0.2, 0.8), 4, 1))
	hud_group.add_child(mini_bg)
	mini = TextureRect.new()
	mini.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mini.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mini.stretch_mode = TextureRect.STRETCH_SCALE
	hud_group.add_child(mini)

	hud_c = Control.new()
	_full(hud_c)
	hud_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_c.draw.connect(_draw_hud)
	hud_group.add_child(hud_c)
	float_c = Control.new()
	_full(float_c)
	float_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	float_c.draw.connect(_draw_floats)
	hud_group.add_child(float_c)
	if touch:
		pad = TouchS.new()
		pad.hud = self
		hud_group.add_child(pad)
	fps_lbl = _lbl("", 20, C_DIM, font, 4)
	_place(fps_lbl, 0.0, 0.0, Vector2(24, 100), Vector2(160, 24))
	fps_lbl.visible = false
	hud_group.add_child(fps_lbl)

	depth_lbl = _lbl("", 18, C_DIM, font, 4)
	depth_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(depth_lbl, 0.5, 0.0, Vector2(0, 14), Vector2(600, 26))
	hud_group.add_child(depth_lbl)
	mode_lbl = _lbl("", 14, C_DIM, font, 3)
	mode_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_place(mode_lbl, 0.5, 0.0, Vector2(0, 38), Vector2(600, 20))
	hud_group.add_child(mode_lbl)

	hint_lbl = _lbl("WASD  move        Mouse  aim\nLeft click  strike  (third strike is heavy)\nRight click  ember bolt        X / middle click  throw oil\nSpace  dash  (your last blows echo)        C  snuff the lamp\nE  interact        Esc  pause        Q / R / F  relic powers", 20, C_PARCH, font, 5)
	_place(hint_lbl, 0.0, 1.0, Vector2(24, -18), Vector2(520, 156))
	hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	if touch:
		hint_lbl.text = "Left thumb  move\nHold STRIKE  fight  (third strike is heavy)\nHold BOLT  ember bolt  (uses oil)\nDrag off either stone to aim by hand\nFlask throws oil; the hooded lamp snuffs yours"
		hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_place(hint_lbl, 0.5, 0.0, Vector2(0, 46), Vector2(560, 136))
	hud_group.add_child(hint_lbl)

	prompt_lbl = _lbl("", 20, C_PARCH, font_b, 6)
	prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_lbl.size = Vector2(360, 30)
	prompt_lbl.visible = false
	hud_group.add_child(prompt_lbl)

	sub_lbl = _lbl("", 30, C_TEAL, font_i, 7)
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_place(sub_lbl, 0.5, 1.0, Vector2(0, -128), Vector2(980, 110))
	sub_lbl.modulate.a = 0.0
	if touch:
		# No power bar along the bottom on a phone, and thumbs on either side.
		_place(sub_lbl, 0.5, 1.0, Vector2(-20, -26), Vector2(620, 150))
	hud_group.add_child(sub_lbl)

	# A lesson, high in the middle (below the phone's control notes, which sit at the top there).
	var args := OS.get_cmdline_user_args()
	lesson_quiet = args.has("--showcase") or args.has("--showreel") or args.has("--wildreel")
	key_sb = StyleBoxTexture.new()
	key_sb.texture = Art.tex["ui_key"]
	key_sb.set_texture_margin_all(12)
	lesson_box = HBoxContainer.new()
	lesson_box.alignment = BoxContainer.ALIGNMENT_CENTER
	lesson_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(lesson_box, 0.5, 0.0, Vector2(0, 190 if touch else 104), Vector2(1000, 120))
	lesson_box.visible = false
	hud_group.add_child(lesson_box)
	var lp := PanelContainer.new()
	lp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lp.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	lp.add_theme_stylebox_override("panel", _frame_sb("ui_panel", 26))
	lesson_box.add_child(lp)
	var lh := HBoxContainer.new()
	lh.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lh.add_theme_constant_override("separation", 18)
	lp.add_child(lh)
	lesson_glyph = Control.new()
	lesson_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lesson_glyph.custom_minimum_size = Vector2(84, 52)
	lesson_glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lesson_glyph.draw.connect(func(): _draw_glyph(lesson_glyph, Rect2(Vector2.ZERO, lesson_glyph.size), lesson_cur, true))
	lh.add_child(lesson_glyph)
	var lv := VBoxContainer.new()
	lv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lv.add_theme_constant_override("separation", 0)
	lh.add_child(lv)
	lesson_name = _lbl("", 20, C_EMBER, _spaced(font, 3))
	lv.add_child(lesson_name)
	lesson_text = _lbl("", 30, C_PARCH, font)
	lesson_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(lesson_text)

	var cc := CenterContainer.new()
	_full(cc)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_group.add_child(cc)
	card_box = VBoxContainer.new()
	card_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_box.add_theme_constant_override("separation", 4)
	card_box.modulate.a = 0.0
	cc.add_child(card_box)
	card_a = _lbl("", 30, C_EMBER, _spaced(font, 6), 6)
	card_a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_box.add_child(card_a)
	card_b = _lbl("", 76, C_PARCH, font_t, 10)
	card_b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_box.add_child(card_b)
	var pad := Control.new()
	pad.custom_minimum_size = Vector2(0, 180)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_box.add_child(pad)

	cap_box = VBoxContainer.new()
	cap_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cap_box.add_theme_constant_override("separation", 0)
	_place(cap_box, 0.5, 0.0, Vector2(0, 26), Vector2(1200, 130))
	cap_box.modulate.a = 0.0
	hud_group.add_child(cap_box)
	cap_a = _lbl("", 52, C_EMBER, font_t, 10)
	cap_a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap_box.add_child(cap_a)
	cap_b = _lbl("", 30, C_PARCH, font, 8)
	cap_b.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap_box.add_child(cap_b)

	punch_lbl = _lbl("", 120, Color(1.0, 0.93, 0.78), font_t, 16)
	_full(punch_lbl)
	punch_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	punch_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	punch_lbl.modulate.a = 0.0
	root.add_child(punch_lbl)

	fader = ColorRect.new()
	_full(fader)
	fader.color = Color(0, 0, 0, 0)
	fader.visible = false
	fader.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fader)


# --- Small builders -------------------------------------------------------------

func _load_font(file: String) -> Font:
	var f := FontFile.new()
	if f.load_dynamic_font("res://fonts/" + file) != OK:
		var sys := SystemFont.new()
		sys.font_names = PackedStringArray(["Georgia", "Times New Roman"])
		return sys
	f.hinting = TextServer.HINTING_NONE
	f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	return f


func _is_title_font(f: Font) -> bool:
	return f == font_t or (f is FontVariation and (f as FontVariation).base_font == font_t)


func _spaced(base: Font, px: int) -> FontVariation:
	var fv := FontVariation.new()
	fv.base_font = base
	fv.spacing_glyph = px
	return fv


func _full(c: Control) -> void:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


## Pins a control of a given size to a point on the screen (0..1 on each axis),
## so the layout holds at any window shape.
func _place(c: Control, ax: float, ay: float, off: Vector2, sz: Vector2) -> void:
	c.anchor_left = ax
	c.anchor_right = ax
	c.anchor_top = ay
	c.anchor_bottom = ay
	c.offset_left = off.x - sz.x * ax
	c.offset_right = off.x + sz.x * (1.0 - ax)
	c.offset_top = off.y - sz.y * ay
	c.offset_bottom = off.y + sz.y * (1.0 - ay)


func _lbl(text: String, size: int, col: Color, f: Font = null, outline: int = 0) -> Label:
	var l := Label.new()
	l.text = text
	if f == null:
		f = font
	if not _is_title_font(f):
		size = maxi(20, roundi(size / 10.0) * 10)
	l.add_theme_font_override("font", f)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	if outline > 0:
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
		l.add_theme_constant_override("outline_size", outline)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _wrapped(text: String, size: int, col: Color, width: float, f: Font = null) -> Label:
	var l := _lbl(text, size, col, f)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(width, 0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


func _sb(bg: Color, border: Color, radius: int = 6, bw: int = 2) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(24)
	return s


## A nine-patch style cut from one of the stone frames in Art.
func _frame_sb(id: String, pad: int) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = Art.tex[id]
	s.set_texture_margin_all(24)
	s.set_content_margin_all(pad)
	s.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	s.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE_FIT
	return s


func _btn(text: String, cb: Callable, w: float = 380.0) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(w, 54)
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", 30)
	b.add_theme_color_override("font_color", C_PARCH)
	b.add_theme_color_override("font_hover_color", C_EMBER)
	b.add_theme_color_override("font_pressed_color", C_EMBER)
	b.add_theme_stylebox_override("normal", _frame_sb("ui_btn", 20))
	b.add_theme_stylebox_override("hover", _frame_sb("ui_btn_hot", 20))
	b.add_theme_stylebox_override("pressed", _frame_sb("ui_btn_down", 20))
	b.add_theme_stylebox_override("disabled", _frame_sb("ui_btn", 20))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if cb.is_valid():
		b.pressed.connect(cb)
	b.mouse_entered.connect(func(): Sfx.play("ui", -10.0))
	return b


func _spacer(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## Starts a full-screen modal and returns a centred column to fill.
func _modal(id: String, dim: Color, backdrop: String = "") -> VBoxContainer:
	_close_modal()
	modal = id
	modal_t0 = t
	modal_root = Control.new()
	_full(modal_root)
	root.add_child(modal_root)
	root.move_child(fader, -1)
	if backdrop != "":
		bg_c = Control.new()
		_full(bg_c)
		bg_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bg_c.draw.connect(_draw_backdrop.bind(bg_c, backdrop))
		modal_root.add_child(bg_c)
	else:
		var d := ColorRect.new()
		_full(d)
		d.color = dim
		modal_root.add_child(d)
	var cc := CenterContainer.new()
	_full(cc)
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.add_child(cc)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 14)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cc.add_child(vb)
	return vb


func _close_modal() -> void:
	if modal_root != null:
		modal_root.queue_free()
	modal_root = null
	bg_c = null
	type_lbl = null
	name_lbl = null
	blink_lbl = null
	typing = false
	modal = ""
	auto_t = 0.0
	nav_btns.clear()
	nav_idx = 0
	nav_dir = Vector2i.ZERO
	nav_key = 0
	nav_rep_t = 0.0
	nav_hl = null
	skip_held = false
	skip_t = 0.0
	skip_bar = null
	if game != null:
		game.input_lock = 0.25


func _finish_modal() -> void:
	var cb := modal_cb
	modal_cb = Callable()
	_close_modal()
	if cb.is_valid():
		cb.call()


func blocking() -> bool:
	return modal != ""


# --- Public API used by the game ------------------------------------------------

func set_map(tex: Texture2D, w: int, h: int) -> void:
	map_w = w
	map_h = h
	mini.texture = tex
	var sz := Vector2(w * 3, h * 3)
	_place(mini, 1.0, 0.0, Vector2(-20, 20), sz)
	_place(mini_bg, 1.0, 0.0, Vector2(-16, 16), sz + Vector2(8, 8))


func show_mode(id: String) -> void:
	var m: Dictionary = Story.MODES.get(id, Story.MODES["pilgrim"])
	mode_lbl.text = m["badge"]
	var c: Color = m["col"]
	mode_lbl.add_theme_color_override("font_color", Color(c.r, c.g, c.b, 0.75))


func floor_card(a: String, b: String) -> void:
	card_a.text = a
	card_b.text = b
	card_t = 4.0
	depth_lbl.text = "%s   -   %s" % [a, b]
	hint_t = 26.0 if game != null and game.depth == 1 else 0.0


## One huge word slammed into the middle of the screen, then gone (trailer).
func punch(text: String) -> void:
	punch_lbl.text = text
	punch_t = 0.0


## A flash to cut on.
func flash(col: Color = Color(1.0, 0.95, 0.85), strength: float = 0.8) -> void:
	fader.color = Color(col.r, col.g, col.b, strength)
	fader.visible = true
	var tw := create_tween()
	tw.tween_property(fader, "color:a", 0.0, 0.24)
	tw.tween_callback(fader.hide)


## A full-screen painting with the title over it, slowly pushing in (trailer).
func show_art(path: String, title: String, sub: String) -> void:
	_close_modal()
	modal = "art"
	modal_root = Control.new()
	_full(modal_root)
	modal_root.clip_contents = true
	root.add_child(modal_root)
	root.move_child(punch_lbl, -1)
	root.move_child(fader, -1)
	var back := ColorRect.new()
	_full(back)
	back.color = Color(0.015, 0.012, 0.03)
	modal_root.add_child(back)
	if FileAccess.file_exists(path):
		var img := Image.load_from_file(path)
		if img != null:
			var pic := TextureRect.new()
			_full(pic)
			pic.texture = ImageTexture.create_from_image(img)
			pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			pic.pivot_offset = root.size * 0.5
			pic.scale = Vector2(1.13, 1.13)
			modal_root.add_child(pic)
			pic.create_tween().tween_property(pic, "scale", Vector2(1.27, 1.27), 6.0)
	# Darken the lower half so the title reads.
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	grad.colors = PackedColorArray([Color(0, 0, 0, 0.25), Color(0, 0, 0, 0.0), Color(0, 0, 0, 0.9)])
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill_from = Vector2(0.5, 0.0)
	gt.fill_to = Vector2(0.5, 1.0)
	gt.width = 8
	gt.height = 128
	var shade := TextureRect.new()
	_full(shade)
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	modal_root.add_child(shade)
	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_END
	vb.add_theme_constant_override("separation", 0)
	_full(vb)
	vb.offset_bottom = -46
	modal_root.add_child(vb)
	var tl := _lbl(title, 128, C_EMBER, _spaced(font_t, 8), 16)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tl.add_theme_color_override("font_outline_color", Color(0.12, 0.04, 0.02, 0.95))
	vb.add_child(tl)
	var sl := _lbl(sub, 30, C_PARCH, font, 8)
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sl)
	vb.modulate.a = 0.0
	var tw := vb.create_tween()
	tw.tween_interval(0.5)
	tw.tween_property(vb, "modulate:a", 1.0, 0.9)


## A large heading across the top of the screen (used by the showcase reel).
func caption(a: String, b: String = "") -> void:
	cap_a.text = a
	cap_a.add_theme_font_size_override("font_size", 52 if a.length() <= 28 else 36)
	cap_b.text = b
	cap_t = 0.0


func say(text: String, dur: float = 4.5, col: Color = C_TEAL) -> void:
	say_q.append([text, dur, col])


## A line that cannot wait its turn: whatever is showing fades out at once.
func say_now(text: String, dur: float = 4.5, col: Color = C_TEAL) -> void:
	say_q.push_front([text, dur, col])
	sub_t = minf(sub_t, 0.2)


## Shows one of Story.LESSONS for a few seconds. It never waits for input.
func lesson(id: String) -> void:
	for l in Story.LESSONS:
		if l["id"] == id:
			lesson_cur = l
	if lesson_cur.is_empty() or lesson_cur["id"] != id:
		return
	lesson_name.text = (lesson_cur["name"] as String).to_upper()
	lesson_text.text = lesson_cur["hint"]
	# As wide as the line needs, up to a point; past that it wraps.
	var w := font.get_string_size(lesson_text.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
	lesson_text.custom_minimum_size.x = minf(w + 4.0, 620.0)
	lesson_t = LESSON_DUR
	lesson_glyph.queue_redraw()
	if not lesson_quiet:
		Sfx.play("page", -12.0)


## A lesson is showing, or has only just gone (so two never crowd each other).
func lesson_busy() -> bool:
	return lesson_t > -1.5


func float_text(wpos: Vector2, text: String, col: Color) -> void:
	floats.append({"w": wpos, "s": text, "c": col, "t": 0.0})


func fade_through(cb: Callable) -> void:
	_close_modal()
	modal = "fade"
	fade_cb = cb
	fader.color = Color(0, 0, 0, fader.color.a)
	fader.visible = true
	var tw := create_tween()
	tw.tween_property(fader, "color:a", 1.0, 0.26)
	tw.tween_callback(_fade_mid)
	tw.tween_property(fader, "color:a", 0.0, 0.42)
	tw.tween_callback(fader.hide)


func _fade_mid() -> void:
	if modal == "fade":
		modal = ""
	var cb := fade_cb
	fade_cb = Callable()
	if cb.is_valid():
		cb.call()


# --- Title ----------------------------------------------------------------------

func show_title() -> void:
	var vb := _modal("title", Color.BLACK, "title")
	vb.add_theme_constant_override("separation", 4)
	var title := _lbl("LANTERNFALL", 120, C_EMBER, _spaced(font_t, 8), 14)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_outline_color", Color(0.25, 0.08, 0.02, 0.9))
	vb.add_child(title)
	var s := _lbl("A  DESCENT  IN  SEVEN  DEPTHS", 30, C_DIM, font_i)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(s)
	var has_save: bool = main.latest_slot() >= 0
	var items: Array = []
	if has_save:
		items.append(["Continue", main.continue_game])
	items.append(["New Descent", main.pick_new])
	if has_save:
		items.append(["Load", main.pick_load])
	items.append(["Depths", main.pick_depth])
	items.append(["Town (%d embers)" % int(main.profile["embers"]), show_town])
	items.append(["Options", show_options])
	items.append(["Quit", main.quit_game])
	var tall := items.size() > 6
	vb.add_child(_spacer(138 if tall else 150))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8 if tall else 10)
	for it in items:
		var b := _btn(it[0], it[1], 290.0)
		if tall:
			b.custom_minimum_size.y = 48
		grid.add_child(b)
	var cc := CenterContainer.new()
	cc.add_child(grid)
	vb.add_child(cc)
	vb.add_child(_spacer(8))
	var k := _lbl("WASD move    Mouse aim    LMB strike    RMB bolt    Space dash    E interact    Q R F powers    F11 fullscreen    F3 2D / 3D    M mute", 20, C_DIM)
	if touch:
		k.text = "Left thumb moves    Hold STRIKE to fight    Drag off a stone to aim by hand"
	k.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(k)
	_nav_setup()


## Options reached from the title screen, so sound, shake, flashes and captions
## can be set before descending.
func show_options() -> void:
	var vb := _modal("options", Color.BLACK, "dark")
	vb.add_theme_constant_override("separation", 12)
	var tl := _lbl("OPTIONS", 56, C_EMBER, _spaced(font_t, 6), 8)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	vb.add_child(_wrapped("Saved to your profile at once, and shared across every slot.", 20, C_DIM, 820.0))
	vb.add_child(_spacer(6))
	vb.add_child(_options_row())
	vb.add_child(_spacer(10))
	var bc := CenterContainer.new()
	bc.add_child(_btn("Back", show_title, 260.0))
	vb.add_child(bc)
	_nav_setup()


## Pick a depth to start from. Depths unlock the first time they are reached.
func show_depths(unlocked: int, cb: Callable, back: Callable) -> void:
	var vb := _modal("depths", Color.BLACK, "dark")
	vb.add_theme_constant_override("separation", 8)
	var tl := _lbl("Choose a depth", 56, C_EMBER, font_t, 8)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	vb.add_child(_wrapped("Start below the first depth and you arrive with the relics and kindlings you would have gathered on the way. Reach a depth once to unlock it.", 20, C_DIM, 980.0))
	vb.add_child(_spacer(6))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 8)
	for i in Story.DEPTHS.size():
		var open := i + 1 <= unlocked
		var text: String = "%s      %s" % [Story.ROMAN[i], Story.DEPTHS[i]["name"]] if open else "%s      - not yet reached -" % Story.ROMAN[i]
		var b := _btn(text, cb.bind(i + 1), 430.0)
		b.custom_minimum_size.y = 44
		b.disabled = not open
		b.add_theme_color_override("font_disabled_color", Color(0.36, 0.33, 0.31))
		if not open:
			b.modulate = Color(0.62, 0.6, 0.62)
		grid.add_child(b)
	var gc := CenterContainer.new()
	gc.add_child(grid)
	vb.add_child(gc)
	vb.add_child(_spacer(6))
	var bc := CenterContainer.new()
	bc.add_child(_btn("Back", back, 240.0))
	vb.add_child(bc)
	_nav_setup()


func _draw_backdrop(c: Control, kind: String) -> void:
	var sz := c.size
	var glow: Texture2D = Art.tex["glow"]
	var cx := sz.x * 0.5
	if kind == "dawn":
		_draw_dawn(c, sz, glow)
		return
	c.draw_rect(Rect2(Vector2.ZERO, sz), Color(0.015, 0.012, 0.03))
	if kind == "title":
		var gy := sz.y * 0.5 - 14.0
		var pul := 1.0 + 0.04 * sin(t * 2.3) + 0.02 * sin(t * 7.1)
		var r := 400.0 * pul
		c.draw_texture_rect(glow, Rect2(cx - r, gy - r, r * 2.0, r * 2.0), false, Color(1.0, 0.45, 0.12, 0.32))
		r = 150.0 * pul
		c.draw_texture_rect(glow, Rect2(cx + 42.0 - r, gy - 34.0 - r, r * 2.0, r * 2.0), false, Color(1.0, 0.75, 0.35, 0.55))
		var pt: Texture2D = Art.tex["player0"]
		var ps := Vector2(pt.get_width(), pt.get_height()) * 6.0
		var top := Vector2(cx, gy) - ps * 0.5
		c.draw_rect(Rect2(cx - 380.0, top.y + ps.y - 6.0, 760.0, 3.0), Color(0.4, 0.22, 0.1, 0.6))
		c.draw_texture_rect(pt, Rect2(top, ps), false)
	else:
		var r2 := 520.0
		c.draw_texture_rect(glow, Rect2(cx - r2, sz.y - 220.0, r2 * 2.0, r2 * 2.0), false, Color(1.0, 0.45, 0.12, 0.16))
	for e in embers:
		var p: Vector2 = e["p"]
		var a: float = 0.25 + 0.55 * (0.5 + 0.5 * sin(t * 2.0 + e["ph"])) * p.y
		var es: float = e["s"]
		c.draw_rect(Rect2(p.x * sz.x + sin(t + e["ph"]) * 12.0, p.y * sz.y, es, es), Color(1.0, 0.6, 0.2, a))


## The first morning Vesper has ever had: the sky warms, the sun clears the
## rooftops, and the Great Lantern stands dark against it.
func _draw_dawn(c: Control, sz: Vector2, glow: Texture2D) -> void:
	var k := clampf((t - modal_t0) / 9.0, 0.0, 1.0)
	k = k * k * (3.0 - 2.0 * k)
	var top := Color(0.03, 0.04, 0.12).lerp(Color(0.16, 0.22, 0.45), k)
	var mid := Color(0.12, 0.08, 0.2).lerp(Color(0.75, 0.42, 0.42), k)
	var low := Color(0.3, 0.14, 0.12).lerp(Color(1.0, 0.8, 0.45), k)
	var hy := sz.y * 0.82
	c.draw_polygon(PackedVector2Array([Vector2(0, 0), Vector2(sz.x, 0), Vector2(sz.x, hy * 0.6), Vector2(0, hy * 0.6)]),
		PackedColorArray([top, top, mid, mid]))
	c.draw_polygon(PackedVector2Array([Vector2(0, hy * 0.6), Vector2(sz.x, hy * 0.6), Vector2(sz.x, sz.y), Vector2(0, sz.y)]),
		PackedColorArray([mid, mid, low, low]))
	var cx := sz.x * 0.5
	var sun_y := hy + 60.0 - 150.0 * k
	var r := 620.0
	c.draw_texture_rect(glow, Rect2(cx - r, sun_y - r, r * 2.0, r * 2.0), false, Color(1.0, 0.8, 0.45, 0.25 + 0.6 * k))
	r = 150.0
	c.draw_texture_rect(glow, Rect2(cx - r, sun_y - r, r * 2.0, r * 2.0), false, Color(1.0, 0.97, 0.85, 0.3 + 0.7 * k))
	c.draw_circle(Vector2(cx, sun_y), 34.0, Color(1.0, 0.97, 0.86, k))
	# Rooftops, and the lantern tower in the middle of town.
	var dark := Color(0.035, 0.03, 0.07)
	var n := 46
	var bw := sz.x / n
	for i in n:
		var hh := 26.0 + float((i * 7919 + 13) % 61) + (18.0 if i % 5 == 0 else 0.0)
		c.draw_rect(Rect2(i * bw, hy - hh, bw + 1.0, sz.y - hy + hh), dark)
		if (i * 31) % 4 == 0:
			c.draw_colored_polygon(PackedVector2Array([Vector2(i * bw, hy - hh), Vector2(i * bw + bw * 0.5, hy - hh - 16.0),
				Vector2(i * bw + bw, hy - hh)]), dark)
	var tx := sz.x * 0.74
	c.draw_rect(Rect2(tx - 22.0, hy - 250.0, 44.0, 260.0), dark)
	c.draw_rect(Rect2(tx - 32.0, hy - 258.0, 64.0, 10.0), dark)
	c.draw_colored_polygon(PackedVector2Array([Vector2(tx - 26.0, hy - 322.0), Vector2(tx, hy - 356.0), Vector2(tx + 26.0, hy - 322.0)]), dark)
	c.draw_rect(Rect2(tx - 26.0, hy - 324.0, 52.0, 5.0), dark)
	for bx in [-24.0, -9.0, 6.0, 21.0]:
		c.draw_rect(Rect2(tx + bx, hy - 322.0, 3.0, 66.0), dark)
	for e in embers:
		var p: Vector2 = e["p"]
		var es: float = e["s"] * 0.7
		c.draw_rect(Rect2(p.x * sz.x + sin(t + e["ph"]) * 12.0, p.y * sz.y, es, es), Color(1.0, 0.95, 0.75, 0.35 * k))


# --- Story cards and dialogue ---------------------------------------------------

func show_cards(cards: Array, cb: Callable) -> void:
	var vb := _modal("cards", Color.BLACK, "dark")
	modal_cb = cb
	lines = cards.duplicate()
	line_i = -1
	name_lbl = null
	type_lbl = _wrapped("", 30, C_PARCH, 900.0)
	type_lbl.custom_minimum_size = Vector2(900, 340)
	type_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	type_lbl.add_theme_constant_override("line_spacing", 8)
	vb.add_child(type_lbl)
	var prompt := ("tap to continue" if touch else "click to continue")
	if Feel.on("hold_skip"):
		prompt += "    (hold to skip)"
	blink_lbl = _lbl(prompt, 17, C_DIM, font_i)
	blink_lbl.visible = not showcase
	blink_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(blink_lbl)
	skip_bar = Control.new()
	skip_bar.custom_minimum_size = Vector2(240, 8)
	skip_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	skip_bar.visible = not showcase
	skip_bar.draw.connect(_draw_skip_bar)
	vb.add_child(skip_bar)
	_next_line()


## Draws the thin ember fill beneath the story-card prompt while holding to skip.
func _draw_skip_bar() -> void:
	if skip_bar == null or not Feel.on("hold_skip") or skip_t <= 0.03:
		return
	var k := clampf(skip_t / maxf(0.01, Feel.HOLD_SKIP_MS / 1000.0), 0.0, 1.0)
	var w := 220.0
	var h := 3.0
	var x0 := (skip_bar.size.x - w) * 0.5
	var y0 := (skip_bar.size.y - h) * 0.5
	var fade := clampf(k * 4.0, 0.0, 1.0)
	skip_bar.draw_rect(Rect2(x0, y0, w, h), Color(0.32, 0.27, 0.23, 0.5 * fade))
	skip_bar.draw_rect(Rect2(x0, y0, w * k, h), Color(C_EMBER.r, C_EMBER.g, C_EMBER.b, 0.9 * fade))
	if w * k > 4.0:
		skip_bar.draw_rect(Rect2(x0 + w * k - 4.0, y0, 4.0, h), Color(1.0, 0.94, 0.78, 0.95 * fade))


func dialog(entries: Array, cb: Callable = Callable()) -> void:
	_close_modal()
	modal = "dialog"
	modal_cb = cb
	lines = entries.duplicate()
	line_i = -1
	modal_root = Control.new()
	_full(modal_root)
	root.add_child(modal_root)
	root.move_child(fader, -1)
	var d := ColorRect.new()
	_full(d)
	d.color = Color(0, 0, 0, 0.35)
	modal_root.add_child(d)
	var mc := MarginContainer.new()
	_full(mc)
	mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mc.add_theme_constant_override("margin_bottom", 44)
	modal_root.add_child(mc)
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_END
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mc.add_child(col)
	var cc := CenterContainer.new()
	cc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(cc)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _frame_sb("ui_panel", 32))
	cc.add_child(panel)
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	name_lbl = _lbl("", 30, C_EMBER, font)
	vb.add_child(name_lbl)
	type_lbl = _wrapped("", 30, C_PARCH, 880.0)
	type_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	type_lbl.add_theme_constant_override("line_spacing", 5)
	vb.add_child(type_lbl)
	blink_lbl = _lbl("tap" if touch else "Space / click", 15, C_DIM, font_i)
	blink_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vb.add_child(blink_lbl)
	_next_line()


func _next_line() -> void:
	line_i += 1
	if line_i >= lines.size():
		_finish_modal()
		return
	var entry = lines[line_i]
	var text: String
	if entry is Array:
		var who: String = entry[0]
		text = entry[1]
		if name_lbl != null:
			name_lbl.text = who
			name_lbl.add_theme_color_override("font_color", SPEAKERS.get(who, Color(0.85, 0.78, 0.6)))
	else:
		text = entry
	type_lbl.text = text
	type_lbl.visible_characters = 0
	typing = true
	type_acc = 0.0
	type_last = 0


func _advance() -> void:
	if type_lbl == null:
		return
	if typing:
		typing = false
		type_lbl.visible_characters = -1
	else:
		Sfx.play("ui", -8.0)
		_next_line()


# --- Choices (boons, and the last decision) -------------------------------------

func show_choice(title: String, sub: String, opts: Array, cb: Callable, back: Callable = Callable(),
		back_label: String = "Back") -> void:
	var vb := _modal("choice", Color(0.0, 0.0, 0.02, 0.82))
	choice_cb = cb
	choice_n = opts.size()
	choice_opts = opts
	var tl := _lbl(title, 50, C_EMBER, font_t, 8)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	var sl := _lbl(sub, 21, C_DIM, font_i)
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sl)
	vb.add_child(_spacer(6))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 22)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(row)
	# Every plaque in the row hangs to the same length: room for a bargain's
	# price, a pairing, or a line under the name, if any card has one.
	# Lines are guessed from length: about 30 letters fit across a plaque.
	card_extra = 0.0
	for o in opts:
		var extra := 0.0
		for k in ["cost", "hint", "held", "tag"]:
			if o.has(k):
				var n := String(o[k]).length() + (10 if k == "cost" else 0)
				extra += 28.0 * ceilf(n / 30.0)
		card_extra = maxf(card_extra, extra)
	for i in opts.size():
		row.add_child(_plaque(opts[i], i))
	if back.is_valid():
		vb.add_child(_spacer(4))
		var bc := CenterContainer.new()
		bc.add_child(_btn(back_label, back, 240.0 if back_label == "Back" else 520.0))
		vb.add_child(bc)


## One choice, as a stone plaque hung on two chains: an icon set into a niche,
## the name, a rule, what it does, and the key that picks it. It drops into
## place when the choice opens and lifts toward the lamp when pointed at.
func _plaque(o: Dictionary, i: int) -> Control:
	var col: Color = o.get("col", C_EMBER)
	# Four plaques (the chapel lamp) hang a little narrower to fit the row.
	var w := 300.0 if choice_n <= 3 else 268.0
	var h := 396.0 + card_extra
	var hang := 42.0
	# A kindling's face of the lamp, on a tag hung between the chains.
	var aspect: Dictionary = Story.ASPECTS.get(o.get("aspect", ""), {})
	# The holder keeps its place in the row; the card inside is free to move.
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(w, h)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card := Control.new()
	card.size = Vector2(w, h)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(card)
	# With a tag to hang between them, the chains move out toward the corners.
	var ci := 54.0 if aspect.is_empty() else 16.0
	for cx in [ci, w - ci - 24.0]:
		var chain := TextureRect.new()
		chain.texture = Art.tex["ui_chain"]
		chain.position = Vector2(cx, -6)
		chain.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(chain)
	if not aspect.is_empty():
		var acol: Color = aspect["col"]
		var tag := HBoxContainer.new()
		tag.alignment = BoxContainer.ALIGNMENT_CENTER
		tag.add_theme_constant_override("separation", 6)
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.position = Vector2(0, 2)
		tag.size = Vector2(w, 34)
		var glyph := TextureRect.new()
		glyph.texture = Art.tex[aspect["icon"]]
		glyph.custom_minimum_size = Vector2(26, 26)
		glyph.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		glyph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		glyph.modulate = acol
		glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.add_child(glyph)
		tag.add_child(_lbl((aspect["name"] as String).to_upper(), 20, acol, font, 6))
		card.add_child(tag)

	var b := Button.new()
	b.position = Vector2(0, hang)
	b.size = Vector2(w, h - hang)
	b.add_theme_stylebox_override("normal", _frame_sb("ui_card", 26))
	b.add_theme_stylebox_override("hover", _frame_sb("ui_card_hot", 26))
	b.add_theme_stylebox_override("pressed", _frame_sb("ui_card_hot", 26))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(_choose.bind(i))
	if o.has("cost"):
		# A bargain's stone is stained, so it reads as one before a word is read.
		b.self_modulate = Color(1.0, 0.72, 0.68)
	card.add_child(b)

	var mc := MarginContainer.new()
	_full(mc)
	mc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		mc.add_theme_constant_override("margin_" + side, 28)
	mc.add_theme_constant_override("margin_top", 30)
	mc.add_theme_constant_override("margin_bottom", 24)
	b.add_child(mc)
	var cv := VBoxContainer.new()
	cv.add_theme_constant_override("separation", 8)
	cv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mc.add_child(cv)

	var niche := PanelContainer.new()
	niche.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nsb := StyleBoxTexture.new()
	nsb.texture = Art.tex["ui_niche"]
	nsb.set_texture_margin_all(9)
	nsb.set_content_margin_all(12)
	niche.add_theme_stylebox_override("panel", nsb)
	var icon := TextureRect.new()
	var key: String = o.get("icon", ICONS.get(o.get("id", ""), "i_flame"))
	icon.texture = Art.tex[key]
	icon.custom_minimum_size = Vector2(60, 60)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	niche.add_child(icon)
	var nc := CenterContainer.new()
	nc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nc.add_child(niche)
	cv.add_child(nc)

	cv.add_child(_wrapped(o["name"], 30, col.lightened(0.3), 240.0, font_t))
	if o.has("tag"):
		# What a relic is for, or that a kindling is two made one.
		cv.add_child(_wrapped(o["tag"], 20, col.darkened(0.15), 240.0, font_i))
	var rule := TextureRect.new()
	rule.texture = Art.tex["ui_rule"]
	var rc: Color = aspect.get("col", col)
	rule.modulate = Color(rc.r, rc.g, rc.b, 0.9)
	rule.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cv.add_child(rule)
	var desc := _wrapped(o["desc"], 20, C_PARCH, 240.0)
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cv.add_child(desc)
	if o.has("cost"):
		# A bargain says its price in red, under what it gives.
		cv.add_child(_wrapped("BARGAIN:  " + o["cost"], 20, Story.BARGAIN_COL, 240.0))
	if o.has("hint"):
		var hc: Color = Story.DUO_COL.lightened(0.25) if o.get("pairs", false) else Story.DUO_COL.darkened(0.2)
		cv.add_child(_wrapped(o["hint"], 20, hc, 240.0))
	elif o.has("held"):
		cv.add_child(_wrapped("Held:  " + o["held"], 20, C_DIM, 240.0))

	var cap := TextureRect.new()
	cap.texture = Art.tex["ui_key"]
	cap.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var num := _lbl(str(i + 1), 20, C_PARCH)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_full(num)
	num.offset_bottom = -6
	cap.add_child(num)
	cap.visible = not touch
	cv.add_child(cap)

	b.mouse_entered.connect(_plaque_hover.bind(card, true))
	b.mouse_exited.connect(_plaque_hover.bind(card, false))
	# Drop in from above, one after another, with a little overshoot.
	card.position.y = -70.0
	card.modulate.a = 0.0
	var tw := card.create_tween()
	tw.tween_interval(0.02 + 0.05 * i)
	tw.tween_callback(Sfx.play.bind("clank", -10.0, 0.25))
	tw.set_parallel(true)
	tw.tween_property(card, "position:y", 0.0, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(card, "modulate:a", 1.0, 0.1)
	return holder


func _plaque_hover(card: Control, on: bool) -> void:
	if not is_instance_valid(card):
		return
	if on:
		Sfx.play("ui", -10.0)
	card.create_tween().tween_property(card, "position:y", -10.0 if on else 0.0, 0.12).set_trans(Tween.TRANS_SINE)


func _choose(i: int) -> void:
	if modal != "choice" or i < 0 or i >= choice_n:
		return
	# A thumb already hammering STRIKE must not pick a plaque as it drops in.
	if touch and t - modal_t0 < 0.45:
		return
	Sfx.play("ui_ok")
	var cb := choice_cb
	choice_cb = Callable()
	_close_modal()
	if cb.is_valid():
		cb.call(i)


# --- Pause, death, ending -------------------------------------------------------

func _stats_text() -> String:
	if game == null:
		return ""
	var secs := int(game.run_time)
	return "Depth %s      Level %d      Foes put out: %d      Writings found: %d / %d      Time %d:%02d" % [
		Story.ROMAN[maxi(game.depth, 1) - 1], game.level, game.kills, game.pages,
		Story.PAGES.size() + Story.PLAQUES.size(), secs / 60, secs % 60]


func show_pause() -> void:
	var vb := _modal("pause", Color(0.0, 0.0, 0.02, 0.8))
	var tl := _lbl("PAUSED", 60, C_EMBER, _spaced(font_t, 6))
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	vb.add_child(_wrapped(_stats_text(), 18, C_DIM, 900.0))
	var names: Array = game.boon_names()
	var bt := "Kindlings:  " + (", ".join(PackedStringArray(names)) if names.size() > 0 else "none yet")
	vb.add_child(_wrapped(bt, 18, C_PARCH, 900.0))
	vb.add_child(_spacer(6))
	vb.add_child(_wrapped("Your descent is saved at every lamp you light and every depth you reach.", 20, C_DIM, 900.0))
	vb.add_child(_options_row())
	# Resume and the bestiary share a row, to keep the column short.
	var top := HBoxContainer.new()
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 12)
	top.add_child(_btn("Resume", _close_modal, 260.0))
	top.add_child(_btn("Bestiary", show_codex.bind(show_pause), 260.0))
	vb.add_child(top)
	for b in [_btn("Quit to title", main.to_title),
			_btn("Quit game" if touch else "Quit to desktop", main.quit_game)]:
		var cc := CenterContainer.new()
		cc.add_child(b)
		vb.add_child(cc)
	_nav_setup("Resume")


## Small switches on the pause and options screens, arranged in two balanced
## rows so they fit comfortably on a 1280x720 frame.
func _options_row() -> Control:
	var keys := ["sound", "shake", "flash", "captions", "fps", "fast"]
	if touch:
		keys.insert(1, "haptics")
	var split := ceili(keys.size() / 2.0)
	var bw := 260.0 if split <= 3 else 235.0
	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 8)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for r in 2:
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 10)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var a := r * split
		var z := mini(keys.size(), a + split)
		for i in range(a, z):
			var k: String = keys[i]
			var b := _btn(_opt_text(k), Callable(), bw)
			b.custom_minimum_size.y = 46
			b.add_theme_font_size_override("font_size", 20)
			b.pressed.connect(_opt_flip.bind(k, b))
			row.add_child(b)
		col.add_child(row)
	return col


func _opt_text(k: String) -> String:
	if k == "shake":
		return "Shake:  " + ["off", "low", "full"][clampi(int(main.profile.get("shake", 2)), 0, 2)]
	if k == "flash":
		return "Flash:  " + ["off", "low", "full"][clampi(int(main.profile.get("flash", 2)), 0, 2)]
	var on: bool = bool(main.profile.get(k, false))
	match k:
		"sound":
			return "Sound:  " + ("on" if on else "off")
		"haptics":
			return "Rumble:  " + ("on" if on else "off")
		"captions":
			return "Captions:  " + ("on" if on else "off")
		"fps":
			return "Frame rate:  " + ("shown" if on else "hidden")
	return "Picture:  " + ("fast" if on else "sharp")


func _opt_flip(k: String, b: Button) -> void:
	if k == "shake" or k == "flash":
		# Full, then low, then off, then round again.
		main.profile[k] = (int(main.profile.get(k, 2)) + 2) % 3
	else:
		main.profile[k] = not bool(main.profile.get(k, false))
		if k == "captions" and not main.profile["captions"]:
			sfx_captions.clear()
	main.apply_options()
	main._save_profile()
	b.text = _opt_text(k)
	Sfx.play("ui_ok")


## Scales full-screen flashes and hit washes by the player's flash setting.
func flash_scale() -> float:
	if not Feel.on("flash_safety") or main == null:
		return 1.0
	var idx := clampi(int(main.profile.get("flash", 2)), 0, 2)
	return float(Feel.FLASH_LEVELS[idx])


## Enforces a rolling cap on how many white flashes may fire per second.
func _flash_allow() -> bool:
	if not Feel.on("flash_safety"):
		return true
	var win: float = Feel.FLASH_WINDOW_MS / 1000.0
	var i := _flash_ts.size() - 1
	while i >= 0:
		if t - _flash_ts[i] >= win or _flash_ts[i] > t:
			_flash_ts.remove_at(i)
		i -= 1
	if _flash_ts.size() >= Feel.FLASH_MAX_PER_SEC_N:
		return false
	_flash_ts.append(t)
	return true


func flash_white(a: float) -> void:
	var sc := flash_scale()
	if sc <= 0.0:
		flash_w = 0.0
		return
	if not _flash_allow():
		return
	flash_w = maxf(flash_w, a * sc)


## Wren is struck: the edges redden and the screen blushes for an instant, both
## more the nearer she is to going out (k from 0, unhurt, to 1, out).
func hurt_hit(k: float) -> void:
	k = clampf(k, 0.0, 1.0)
	hurt = maxf(hurt, 0.6 + 0.4 * k)
	var sc := flash_scale()
	if sc <= 0.0:
		hurt_wash = 0.0
	else:
		hurt_wash = maxf(hurt_wash, (0.3 + 0.7 * k) * sc)


## Jolts a power slot when Wren tries a power that is on cooldown or short of oil.
func refuse(slot_id: String) -> void:
	if not Feel.on("refuse_feedback"):
		return
	refuse_timers[slot_id] = Feel.REFUSE_SHAKE_MS / 1000.0
	refuse_count += 1
	last_refuse_id = slot_id
	if pad != null and pad.has_method("refuse"):
		pad.refuse(slot_id)


## Queues an optional directional caption for an important sound cue.
func caption_sfx(text: String, world_pos: Vector2 = Vector2.INF) -> void:
	if text == "" or main == null or not Feel.on("sound_captions"):
		return
	if not bool(main.profile.get("captions", false)) or lesson_quiet:
		return
	var dur: float = Feel.CAPTION_DUR_MS / 1000.0
	var dir_s := _caption_dir(world_pos)
	for entry in sfx_captions:
		if entry["text"] == text:
			entry["t"] = dur
			entry["dur"] = dur
			if world_pos != Vector2.INF:
				entry["pos"] = world_pos
				entry["dir"] = dir_s
			return
	while sfx_captions.size() >= Feel.CAPTION_MAX_N:
		sfx_captions.pop_front()
	sfx_captions.append({"text": text, "pos": world_pos, "dir": dir_s, "t": dur, "dur": dur})


func _caption_dir(world_pos: Vector2) -> String:
	if world_pos == Vector2.INF or game == null or not is_instance_valid(game):
		return ""
	var sp: Vector2 = game.screen_pos(world_pos) - hud_group.position
	var d: Vector2 = sp - hud_c.size * 0.5
	if d.length() < 60.0:
		return ""
	if absf(d.x) >= absf(d.y):
		return "<" if d.x < 0.0 else ">"
	return "^" if d.y < 0.0 else "v"


## A short rumble on phones; calls that come too close together are dropped.


func buzz(ms: int) -> void:
	if not touch or not main.profile["haptics"] or t - buzz_t < 0.07:
		return
	buzz_t = t
	Input.vibrate_handheld(ms)


## Keeps the HUD clear of camera cut-outs and rounded corners.
func _fit_safe_area() -> void:
	var win := Vector2(DisplayServer.window_get_size())
	var safe := DisplayServer.get_display_safe_area()
	if win.x <= 0.0 or safe.size.x <= 0:
		return
	var k := root.size.x / win.x
	hud_group.offset_left = clampf(safe.position.x * k, 0.0, 120.0)
	hud_group.offset_right = -clampf((win.x - safe.end.x) * k, 0.0, 120.0)


## Menus are built from ordinary buttons, which listen for a mouse. On a touch
## screen every finger is turned into a click here, so a menu still answers
## while another thumb is resting on the stick.
func _touch_ui(ev: InputEventScreenTouch) -> void:
	if ev.pressed:
		if ui_finger != -1 or modal == "" or modal == "fade":
			return
		ui_finger = ev.index
	elif ev.index != ui_finger:
		return
	else:
		ui_finger = -1
	var vp := get_viewport()
	var mm := InputEventMouseMotion.new()
	mm.position = ev.position
	mm.global_position = ev.position
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = ev.pressed
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if ev.pressed else 0
	mb.position = ev.position
	mb.global_position = ev.position
	if ev.pressed:
		vp.push_input.call_deferred(mm, true)
	vp.push_input.call_deferred(mb, true)
	if not ev.pressed:
		# Lift the pointer away again so nothing stays lit as if hovered.
		var off := InputEventMouseMotion.new()
		off.position = Vector2(-200, -200)
		off.global_position = off.position
		vp.push_input.call_deferred(off, true)


func show_death() -> void:
	var vb := _modal("death", Color(0.05, 0.0, 0.01, 0.86))
	var tl := _lbl("The dark takes you.", 70, Color(0.9, 0.3, 0.3), font_t, 8)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	# What did it, shown, and what to do about it next time.
	var cause: Dictionary = Story.CAUSES.get(main.last_cause, {})
	if not cause.is_empty():
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 18)
		var icon := TextureRect.new()
		icon.texture = Art.tex.get(cause["icon"], Art.tex["glow"])
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(96, 96)
		icon.modulate = Color(1.0, 0.75, 0.7)
		row.add_child(icon)
		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		var who := "Put out by %s%s." % [cause["who"], "'s " + cause["how"] if not cause["how"].contains(",") else ", " + cause["how"]]
		col.add_child(_lbl(who, 30, C_PARCH, font_b))
		col.add_child(_wrapped(cause["tip"], 19, C_TEAL, 640.0, font_i))
		row.add_child(col)
		vb.add_child(row)
	if main.nem_news != "":
		vb.add_child(_wrapped(main.nem_news, 22, Color(1.0, 0.45, 0.35), 900.0, font_b))
	else:
		var quotes: Array = Story.DESCENT_END if main.descent() else Story.DEATH_LINES
		vb.add_child(_wrapped(quotes[randi() % quotes.size()], 20, C_DIM, 900.0, font_i))
	vb.add_child(_wrapped(_stats_text(), 18, C_DIM, 900.0))
	# Nothing earned is lost: say so.
	var got: int = main.run_embers
	var btns: Array = []
	if main.descent():
		# One wick: the run is over. Say how far it went, and what it left.
		var best := int(main.profile["best"].get("depth_descent", 0))
		var fd := clampi(int(main.fallen_depth), 1, Story.DEPTHS.size())
		var dl := _lbl("Descent ended at Depth %s   -   embers kept: %d   -   best: Depth %s" % [Story.ROMAN[fd - 1], got,
			Story.ROMAN[clampi(best, 1, Story.DEPTHS.size()) - 1]], 26, Story.MODES["descent"]["col"], font_b)
		dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(dl)
		var lost := _wrapped("The kindlings and relics went out with the wick. %d embers, and every lamp lit in town, wait above." % int(main.profile["embers"]),
			20, C_EMBER, 900.0, font)
		vb.add_child(lost)
		vb.add_child(_spacer(8))
		btns = [_btn("Back to town", main.to_town), _btn("Begin a new Descent", main.new_descent)]
	else:
		var em := _lbl("%s%d embers wait for you in the town above." % [("+%d embers kept.   " % got) if got > 0 else "",
			int(main.profile["embers"])], 22, C_EMBER, font)
		em.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vb.add_child(em)
		vb.add_child(_spacer(8))
		btns = [_btn("Wake at your last lamp", main.retry), _btn("Quit to title", main.to_title)]
	# After a few falls, offer the lamp's resolve; it can be put down again any time.
	if int(main.profile["tally"].get("deaths", 0)) >= 3 or main.profile["resolve"]:
		var rb := _btn("", Callable(), 620.0)
		rb.add_theme_font_size_override("font_size", 22)
		_resolve_text(rb)
		rb.pressed.connect(func():
			main.set_resolve(not main.profile["resolve"])
			_resolve_text(rb))
		btns.append(rb)
	for b in btns:
		var cc := CenterContainer.new()
		cc.add_child(b)
		vb.add_child(cc)
	_nav_setup()


func _resolve_text(b: Button) -> void:
	if main.profile["resolve"]:
		b.text = "The lamp's resolve: ON  (%d%% of blows turned)" % roundi(main.resolve_chance() * 100.0)
	else:
		b.text = "Accept the lamp's resolve (blows sometimes turned)"


# --- The town above ----------------------------------------------------------------

## The town Wren comes home to between descents. Embers carried up light its
## lamps one by one, and each lit lamp helps every descent after.
func show_town() -> void:
	var vb := _modal("town", Color.BLACK, "dark")
	vb.add_theme_constant_override("separation", 10)
	var tl := _lbl("THE LAMPLIT STREET", 56, C_EMBER, _spaced(font_t, 6), 8)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	var lit: int = (main.profile["town"] as Array).size()
	var sub := _lbl("%d embers      %d of %d lamps lit" % [int(main.profile["embers"]), lit, Story.TOWN.size()], 24, C_PARCH, font)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	for l in Story.TOWN:
		grid.add_child(_town_card(l))
	var cc := CenterContainer.new()
	cc.add_child(grid)
	vb.add_child(cc)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	row.add_child(_btn("Deeds", show_deeds, 260.0))
	row.add_child(_btn("Bestiary", show_codex.bind(show_town), 260.0))
	row.add_child(_btn("Back", show_title, 260.0))
	vb.add_child(row)
	_nav_setup()


func _town_card(l: Dictionary) -> Control:
	var have: bool = main.has_lamp(l["id"])
	var cost := int(l["cost"])
	var afford: bool = int(main.profile["embers"]) >= cost
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(390, 150)
	b.add_theme_stylebox_override("normal", _frame_sb("ui_btn_hot" if have else "ui_btn", 20))
	b.add_theme_stylebox_override("hover", _frame_sb("ui_btn_hot", 20))
	b.add_theme_stylebox_override("pressed", _frame_sb("ui_btn_down", 20))
	b.add_theme_stylebox_override("disabled", _frame_sb("ui_btn", 20))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.disabled = have or not afford
	b.pressed.connect(func():
		if main.light_town_lamp(l["id"]):
			Sfx.play("whoomp", -4.0)
			Sfx.play("chime", -6.0)
			show_town())
	var hb := HBoxContainer.new()
	_full(hb)
	# Keep clear of the carved frame.
	hb.offset_left = 14
	hb.offset_right = -14
	hb.offset_top = 12
	hb.offset_bottom = -12
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 10)
	b.add_child(hb)
	var lamp := TextureRect.new()
	lamp.texture = Art.tex["lamp1" if have else "lamp0"]
	lamp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	lamp.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	lamp.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	lamp.custom_minimum_size = Vector2(64, 0)
	lamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(lamp)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 2)
	v.add_child(_lbl(l["name"], 21, C_EMBER if have else C_PARCH, font_b))
	var d := _wrapped(l["desc"], 15, C_DIM, 268.0)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(d)
	var price := _lbl("LIT" if have else "%d embers" % cost, 18, C_EMBER if have else (C_TEAL if afford else Color(0.55, 0.4, 0.38)), font)
	v.add_child(price)
	hb.add_child(v)
	for n in [v, d, price]:
		n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


## Deeds done and to do, and the best of all descents.
func show_deeds() -> void:
	var vb := _modal("deeds", Color.BLACK, "dark")
	vb.add_theme_constant_override("separation", 6)
	var tl := _lbl("DEEDS", 56, C_EMBER, _spaced(font_t, 6), 8)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 6)
	for f in Story.FEATS:
		var done: bool = (main.profile["feats"] as Array).has(f["id"])
		var prog: int = mini(main.feat_progress(f), int(f["goal"]))
		var left := _lbl(("[x]  " if done else "[  ]  ") + f["name"], 22, C_EMBER if done else C_PARCH, font_b)
		left.custom_minimum_size = Vector2(380, 0)
		grid.add_child(left)
		var right := _lbl("%s   %d / %d%s" % [f["desc"], prog, int(f["goal"]),
			("   +%d" % int(f["reward"])) if int(f["reward"]) > 0 else ""], 18, C_DIM if not done else C_PARCH, font)
		grid.add_child(right)
	var cc := CenterContainer.new()
	cc.add_child(grid)
	vb.add_child(cc)
	vb.add_child(_spacer(6))
	var b: Dictionary = main.profile["best"]
	var ws := int(b.get("win_secs", 0))
	var best := _lbl("Deepest reached: %s      Most put out in one descent: %d      Quickest finish: %s      Falls: %d" % [
		Story.ROMAN[clampi(int(b.get("depth", 1)), 1, 7) - 1], int(b.get("kills", 0)),
		("%d:%02d" % [ws / 60, ws % 60]) if ws > 0 else "-", int(main.profile["tally"].get("deaths", 0))], 19, C_TEAL, font)
	best.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(best)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 14)
	var rb := _btn("", Callable(), 620.0)
	rb.add_theme_font_size_override("font_size", 22)
	_resolve_text(rb)
	rb.pressed.connect(func():
		main.set_resolve(not main.profile["resolve"])
		_resolve_text(rb))
	row.add_child(rb)
	row.add_child(_btn("Back", show_town, 240.0))
	vb.add_child(row)
	_nav_setup()


# --- The bestiary ------------------------------------------------------------------

## A page for each kind of foe (a shadow and "???" until it is met) and a last
## page of what the lamp has taught. Back returns to wherever it was opened
## from: the pause screen or the town. Mouse, keys and taps all turn the pages.
func show_codex(back: Callable = Callable(), page: int = 0) -> void:
	if back.is_valid():
		codex_back = back
	var pages: int = Story.FOES.size() + 1
	codex_page = posmod(page, pages)
	var vb := _modal("codex", Color(0.0, 0.0, 0.02, 0.88), "" if game != null else "dark")
	vb.add_theme_constant_override("separation", 8)
	var seen: Array = main.profile["seen"]
	var met := 0
	for f in Story.FOES:
		if seen.has(f["kind"]):
			met += 1
	var tl := _lbl("BESTIARY", 40, C_EMBER, _spaced(font_t, 6), 8)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	var sub := _lbl("%d of %d kinds met" % [met, Story.FOES.size()], 20, C_DIM, font)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(sub)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(row)
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 5)
	list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(list)
	for i in pages:
		var text := "Lamp lore"
		if i < Story.FOES.size():
			var f: Dictionary = Story.FOES[i]
			text = f["name"] if seen.has(f["kind"]) else "? ? ?"
		var b := _codex_btn(text, _codex_turn.bind(i), 250.0)
		if i == codex_page:
			b.add_theme_stylebox_override("normal", _frame_sb("ui_btn_hot", 6))
			b.add_theme_color_override("font_color", C_EMBER)
		list.add_child(b)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _frame_sb("ui_panel", 24))
	panel.custom_minimum_size = Vector2(860, 400)
	if codex_page < Story.FOES.size():
		var f: Dictionary = Story.FOES[codex_page]
		panel.add_child(_foe_page(f, seen.has(f["kind"])))
	else:
		panel.add_child(_lore_page())
	row.add_child(panel)
	var foot := HBoxContainer.new()
	foot.alignment = BoxContainer.ALIGNMENT_CENTER
	foot.add_theme_constant_override("separation", 24)
	foot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not touch:
		foot.add_child(_lbl("Arrow keys turn the page      Esc closes", 20, C_DIM, font))
	foot.add_child(_codex_btn("Back", close_codex, 240.0))
	vb.add_child(foot)


## The bestiary's buttons are slimmer than the menus', so it all fits a short screen.
func _codex_btn(text: String, cb: Callable, w: float) -> Button:
	var b := _btn(text, cb, w)
	b.custom_minimum_size.y = 42
	b.add_theme_font_size_override("font_size", 20)
	for st in [["normal", "ui_btn"], ["hover", "ui_btn_hot"], ["pressed", "ui_btn_down"]]:
		b.add_theme_stylebox_override(st[0], _frame_sb(st[1], 6))
	return b


func _codex_turn(i: int) -> void:
	if modal != "codex":
		return
	Sfx.play("page", -10.0)
	show_codex(Callable(), i)


func close_codex() -> void:
	var back := codex_back
	codex_back = Callable()
	if back.is_valid():
		back.call()
	else:
		_close_modal()


func _foe_page(f: Dictionary, known: bool) -> Control:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 26)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var niche := PanelContainer.new()
	niche.mouse_filter = Control.MOUSE_FILTER_IGNORE
	niche.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var nsb := StyleBoxTexture.new()
	nsb.texture = Art.tex["ui_niche"]
	nsb.set_texture_margin_all(9)
	nsb.set_content_margin_all(14)
	niche.add_theme_stylebox_override("panel", nsb)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(200, 200)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	niche.add_child(holder)
	var id: String = f["icon"]
	var layers: Array = [Art.tex[id] if known else _silhouette(id)]
	if known and Art.tex.has(id + "_e"):
		layers.append(Art.tex[id + "_e"])
	for i in layers.size():
		var tr := TextureRect.new()
		tr.texture = layers[i]
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_full(tr)
		# A gloam is a keeper's shape swallowed by the dark, all but its eyes.
		if f["kind"] == "gloam" and i == 0 and known:
			tr.modulate = Color(0.24, 0.18, 0.4)
		holder.add_child(tr)
	hb.add_child(niche)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_lbl(f["name"] if known else "? ? ?", 40, C_EMBER if known else C_DIM, font_t, 6))
	v.add_child(_lbl(f["where"], 20, C_DIM, font))
	var rule := TextureRect.new()
	rule.texture = Art.tex["ui_rule"]
	rule.modulate = Color(C_EMBER.r, C_EMBER.g, C_EMBER.b, 0.8)
	rule.stretch_mode = TextureRect.STRETCH_KEEP
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(rule)
	var lore := _wrapped(f["lore"] if known else Story.FOE_UNMET, 20, C_PARCH if known else C_DIM, 540.0)
	lore.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(lore)
	if known:
		v.add_child(_spacer(4))
		v.add_child(_lbl("HOW TO MEET IT", 20, C_EMBER, _spaced(font, 3)))
		var tip := _wrapped(f["tip"], 20, C_TEAL, 540.0)
		tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		v.add_child(tip)
	hb.add_child(v)
	return hb


## Every control the lamp has taught, with its key (or stone, on a phone).
## The plain moves are always there; the rest stay dark until learnt.
func _lore_page() -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(_lbl("LAMP LORE   -   what the dark has taught you", 20, C_EMBER, _spaced(font, 2)))
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 0)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(grid)
	var rows: Array = Story.BASICS + Story.LESSONS
	for l in rows:
		var lit: bool = not l.has("id") or main.knows(l["id"])
		var g := Control.new()
		g.custom_minimum_size = Vector2(80, 28)
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		g.draw.connect(func(): _draw_glyph(g, Rect2(Vector2.ZERO, g.size), l, lit))
		grid.add_child(g)
		var n := _lbl(l["name"], 20, C_PARCH if lit else C_DIM, font)
		n.custom_minimum_size.x = 150
		grid.add_child(n)
		grid.add_child(_lbl(l["lore"] if lit else "Not yet learnt.", 20, C_TEAL if lit else Color(0.4, 0.37, 0.35), font))
	return v


## The key to press, as a key cap; on a phone, the stone to touch.
func _draw_glyph(c: Control, r: Rect2, l: Dictionary, lit: bool) -> void:
	if l.is_empty():
		return
	var mid := r.get_center()
	if touch:
		var rad := minf(r.size.x, r.size.y) * 0.5 - 1.0
		var edge := C_EMBER if lit else C_DIM
		c.draw_circle(mid, rad, Color(0.05, 0.04, 0.07, 0.9))
		c.draw_arc(mid, rad, 0.0, TAU, 28, Color(edge.r, edge.g, edge.b, 0.85), 2.0)
		var k := rad / 30.0
		c.draw_set_transform(mid, 0.0, Vector2(k, k))
		_draw_icon(c, l["icon"], Vector2.ZERO, lit)
		c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var key: String = l["key"]
	var kw := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
	var h := minf(r.size.y, 40.0)
	var w := maxf(h, kw + 22.0)
	var kr := Rect2(mid - Vector2(w, h) * 0.5, Vector2(w, h))
	c.draw_style_box(key_sb, kr)
	c.draw_string(font, Vector2(kr.position.x + (w - kw) * 0.5, kr.position.y + h * 0.5 + 4.0), key,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 20, C_PARCH if lit else C_DIM)


## A foe not yet met, as a flat shadow of its own shape.
func _silhouette(id: String) -> Texture2D:
	if sil_cache.has(id):
		return sil_cache[id]
	var src: Image = Art.image_of(Art.tex[id])
	var img := Image.create(src.get_width(), src.get_height(), false, Image.FORMAT_RGBA8)
	for y in src.get_height():
		for x in src.get_width():
			if src.get_pixel(x, y).a > 0.5:
				img.set_pixel(x, y, Color(0.17, 0.15, 0.21))
	var t := ImageTexture.create_from_image(img)
	sil_cache[id] = t
	return t


func show_end(kind: int) -> void:
	var vb := _modal("end", Color.BLACK, "dawn" if kind == 1 else "dark")
	var a := _lbl("LANTERNFALL", 24, C_DIM, _spaced(font, 8))
	a.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(a)
	var tl := _lbl(Story.ENDING_NAMES[kind], 88, C_EMBER if kind == 0 else Color(1.0, 0.92, 0.7), _spaced(font_t, 6), 10)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(tl)
	vb.add_child(_spacer(10))
	var st := _wrapped(_stats_text(), 19, C_PARCH, 1000.0)
	st.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	st.add_theme_constant_override("outline_size", 6)
	vb.add_child(st)
	var hint := _wrapped(Story.ENDING_HINTS[kind], 18, Color(0.85, 0.82, 0.75), 900.0, font_i)
	hint.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	hint.add_theme_constant_override("outline_size", 6)
	vb.add_child(hint)
	vb.add_child(_spacer(250 if kind == 1 else 20))
	var cc := CenterContainer.new()
	cc.add_child(_btn("Return to the title", main.to_title))
	vb.add_child(cc)


# --- Menu navigation ------------------------------------------------------------

## Gathers visible, active buttons in the current modal and adds a subtle
## ember highlight overlay for keyboard navigation.
func _nav_setup(default_label: String = "") -> void:
	nav_btns.clear()
	nav_idx = 0
	nav_dir = Vector2i.ZERO
	nav_key = 0
	nav_rep_t = 0.0
	if modal_root == null:
		return
	_nav_collect(modal_root)
	for i in nav_btns.size():
		var b := nav_btns[i]
		b.mouse_entered.connect(_nav_hover.bind(b))
		if default_label != "" and b.text == default_label:
			nav_idx = i
	nav_hl = Control.new()
	_full(nav_hl)
	nav_hl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	nav_hl.draw.connect(_draw_nav_hl)
	modal_root.add_child(nav_hl)


func _nav_collect(node: Node) -> void:
	for ch in node.get_children():
		if ch is Button:
			var b := ch as Button
			if b.visible and not b.disabled:
				nav_btns.append(b)
		elif ch.get_child_count() > 0:
			_nav_collect(ch)


func _nav_hover(b: Button) -> void:
	var idx := nav_btns.find(b)
	if idx >= 0 and idx != nav_idx:
		nav_idx = idx
		if nav_hl != null:
			nav_hl.queue_redraw()


func _nav_move(dir: Vector2i) -> void:
	if nav_btns.is_empty():
		return
	nav_used = true
	var n := nav_btns.size()
	if n == 1:
		nav_idx = 0
		if nav_hl != null:
			nav_hl.queue_redraw()
		return
	var cur := nav_btns[clampi(nav_idx, 0, n - 1)]
	var cur_r := cur.get_global_rect()
	var cur_c := cur_r.get_center()
	var laid_out := cur_r.size.x > 1.0 and cur_r.size.y > 1.0
	var best := -1
	var best_score := 1e12
	if laid_out:
		for i in n:
			if i == nav_idx:
				continue
			var b := nav_btns[i]
			if not is_instance_valid(b) or not b.visible or b.disabled:
				continue
			var br := b.get_global_rect()
			var d := br.get_center() - cur_c
			var along: float = d.x * dir.x + d.y * dir.y
			if along <= 4.0:
				continue
			var perp: float = absf(d.y) if dir.x != 0 else absf(d.x)
			if dir.x != 0 and perp > maxf(cur_r.size.y, br.size.y) * 0.85:
				continue
			var score := along + perp * (3.0 if dir.x != 0 else 1.8)
			if score < best_score:
				best_score = score
				best = i
		# Wrap around within the same row for horizontal moves, or top/bottom for vertical.
		if best == -1 and dir.x != 0:
			var far := -1e12
			for i in n:
				if i == nav_idx:
					continue
				var b := nav_btns[i]
				if not is_instance_valid(b) or not b.visible or b.disabled:
					continue
				var br := b.get_global_rect()
				if absf(br.get_center().y - cur_c.y) > maxf(cur_r.size.y, br.size.y) * 0.85:
					continue
				var proj: float = -(br.get_center().x - cur_c.x) * dir.x
				if proj > far:
					far = proj
					best = i
	if best == -1:
		var step := dir.y if dir.y != 0 else dir.x
		best = posmod(nav_idx + step, n)
	if best != nav_idx:
		nav_idx = best
		Sfx.play("ui", -10.0)
	if nav_hl != null:
		nav_hl.queue_redraw()


func _nav_activate() -> void:
	if nav_btns.is_empty():
		return
	var b := nav_btns[clampi(nav_idx, 0, nav_btns.size() - 1)]
	if not is_instance_valid(b) or not b.visible or b.disabled:
		return
	Sfx.play("ui_ok")
	b.emit_signal("pressed")


## Draws a crisp carved-ember highlight around the focused modal button.
func _draw_nav_hl() -> void:
	if nav_hl == null or not Feel.on("menu_nav") or (touch and not nav_used):
		return
	if nav_idx < 0 or nav_idx >= nav_btns.size():
		return
	var b := nav_btns[nav_idx]
	if not is_instance_valid(b) or not b.visible or b.disabled:
		return
	var gr := b.get_global_rect()
	if gr.size.x < 4.0 or gr.size.y < 4.0:
		return
	var r := Rect2(gr.position - nav_hl.get_global_position(), gr.size)
	var fr := r.grow(2.0)
	var pulse := 0.82 + 0.18 * sin(t * 5.0)
	nav_hl.draw_rect(r, Color(C_EMBER.r, C_EMBER.g, C_EMBER.b, 0.07))
	nav_hl.draw_rect(fr, Color(C_EMBER.r, C_EMBER.g, C_EMBER.b, pulse), false, 2.0)
	var corn := Color(1.0, 0.88, 0.62, 0.95)
	var leg := 10.0
	for p in [
		[fr.position, Vector2(1, 0), Vector2(0, 1)],
		[Vector2(fr.end.x, fr.position.y), Vector2(-1, 0), Vector2(0, 1)],
		[Vector2(fr.position.x, fr.end.y), Vector2(1, 0), Vector2(0, -1)],
		[fr.end, Vector2(-1, 0), Vector2(0, -1)],
	]:
		var o: Vector2 = p[0]
		nav_hl.draw_line(o, o + p[1] * leg, corn, 2.5)
		nav_hl.draw_line(o, o + p[2] * leg, corn, 2.5)


func _nav_key_dir(k: int) -> Vector2i:
	match k:
		KEY_UP, KEY_W:
			return Vector2i(0, -1)
		KEY_DOWN, KEY_S:
			return Vector2i(0, 1)
		KEY_LEFT, KEY_A:
			return Vector2i(-1, 0)
		KEY_RIGHT, KEY_D:
			return Vector2i(1, 0)
	return Vector2i.ZERO


# --- Input ----------------------------------------------------------------------

func _input(ev: InputEvent) -> void:
	if touch and ev is InputEventScreenTouch:
		_touch_ui(ev)
		return
	if modal == "" or modal == "fade":
		return
	# Hold-to-skip on story cards: tap advances one card, hold skips all.
	if modal == "cards" and Feel.on("hold_skip"):
		var hold_btn := false
		if ev is InputEventKey and not ev.echo:
			var ck: int = ev.physical_keycode
			if ck == KEY_E and ev.pressed:
				get_viewport().set_input_as_handled()
				_advance()
				return
			hold_btn = ck == KEY_SPACE or ck == KEY_ENTER or ck == KEY_KP_ENTER
		elif ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
			hold_btn = true
		if hold_btn:
			get_viewport().set_input_as_handled()
			if ev.pressed:
				skip_held = true
				skip_t = 0.0
			elif skip_held:
				var held_t := skip_t
				skip_held = false
				skip_t = 0.0
				if skip_bar != null:
					skip_bar.queue_redraw()
				if held_t < Feel.HOLD_SKIP_MS / 1000.0:
					_advance()
			return
	# Keyboard navigation inside button modals.
	if Feel.on("menu_nav") and modal in NAV_MODALS and ev is InputEventKey:
		var nk: int = ev.physical_keycode
		if not ev.pressed:
			if nk == nav_key:
				nav_dir = Vector2i.ZERO
				nav_key = 0
			return
		if ev.echo:
			if _nav_key_dir(nk) != Vector2i.ZERO:
				get_viewport().set_input_as_handled()
			return
		if nk == KEY_ESCAPE or (nk == KEY_P and modal == "pause"):
			match modal:
				"pause":
					get_viewport().set_input_as_handled()
					_close_modal()
					return
				"options", "town", "depths":
					get_viewport().set_input_as_handled()
					Sfx.play("ui", -8.0)
					show_title()
					return
				"deeds":
					get_viewport().set_input_as_handled()
					Sfx.play("ui", -8.0)
					show_town()
					return
		var ndir := _nav_key_dir(nk)
		if ndir != Vector2i.ZERO:
			get_viewport().set_input_as_handled()
			_nav_move(ndir)
			nav_dir = ndir
			nav_key = nk
			nav_rep_t = Feel.MENU_REPEAT_DELAY_MS / 1000.0
			return
		if nk == KEY_ENTER or nk == KEY_KP_ENTER or nk == KEY_SPACE or (modal == "title" and nk == KEY_E and nav_idx == 0):
			get_viewport().set_input_as_handled()
			_nav_activate()
			return
	var press := false
	if ev is InputEventKey and ev.pressed and not ev.echo:
		var k: int = ev.physical_keycode
		if modal == "choice" and k >= KEY_1 and k <= KEY_9:
			get_viewport().set_input_as_handled()
			_choose(k - KEY_1)
			return
		if modal == "pause" and (k == KEY_ESCAPE or k == KEY_P):
			get_viewport().set_input_as_handled()
			_close_modal()
			return
		if modal == "options" and k == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			show_title()
			return
		if modal == "codex":
			var turn := 0
			match k:
				KEY_ESCAPE, KEY_P, KEY_BACKSPACE:
					get_viewport().set_input_as_handled()
					close_codex()
					return
				KEY_LEFT, KEY_A, KEY_UP, KEY_W:
					turn = -1
				KEY_RIGHT, KEY_D, KEY_DOWN, KEY_S:
					turn = 1
			if turn != 0:
				get_viewport().set_input_as_handled()
				_codex_turn(codex_page + turn)
				return
		press = k == KEY_SPACE or k == KEY_ENTER or k == KEY_KP_ENTER or k == KEY_E
	elif ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		press = true
	if not press:
		return
	match modal:
		"title":
			if ev is InputEventKey:
				get_viewport().set_input_as_handled()
				Sfx.play("ui_ok")
				main.continue_game()
		"cards", "dialog":
			get_viewport().set_input_as_handled()
			_advance()


# --- Per-frame ------------------------------------------------------------------

## Advances one bar's delayed catch-up trail and returns (trail, wait, cur).
func _step_trail(cur: float, last: float, trail: float, wait: float, dt: float) -> Vector3:
	if not Feel.on("bar_trail"):
		return Vector3(cur, 0.0, cur)
	if cur < last - 0.0005:
		trail = maxf(trail, last)
		wait = Feel.BAR_TRAIL_WAIT_MS / 1000.0
	elif cur > last + 0.0005:
		if cur >= trail:
			trail = cur
			wait = 0.0
		else:
			trail = maxf(trail, cur)
	if wait > 0.0:
		wait = maxf(0.0, wait - dt)
	elif trail > cur:
		var drain_s := maxf(0.01, Feel.BAR_TRAIL_DRAIN_MS / 1000.0)
		trail = maxf(cur, trail - dt / drain_s)
	else:
		trail = cur
	return Vector3(trail, wait, cur)


func _update_trails(dt: float) -> void:
	if game == null:
		return
	var oil_k: float = clampf(game.oil / maxf(game.max_oil, 1.0), 0.0, 1.0)
	if game != _trail_game:
		_trail_game = game
		oil_trail = oil_k
		oil_trail_wait = 0.0
		oil_last_k = oil_k
		boss_trail = 1.0
		boss_trail_wait = 0.0
		boss_last_fr = 1.0
		_boss_trail_id = 0
		nem_trails.clear()
	else:
		var ot := _step_trail(oil_k, oil_last_k, oil_trail, oil_trail_wait, dt)
		oil_trail = ot.x
		oil_trail_wait = ot.y
		oil_last_k = ot.z
	if game.boss_started and not game.boss_dead and is_instance_valid(game.boss) and game.boss.awake:
		var fr: float = clampf(game.boss.hp / maxf(game.boss.max_hp, 1.0), 0.0, 1.0)
		var bid: int = game.boss.get_instance_id()
		if bid != _boss_trail_id:
			_boss_trail_id = bid
			boss_trail = fr
			boss_trail_wait = 0.0
			boss_last_fr = fr
		else:
			var bt := _step_trail(fr, boss_last_fr, boss_trail, boss_trail_wait, dt)
			boss_trail = bt.x
			boss_trail_wait = bt.y
			boss_last_fr = bt.z
	else:
		_boss_trail_id = 0
	var live_nem := 0
	for e in game.enemies:
		if e.dead or not e.nemesis:
			continue
		live_nem += 1
		var nid: int = e.get_instance_id()
		var hp_k: float = clampf(e.hp / maxf(e.max_hp, 1.0), 0.0, 1.0)
		if not nem_trails.has(nid):
			nem_trails[nid] = {"trail": hp_k, "wait": 0.0, "last": hp_k}
		else:
			var nd: Dictionary = nem_trails[nid]
			var nt := _step_trail(hp_k, float(nd["last"]), float(nd["trail"]), float(nd["wait"]), dt)
			nd["trail"] = nt.x
			nd["wait"] = nt.y
			nd["last"] = nt.z
	if nem_trails.size() > live_nem:
		var stale: Array = []
		for nid in nem_trails:
			var obj := instance_from_id(int(nid))
			if obj == null or not is_instance_valid(obj) or bool(obj.get("dead")):
				stale.append(nid)
		for nid in stale:
			nem_trails.erase(nid)


func _process(dt: float) -> void:
	t += dt
	hurt = maxf(0.0, hurt - dt * 2.2)
	var low := 0.0
	var in_game: bool = game != null and modal != "title" and modal != "cards" and modal != "end"
	if in_game and not game.dead and game.hp <= 2:
		low = 0.22 + 0.14 * sin(t * 5.0)
	var red := maxf(hurt, low) if in_game else 0.0
	hurt_wash = maxf(0.0, hurt_wash - dt * 7.0)
	flash_w = maxf(0.0, flash_w - dt * 9.0)
	if flash_scale() <= 0.0:
		hurt_wash = 0.0
		flash_w = 0.0
	var wash := hurt_wash if in_game else 0.0
	vmat.set_shader_parameter("hurt", red)
	vmat.set_shader_parameter("wash", wash)
	# Full-screen layers are only drawn while they have something to show.
	vig.visible = red > 0.01 or wash > 0.01
	flash_rect.color.a = flash_w * 0.2
	flash_rect.visible = flash_w > 0.01 and in_game
	hud_group.visible = in_game

	for e in embers:
		var p: Vector2 = e["p"]
		p.y -= e["v"] * dt
		if p.y < -0.02:
			p = Vector2(randf(), 1.02)
		e["p"] = p
	if bg_c != null:
		bg_c.queue_redraw()
	if blink_lbl != null:
		blink_lbl.modulate.a = 0.75 + 0.25 * sin(t * 3.0) if not typing else 0.0

	# Hold-to-skip progress on story cards.
	if modal == "cards" and Feel.on("hold_skip") and skip_held:
		skip_t += dt
		if skip_bar != null:
			skip_bar.queue_redraw()
		if skip_t >= Feel.HOLD_SKIP_MS / 1000.0:
			skip_held = false
			skip_t = 0.0
			Sfx.play("ui_ok")
			_finish_modal()
	elif skip_t > 0.0:
		skip_t = maxf(0.0, skip_t - dt * 4.0)
		if skip_bar != null:
			skip_bar.queue_redraw()

	# Menu keyboard hold-to-repeat and subtle ember highlight pulse.
	if Feel.on("menu_nav") and modal in NAV_MODALS:
		if nav_dir != Vector2i.ZERO:
			if nav_key != 0 and not Input.is_physical_key_pressed(nav_key):
				nav_dir = Vector2i.ZERO
				nav_key = 0
			else:
				nav_rep_t -= dt
				var rate_s := maxf(0.01, Feel.MENU_REPEAT_RATE_MS / 1000.0)
				while nav_rep_t <= 0.0:
					_nav_move(nav_dir)
					nav_rep_t += rate_s
		if nav_hl != null:
			nav_hl.queue_redraw()

	if not refuse_timers.is_empty():
		var rdone: Array[String] = []
		for rk in refuse_timers:
			var rem: float = float(refuse_timers[rk]) - dt
			if rem <= 0.0:
				rdone.append(rk)
			else:
				refuse_timers[rk] = rem
		for rk in rdone:
			refuse_timers.erase(rk)

	punch_t += dt
	if punch_t < 1.3:
		var ps := 1.0 + 0.7 * exp(-punch_t * 16.0)
		punch_lbl.pivot_offset = punch_lbl.size * 0.5
		punch_lbl.scale = Vector2(ps, ps)
		punch_lbl.modulate.a = clampf(punch_t * 14.0, 0.0, 1.0) * clampf((1.15 - punch_t) * 6.0, 0.0, 1.0)
		punch_lbl.visible = true
	else:
		punch_lbl.visible = false

	if typing and type_lbl != null:
		type_acc += dt * 60.0
		var n := int(type_acc)
		if n >= type_lbl.text.length():
			typing = false
			type_lbl.visible_characters = -1
		else:
			type_lbl.visible_characters = n
			if n - type_last >= 3:
				type_last = n
				Sfx.play("type", -15.0, 0.2)

	if auto and modal != "":
		auto_t += dt
		if auto_t > 0.3:
			auto_t = 0.0
			match modal:
				"cards", "dialog":
					typing = false
					_advance()
				"choice":
					_choose(game.bot_choose(choice_opts) if game != null else 0)

	if pad != null:
		pad.game = game
	if not in_game:
		return
	_update_trails(dt)
	if modal == "" and not sfx_captions.is_empty():
		var ci := sfx_captions.size() - 1
		while ci >= 0:
			sfx_captions[ci]["t"] = float(sfx_captions[ci]["t"]) - dt
			if float(sfx_captions[ci]["t"]) <= 0.0:
				sfx_captions.remove_at(ci)
			ci -= 1
	if OS.has_feature("mobile") and Engine.get_frames_drawn() % 30 == 0:
		_fit_safe_area()
	fps_lbl.visible = main.profile["fps"] and not showcase
	if fps_lbl.visible and Engine.get_frames_drawn() % 15 == 0:
		fps_lbl.text = "%d fps" % roundi(Engine.get_frames_per_second())
	hud_c.queue_redraw()
	float_c.queue_redraw()
	var i := floats.size() - 1
	while i >= 0:
		floats[i]["t"] += dt
		if floats[i]["t"] >= 0.8:
			floats.remove_at(i)
		i -= 1

	# Wren's thoughts and other one-line notices, shown one at a time.
	if sub_t > 0.0:
		sub_t -= dt
		sub_lbl.modulate.a = clampf(minf(sub_t * 2.0, (sub_dur - sub_t) * 4.0), 0.0, 1.0)
	elif say_q.size() > 0 and modal == "":
		var s: Array = say_q.pop_front()
		sub_lbl.text = s[0]
		sub_dur = s[1]
		sub_t = sub_dur
		sub_lbl.add_theme_color_override("font_color", s[2])
	else:
		sub_lbl.modulate.a = 0.0
	# Under a full-screen choice or the death screen, in-world lines only clutter.
	sub_lbl.visible = sub_lbl.modulate.a > 0.0 and modal == ""
	# A lesson only counts down while it can be read.
	if modal == "":
		lesson_t -= dt
	var la := clampf(minf(lesson_t * 1.5, (LESSON_DUR - lesson_t) * 5.0), 0.0, 1.0)
	lesson_box.modulate.a = la
	lesson_box.visible = la > 0.0 and modal == "" and not lesson_quiet and not game.dead

	if card_t > 0.0:
		card_t -= dt
		card_box.modulate.a = clampf(minf(card_t * 0.9, (4.0 - card_t) * 2.0), 0.0, 1.0)
	else:
		card_box.modulate.a = 0.0
	card_box.visible = card_t > 0.0
	hint_t -= dt
	hint_lbl.modulate.a = clampf(hint_t * 0.5, 0.0, 0.9)
	cap_t += dt
	cap_box.modulate.a = clampf(cap_t * 3.0, 0.0, 1.0) if cap_a.text != "" else 0.0
	cap_box.visible = cap_a.text != ""
	depth_lbl.visible = not showcase
	mode_lbl.visible = not showcase and depth_lbl.text != ""
	hint_lbl.visible = not showcase and hint_t > 0.0 and modal == ""
	mini.visible = not showcase
	mini_bg.visible = not showcase

	var p = game.near_prop
	if p != null and modal == "" and not game.dead:
		prompt_lbl.text = ("" if touch else "[E]   ") + game.prompt_for(p)
		var sp: Vector2 = game.screen_pos(p["pos"])
		prompt_lbl.position = sp + Vector2(-180, -78) - hud_group.position
		prompt_lbl.visible = true
	else:
		prompt_lbl.visible = false


func _draw_hud() -> void:
	if game == null:
		return
	var c := hud_c
	var vs := hud_c.size
	_draw_warnings(c, vs)
	# Hearts.
	var hearts := int(ceil(game.max_hp / 2.0))
	for i in hearts:
		var v: int = game.hp - i * 2
		var key := "heart2" if v >= 2 else ("heart1" if v == 1 else "heart0")
		c.draw_texture_rect(Art.tex[key], Rect2(22 + i * 37, 18, 33, 30), false)
	# Oil, then experience, then the dash meter.
	var bx := 24.0
	var by := 58.0
	var oil_k: float = clampf(game.oil / game.max_oil, 0.0, 1.0)
	var bw: float = 150.0 + (game.max_oil - 100.0) * 0.8
	# The light dial: the bar takes the colour of how dark Wren walks, with
	# notches where the tiers change, and names the tier and what it pays.
	const LIGHT_COL := [Color(1.0, 0.6, 0.14), Color(0.9, 0.48, 0.14), Color(0.7, 0.36, 0.22), Color(0.56, 0.32, 0.68)]
	var tier: int = game.light_tier()
	var oil_c: Color = LIGHT_COL[tier]
	if game.oil < game.bolt_cost():
		oil_c = oil_c.darkened(0.45)
	c.draw_rect(Rect2(bx - 2, by - 2, bw + 4, 16), Color(0, 0, 0, 0.65))
	if Feel.on("bar_trail") and oil_trail > oil_k + 0.002:
		c.draw_rect(Rect2(bx, by, bw * oil_trail, 12), Color(0.94, 0.84, 0.60, 0.72))
	c.draw_rect(Rect2(bx, by, bw * oil_k, 12), oil_c)
	c.draw_rect(Rect2(bx, by, bw * oil_k, 4), oil_c.lightened(0.35) * Color(1, 1, 1, 0.8))
	c.draw_rect(Rect2(bx + bw * game.GLOAM_LOW - 1, by, 2, 12), Color(0.6, 0.55, 0.5, 0.45))
	c.draw_rect(Rect2(bx + bw * game.GLOAM_SAFE - 1, by, 2, 12), Color(0.6, 0.55, 0.5, 0.45))
	c.draw_rect(Rect2(bx + bw * game.LIGHT_DIM_AT - 1, by, 2, 12), Color(0.6, 0.55, 0.5, 0.45))
	c.draw_texture_rect(Art.tex["oil"], Rect2(bx + bw + 10, by - 8, 18, 20), false)
	var tier_s: String = Story.LIGHT_TIERS[tier]
	if tier > 0:
		tier_s += "  +%d%% loot" % roundi((game.loot_mult() - 1.0) * 100.0)
	c.draw_string(font, Vector2(bx + bw + 34, by + 11), tier_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, LIGHT_COL[tier].lightened(0.2))
	var xp_k: float = clampf(float(game.xp) / game.xp_next, 0.0, 1.0)
	c.draw_rect(Rect2(bx - 2, by + 20, 154, 9), Color(0, 0, 0, 0.65))
	c.draw_rect(Rect2(bx, by + 22, 150.0 * xp_k, 5), Color(0.55, 0.9, 0.95))
	c.draw_string(font, Vector2(bx + 162, by + 32), "Lv %d" % game.level, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, C_DIM)
	if game.spare_match:
		# The spare match sits beside the hearts until it is spent.
		var mx := 26.0 + hearts * 37.0
		var lit: bool = not game.match_used
		c.draw_rect(Rect2(mx + 5, 26, 4, 20), Color(0.85, 0.7, 0.45) if lit else Color(0.3, 0.26, 0.22))
		c.draw_rect(Rect2(mx + 3, 18, 8, 9), Color(1.0, 0.55, 0.15) if lit else Color(0.18, 0.15, 0.14))
		if lit:
			c.draw_rect(Rect2(mx + 5, 20, 4, 4), Color(1.0, 0.95, 0.6))
	if not touch:
		_draw_bar(c, vs)
	# Minimap marker.
	var pt: Vector2i = game.ptile
	var mp := mini.position + Vector2(pt) * 3.0
	c.draw_rect(Rect2(mp - Vector2(2, 2), Vector2(6, 6)), Color(0, 0, 0, 0.9))
	c.draw_rect(Rect2(mp - Vector2(1, 1), Vector2(4, 4)), Color(1.0, 0.85, 0.4) if int(t * 4.0) % 2 == 0 else Color(1.0, 1.0, 0.9))
	# The Warden's health.
	if game.boss_started and not game.boss_dead and is_instance_valid(game.boss) and game.boss.awake:
		var w := 560.0
		var x0 := (vs.x - w) * 0.5
		var y0 := 84.0
		var fr: float = clampf(game.boss.hp / game.boss.max_hp, 0.0, 1.0)
		c.draw_string(font_b, Vector2(x0, y0 - 9), "MAREN,  THE  HOLLOW  WARDEN", HORIZONTAL_ALIGNMENT_CENTER, w, 30, C_EMBER)
		c.draw_rect(Rect2(x0 - 3, y0 - 3, w + 6, 18), Color(0, 0, 0, 0.75))
		if Feel.on("bar_trail") and boss_trail > fr + 0.002:
			c.draw_rect(Rect2(x0, y0, w * boss_trail, 12), Color(0.92, 0.74, 0.66, 0.78))
		c.draw_rect(Rect2(x0, y0, w * fr, 12), Color(0.85, 0.25, 0.15))
		c.draw_rect(Rect2(x0, y0, w * fr, 4), Color(1.0, 0.55, 0.3))
		for m in [0.33, 0.66]:
			c.draw_rect(Rect2(x0 + w * m - 1, y0, 2, 12), Color(0, 0, 0, 0.8))
	_draw_captions(c, vs)


## Draws optional directional captions for important sounds in the lower-right
## corner, clear of the power bar and minimap.
func _draw_captions(c: Control, vs: Vector2) -> void:
	if sfx_captions.is_empty() or modal != "" or showcase or not Feel.on("sound_captions"):
		return
	var rx := vs.x - 24.0
	var pad_x := 12.0
	var row_h := 28.0
	var gap := 6.0
	var base_y := (mini_bg.position.y + mini_bg.size.y + 16.0) if touch else (vs.y - 96.0)
	for i in sfx_captions.size():
		var item: Dictionary = sfx_captions[i]
		var rem: float = float(item["t"])
		var dur: float = maxf(0.1, float(item["dur"]))
		var a := clampf(minf(rem / 0.45, (dur - rem) / 0.12), 0.0, 1.0)
		var dir_s: String = _caption_dir(item["pos"]) if item["pos"] != Vector2.INF else str(item["dir"])
		var label: String = str(item["text"])
		if dir_s == ">":
			label = label + "  >"
		elif dir_s != "":
			label = dir_s + "  " + label
		var tw := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var w := tw + pad_x * 2.0
		var y := (base_y + i * (row_h + gap)) if touch else (base_y - (sfx_captions.size() - 1 - i) * (row_h + gap) - row_h)
		var r := Rect2(rx - w, y, w, row_h)
		c.draw_rect(r, Color(0.05, 0.04, 0.07, 0.78 * a))
		c.draw_rect(r, Color(0.42, 0.34, 0.25, 0.72 * a), false, 1.0)
		var tx := r.position.x + pad_x
		var ty := r.position.y + row_h * 0.5 + 6.0
		if dir_s != "" and dir_s != ">":
			var dw := font.get_string_size(dir_s + "  ", HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
			c.draw_string(font, Vector2(tx, ty), dir_s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(C_EMBER.r, C_EMBER.g, C_EMBER.b, a))
			c.draw_string(font, Vector2(tx + dw, ty), str(item["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(C_PARCH.r, C_PARCH.g, C_PARCH.b, a))
		elif dir_s == ">":
			var bw_t := font.get_string_size(str(item["text"]) + "  ", HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
			c.draw_string(font, Vector2(tx, ty), str(item["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(C_PARCH.r, C_PARCH.g, C_PARCH.b, a))
			c.draw_string(font, Vector2(tx + bw_t, ty), ">", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(C_EMBER.r, C_EMBER.g, C_EMBER.b, a))
		else:
			c.draw_string(font, Vector2(tx, ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(C_PARCH.r, C_PARCH.g, C_PARCH.b, a))


## The row of powers along the bottom: what you have, what it is bound to,
## and how long until it is ready again.
func _draw_bar(c: Control, vs: Vector2) -> void:
	var slots := [["LMB", "strike"], ["RMB", "bolt"], ["SPACE", "dash"], ["Q", "nova"], ["R", "spark"], ["F", "ward"]]
	var sw := 54.0
	var gap := 10.0
	var total := slots.size() * sw + (slots.size() - 1) * gap
	var sx := (vs.x - total) * 0.5
	var sy := vs.y - sw - 16.0
	for i in slots.size():
		var id: String = slots[i][1]
		var ref_k := 0.0
		if Feel.on("refuse_feedback") and refuse_timers.has(id):
			ref_k = clampf(float(refuse_timers[id]) / maxf(0.001, Feel.REFUSE_SHAKE_MS / 1000.0), 0.0, 1.0)
		var jolt := sin(ref_k * TAU * 2.5) * ref_k * Feel.REFUSE_SHAKE_PX if ref_k > 0.0 else 0.0
		var r := Rect2(sx + i * (sw + gap) + jolt, sy, sw, sw)
		var owned := true
		var cdk := 0.0
		var can_pay := true
		match id:
			"strike":
				pass
			"bolt":
				can_pay = game.oil >= 18.0
			"dash":
				if game.dash_stock <= 0:
					cdk = clampf(game.dash_cd / game.stats["dash_cd"], 0.0, 1.0)
			_:
				owned = game.powers[id]
				cdk = clampf(game.pcd[id] / (Story.POWERS[id]["cd"] * game.stats["cdr"]), 0.0, 1.0)
				can_pay = game.oil >= game.power_cost(id)
		var ready := owned and can_pay and cdk <= 0.0
		c.draw_rect(r, Color(0.05, 0.04, 0.07, 0.82))
		if owned:
			_draw_icon(c, id, r.get_center(), ready)
		else:
			c.draw_rect(Rect2(r.get_center() - Vector2(7, 2), Vector2(14, 12)), Color(0.3, 0.27, 0.25))
			c.draw_arc(r.get_center() + Vector2(0, -3), 6.0, PI, TAU, 10, Color(0.3, 0.27, 0.25), 2.5)
		if cdk > 0.0:
			c.draw_rect(Rect2(r.position.x, r.position.y + sw * (1.0 - cdk), sw, sw * cdk), Color(0, 0, 0, 0.7))
		var border_c := C_EMBER if ready else Color(0.35, 0.28, 0.22)
		if ref_k > 0.0:
			border_c = border_c.lerp(Color(0.86, 0.28, 0.24), ref_k * 0.85)
		c.draw_rect(r, border_c, false, 2.0)
		if id == "dash" and game.stats["dash_n"] > 1:
			for k in game.stats["dash_n"]:
				c.draw_rect(Rect2(r.position.x + 6 + k * 10, r.end.y - 10, 7, 5), Color(0.7, 0.95, 1.0) if k < game.dash_stock else Color(0.2, 0.25, 0.3))
		var key: String = slots[i][0]
		var kw := font.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var kp := Vector2(r.position.x + (sw - kw) * 0.5, sy - 6.0)
		c.draw_string_outline(font, kp, key, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 5, Color(0, 0, 0, 0.85))
		c.draw_string(font, kp, key, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, C_PARCH if owned else C_DIM)


func _draw_icon(c: Control, id: String, o: Vector2, on: bool) -> void:
	var col := Color(1.0, 0.8, 0.45) if on else Color(0.42, 0.37, 0.33)
	match id:
		"strike":
			c.draw_arc(o + Vector2(-7, 8), 22.0, -1.45, 0.1, 14, col, 5.0)
			c.draw_arc(o + Vector2(-7, 8), 15.0, -1.2, -0.2, 10, Color(col.r, col.g, col.b, 0.5), 2.0)
		"bolt":
			c.draw_line(o + Vector2(-16, 14), o + Vector2(2, -1), Color(col.r, col.g, col.b, 0.55), 4.0)
			c.draw_circle(o + Vector2(7, -6), 8.0, col)
			c.draw_circle(o + Vector2(7, -6), 3.5, Color(1, 1, 0.9) if on else col)
		"dash":
			var blue := Color(0.6, 0.92, 1.0) if on else col
			for k in 3:
				var x := -14.0 + k * 11.0
				c.draw_polyline(PackedVector2Array([o + Vector2(x, -12), o + Vector2(x + 10, 0), o + Vector2(x, 12)]),
					Color(blue.r, blue.g, blue.b, 0.4 + 0.3 * k), 3.5)
		"nova":
			c.draw_arc(o, 15.0, 0.0, TAU, 24, col, 3.5)
			c.draw_circle(o, 5.0, Color(1, 1, 0.9) if on else col)
			for k in 8:
				var d := Vector2.from_angle(TAU * k / 8.0)
				c.draw_line(o + d * 18.0, o + d * 24.0, col, 3.0)
		"spark":
			var blue := Color(0.65, 0.88, 1.0) if on else col
			c.draw_polyline(PackedVector2Array([o + Vector2(6, -22), o + Vector2(-8, -2), o + Vector2(3, -2), o + Vector2(-7, 22)]), blue, 4.0)
			c.draw_polyline(PackedVector2Array([o + Vector2(14, -10), o + Vector2(8, 2), o + Vector2(15, 2), o + Vector2(9, 14)]),
				Color(blue.r, blue.g, blue.b, 0.6), 2.0)
		"snuff":
			# A lamp with a hood over it; open when the lamp is covered.
			var lit: bool = game != null and not game.snuffed
			c.draw_rect(Rect2(o + Vector2(-9, -8), Vector2(18, 20)), Color(col.r, col.g, col.b, 0.35), false, 2.5)
			c.draw_circle(o + Vector2(0, 2), 5.0, Color(1, 0.85, 0.5) if lit else Color(0.25, 0.25, 0.32))
			c.draw_line(o + Vector2(-15, -12), o + Vector2(15, -12), col, 4.0)
			c.draw_line(o + Vector2(0, -18), o + Vector2(0, -12), col, 3.0)
		"flask":
			c.draw_circle(o + Vector2(0, 5), 11.0, col)
			c.draw_rect(Rect2(o + Vector2(-4, -15), Vector2(8, 10)), col)
			c.draw_circle(o + Vector2(-3, 3), 3.0, Color(1, 1, 0.9, 0.7) if on else Color(0, 0, 0, 0.3))
		"ward":
			c.draw_arc(o, 19.0, 0.0, TAU, 28, col, 3.0)
			c.draw_polyline(PackedVector2Array([o + Vector2(0, -11), o + Vector2(11, 0), o + Vector2(0, 11), o + Vector2(-11, 0),
				o + Vector2(0, -11)]), col, 2.5)
			c.draw_circle(o, 3.0, Color(1, 1, 0.9) if on else col)


## A foe winding up out of sight (off the screen, or lost in the dark) gets a
## red chevron at the edge of the screen, pointing at it: no blow should come
## from nowhere.
func _draw_warnings(c: Control, vs: Vector2) -> void:
	if game.dead or blocking():
		return
	var mid := vs * 0.5
	var pulse := 0.6 + 0.4 * sin(t * 18.0)
	for e in game.enemies:
		if e.dead or not e.awake:
			continue
		var tele: bool = e.state == "wind" or e.state == "cast" or e.state == "fuse" or e.state.ends_with("_w") \
			or e.state == "charge" or e.state == "lunge"
		if not tele:
			continue
		var sp: Vector2 = game.screen_pos(e.position) - hud_group.position
		var on_screen := Rect2(Vector2(40, 40), vs - Vector2(80, 80)).has_point(sp)
		if on_screen and e.visible:
			continue
		if (e.position - game.ppos).length() > 260.0:
			continue
		var d := (sp - mid).normalized() if sp != mid else Vector2.UP
		# Where the line from the centre toward it leaves the screen.
		var k := minf((mid.x - 44.0) / maxf(absf(d.x), 0.001), (mid.y - 44.0) / maxf(absf(d.y), 0.001))
		var at := mid + d * k
		if on_screen:
			at = sp
		var side := d.orthogonal()
		var col := Color(1.0, 0.25, 0.2, 0.9 * pulse)
		c.draw_colored_polygon(PackedVector2Array([at + d * 16.0, at - d * 6.0 + side * 13.0, at - d * 6.0 - side * 13.0]), col)
		c.draw_colored_polygon(PackedVector2Array([at - d * 4.0, at - d * 20.0 + side * 13.0, at - d * 20.0 - side * 13.0]),
			Color(col.r, col.g, col.b, col.a * 0.5))


## Over the world: the nemesis's name above its head, and, with the lamp
## snuffed, the eyes of whatever is moving out in the dark.
func _draw_marks() -> void:
	if game.dead or blocking():
		return
	for e in game.enemies:
		if e.dead:
			continue
		var d: float = (e.position - game.ppos).length()
		if e.nemesis and e.visible and d < 260.0:
			var s: String = e.nem["name"]
			var sp: Vector2 = game.screen_pos(e.position + Vector2(0, -e.cy * 2.0 - 6.0)) - hud_group.position
			var w := font_b.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			var at := sp - Vector2(w * 0.5, 0)
			float_c.draw_string_outline(font_b, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, 5, Color(0, 0, 0, 0.9))
			float_c.draw_string(font_b, at, s, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(1.0, 0.45, 0.35))
			var bw := 60.0
			var hp_k: float = clampf(e.hp / e.max_hp, 0.0, 1.0)
			float_c.draw_rect(Rect2(sp + Vector2(-bw * 0.5, 6), Vector2(bw, 5)), Color(0, 0, 0, 0.7))
			var nid: int = e.get_instance_id()
			if Feel.on("bar_trail") and nem_trails.has(nid):
				var nt: float = float(nem_trails[nid]["trail"])
				if nt > hp_k + 0.002:
					float_c.draw_rect(Rect2(sp + Vector2(-bw * 0.5, 6), Vector2(bw * nt, 5)), Color(0.92, 0.74, 0.66, 0.8))
			float_c.draw_rect(Rect2(sp + Vector2(-bw * 0.5, 6), Vector2(bw * hp_k, 5)), Color(1.0, 0.35, 0.25))
		if game.snuffed and not e.visible and d < 170.0 and (e.awake or d < 90.0) and e.kind != "slime" and e.kind != "slimelet":
			var ep: Vector2 = game.screen_pos(e.center() + Vector2(0, -2)) - hud_group.position
			var blink := 1.0 if fmod(t * 0.7 + e.seed_f, 3.0) > 0.12 else 0.0
			var a := (1.0 - d / 170.0) * 0.9 * blink
			var col := Color(1.0, 0.25, 0.2, a) if e.kind != "gloam" else Color(0.7, 0.45, 1.0, a)
			var gap := 4.0 if e.kind != "brute" else 6.0
			float_c.draw_circle(ep + Vector2(-gap, 0), 2.2, col)
			float_c.draw_circle(ep + Vector2(gap, 0), 2.2, col)
			float_c.draw_circle(ep, 9.0, Color(col.r, col.g, col.b, a * 0.12))


## A deed done: a line in ember, and the embers it pays.
func deed(f: Dictionary) -> void:
	var r := int(f["reward"])
	say("Deed done: %s%s" % [f["name"], ("   (+%d embers)" % r) if r > 0 else ""], 4.0, C_EMBER)
	Sfx.play("chime", -4.0)


func _draw_floats() -> void:
	if game == null:
		return
	_draw_marks()
	for f in floats:
		var k: float = f["t"] / 0.8
		var sp: Vector2 = game.screen_pos(f["w"]) - hud_group.position + Vector2(0, -36.0 * k)
		var c: Color = f["c"]
		c.a = 1.0 - k * k
		var s: String = f["s"]
		var w := font_b.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		var pos := sp - Vector2(w * 0.5, 0)
		float_c.draw_string_outline(font_b, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, 5, Color(0, 0, 0, c.a))
		float_c.draw_string(font_b, pos, s, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, c)
