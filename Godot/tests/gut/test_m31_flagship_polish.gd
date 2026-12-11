extends GutTest

# Milestone #031 Flagship Launch Polish Regression Suite:
# - Pillar 1: Independent dual-revive flags, stamina overcap protection, complete haptics gate,
#             Boss Phase 2 music trigger parity + Combat Undo sync, scroll-safe gui_input taps.
# - Pillar 2: iPhone-balanced battle_tension_drums.wav (-25 dBFS, >=70% >150Hz, seamless loop),
#             6-9 dB acoustic tuck vs battle_stage_0..4.wav, zero-crossing SFX tails across all 24 SFX,
#             and semantic SFX coverage across Shop / Crafting / Treasury / Loadout.
# - Pillar 3: 5 distinct horizon-grounded battle_arena_0..4.jpg, FamiliarCompanion / PlayerSidePanel
#             non-overlap & ChargePill legibility, Deck 176x304 portrait framing + GradientTexture2D scrim,
#             localized logos (zh/en) + Title/Account medallions, painted Shop badges & bust Camp portraits.
# - Pillar 4: Title-Case kind/element tags (zero ALL-CAPS), unclipped <=41.5px compact battle fan labels
#             for every card in both locales, DeckElementScroll horizontal hints, and TitleAccountTray.

var content: SpiritContent
var _saved_backup: String = ""
var _had_save := false

func before_all():
	content = SpiritContent.new()
	if FileAccess.file_exists(SpiritSave.PATH):
		_had_save = true
		var f := FileAccess.open(SpiritSave.PATH, FileAccess.READ)
		if f != null:
			_saved_backup = f.get_as_text()
			f.close()

func after_each():
	content.clear_custom_cards()
	TouchScrollContainer.is_any_dragging = false
	TouchScrollContainer.last_drag_finish_msec = 0
	await get_tree().process_frame
	await get_tree().process_frame

func after_all():
	content.clear_custom_cards()
	TouchScrollContainer.is_any_dragging = false
	TouchScrollContainer.last_drag_finish_msec = 0
	if _had_save and not _saved_backup.is_empty():
		var f := FileAccess.open(SpiritSave.PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_saved_backup)
			f.close()
	elif not _had_save:
		SpiritSave.reset()

func _make_game(lang_code := "en") -> SpiritGame:
	var g := SpiritGame.new()
	g.content = content
	add_child_autofree(g)
	g.custom_minimum_size = Vector2(390, 844)
	g.size = Vector2(390, 844)
	g.lang = lang_code
	g.profile = SpiritSave.defaults(content)
	g.profile.language = lang_code
	g.profile.account = {"id": "m31-test", "name": "Tester"}
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true, "rune_resonance": true}
	g.profile.first_battle_hint_seen = true
	g.profile.first_card_drag_hint_seen = true
	g.profile.intro_seen = true
	g.profile.gold = 999
	g.profile.spirit_jade = 99
	g.profile.spirit_dust = 999
	g.profile.unlocked = 30
	g.muted = false
	g.profile.music_muted = false
	g.profile.music_volume = 1.0
	g.sfx_muted = false
	g.profile.sfx_muted = false
	g.profile.sfx_volume = 1.0
	g.test_seed_override = 31031
	g.test_day_override = 20000
	return g

func _cleanup_game(g: SpiritGame) -> void:
	if g != null and is_instance_valid(g):
		g.shutdown_for_exit()
		if not g.is_inside_tree():
			g.free()

func _settle(frames := 2) -> void:
	for _i in frames:
		await get_tree().process_frame

func _sfx_delta(before: int, after: int, pool_size: int) -> int:
	return (after - before + pool_size) % pool_size

func _last_sfx_path(g: SpiritGame) -> String:
	var idx: int = (g._sfx_pool_index - 1 + g._sfx_pool.size()) % g._sfx_pool.size()
	var p: AudioStreamPlayer = g._sfx_pool[idx]
	if p != null and p.stream != null:
		return p.stream.resource_path
	return ""

func _parse_wav_pcm16(res_path: String) -> Dictionary:
	var f := FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		return {"ok": false}
	var bytes: PackedByteArray = f.get_buffer(f.get_length())
	f.close()
	if bytes.size() < 44:
		return {"ok": false}
	var pos := 12
	var nchannels := 1
	var sample_rate := 44100
	var bits_per_sample := 16
	var data_offset := -1
	var data_size := 0
	while pos + 8 <= bytes.size():
		var chunk_id := bytes.slice(pos, pos + 4).get_string_from_ascii()
		var chunk_size := bytes.decode_u32(pos + 4)
		var body_start := pos + 8
		if chunk_id == "fmt " and body_start + 16 <= bytes.size():
			nchannels = bytes.decode_u16(body_start + 2)
			sample_rate = bytes.decode_u32(body_start + 4)
			bits_per_sample = bytes.decode_u16(body_start + 14)
		elif chunk_id == "data":
			data_offset = body_start
			data_size = mini(chunk_size, bytes.size() - body_start)
			break
		pos = body_start + chunk_size + (chunk_size & 1)
	if data_offset < 0 or bits_per_sample != 16 or data_size < 4:
		return {"ok": false}
	var total_samples: int = data_size / 2
	var nframes: int = total_samples / maxi(1, nchannels)
	var sum_sq := 0.0
	for i in total_samples:
		var v: float = float(bytes.decode_s16(data_offset + i * 2)) / 32767.0
		sum_sq += v * v
	var rms: float = sqrt(sum_sq / float(maxi(1, total_samples)))
	var rms_db: float = 20.0 * log(maxf(rms, 1e-12)) / log(10.0)
	var max_jump := 0.0
	var max_end := 0.0
	for c in nchannels:
		var s0: float = float(bytes.decode_s16(data_offset + c * 2)) / 32767.0
		var s_end: float = float(bytes.decode_s16(data_offset + ((nframes - 1) * nchannels + c) * 2)) / 32767.0
		max_jump = maxf(max_jump, absf(s0 - s_end))
		max_end = maxf(max_end, absf(s_end))
	return {
		"ok": true,
		"channels": nchannels,
		"sample_rate": sample_rate,
		"nframes": nframes,
		"rms_db": rms_db,
		"loop_jump": max_jump,
		"end_amp": max_end,
		"bytes": bytes,
		"data_offset": data_offset,
	}

