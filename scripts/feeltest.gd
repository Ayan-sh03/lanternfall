extends RefCounted
## Deterministic checks for Lanternfall's game-feel systems: unified action
## buffering, fixed-step parity across frame rates, SOCD newest-direction-wins,
## movement shaping and surface feel, doorway corner correction, rate-limited
## refusal feedback, fair-fight rules, audio feel, flash safety, and atomic saves.
## Run with:  godot --headless --path . -- --autotest --feel [--savetag=<name>]

const Feel = preload("res://scripts/feel.gd")

## Keeps the runner alive across awaits until the suite exits.
static var _active = null

var main
var at
var sfx
var fails := 0


## Entry point invoked by autotest.gd when --feel is passed.
static func run(auto) -> void:
	var runner = new()
	_active = runner
	await runner._run(auto.main, auto)
	_active = null


func fcheck(ok: bool, label: String) -> void:
	print("FEEL %s %s" % ["ok  " if ok else "FAIL", label])
	if not ok:
		fails += 1


func _run(m, auto) -> void:
	main = m
	at = auto
	var tree: SceneTree = at.get_tree()
	sfx = tree.root.get_node("Sfx")

	var saved_enabled: Dictionary = Feel.enabled.duplicate(true)
	var saved_profile: Dictionary = main.profile.duplicate(true)
	var saved_muted: bool = sfx.muted
	var saved_slot: int = main.slot

	# Let Sfx's background synthesis thread finish before testing refuse and audio cues.
	var wait_end := Time.get_ticks_msec() + 2500
	while not sfx.sounds.has("refuse") and Time.get_ticks_msec() < wait_end:
		await tree.process_frame

	main.slot = 9
	main.delete_save(9)
	main.profile["resolve"] = false
	main.hud._close_modal()
	main.hud.auto = false
	main.new_game(1)
	await tree.process_frame
	await tree.process_frame

	var g = main.game
	# Drive simulation ticks manually so frame deltas are completely deterministic.
	g.set_process(false)
	g.bot = true
	g.bot_manual = true
	g.god = false
	g.teach_done = true
	g.xp_next = 999999
	g.intro_t = 0.0
	g.cam_zoom = 3.0
	g.cam.zoom = Vector2(3.0, 3.0)
	g.hud.hint_t = 0.0
	g.hud.card_t = 0.0
	_clear_enemies(g)
	g.surf.clear()

	# Save the real floor tiles and carve a spacious open room for deterministic movement tests.
	var saved_tiles: PackedByteArray = g.tiles.duplicate()
	var cx: int = clampi(g.W / 2, 7, g.W - 8)
	var cy: int = clampi(g.H / 2, 7, g.H - 8)
	var origin: Vector2 = g.tile_center(Vector2i(cx, cy))
	_carve_open_room(g, cx, cy, 6)
	_reset_wren(g, origin)

	_test_action_buffer(g, origin)
	_test_framerate_parity(g, origin)
	_test_socd(g)
	_test_move_shaping(g, origin)
	_test_corner_correction(g, cx, cy)
	_test_refusal_feedback(g, origin)
	_test_fair_fights(g, cx, cy, origin)
	_test_audio_access_save()

	# Restore floor tiles, feature switches, profile, audio state, and remove slot 9.
	g.tiles = saved_tiles
	for k in saved_enabled:
		Feel.enabled[k] = saved_enabled[k]
	main.profile = saved_profile
	main.apply_options()
	sfx.muted = saved_muted
	for p in sfx.pool:
		(p as AudioStreamPlayer).stop()
	main.delete_save(9)
	main.slot = saved_slot

	print("FEEL %s" % ("PASS" if fails == 0 else "FAIL %d" % fails))
	tree.quit(1 if fails > 0 else 0)


# --- Helpers --------------------------------------------------------------------

func _carve_open_room(g, cx: int, cy: int, rad: int) -> void:
	for y in range(cy - rad, cy + rad + 1):
		for x in range(cx - rad, cx + rad + 1):
			g.tiles[y * g.W + x] = 1


func _clear_enemies(g) -> void:
	for e in g.enemies:
		if is_instance_valid(e):
			e.dead = true
			e.visible = false
			e.queue_free()
	g.enemies.clear()
	_clear_shots(g)


func _clear_shots(g) -> void:
	for s in g.shots:
		if is_instance_valid(s["node"]):
			s["node"].queue_free()
	g.shots.clear()


func _reset_wren(g, pos: Vector2) -> void:
	g.dead = false
	g.death_t = 0.0
	g.death_shown = false
	g.hp = g.max_hp
	g.oil = g.max_oil
	g.invuln = 0.0
	g.hitstop = 0.0
	g.stop_debt = 0.0
	g.slow_t = 0.0
	g.input_lock = 0.0
	g.atk_cd = 0.0
	g.bolt_cd = 0.0
	g.flask_cd = 0.0
	g.dash_t = 0.0
	g.dash_cd = 0.0
	g.dash_stock = g.stats["dash_n"]
	g.combo = 0
	g.combo_t = 0.0
	g.swing_t = -1.0
	g.pvel = Vector2.ZERO
	g.pknock = Vector2.ZERO
	g.bot_mv = Vector2.ZERO
	g.bot_atk = false
	g.bot_bolt = false
	g.aim = Vector2.RIGHT
	g.last_mv = Vector2.ZERO
	g.snuffed = false
	g.snuff_t = 0.0
	g.snuff_k = 0.0
	g.gloam_t = 0.0
	g.cine_t = 0.0
	g.cine_has_pos = false
	g.cam_script = false
	g.pspr.modulate = Color.WHITE
	g.light_k = 1.0
	g._sim_acc = 0.0
	g._was_blocking = false
	g._refuse_cd = 0.0
	g.clear_buffers()
	g._clear_socd()
	g.surf.clear()
	g.teleport(pos)
	g.ptile = Vector2i(int(pos.x / g.TS), int(pos.y / g.TS))
	g._update_fov()
	g._update_flow()
	g.cam.position = pos
	g.cam.zoom = Vector2(3.0, 3.0)
	g.cam.offset = Vector2.ZERO
	if g.view != null:
		g.view.sync()


func _step_n(g, n: int, dt: float = 1.0 / 60.0) -> void:
	for i in n:
		g.step_frame(dt)


# --- 1. Unified action buffer timing --------------------------------------------

func _test_action_buffer(g, origin: Vector2) -> void:
	_reset_wren(g, origin)
	var dt := 1.0 / 60.0

	# Just inside the buffer window: queued strike fires as soon as recovery finishes.
	g.atk_cd = (Feel.ACTION_BUFFER_MS - 30.0) / 1000.0
	g.queue_action("atk")
	var queued: bool = g.buf_act == "atk" and g.buf_t > 0.0
	_step_n(g, 15, dt)
	fcheck(queued and g.combo == 1 and g.buf_act == "",
		"buffer: attack queued inside window fires on recovery (combo=%d)" % g.combo)

	# Dash queued just inside its window also fires once stock refills.
	_reset_wren(g, origin)
	g.dash_stock = 0
	g.dash_cd = (Feel.DASH_BUFFER_MS - 30.0) / 1000.0
	g.queue_action("dash")
	_step_n(g, 11, dt)
	fcheck(g.dash_t > 0.0 and g.buf_act == "",
		"buffer: dash queued inside window fires on refill (dash_t=%.3f)" % g.dash_t)

	# Just outside the buffer window: buffer expires before recovery ends and does not fire.
	_reset_wren(g, origin)
	g.atk_cd = (Feel.ACTION_BUFFER_MS + 50.0) / 1000.0
	g.queue_action("atk")
	_step_n(g, 20, dt)
	fcheck(g.combo == 0 and g.buf_act == "",
		"buffer: attack queued outside window expires without firing (combo=%d)" % g.combo)

	# Cleared on death.
	_reset_wren(g, origin)
	g.hp = 1
	g.spare_match = false
	g.match_used = true
	g.atk_cd = 0.12
	g.queue_action("atk")
	var had_before_death: bool = g.buf_act == "atk"
	g.hurt_player(2, origin + Vector2(10.0, 0.0), 60.0, "husk")
	fcheck(had_before_death and g.dead and g.buf_act == "" and g.buf_t == 0.0,
		"buffer: cleared on death (dead=%s, buf_act='%s')" % [str(g.dead), g.buf_act])

	# Cleared when entering pause/modal.
	_reset_wren(g, origin)
	g.atk_cd = 0.12
	g.queue_action("atk")
	var had_before_pause: bool = g.buf_act == "atk"
	main.hud.show_pause()
	g.step_frame(dt)
	var cleared_on_pause: bool = g.buf_act == "" and g.buf_t == 0.0
	main.hud._close_modal()
	g.input_lock = 0.0
	g.step_frame(dt)
	fcheck(had_before_pause and cleared_on_pause,
		"buffer: cleared when pause modal opens")

	# Fires cleanly when button is already released (no held input, only unified buffer).
	_reset_wren(g, origin)
	g.atk_cd = 0.10
	g.bot_atk = false
	g.atk_buf = 0.0
	g.queue_action("atk")
	_step_n(g, 10, dt)
	fcheck(g.combo == 1 and g.buf_act == "",
		"buffer: queued action fires with button already released (combo=%d)" % g.combo)


# --- 2. Frame-rate parity at 30, 60, and 144 fps --------------------------------