# ------------------------------------------------------------------------------
# Pillar 1: Gameplay Integrity, Haptics Gate, Boss Audio Sync & Scroll-Safe Tap
# ------------------------------------------------------------------------------

func test_pillar1_dual_revive_independent_flags():
	var enc := {
		"chapter": 1, "level": 1, "title": "Duel", "title_en": "Duel",
		"enemies": [{"id": "foe", "name": "Foe", "name_en": "Foe", "health": 90, "max_health": 90, "attack": 10, "art": "sentinel"}]
	}
	var c := SpiritCombat.new(content)
	c.create(31011, enc, content.raw.startingDeck, 60, {}, ["phoenixMail"], {}, {}, ["phoenixFeather"], {"destiny_boons": ["phoenix_rebirth"]})
	assert_false(bool(c.state.get("phoenix_mail_used", true)), "phoenix_mail_used initializes false")
	assert_false(bool(c.state.get("phoenix_feather_used", true)), "phoenix_feather_used initializes false")
	assert_false(bool(c.state.get("phoenix_used", true)), "phoenix_used initializes false")

	# 1st lethal -> phoenixMail
	c.state.enemies[0].intent = {"kind": "defend", "amount": 0}
	c.state.player.health = 2
	c.state.player.burn = 5
	c.end_turn()
	assert_eq(c.state.phase, "player", "1st lethal triggers phoenixMail")
	assert_true(bool(c.state.phoenix_mail_used), "phoenix_mail_used set true")
	assert_false(bool(c.state.phoenix_feather_used), "phoenix_feather_used still false")
	assert_true(bool(c.state.phoenix_used), "back-compat phoenix_used set true")

	# 2nd lethal -> phoenixFeather
	c.state.enemies[0].intent = {"kind": "defend", "amount": 0}
	c.state.player.health = 2
	c.state.player.burn = 5
	c.end_turn()
	assert_eq(c.state.phase, "player", "2nd lethal triggers phoenixFeather")
	assert_true(bool(c.state.phoenix_feather_used), "phoenix_feather_used set true")
	assert_false(bool(c.state.get("phoenix_rebirth_used", false)), "phoenix_rebirth_used still false")

	# 3rd lethal -> phoenix_rebirth
	c.state.enemies[0].intent = {"kind": "defend", "amount": 0}
	c.state.player.health = 2
	c.state.player.burn = 5
	c.end_turn()
	assert_eq(c.state.phase, "player", "3rd lethal triggers phoenix_rebirth")
	assert_true(bool(c.state.phoenix_rebirth_used), "phoenix_rebirth_used set true")

	# 4th lethal -> defeated
	c.state.enemies[0].intent = {"kind": "defend", "amount": 0}
	c.state.player.health = 2
	c.state.player.burn = 5
	c.end_turn()
	assert_eq(c.state.phase, "lost", "4th lethal loses battle")

func test_pillar1_stamina_overcap_guard_and_disabled_buttons():
	var g := _make_game("en")
	await _settle(1)
	g.profile.spirit_jade = 50
	g.profile.stamina = {"current": SpiritGame.STAMINA_OVERCAP_MAX, "max": 100, "last_regen_time": int(Time.get_unix_time_from_system())}

	assert_false(g.recharge_stamina_with_jade(10, 50), "recharge_stamina_with_jade returns false at cap 150")
	assert_eq(int(g.profile.spirit_jade), 50, "0 Spirit Jade deducted when stamina already at 150")
	assert_eq(int(g.profile.stamina.current), 150, "stamina stays at 150")

	g.show_treasury_inspector()
	await _settle(1)
	var treas_btn: Button = g.overlay.find_child("TreasuryRechargeStaminaBtn", true, false) as Button
	assert_not_null(treas_btn, "TreasuryRechargeStaminaBtn exists")
	if treas_btn != null:
		assert_true(treas_btn.disabled, "TreasuryRechargeStaminaBtn is disabled at 150 stamina")

	g.show_stamina_modal()
	await _settle(1)
	var stam_btn: Button = g.overlay.find_child("StaminaRechargeBtn", true, false) as Button
	assert_not_null(stam_btn, "StaminaRechargeBtn exists")
	if stam_btn != null:
		assert_true(stam_btn.disabled, "StaminaRechargeBtn is disabled at 150 stamina")

	# M32: At cur=120 (+50 would exceed 150), recharge is blocked (0 Jade wasted)
	g.show_stamina_modal() # toggle close
	g.profile.stamina.current = 120
	g.show_stamina_modal()
	await _settle(1)
	var stam_btn_overcap: Button = g.overlay.find_child("StaminaRechargeBtn", true, false) as Button
	assert_not_null(stam_btn_overcap, "StaminaRechargeBtn reopened at 120")
	if stam_btn_overcap != null:
		assert_true(stam_btn_overcap.disabled, "StaminaRechargeBtn disabled at 120 to prevent overcap Jade waste")
	assert_false(g.recharge_stamina_with_jade(10, 50), "recharge rejected at cur=120")
	assert_eq(int(g.profile.spirit_jade), 50, "0 Jade spent when rejected at 120")

	# At cur=100 (+50 == 150 exact), button enabled and recharge succeeds cleanly to 150
	g.show_stamina_modal() # toggle close
	g.profile.stamina.current = 100
	g.show_stamina_modal()
	await _settle(1)
	var stam_btn2: Button = g.overlay.find_child("StaminaRechargeBtn", true, false) as Button
	assert_not_null(stam_btn2, "StaminaRechargeBtn reopened at 100")
	if stam_btn2 != null:
		assert_false(stam_btn2.disabled, "StaminaRechargeBtn enabled at 100 with >=10 Jade")
	assert_true(g.recharge_stamina_with_jade(10, 50), "recharge succeeds at cur=100")
	assert_eq(int(g.profile.spirit_jade), 40, "10 Jade deducted at 100")
	assert_eq(int(g.profile.stamina.current), 150, "stamina reaches exact 150")
	_cleanup_game(g)