func _test_framerate_parity(g, origin: Vector2) -> void:
	# 0.5 s divides evenly into 30 sim steps at 30 fps (15 f), 60 fps (30 f), and 144 fps (72 f).
	var rates := [
		{"fps": 30, "dt": 1.0 / 30.0, "frames": 15, "accel_f": 1},
		{"fps": 60, "dt": 1.0 / 60.0, "frames": 30, "accel_f": 2},
		{"fps": 144, "dt": 1.0 / 144.0, "frames": 72, "accel_f": 5},
	]
	var dash_dists: Array[float] = []
	var walk_vels: Array[float] = []
	var walk_dists: Array[float] = []
	var kb_dists: Array[float] = []

	for r in rates:
		var dt: float = r["dt"]
		var n: int = r["frames"]

		# Dash distance over 0.5 s.
		_reset_wren(g, origin)
		g.stats["dash_len"] = 1.0
		g.last_mv = Vector2.RIGHT
		g.aim = Vector2.RIGHT
		g.try_dash()
		_step_n(g, n, dt)
		dash_dists.append(g.ppos.x - origin.x)

		# Walk acceleration velocity mid-ramp (~33 ms, 2 fixed steps) and full 0.5 s distance.
		_reset_wren(g, origin)
		g.bot_mv = Vector2.RIGHT
		_step_n(g, int(r["accel_f"]), dt)
		walk_vels.append(g.pvel.x)
		_step_n(g, n - int(r["accel_f"]), dt)
		walk_dists.append(g.ppos.x - origin.x)

		# Knockback displacement over 0.5 s.
		_reset_wren(g, origin)
		g.pknock = Vector2(200.0, 0.0)
		_step_n(g, n, dt)
		kb_dists.append(g.ppos.x - origin.x)

	var dash_spread := _spread(dash_dists)
	var vel_spread := _spread(walk_vels)
	var walk_spread := _spread(walk_dists)
	var kb_spread := _spread(kb_dists)
	fcheck(dash_dists[1] > 40.0 and dash_spread < 1.0,
		"parity: dash distance 30/60/144 fps = %.2f / %.2f / %.2f px (spread %.3f)" % [
			dash_dists[0], dash_dists[1], dash_dists[2], dash_spread])
	fcheck(walk_vels[1] > 10.0 and walk_vels[1] < g.stats["speed"] - 1.0 and vel_spread < 1.0 and walk_spread < 1.0,
		"parity: walk accel vel = %.2f / %.2f / %.2f px/s, dist = %.2f / %.2f / %.2f px" % [
			walk_vels[0], walk_vels[1], walk_vels[2], walk_dists[0], walk_dists[1], walk_dists[2]])
	fcheck(kb_dists[1] > 20.0 and kb_spread < 1.0,
		"parity: knockback disp 30/60/144 fps = %.2f / %.2f / %.2f px (spread %.3f)" % [
			kb_dists[0], kb_dists[1], kb_dists[2], kb_spread])


func _spread(vals: Array[float]) -> float:
	var lo := vals[0]
	var hi := vals[0]
	for v in vals:
		lo = minf(lo, v)
		hi = maxf(hi, v)
	return hi - lo


# --- 3. Newest-direction-wins (SOCD) --------------------------------------------

func _test_socd(g) -> void:
	g._clear_socd()
	g.socd_event(KEY_A, true)
	var h1: float = g.move_intent().x
	g.socd_event(KEY_D, true)
	var h2: float = g.move_intent().x
	g.socd_event(KEY_D, false)
	var h3: float = g.move_intent().x
	g.socd_event(KEY_A, false)
	var h4: float = g.move_intent().x
	fcheck(h1 < 0.0 and h2 > 0.0 and h3 < 0.0 and h4 == 0.0,
		"socd: horizontal A->AD->A->none gives %.0f / %.0f / %.0f / %.0f" % [h1, h2, h3, h4])

	g._clear_socd()
	g.socd_event(KEY_W, true)
	var v1: float = g.move_intent().y
	g.socd_event(KEY_S, true)
	var v2: float = g.move_intent().y
	g.socd_event(KEY_S, false)
	var v3: float = g.move_intent().y
	g.socd_event(KEY_W, false)
	var v4: float = g.move_intent().y
	fcheck(v1 < 0.0 and v2 > 0.0 and v3 < 0.0 and v4 == 0.0,
		"socd: vertical W->WS->W->none gives %.0f / %.0f / %.0f / %.0f" % [v1, v2, v3, v4])

	# Switching socd_newest off reverts to opposing-key cancellation.
	Feel.enabled["socd_newest"] = false
	g._clear_socd()
	g.socd_event(KEY_A, true)
	g.socd_event(KEY_D, true)
	var cancel_x: float = g.move_intent().x
	g._clear_socd()
	Feel.enabled["socd_newest"] = true
	fcheck(cancel_x == 0.0,
		"socd: Feel.enabled['socd_newest']=false reverts to cancellation (x=%.1f)" % cancel_x)


# --- 4. Quick start / quicker stop / fastest turn + surfaces + toggles ----------

func _measure_rates(g, origin: Vector2) -> Dictionary:
	var dt := 1.0 / 60.0
	var spd: float = g.stats["speed"]

	# Start: one step from rest toward +X.
	_reset_wren(g, origin)
	g.bot_mv = Vector2.RIGHT
	g.step_frame(dt)
	var start_rate: float = g.pvel.x

	# Stop: one step from +spd toward zero.
	_reset_wren(g, origin)
	g.pvel = Vector2(spd, 0.0)
	g.bot_mv = Vector2.ZERO
	g.step_frame(dt)
	var stop_rate: float = spd - g.pvel.x

	# Turn: one step from +spd toward -X.
	_reset_wren(g, origin)
	g.pvel = Vector2(spd, 0.0)
	g.bot_mv = Vector2.LEFT
	g.step_frame(dt)
	var turn_rate: float = spd - g.pvel.x

	return {"start": start_rate, "stop": stop_rate, "turn": turn_rate}


func _test_move_shaping(g, origin: Vector2) -> void:
	var shaped := _measure_rates(g, origin)
	fcheck(shaped["turn"] > shaped["stop"] and shaped["stop"] > shaped["start"] and shaped["start"] > 0.0,
		"shaping: turn (%.2f) > stop (%.2f) > start (%.2f) px/s per tick" % [
			shaped["turn"], shaped["stop"], shaped["start"]])

	# Surface accel/decel multipliers on bare stone, oil, web, and water.
	_reset_wren(g, origin)
	var stone_ok: bool = is_equal_approx(g.surf.player_accel_mult(), 1.0) \
		and is_equal_approx(g.surf.player_decel_mult(), 1.0)
	g.surf.add("oil", origin, 24.0)
	var oil_ok: bool = is_equal_approx(g.surf.player_accel_mult(), Feel.SURFACE_OIL_ACCEL_K) \
		and is_equal_approx(g.surf.player_decel_mult(), Feel.SURFACE_OIL_DECEL_K)
	# Confirm oil actually slows stopping in movement.
	g.pvel = Vector2(g.stats["speed"], 0.0)
	g.bot_mv = Vector2.ZERO
	g.step_frame(1.0 / 60.0)
	var oil_stop: float = g.stats["speed"] - g.pvel.x
	g.surf.clear()
	g.surf.add("web", origin, 24.0)
	var web_ok: bool = is_equal_approx(g.surf.player_accel_mult(), Feel.SURFACE_WEB_ACCEL_K) \
		and is_equal_approx(g.surf.player_decel_mult(), Feel.SURFACE_WEB_DECEL_K)
	g.surf.clear()
	g.surf.add("water", origin, 24.0)
	var water_ok: bool = is_equal_approx(g.surf.player_accel_mult(), Feel.SURFACE_WATER_ACCEL_K) \
		and is_equal_approx(g.surf.player_decel_mult(), Feel.SURFACE_WATER_DECEL_K)
	fcheck(stone_ok and oil_ok and web_ok and water_ok and oil_stop < shaped["stop"],
		"shaping: surface multipliers match oil/web/water and oil slides (stop %.2f < %.2f)" % [
			oil_stop, shaped["stop"]])

	# Toggling Feel.enabled off reverts cleanly to baseline rates, then restores to true.
	Feel.enabled["surface_feel"] = false
	var surf_off_ok: bool = is_equal_approx(g.surf.player_accel_mult(), 1.0) \
		and is_equal_approx(g.surf.player_decel_mult(), 1.0)
	g.surf.clear()
	Feel.enabled["move_shaping"] = false
	var base := _measure_rates(g, origin)
	var expected_base: float = 1900.0 / 60.0
	var base_ok: bool = absf(base["start"] - expected_base) < 0.05 \
		and absf(base["stop"] - expected_base) < 0.05 \
		and absf(base["turn"] - expected_base) < 0.05
	Feel.enabled["surface_feel"] = true
	Feel.enabled["move_shaping"] = true
	fcheck(surf_off_ok and base_ok,
		"shaping: Feel.enabled toggles revert cleanly (base %.2f / %.2f / %.2f)" % [
			base["start"], base["stop"], base["turn"]])


# --- 5. Doorway & dash corner correction ----------------------------------------