func test_pillar1_complete_haptics_gate():
	# Static scan: zero raw Input.vibrate_handheld() calls outside SpiritGame._haptic()
	var dir := DirAccess.open("res://scripts")
	assert_not_null(dir, "Can scan res://scripts")
	var offenders: Array[String] = []
	if dir != null:
		dir.list_dir_begin()
		var fname := dir.get_next()
		while not fname.is_empty():
			if fname.ends_with(".gd"):
				var src: String = FileAccess.open("res://scripts/" + fname, FileAccess.READ).get_as_text()
				var lines := src.split("\n")
				var in_haptic_fn := false
				for idx in lines.size():
					var ln := lines[idx]
					if fname == "game.gd" and ln.begins_with("func _haptic("):
						in_haptic_fn = true
					elif in_haptic_fn and ln.begins_with("func "):
						in_haptic_fn = false
					if "vibrate_handheld" in ln and not in_haptic_fn:
						offenders.append("%s:%d" % [fname, idx + 1])
			fname = dir.get_next()
		dir.list_dir_end()
	assert_eq(offenders.size(), 0, "Zero raw vibrate_handheld() calls outside _haptic() (found: %s)" % str(offenders))

	# Runtime check: haptics_enabled = false routes through _haptic() safely without error
	var g := _make_game("en")
	await _settle(1)
	g.profile.haptics_enabled = false
	g._haptic("card_drag")
	g._toggle_haptics()
	assert_true(bool(g.profile.haptics_enabled), "_toggle_haptics flips false -> true")
	g._toggle_haptics()
	assert_false(bool(g.profile.haptics_enabled), "_toggle_haptics flips true -> false")
	_cleanup_game(g)

func test_pillar1_boss_phase2_music_parity_and_undo_sync():
	var g := _make_game("en")
	await _settle(1)
	# Stage 4 is Chapter 1 Level 5 normal chapter boss (is_boss == true, id == "boss")
	g.begin_battle(4)
	await _settle(2)
	assert_false(g._boss_phase_music_active, "Boss Phase 2 music starts false at full HP")
	assert_true(g._battle_screen._is_boss_enemy(g.combat.state.enemies[0]), "_is_boss_enemy identifies chapter boss (id == 'boss')")

	# Trigger boss_phase_transition signal directly -> enables Boss Phase 2 music + boss_phase2 SFX
	var sfx_before: int = g._sfx_pool_index
	g._battle_screen._combat_event("boss_phase_transition", {"enrage_quote_key": "ui.boss_phase2_enrage_quote"})
	assert_true(g._boss_phase_music_active, "boss_phase_transition activates _boss_phase_music_active")
	assert_gt(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "boss_phase_transition plays boss_phase2 SFX")

	# Reset & verify damage_dealt on boss <= 50% HP triggers _boss_phase_music_active
	g._set_boss_phase_music(false)
	var boss_en: Dictionary = g.combat.state.enemies[0]
	var orig_hp: int = int(boss_en.max_health)
	boss_en["health"] = orig_hp / 2
	g._battle_screen._combat_event("damage_dealt", {"enemy": 0, "damage": 10, "absorbed": 0})
	assert_true(g._boss_phase_music_active, "damage_dealt crossing <= 50% HP activates _boss_phase_music_active")

	# Undo rollback to full HP resets _boss_phase_music_active cleanly to false
	g.begin_battle(4)
	await _settle(2)
	var b_en: Dictionary = g.combat.state.enemies[0]
	b_en["health"] = int(b_en.max_health) / 2 + 2
	g.combat.state.hand = [{"uid": 999, "card_id": "strike"}]
	g.combat.state.energy = 3
	g.combat.play(0, 0)
	assert_true(bool(g.combat.state.get("boss_phase_2_triggered", false)), "Playing lethal-threshold card triggers boss_phase_2_triggered")
	g.show_battle()
	await _settle(2)
	assert_true(g._boss_phase_music_active, "Boss Phase 2 music active after crossing threshold")

	var undo_btn: Button = g.root.find_child("CombatUndoBtn", true, false) as Button
	assert_not_null(undo_btn, "CombatUndoBtn available after playing card")
	if undo_btn != null:
		undo_btn.pressed.emit()
		await _settle(2)
	assert_false(g._boss_phase_music_active, "CombatUndoBtn rollback resets _boss_phase_music_active back to false")

	g._leave_battle()
	_cleanup_game(g)