func _test_corner_correction(g, cx: int, cy: int) -> void:
	var prev_tiles: PackedByteArray = g.tiles.duplicate()
	_carve_open_room(g, cx, cy, 4)

	# Single 16 px wall tile at (cx + 1, cy); bottom lip is at y_lip = (cy + 1) * 16.
	var wx: int = cx + 1
	g.tiles[cy * g.W + wx] = 0
	var wall_left: float = float(wx * g.TS)
	var y_lip: float = float((cy + 1) * g.TS)

	# Walk clipping the bottom corner by 3 px (top edge y - 4 = y_lip - 3).
	var pos := Vector2(wall_left - 4.5, y_lip + 1.0)
	var start_clear: bool = not g._box_blocked(pos.x, pos.y, 4.0)
	for i in 15:
		pos = g.move_player_body(pos, Vector2(80.0 / 60.0, 0.0), 4.0, Vector2.RIGHT, Feel.CORNER_NUDGE_PX)
	fcheck(start_clear and pos.x > wall_left + 4.0 and not g._box_blocked(pos.x, pos.y, 4.0),
		"corner: 3 px doorway clip slides cleanly around lip (x=%.1f > %.1f, y=%.1f)" % [
			pos.x, wall_left + 4.0, pos.y])

	# Dash clipping the corner by 4 px (within CORNER_NUDGE_DASH_PX = 5 px).
	var dpos := Vector2(wall_left - 4.5, y_lip)
	for i in 6:
		dpos = g.move_player_body(dpos, Vector2(330.0 / 60.0, 0.0), 4.0, Vector2.RIGHT, Feel.CORNER_NUDGE_DASH_PX)
	fcheck(dpos.x > wall_left + 8.0 and not g._box_blocked(dpos.x, dpos.y, 4.0),
		"corner: 4 px dash clip slides around lip (x=%.1f > %.1f, y=%.1f)" % [
			dpos.x, wall_left + 8.0, dpos.y])

	# Corner nudge switch off: 3 px clip stops dead without lateral slide.
	Feel.enabled["corner_nudge"] = false
	var off_start := Vector2(wall_left - 4.5, y_lip + 1.0)
	var off_pos := off_start
	for i in 10:
		off_pos = g.move_player_body(off_pos, Vector2(80.0 / 60.0, 0.0), 4.0, Vector2.RIGHT, Feel.CORNER_NUDGE_PX)
	Feel.enabled["corner_nudge"] = true
	fcheck(off_pos.x <= wall_left - 4.0 and absf(off_pos.y - off_start.y) == 0.0,
		"corner: Feel.enabled['corner_nudge']=false stops on lip (dx=%.2f, dy=%.2f)" % [
			off_pos.x - off_start.x, off_pos.y - off_start.y])

	# Flat 3-tile vertical wall: centered Wren must not shift sideways or penetrate.
	g.tiles[(cy - 1) * g.W + wx] = 0
	g.tiles[(cy + 1) * g.W + wx] = 0
	var flat_start := Vector2(wall_left - 4.5, float(cy * g.TS) + 8.0)
	var flat_pos := flat_start
	for i in 10:
		flat_pos = g.move_player_body(flat_pos, Vector2(4.0, 0.0), 4.0, Vector2.RIGHT, Feel.CORNER_NUDGE_PX)
	fcheck(absf(flat_pos.y - flat_start.y) == 0.0 and flat_pos.x <= wall_left - 4.0 and not g._box_blocked(flat_pos.x, flat_pos.y, 4.0),
		"corner: flat wall has zero perpendicular drift and no penetration (x=%.2f, dy=%.2f)" % [
			flat_pos.x, flat_pos.y - flat_start.y])

	g.tiles = prev_tiles


# --- 6. Never eat an input (rate-limited refusal feedback) ----------------------

func _test_refusal_feedback(g, origin: Vector2) -> void:
	_reset_wren(g, origin)
	var hud = main.hud
	var dt := 1.0 / 60.0

	# Bolt with empty oil triggers refusal.
	g.oil = 0.0
	var h0: int = g.refuse_hits
	var c0: int = hud.refuse_count
	g.queue_action("bolt")
	fcheck(g.refuse_hits == h0 + 1 and hud.refuse_count == c0 + 1 and hud.last_refuse_id == "bolt",
		"refuse: bolt at 0 oil triggers refusal (hits %d->%d, hud %d->%d)" % [
			h0, g.refuse_hits, c0, hud.refuse_count])

	# Wait out REFUSE_COOLDOWN_MS, then dash with no stock and long cooldown.
	_step_n(g, 12, dt)
	g.dash_stock = 0
	g.dash_cd = 0.8
	var h1: int = g.refuse_hits
	var c1: int = hud.refuse_count
	g.queue_action("dash")
	fcheck(g.refuse_hits == h1 + 1 and hud.refuse_count == c1 + 1 and hud.last_refuse_id == "dash",
		"refuse: dash on cooldown triggers refusal (hits %d->%d, hud %d->%d)" % [
			h1, g.refuse_hits, c1, hud.refuse_count])

	# Wait out cooldown, then owned power on cooldown.
	_step_n(g, 12, dt)
	var had_nova: bool = g.powers["nova"]
	g.powers["nova"] = true
	g.pcd["nova"] = 2.0
	g.oil = g.max_oil
	var h2: int = g.refuse_hits
	var c2: int = hud.refuse_count
	g.queue_action("nova")
	fcheck(g.refuse_hits == h2 + 1 and hud.refuse_count == c2 + 1 and hud.last_refuse_id == "nova",
		"refuse: power on cooldown triggers refusal (hits %d->%d, hud %d->%d)" % [
			h2, g.refuse_hits, c2, hud.refuse_count])

	# Spamming within REFUSE_COOLDOWN_MS is rate-limited to 1, then fires again after cooldown.
	_step_n(g, 12, dt)
	g.oil = 0.0
	var h3: int = g.refuse_hits
	var c3: int = hud.refuse_count
	for i in 5:
		g.oil = 0.0
		g.queue_action("bolt")
		if i < 3:
			g.step_frame(dt)
	var limited_ok: bool = g.refuse_hits == h3 + 1 and hud.refuse_count == c3 + 1
	_step_n(g, 12, dt)
	g.oil = 0.0
	g.queue_action("bolt")
	var resumed_ok: bool = g.refuse_hits == h3 + 2 and hud.refuse_count == c3 + 2
	fcheck(limited_ok and resumed_ok,
		"refuse: spam inside cooldown rate-limited to 1, resumes after cooldown (delta=%d)" % (g.refuse_hits - h3))

	g.powers["nova"] = had_nova
	g.pcd["nova"] = 0.0
	_reset_wren(g, origin)


# --- 7. Fair fights -------------------------------------------------------------

func _test_fair_fights(g, cx: int, cy: int, origin: Vector2) -> void:
	_clear_enemies(g)
	_carve_open_room(g, cx, cy, 6)
	_reset_wren(g, origin)
	g.god = true
	g.cam_script = true
	var dt := 1.0 / 60.0

	# 7a. 5 awake Husks around Wren respect MELEE_TOKENS_N at full HP and reduce at hp <= 2.
	var husks: Array = []
	for i in 5:
		var ang := TAU * float(i) / 5.0
		var e = g.spawn_enemy("husk", origin + Vector2.from_angle(ang) * 18.0, 0)
		e.hp = 999.0
		e.max_hp = 999.0
		e.awake = true
		e.has_los = true
		e.think = 0.0
		husks.append(e)
	g.hp = g.max_hp
	var max_melee := 0
	for step_i in 90:
		g.step_frame(dt)
		var cur := 0
		for e in husks:
			if e.state == "wind" or e.state == "lunge" or e.state == "charge":
				cur += 1
		max_melee = maxi(max_melee, cur)
	fcheck(max_melee >= 1 and max_melee <= Feel.MELEE_TOKENS_N,
		"fair: 5 husks cap simultaneous melee attackers at %d (limit %d)" % [max_melee, Feel.MELEE_TOKENS_N])

	# Low HP (hp <= 2) reduces melee token allowance.
	for i in husks.size():
		var e = husks[i]
		var ang := TAU * float(i) / 5.0
		e.position = origin + Vector2.from_angle(ang) * 18.0
		e.state = "chase"
		e.st = 0.0
		e.has_los = true
	g.hp = 2
	var low_melee_cap := maxi(1, Feel.MELEE_TOKENS_N - Feel.LOW_HP_TOKEN_REDUCE_N)
	var max_melee_low := 0
	for step_i in 90:
		g.step_frame(dt)
		var cur := 0
		for e in husks:
			if e.state == "wind" or e.state == "lunge" or e.state == "charge":
				cur += 1
		max_melee_low = maxi(max_melee_low, cur)
	fcheck(max_melee_low >= 1 and max_melee_low <= low_melee_cap,
		"fair: low-HP melee cap holds at %d (limit %d)" % [max_melee_low, low_melee_cap])
	_clear_enemies(g)

	# 7b. 5 awake Cantors respect RANGED_TOKENS_N at full HP and reduce at hp <= 2.
	_reset_wren(g, origin)
	g.god = true
	g.cam_script = true
	var cantors: Array = []
	for i in 5:
		var ang := TAU * float(i) / 5.0
		var e = g.spawn_enemy("cantor", origin + Vector2.from_angle(ang) * 72.0, 0)
		e.hp = 999.0
		e.max_hp = 999.0
		e.awake = true
		e.has_los = true
		e.cd = 0.0
		e.on_screen_t = 1.0
		e.shots_fired = 1
		cantors.append(e)
	g.view.sync()
	g.hp = g.max_hp
	var max_ranged := 0
	for step_i in 60:
		g.step_frame(dt)
		var cur := 0
		for e in cantors:
			if e.state == "cast":
				cur += 1
		max_ranged = maxi(max_ranged, cur)
	fcheck(max_ranged >= 1 and max_ranged <= Feel.RANGED_TOKENS_N,
		"fair: 5 cantors cap simultaneous casts at %d (limit %d)" % [max_ranged, Feel.RANGED_TOKENS_N])

	for i in cantors.size():
		var e = cantors[i]
		var ang := TAU * float(i) / 5.0
		e.position = origin + Vector2.from_angle(ang) * 72.0
		e.state = "chase"
		e.st = 0.0
		e.cd = 0.0
		e.on_screen_t = 1.0
		e.has_los = true
	_clear_shots(g)
	g.hp = 2
	var low_ranged_cap := maxi(1, Feel.RANGED_TOKENS_N - Feel.LOW_HP_TOKEN_REDUCE_N)
	var max_ranged_low := 0
	for step_i in 60:
		g.step_frame(dt)
		var cur := 0
		for e in cantors:
			if e.state == "cast":
				cur += 1
		max_ranged_low = maxi(max_ranged_low, cur)
	fcheck(max_ranged_low >= 1 and max_ranged_low <= low_ranged_cap,
		"fair: low-HP ranged cap holds at %d (limit %d)" % [max_ranged_low, low_ranged_cap])
	_clear_enemies(g)

	# 7c. Off-screen grace delays Cantor cast while off-screen and for OFFSCREEN_GRACE_MS after entry.
	_reset_wren(g, origin)
	g.god = true
	g.cam_script = true
	var c = g.spawn_enemy("cantor", origin + Vector2(85.0, 0.0), 0)
	c.hp = 999.0
	c.max_hp = 999.0
	c.awake = true
	c.has_los = true
	c.cd = 0.0
	c.on_screen_t = 0.0
	# Hold the camera far left via cine so the Cantor sits off the right edge of the frame.
	var far_left := origin + Vector2(-420.0, 0.0)
	g.cine(3.0, 5.0, far_left)
	g.cam.position = far_left
	g.view.sync()
	var off_cast := false
	for step_i in 40:
		g.step_frame(dt)
		g.view.sync()
		if c.state == "cast":
			off_cast = true
	# Now bring the camera back onto Wren and reset the Cantor's on-screen timer.
	g.cine_t = 0.0
	g.cine_has_pos = false
	g.cam.position = origin
	g.view.sync()
	c.position = origin + Vector2(85.0, 0.0)
	c.state = "chase"
	c.cd = 0.0
	c.on_screen_t = 0.0
	c.has_los = true
	var early_cast := false
	# 20 ticks = 0.333 s < OFFSCREEN_GRACE_MS (0.5 s): must still wait.
	for step_i in 20:
		g.step_frame(dt)
		g.view.sync()
		if c.state == "cast":
			early_cast = true
	# 20 more ticks = 0.667 s > 0.5 s: grace expires and Cantor begins casting.
	var late_cast := false
	for step_i in 20:
		g.step_frame(dt)
		g.view.sync()
		if c.state == "cast":
			late_cast = true
			break
	fcheck(not off_cast and not early_cast and late_cast,
		"fair: off-screen grace blocks off-screen & early casts, allows cast after %.0f ms" % Feel.OFFSCREEN_GRACE_MS)

	# 7d. Cantor's opening shot (shots_fired == 0) misses slightly wide (> 5 deg); second shot aims true.
	_clear_shots(g)
	c.position = origin + Vector2(85.0, 0.0)
	c.state = "cast"
	c.st = 0.05
	c.shots_fired = 0
	c.has_los = true
	for step_i in 10:
		g.step_frame(dt)
		if not g.shots.is_empty():
			break
	var first_deg := 0.0
	if not g.shots.is_empty():
		var true_dir: Vector2 = (g.ppos - c.position).normalized()
		var shot_dir: Vector2 = (g.shots[0]["vel"] as Vector2).normalized()
		first_deg = rad_to_deg(absf(true_dir.angle_to(shot_dir)))
	var first_ok: bool = c.shots_fired == 1 and first_deg > 5.0

	_clear_shots(g)
	c.position = origin + Vector2(85.0, 0.0)
	c.state = "cast"
	c.st = 0.05
	for step_i in 10:
		g.step_frame(dt)
		if not g.shots.is_empty():
			break
	var second_deg := 99.0
	if not g.shots.is_empty():
		var true_dir2: Vector2 = (g.ppos - c.position).normalized()
		var shot_dir2: Vector2 = (g.shots[0]["vel"] as Vector2).normalized()
		second_deg = rad_to_deg(absf(true_dir2.angle_to(shot_dir2)))
	fcheck(first_ok and second_deg < 2.0,
		"fair: cantor first shot misses wide (%.1f deg > 5), follow-up aims true (%.1f deg)" % [
			first_deg, second_deg])

	_clear_enemies(g)
	g.god = false
	g.cam_script = false
	_reset_wren(g, origin)