func test_pillar1_scroll_safe_tap_guard():
	var g := _make_game("en")
	await _settle(1)
	var target := Control.new()
	g.root.add_child(target)
	var fired := [0]
	g._bind_scroll_safe_tap(target, func(): fired[0] += 1, 12.0, "button")

	# 1. Drag > 12px and return near start -> MUST NOT fire
	var p1 := InputEventMouseButton.new()
	p1.button_index = MOUSE_BUTTON_LEFT; p1.pressed = true; p1.position = Vector2(20, 20)
	target.gui_input.emit(p1)
	var m1 := InputEventMouseMotion.new()
	m1.position = Vector2(20, 45) # 25px drag > 12px slop
	target.gui_input.emit(m1)
	var r1 := InputEventMouseButton.new()
	r1.button_index = MOUSE_BUTTON_LEFT; r1.pressed = false; r1.position = Vector2(20, 21)
	target.gui_input.emit(r1)
	assert_eq(fired[0], 0, "Drag > 12px rejected even if released near press_start")

	# 2. Active TouchScrollContainer drag -> MUST NOT fire
	TouchScrollContainer.is_any_dragging = true
	var p2 := InputEventMouseButton.new()
	p2.button_index = MOUSE_BUTTON_LEFT; p2.pressed = true; p2.position = Vector2(20, 20)
	target.gui_input.emit(p2)
	var r2 := InputEventMouseButton.new()
	r2.button_index = MOUSE_BUTTON_LEFT; r2.pressed = false; r2.position = Vector2(20, 20)
	target.gui_input.emit(r2)
	assert_eq(fired[0], 0, "Tap during TouchScrollContainer.is_any_dragging rejected")
	TouchScrollContainer.is_any_dragging = false

	# 3. Post-scroll cooldown (< 220ms) -> MUST NOT fire
	TouchScrollContainer.last_drag_finish_msec = Time.get_ticks_msec()
	target.gui_input.emit(p2)
	target.gui_input.emit(r2)
	assert_eq(fired[0], 0, "Tap within 220ms post-scroll cooldown rejected")

	# 4. Clean tap outside cooldown -> fires and triggers click SFX
	TouchScrollContainer.last_drag_finish_msec = 0
	var sfx_before: int = g._sfx_pool_index
	target.gui_input.emit(p2)
	target.gui_input.emit(r2)
	assert_eq(fired[0], 1, "Clean tap fires callback")
	assert_gt(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Clean tap plays click SFX")
	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 2: Harmonic Audio Mix, Click-Free SFX Tails & Semantic SFX Coverage
# ------------------------------------------------------------------------------

func test_pillar2_tension_acoustics_and_sfx_zero_tails():
	var t_info := _parse_wav_pcm16("res://assets/audio/battle_tension_drums.wav")
	assert_true(bool(t_info.get("ok", false)), "battle_tension_drums.wav parsed cleanly")
	var t_rms_db: float = float(t_info.rms_db)
	assert_true(t_rms_db >= -25.5 and t_rms_db <= -24.5,
		"battle_tension_drums.wav RMS (%.2f dBFS) in [-25.5, -24.5]" % t_rms_db)
	assert_lt(float(t_info.loop_jump), 0.002,
		"battle_tension_drums.wav cyclic loop jump (%.6f) < 0.002" % float(t_info.loop_jump))

	# Verify .import preserves LOOP_FORWARD (edit/loop_mode=2) and QOA (compress/mode=2)
	var imp_txt: String = FileAccess.open("res://assets/audio/battle_tension_drums.wav.import", FileAccess.READ).get_as_text()
	assert_true("edit/loop_mode=2" in imp_txt, "battle_tension_drums.wav.import preserves LOOP_FORWARD")
	assert_true("compress/mode=2" in imp_txt, "battle_tension_drums.wav.import preserves QOA compression")

	# Spectral check: >= 70% of energy > 150 Hz (verify 55 Hz sub-bass drone is gone via 512-pt DFT windows)
	var bytes: PackedByteArray = t_info.bytes
	var data_offset: int = int(t_info.data_offset)
	var sr: float = float(t_info.sample_rate)
	var win_n := 512
	var e_low := 0.0
	var e_high := 0.0
	for win_idx in 8:
		var start_f: int = win_idx * 40000
		if start_f + win_n >= int(t_info.nframes):
			break
		var s_win: PackedFloat32Array = PackedFloat32Array()
		s_win.resize(win_n)
		for i in win_n:
			var hann: float = 0.5 * (1.0 - cos(TAU * float(i) / float(win_n - 1)))
			s_win[i] = (float(bytes.decode_s16(data_offset + (start_f + i) * 2)) / 32767.0) * hann
		# Compute bins 1..30 (86 Hz..2584 Hz)
		for k in range(1, 32):
			var re := 0.0
			var im := 0.0
			var w: float = TAU * float(k) / float(win_n)
			for i in win_n:
				var ang: float = w * float(i)
				re += s_win[i] * cos(ang)
				im -= s_win[i] * sin(ang)
			var p: float = re * re + im * im
			var freq: float = float(k) * sr / float(win_n)
			if freq < 150.0:
				e_low += p
			else:
				e_high += p
	var above_150_ratio: float = e_high / maxf(e_low + e_high, 1e-12)
	assert_true(above_150_ratio >= 0.70,
		"battle_tension_drums.wav spectral energy >150Hz (%.1f%%) >= 70%%" % (above_150_ratio * 100.0))

	# Non-rhythmic envelope smoothness check: 50 ms RMS dynamic swing <= 5.0 dB
	# (prevents any beat-grid / periodic transient strike regression that clashes with 109-136 BPM battle scores)
	var win50_frames: int = maxi(1, int(round(sr * 0.05)))
	var total_frames: int = int(t_info.nframes)
	var min_wdb := INF
	var max_wdb := -INF
	var f_start := 0
	while f_start + win50_frames <= total_frames:
		var sq := 0.0
		for i in win50_frames:
			var s_val: float = float(bytes.decode_s16(data_offset + (f_start + i) * 2)) / 32767.0
			sq += s_val * s_val
		var w_rms: float = sqrt(sq / float(win50_frames))
		var w_db: float = 20.0 * log(maxf(w_rms, 1e-12)) / log(10.0)
		min_wdb = minf(min_wdb, w_db)
		max_wdb = maxf(max_wdb, w_db)
		f_start += win50_frames
	var rms_swing_db: float = max_wdb - min_wdb
	assert_lte(rms_swing_db, 5.0,
		"battle_tension_drums.wav 50ms RMS dynamic swing (%.2f dB, [%.2f, %.2f] dBFS) <= 5.0 dB (zero beat-grid)" % [rms_swing_db, min_wdb, max_wdb])

	# Verify exact 6.0-9.0 dB acoustic tuck vs all 5 battle_stage_0..4.wav tracks
	for idx in 5:
		var b_info := _parse_wav_pcm16("res://assets/audio/battle_stage_%d.wav" % idx)
		assert_true(bool(b_info.get("ok", false)), "battle_stage_%d.wav parsed" % idx)
		var b_rms_db: float = float(b_info.rms_db)
		var boss_tuck: float = (b_rms_db + 1.0) - (t_rms_db - 2.5)
		var lowhp_tuck: float = (b_rms_db - 2.5) - (t_rms_db - 4.5)
		assert_true(boss_tuck >= 6.0 and boss_tuck <= 9.0,
			"battle_stage_%d BossP2 tuck (%.2f dB) in [6.0, 9.0]" % [idx, boss_tuck])
		assert_true(lowhp_tuck >= 6.0 and lowhp_tuck <= 9.0,
			"battle_stage_%d Low-HP tuck (%.2f dB) in [6.0, 9.0]" % [idx, lowhp_tuck])

	# Scan ALL 24 SFX WAVs for zero-crossing end tails (abs(end_sample) <= 0.001)
	var sfx_dir := DirAccess.open("res://assets/audio/sfx")
	assert_not_null(sfx_dir, "Can scan res://assets/audio/sfx")
	var wav_count := 0
	if sfx_dir != null:
		sfx_dir.list_dir_begin()
		var sf := sfx_dir.get_next()
		while not sf.is_empty():
			if sf.ends_with(".wav"):
				wav_count += 1
				var info := _parse_wav_pcm16("res://assets/audio/sfx/" + sf)
				assert_true(bool(info.get("ok", false)), "%s parsed cleanly" % sf)
				assert_lte(float(info.end_amp), 0.001, "%s end amplitude (%.5f) <= 0.001" % [sf, float(info.end_amp)])
			sf = sfx_dir.get_next()
		sfx_dir.list_dir_end()
	assert_eq(wav_count, 24, "Verified all 24 SFX WAV tails")

func test_pillar2_semantic_sfx_coverage():
	var g := _make_game("en")
	await _settle(1)

	# Shop buy relic / rune / consumable / card / booster / temper / foil
	var rel: Dictionary = SpiritContent.RELICS[0]
	var before := g._sfx_pool_index
	g._shop_deck_screen._buy_relic(rel, 10, 0, "Relic")
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_buy_relic triggers SFX")

	var rune: Dictionary = SpiritContent.RUNES[0]
	before = g._sfx_pool_index
	g._shop_deck_screen._buy_rune(rune, 10, 0, "Rune")
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_buy_rune triggers SFX")

	var cons: Dictionary = SpiritContent.STORE_CONSUMABLES[0]
	before = g._sfx_pool_index
	g._shop_deck_screen._buy_consumable(cons, 10, 0, "Elixir")
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_buy_consumable triggers SFX")

	before = g._sfx_pool_index
	g._shop_deck_screen._buy_booster_pack(10, 0)
	await get_tree().create_timer(0.22).timeout
	assert_gte(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 2, "_buy_booster_pack triggers chest_open + staggered card_draw SFX")

	var card: Dictionary = content.card("foxfire")
	before = g._sfx_pool_index
	g._shop_deck_screen._buy_card(card, 10)
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_buy_card triggers SFX")

	before = g._sfx_pool_index
	g._shop_deck_screen._apply_temper_affix(card, 30)
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_apply_temper_affix triggers card_upgrade SFX")

	before = g._sfx_pool_index
	g._shop_deck_screen._toggle_foil_reforge(card)
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_toggle_foil_reforge triggers card_upgrade SFX")

	# Loadout equip & socket SFX
	var eq: Dictionary = SpiritContent.EQUIPMENT[0]
	before = g._sfx_pool_index
	g._camp_screen._equip(eq)
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_equip triggers equip SFX")

	g.selected_rune = ""
	before = g._sfx_pool_index
	g._camp_screen._socket("strike")
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_socket with empty rune triggers error SFX")

	g.profile.rune_inventory[rune.id] = 2
	g.selected_rune = rune.id
	before = g._sfx_pool_index
	g._camp_screen._socket("strike")
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_socket success triggers equip SFX")

	# Treasury convert & recharge SFX
	g.profile.gold = 500
	g.profile.spirit_jade = 50
	g.profile.stamina.current = 80
	g.show_treasury_inspector()
	await _settle(1)
	var dust_btn: Button = g.overlay.find_child("TreasuryConvertDustBtn", true, false) as Button
	assert_not_null(dust_btn, "TreasuryConvertDustBtn exists")
	before = g._sfx_pool_index
	if dust_btn != null:
		dust_btn.pressed.emit()
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Treasury Gold->Dust triggers coin SFX")
	assert_true(_last_sfx_path(g).ends_with("sfx_coin.wav"), "Treasury Gold->Dust plays sfx_coin.wav")
	await _settle(1)

	var gold_btn: Button = g.overlay.find_child("TreasuryConvertGoldBtn", true, false) as Button
	assert_not_null(gold_btn, "TreasuryConvertGoldBtn exists")
	before = g._sfx_pool_index
	if gold_btn != null:
		gold_btn.pressed.emit()
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Treasury Jade->Gold triggers coin SFX")
	assert_true(_last_sfx_path(g).ends_with("sfx_coin.wav"), "Treasury Jade->Gold plays sfx_coin.wav")
	await _settle(1)

	var treas_stam_btn: Button = g.overlay.find_child("TreasuryRechargeStaminaBtn", true, false) as Button
	assert_not_null(treas_stam_btn, "TreasuryRechargeStaminaBtn exists")
	before = g._sfx_pool_index
	if treas_stam_btn != null:
		treas_stam_btn.pressed.emit()
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Treasury Jade->Stamina triggers buff SFX")
	assert_true(_last_sfx_path(g).ends_with("sfx_buff.wav"), "Treasury Jade->Stamina plays sfx_buff.wav")
	await _settle(1)

	# Close treasury modal, then verify Stamina modal recharge success & at-cap error SFX
	g.show_treasury_inspector()
	g.profile.stamina.current = 90
	g.show_stamina_modal()
	await _settle(1)
	var stam_btn: Button = g.overlay.find_child("StaminaRechargeBtn", true, false) as Button
	assert_not_null(stam_btn, "StaminaRechargeBtn exists")
	before = g._sfx_pool_index
	if stam_btn != null:
		stam_btn.pressed.emit()
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Stamina modal recharge triggers buff SFX")
	assert_true(_last_sfx_path(g).ends_with("sfx_buff.wav"), "Stamina modal recharge plays sfx_buff.wav")
	await _settle(1)

	# Trigger at-cap error SFX path on StaminaRechargeBtn when stamina == 150
	g.profile.stamina.current = SpiritGame.STAMINA_OVERCAP_MAX
	var stam_btn_cap: Button = g.overlay.find_child("StaminaRechargeBtn", true, false) as Button
	assert_not_null(stam_btn_cap, "StaminaRechargeBtn exists after reopen")
	before = g._sfx_pool_index
	if stam_btn_cap != null:
		stam_btn_cap.pressed.emit()
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Stamina modal at-cap triggers error SFX")
	assert_true(_last_sfx_path(g).ends_with("sfx_error.wav"), "Stamina modal at-cap plays sfx_error.wav")
	g.show_stamina_modal() # close

	# Shop Exchange: Recycle confirm -> coin SFX, Craft confirm -> card_upgrade SFX, Craft insufficient dust -> error SFX
	g.profile.collection["foxfire"] = 3
	g.profile.spirit_dust = 500
	g.shop_tab = "exchange"
	g.show_shop()
	await _settle(2)
	var rec_btn: Button = g.root.find_child("RecycleBtn_foxfire", true, false) as Button
	assert_not_null(rec_btn, "RecycleBtn_foxfire exists in Shop Exchange")
	if rec_btn != null:
		rec_btn.pressed.emit()
		await _settle(1)
		var rec_ok: Button = g.overlay.find_child("ShopConfirmRecycleConfirmBtn", true, false) as Button
		assert_not_null(rec_ok, "ShopConfirmRecycleConfirmBtn exists")
		before = g._sfx_pool_index
		if rec_ok != null:
			rec_ok.pressed.emit()
		assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Shop Recycle confirm triggers coin SFX")
		assert_true(_last_sfx_path(g).ends_with("sfx_coin.wav"), "Shop Recycle confirm plays sfx_coin.wav")
		await _settle(1)

	var craft_cid := ""
	for c_var in content.cards:
		var c_dict: Dictionary = c_var
		if str(c_dict.get("rarity", "")) == "Common":
			craft_cid = str(c_dict.id)
			break
	assert_ne(craft_cid, "", "Found craftable Common card for Shop Exchange test")
	var craft_btn: Button = g.root.find_child("CraftBtn_%s" % craft_cid, true, false) as Button
	assert_not_null(craft_btn, "CraftBtn_%s exists in Shop Exchange" % craft_cid)
	if craft_btn != null:
		craft_btn.pressed.emit()
		await _settle(1)
		var craft_ok: Button = g.overlay.find_child("ShopConfirmCraftConfirmBtn", true, false) as Button
		assert_not_null(craft_ok, "ShopConfirmCraftConfirmBtn exists")
		before = g._sfx_pool_index
		if craft_ok != null:
			craft_ok.pressed.emit()
		assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Shop Craft confirm triggers card_upgrade SFX")
		assert_true(_last_sfx_path(g).ends_with("sfx_card_upgrade.wav"), "Shop Craft confirm plays sfx_card_upgrade.wav")
		await _settle(1)

		# Insufficient dust error SFX on Craft confirm
		g.profile.spirit_dust = 0
		var craft_btn2: Button = g.root.find_child("CraftBtn_%s" % craft_cid, true, false) as Button
		if craft_btn2 != null:
			craft_btn2.pressed.emit()
			await _settle(1)
			var craft_ok2: Button = g.overlay.find_child("ShopConfirmCraftConfirmBtn", true, false) as Button
			before = g._sfx_pool_index
			if craft_ok2 != null:
				craft_ok2.pressed.emit()
			assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Shop Craft insufficient dust triggers error SFX")
			assert_true(_last_sfx_path(g).ends_with("sfx_error.wav"), "Shop Craft insufficient dust plays sfx_error.wav")

	# Shop insufficient-funds error SFX
	g.profile.gold = 0
	g.profile.spirit_jade = 0
	before = g._sfx_pool_index
	g._shop_deck_screen._buy_relic(rel, 999, 0, "Relic")
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_buy_relic insufficient funds triggers error SFX")
	assert_true(_last_sfx_path(g).ends_with("sfx_error.wav"), "_buy_relic insufficient funds plays sfx_error.wav")

	before = g._sfx_pool_index
	g._shop_deck_screen._buy_card(card, 999)
	assert_gt(_sfx_delta(before, g._sfx_pool_index, g._sfx_pool.size()), 0, "_buy_card insufficient funds triggers error SFX")
	assert_true(_last_sfx_path(g).ends_with("sfx_error.wav"), "_buy_card insufficient funds plays sfx_error.wav")

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 3: Battle Arenas, Battle/Deck Framing, Logos & Iconography Unity
# ------------------------------------------------------------------------------

func test_pillar3_arenas_battle_framing_deck_logos_and_camp():
	# 1. 5 distinct battle_arena_0..4.jpg
	assert_eq(SpiritGame.BATTLE_BACKGROUNDS.size(), 5, "5 battle arena backgrounds configured")
	for idx in 5:
		var expected := "battle_arena_%d.jpg" % idx
		assert_eq(SpiritGame.BATTLE_BACKGROUNDS[idx], expected, "Stage %d maps to %s" % [idx, expected])
		assert_true(ResourceLoader.exists("res://assets/backgrounds/" + expected), "%s exists on disk" % expected)

	var g := _make_game("en")
	await _settle(1)

	# 2. Battle FamiliarCompanion vs PlayerSidePanel zero overlap with active statuses/equipment/relics
	g.profile.equipment_slots = {"weapon": "emberBlade", "armor": "phoenixMail"}
	g.profile.relics = ["foxCharm", "ancientSeed", "ironThorns", "dragonScale"]
	g.begin_battle(0)
	g.combat.state.player.shield = 14
	g.combat.state.player.focus = 2
	g.combat.state.player.strength = 3
	g.combat.state["familiar_qi"] = 35
	g.combat.state["relic_resonances"] = ["res_thunder_mirror"]
	g.combat.state.enemies[0].intent = {"kind": "attack", "amount": 99}
	g.show_battle()
	await _settle(2)

	var fam_btn: Control = g.root.find_child("FamiliarCompanion", true, false) as Control
	var side_panel: Control = g.root.find_child("PlayerSidePanel", true, false) as Control
	var danger: Control = g.root.find_child("DangerWarningBadge", true, false) as Control
	var fam_pill: Control = g.root.find_child("FamiliarChargePill", true, false) as Control
	var fam_lbl: Label = g.root.find_child("FamiliarChargeLabel", true, false) as Label
	assert_not_null(fam_btn, "FamiliarCompanion exists")
	assert_not_null(side_panel, "PlayerSidePanel exists")
	assert_not_null(danger, "DangerWarningBadge exists")
	assert_not_null(fam_pill, "FamiliarChargePill exists")
	assert_not_null(fam_lbl, "FamiliarChargeLabel exists")
	if fam_btn != null and side_panel != null:
		var fam_rect := Rect2(fam_btn.position, fam_btn.size)
		var side_rect := Rect2(side_panel.position, side_panel.size)
		assert_false(fam_rect.intersects(side_rect),
			"FamiliarCompanion %s does not intersect PlayerSidePanel %s" % [str(fam_rect), str(side_rect)])
		assert_lte(fam_rect.end.x, side_rect.position.x,
			"FamiliarCompanion right (%.1f) <= PlayerSidePanel left (%.1f)" % [fam_rect.end.x, side_rect.position.x])
	if danger != null and fam_btn != null:
		assert_lte(danger.position.x + danger.size.x, fam_btn.position.x,
			"DangerWarningBadge clears FamiliarCompanion")
	g._leave_battle()

	# 3. Deck CardInfoBox at y=152 inside 176x304 + GradientTexture2D scrim + zero button clipping on multi-line Rares
	for cid in ["worldFlame", "samadhiFire", "mountainSeal"]:
		g.profile.collection[cid] = 2
	g.show_deck()
	await _settle(2)
	var vig: TextureRect = g.root.find_child("ArtBottomVignette", true, false) as TextureRect
	assert_not_null(vig, "Deck ArtBottomVignette is now a smooth GradientTexture2D TextureRect")
	if vig != null:
		assert_true(vig.texture is GradientTexture2D, "ArtBottomVignette uses GradientTexture2D")
	for cid in ["worldFlame", "samadhiFire", "mountainSeal"]:
		var inspect_btn: Control = g.root.find_child("InspectBtn_%s" % cid, true, false) as Control
		assert_not_null(inspect_btn, "Rare card %s InspectBtn rendered in Deck" % cid)
		if inspect_btn != null:
			var info_box: Control = inspect_btn.get_parent().get_parent().get_parent() as Control
			var tile: Control = info_box.get_parent() as Control
			assert_eq(tile.custom_minimum_size, Vector2(176, 304), "%s tile is 176x304" % cid)
			assert_almost_eq(info_box.position.y, 152.0, 0.5, "%s CardInfoBox starts at y=152" % cid)
			assert_lte(inspect_btn.get_global_rect().end.y, tile.get_global_rect().end.y + 1.0,
				"%s 44x44 buttons stay cleanly inside 304px tile (no clipping)" % cid)

	# 4. Localized logos (zh vs en) + Title/Account Medallions
	g.lang = "zh-Hans"
	g.show_title_screen()
	await _settle(2)
	var zh_logo: TextureRect = g.root.find_child("TitleScreenLogo", true, false) as TextureRect
	assert_not_null(zh_logo, "ZH TitleScreenLogo exists")
	if zh_logo != null and zh_logo.texture != null:
		assert_true(zh_logo.texture.resource_path.ends_with("spiritbound_logo_zh.png"),
			"ZH locale renders spiritbound_logo_zh.png (got %s)" % zh_logo.texture.resource_path)
	assert_not_null(g.root.find_child("TitleCrestMedallion", true, false), "TitleCrestMedallion exists")

	g.lang = "en"
	g.show_title_screen()
	await _settle(2)
	var en_logo: TextureRect = g.root.find_child("TitleScreenLogo", true, false) as TextureRect
	assert_not_null(en_logo, "EN TitleScreenLogo exists")
	if en_logo != null and en_logo.texture != null:
		assert_true(en_logo.texture.resource_path.ends_with("spiritbound_logo_en.png"),
			"EN locale renders spiritbound_logo_en.png (got %s)" % en_logo.texture.resource_path)

	g.show_account_setup()
	await _settle(2)
	assert_not_null(g.root.find_child("AccountCrestMedallion", true, false), "AccountCrestMedallion exists")

	# 5. Camp HeroQuickSwitchBtn bust AtlasTexture + HeroQuickRimHalo
	g.show_camp()
	await _settle(2)
	for h in g.content.HERO_CLASSES:
		var h_btn: Control = g.root.find_child("HeroQuickSwitchBtn_%s" % str(h.id), true, false) as Control
		assert_not_null(h_btn, "HeroQuickSwitchBtn_%s exists" % str(h.id))
		if h_btn != null:
			assert_not_null(h_btn.get_node_or_null("HeroQuickRimHalo"), "HeroQuickRimHalo exists on %s" % str(h.id))
			var port: TextureRect = h_btn.get_node_or_null("HeroQuickPortrait") as TextureRect
			assert_not_null(port, "HeroQuickPortrait exists on %s" % str(h.id))
			if port != null:
				assert_true(port.texture is AtlasTexture, "HeroQuickPortrait on %s uses bust-cropped AtlasTexture" % str(h.id))

	# 6. Shop relic/rune painted icon badges
	g.show_shop()
	await _settle(2)
	var relic_buy: Control = g.root.find_child("ShopRelicBuyBtn", true, false) as Control
	if relic_buy != null:
		var row_tr: Node = relic_buy.get_parent().find_child("TextureRect", true, false)
		# Badge panel holds a TextureRect child for painted relic art
		var found_tex := false
		for child in relic_buy.get_parent().get_children():
			for sub in child.find_children("*", "TextureRect", true, false):
				if (sub as TextureRect).texture != null:
					found_tex = true
		assert_true(found_tex, "Shop relic row renders painted TextureRect icon badge")

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 4: Mixed-Case Typography, Horizontal Scroll Cues & Calm Title Tray
# ------------------------------------------------------------------------------

func test_pillar4_title_case_compact_labels_deck_scroll_hints_and_title_tray():
	# 1. Zero ALL-CAPS in kind.* / element.* (content.gd & core.json)
	for key in ["kind.Attack", "kind.Skill", "kind.Power", "kind.Tactic", "kind.Curse",
		"element.fire", "element.spirit", "element.stone", "element.poison", "element.gale",
		"element.water", "element.thunder", "element.void", "element.wood", "element.earth", "element.celestial"]:
		var val: String = content.text(key, "en") if content.raw.get("locales", {}).get("en", {}).has(key) else content.ui(key, "en")
		assert_ne(val, val.to_upper(), "EN %s ('%s') is Title Case, not ALL-CAPS" % [key, val])

	# 2. Every card's _kind_element_compact_line() <= 41.5px at 10pt in LXGWWenKai-Medium.ttf across both locales
	var g := _make_game("en")
	await _settle(1)
	for lang_code in ["en", "zh-Hans"]:
		g.lang = lang_code
		for c_var in content.cards:
			var card: Dictionary = c_var
			var compact: String = g._kind_element_compact_line(card)
			var measured_w: float = g.font_cjk.get_string_size(compact, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			assert_lte(measured_w, 41.5,
				"[%s] Card %s compact label '%s' width (%.2fpx) <= 41.5px at 10pt" % [lang_code, str(card.id), compact, measured_w])

	# 3. DeckElementScrollWrap + horizontal scroll cues exist on expanded Deck tools
	g.show_deck()
	await _settle(1)
	g.deck_tools_expanded = true
	g.show_deck()
	await _settle(2)
	var wrap: Control = g.root.find_child("DeckElementScrollWrap", true, false) as Control
	var hint_l: Control = g.root.find_child("DeckElementScrollHintLeft", true, false) as Control
	var hint_r: Control = g.root.find_child("DeckElementScrollHintRight", true, false) as Control
	assert_not_null(wrap, "DeckElementScrollWrap exists")
	assert_not_null(hint_l, "DeckElementScrollHintLeft exists")
	assert_not_null(hint_r, "DeckElementScrollHintRight exists")
	if hint_l != null and hint_r != null:
		assert_false(hint_l.visible, "DeckElementScrollHintLeft hidden at scroll_horizontal == 0")
		assert_true(hint_r.visible, "DeckElementScrollHintRight visible at scroll_horizontal == 0")

	# 4. TitleAccountTray wraps TitleAuthRow & TitleOAuthStack within <= 366px in both locales
	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.account = {}
		g.show_title_screen()
		await _settle(2)
		var tray: Control = g.root.find_child("TitleAccountTray", true, false) as Control
		var auth_row: Control = g.root.find_child("TitleAuthRow", true, false) as Control
		var oauth_stack: Control = g.root.find_child("TitleOAuthStack", true, false) as Control
		assert_not_null(tray, "[%s] TitleAccountTray exists" % lang_code)
		assert_not_null(auth_row, "[%s] TitleAuthRow exists" % lang_code)
		assert_not_null(oauth_stack, "[%s] TitleOAuthStack exists" % lang_code)
		if tray != null and auth_row != null and oauth_stack != null:
			assert_true(tray.is_ancestor_of(auth_row), "[%s] TitleAccountTray wraps TitleAuthRow" % lang_code)
			assert_true(tray.is_ancestor_of(oauth_stack), "[%s] TitleAccountTray wraps TitleOAuthStack" % lang_code)
			assert_lte(tray.get_combined_minimum_size().x, 366.0,
				"[%s] TitleAccountTray width (%.1f) <= 366.0" % [lang_code, tray.get_combined_minimum_size().x])

	_cleanup_game(g)