# --- 8. Audio, Accessibility & Atomic Save --------------------------------------

func _test_audio_access_save() -> void:
	sfx.muted = false

	# 8a. Anti-repeat variant rotation in Sfx across 12 consecutive plays.
	var multi_id := ""
	for id in sfx.file_sounds:
		if (sfx.file_sounds[id] as Array).size() >= 2:
			multi_id = id
			break
	var no_repeat := multi_id != ""
	var prev_v := -1
	if multi_id != "":
		sfx.last_variant.erase(multi_id)
		for i in 12:
			sfx.last_start.erase(multi_id)
			sfx.play(multi_id, -40.0)
			var cur_v: int = int(sfx.last_variant.get(multi_id, -1))
			if cur_v < 0 or (i > 0 and cur_v == prev_v):
				no_repeat = false
			prev_v = cur_v
	fcheck(no_repeat,
		"audio: anti-repeat variant rotation holds across 12 plays of '%s'" % multi_id)

	# 8b. Cinder streak rises across 4 quick calls and resets after STREAK_RESET_MS.
	var cinder_res: String = sfx.resolve("cinder")
	sfx.streak_n = 0
	sfx.streak_t = -10.0
	var pitches: Array[float] = []
	for i in 4:
		sfx.last_start.erase(cinder_res)
		sfx.play_streak("cinder", -40.0)
		pitches.append(sfx.last_pitch)
	var rose := pitches.size() == 4 and pitches[0] < pitches[1] and pitches[1] < pitches[2] and pitches[2] < pitches[3]
	sfx.streak_t -= (Feel.STREAK_RESET_MS / 1000.0) + 0.25
	sfx.last_start.erase(cinder_res)
	sfx.play_streak("cinder", -40.0)
	var reset_ok: bool = sfx.streak_n == 0 and absf(sfx.last_pitch - 1.0) < 0.001
	fcheck(rose and reset_ok,
		"audio: cinder streak rises (%.3f -> %.3f -> %.3f -> %.3f) and resets (%.3f)" % [
			pitches[0], pitches[1], pitches[2], pitches[3], sfx.last_pitch])

	# 8c. Mix ducking engages on peak cues ("parry") and releases back toward 0.
	sfx.duck_cur = 0.0
	sfx.duck_hold = 0.0
	sfx.last_start.erase(sfx.resolve("parry"))
	sfx.play("parry", -40.0)
	var hold_set: bool = sfx.duck_hold > 0.0
	sfx._process(0.05)
	var peak_duck: float = sfx.duck_cur
	for i in 20:
		sfx._process(0.05)
	var end_duck: float = sfx.duck_cur
	fcheck(hold_set and peak_duck > 0.0 and end_duck < peak_duck and end_duck <= 0.01,
		"audio: mix ducking peaks at %.2f dB and releases to %.2f dB" % [peak_duck, end_duck])

	# 8d. Flash safety: flash=0 clamps both white flash and hurt wash; flash=2 caps rate per second.
	var hud = main.hud
	main.profile["flash"] = 0
	hud._flash_ts.clear()
	hud.flash_w = 0.0
	hud.hurt_wash = 0.0
	hud.hurt = 0.0
	hud.flash_white(1.0)
	hud.hurt_hit(1.0)
	var zero_ok: bool = hud.flash_w == 0.0 and hud.hurt_wash == 0.0 and hud.hurt > 0.0
	fcheck(zero_ok,
		"access: flash=0 clamps flash_w=%.2f and hurt_wash=%.2f while keeping edge vignette" % [
			hud.flash_w, hud.hurt_wash])

	main.profile["flash"] = 2
	hud._flash_ts.clear()
	var allowed := 0
	for i in 6:
		hud.flash_w = 0.0
		hud.flash_white(1.0)
		if hud.flash_w > 0.0:
			allowed += 1
		hud.t += 0.05
	hud._flash_ts.clear()
	hud.flash_w = 0.0
	hud.hurt_wash = 0.0
	hud.hurt = 0.0
	fcheck(allowed == Feel.FLASH_MAX_PER_SEC_N,
		"access: 6 flashes inside 1 s capped at %d (limit %d)" % [allowed, Feel.FLASH_MAX_PER_SEC_N])

	# 8e. Atomic save on slot 9 writes valid JSON, overwrites cleanly, and leaves no .tmp file.
	main.slot = 9
	main.delete_save(9)
	var path: String = main._slot_path(9)
	main.write_save({"v": 1, "depth": 1, "seed": 4242, "stats": {"dmg": 10.0}, "level": 1})
	var exists1 := FileAccess.file_exists(path)
	var no_tmp1 := not FileAccess.file_exists(path + ".tmp")
	var parsed1 = JSON.parse_string(FileAccess.get_file_as_string(path)) if exists1 else null
	var ok1: bool = exists1 and no_tmp1 and parsed1 is Dictionary and int(parsed1.get("seed", 0)) == 4242

	# Overwrite existing save to verify atomic rename on Windows.
	main.write_save({"v": 1, "depth": 2, "seed": 9999, "stats": {"dmg": 12.0}, "level": 2})
	var exists2 := FileAccess.file_exists(path)
	var no_tmp2 := not FileAccess.file_exists(path + ".tmp")
	var parsed2 = JSON.parse_string(FileAccess.get_file_as_string(path)) if exists2 else null
	var ok2: bool = exists2 and no_tmp2 and parsed2 is Dictionary and int(parsed2.get("seed", 0)) == 9999

	main.delete_save(9)
	var cleaned := not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".tmp")
	fcheck(ok1 and ok2 and cleaned,
		"save: atomic write & overwrite produce valid JSON with no leftover .tmp")
