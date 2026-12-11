extends GutTest

# Milestone #030 Regression Suite:
# - Pillar 1: Active-combat audio guard, complete combat/current_screen_name teardown,
#             scoped pentatonic combo pitch, and true perspective ellipse RealmAura.
# - Pillar 2: Click-free loop boundaries (< 0.005 step) across all 12 looping WAVs,
#             IntroCutscene map_biome_0 upgrade & skip SFX, single-fire Settings SFX preview,
#             and newly wired tactile SFX across Auth/Battle/Camp/Map/Rewards.
# - Pillar 3: Mixed-case body font vs. Cinzel display font pairing, InkTransition dual fonts,
#             compact horizontal DeckElementScroll, zero <=9pt labels on Battle, and Settings fold.
# - Pillar 4: Grounded Xianxia battle backdrops, non-washed-out EnemyContactShadow layering,
#             FamiliarChargeLabel, Camp ink-wash dais, and BTN_ACTIVE_JADE / BTN_PRIMARY_LACQUER contrast.

const InkTransitionScript := preload("res://scripts/ink_transition.gd")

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
	await get_tree().process_frame
	await get_tree().process_frame

func after_all():
	content.clear_custom_cards()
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
	g.profile.account = {"id": "m30-test", "name": "Tester"}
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
	g.test_seed_override = 30030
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

func _last_sfx_player(g: SpiritGame) -> AudioStreamPlayer:
	var idx: int = (g._sfx_pool_index - 1 + g._sfx_pool.size()) % g._sfx_pool.size()
	return g._sfx_pool[idx]

func _assert_in_scroll_viewport(ctrl: Control, scroll: ScrollContainer, label_name: String) -> void:
	assert_not_null(ctrl, "%s exists inside SettingsScroll" % label_name)
	if ctrl == null or scroll == null:
		return
	var s_rect: Rect2 = scroll.get_global_rect()
	var c_rect: Rect2 = ctrl.get_global_rect()
	assert_true(c_rect.position.y >= s_rect.position.y - 2.0, "%s top (%.1f) >= scroll top (%.1f)" % [label_name, c_rect.position.y, s_rect.position.y])
	assert_true(c_rect.end.y <= s_rect.end.y + 2.0, "%s bottom (%.1f) <= scroll bottom (%.1f)" % [label_name, c_rect.end.y, s_rect.end.y])

func _read_wav_boundary_jump(res_path: String) -> float:
	var f := FileAccess.open(res_path, FileAccess.READ)
	if f == null:
		return -1.0
	var riff: String = f.get_buffer(4).get_string_from_ascii()
	if riff != "RIFF":
		f.close()
		return -1.0
	f.get_32() # chunk size
	var wave_tag: String = f.get_buffer(4).get_string_from_ascii()
	if wave_tag != "WAVE":
		f.close()
		return -1.0
	var channels := 1
	var bits_per_sample := 16
	var data_offset := -1
	var data_size := 0
	while f.get_position() + 8 <= f.get_length():
		var cid: String = f.get_buffer(4).get_string_from_ascii()
		var csize: int = f.get_32()
		var chunk_start: int = f.get_position()
		if cid == "fmt ":
			f.get_16() # format
			channels = f.get_16()
			f.get_32() # sample_rate
			f.get_32() # byte_rate
			f.get_16() # block_align
			bits_per_sample = f.get_16()
		elif cid == "data":
			data_offset = chunk_start
			data_size = csize
			break
		f.seek(chunk_start + csize + (csize % 2))
	if data_offset < 0 or bits_per_sample != 16 or channels <= 0:
		f.close()
		return -1.0
	var frame_bytes: int = channels * 2
	var total_frames: int = data_size / frame_bytes
	if total_frames < 2:
		f.close()
		return -1.0
	f.seek(data_offset)
	var first_frame: PackedByteArray = f.get_buffer(frame_bytes)
	f.seek(data_offset + (total_frames - 1) * frame_bytes)
	var last_frame: PackedByteArray = f.get_buffer(frame_bytes)
	f.close()
	var max_jump := 0.0
	for c in range(channels):
		var s0: int = first_frame.decode_s16(c * 2)
		var s1: int = last_frame.decode_s16(c * 2)
		max_jump = maxf(max_jump, absf(float(s0 - s1)) / 32767.0)
	return max_jump

# ------------------------------------------------------------------------------
# Pillar 1: Active-Combat Audio Guard, Combat/Screen Teardown & RealmAura Ellipse
# ------------------------------------------------------------------------------

func test_pillar1_active_combat_audio_guard_and_teardown():
	var g := _make_game("en")
	await _settle(1)

	# 1. Start battle -> verify screen name & active combat guard
	g.begin_battle(0)
	await _settle(1)
	assert_eq(g.current_screen_name, "battle", "show_battle() sets current_screen_name == 'battle'")
	assert_true(g._is_in_active_combat(), "_is_in_active_combat() is true during active player phase")

	# 2. Simulate battle ended (won/lost) while combat object is still alive
	for ended_phase in ["won", "lost"]:
		g.combat.state.phase = ended_phase
		assert_false(g._is_in_active_combat(), "_is_in_active_combat() is false when phase == '%s'" % ended_phase)
		g._play_music(false, 0)
		g.battle_music.stop()
		# Toggling music off then on must resume map_music, NEVER battle_music
		g._toggle_music_settings() # mute
		g._toggle_music_settings() # unmute
		assert_true(g.map_music.playing, "[%s] _toggle_music_settings keeps map_music playing" % ended_phase)
		assert_false(g.battle_music.playing, "[%s] _toggle_music_settings never launches battle_music" % ended_phase)
		# Changing music volume must keep map_music playing, NEVER battle_music
		g._change_music_volume(0.7)
		assert_true(g.map_music.playing, "[%s] _change_music_volume(0.7) keeps map_music playing" % ended_phase)
		assert_false(g.battle_music.playing, "[%s] _change_music_volume(0.7) never launches battle_music" % ended_phase)

	# 3. Scoped pentatonic combo pitch scaling
	g.combat.state.phase = "player"
	g.combat.state["turn_combo_count"] = 5
	g.play_sfx("card_play", 0.0, 0.0)
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.667, 0.01, "In-combat card_play scales pentatonically at combo 5")
	g.play_sfx("attack_slash", 0.0, 0.0)
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.667, 0.01, "In-combat attack_slash scales pentatonically at combo 5")
	g.play_sfx("card_upgrade", 0.0, 0.0)
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.001, "card_upgrade always plays at clean 1.0 pitch")
	g.play_sfx("card_draw", 0.0, 0.0)
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.001, "card_draw always plays at clean 1.0 pitch")
	# Out-of-combat (phase == won) -> card_play stays clean 1.0
	g.combat.state.phase = "won"
	g.play_sfx("card_play", 0.0, 0.0)
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.001, "Out-of-combat card_play stays at clean 1.0 pitch even with stale combo_count")

	# 4. _leave_battle() clears g.combat = null
	g._leave_battle()
	await _settle(1)
	assert_null(g.combat, "_leave_battle() clears g.combat to null")

	# 5. All 4 in_sandbox early exits in _advance_to_reward() clear g.combat = null
	var sandbox_modes: Array[Dictionary] = [
		{"name": "Tribulation", "mod": {"is_tribulation": true}},
		{"name": "Demon Pagoda", "mod": {"is_pagoda": true, "pagoda_floor": 1}},
		{"name": "Lethal Puzzle", "mod": {"is_puzzle": true, "puzzle_id": "puzzle_1"}},
		{"name": "Training Dummy", "mod": {}},
	]
	for mode_cfg in sandbox_modes:
		g.begin_battle(0)
		g.in_sandbox = true
		g.active_modifier = (mode_cfg["mod"] as Dictionary).duplicate(true)
		g.combat.state.phase = "won"
		g.battle_speed = 4.0
		g.profile["fast_combat"] = true
		await g._battle_screen._advance_to_reward()
		await _settle(1)
		assert_null(g.combat, "[%s] _advance_to_reward() sandbox exit clears g.combat" % str(mode_cfg["name"]))

	# 6. Rewards screen current_screen_name & _finish_reward() teardown
	g.begin_battle(0)
	g.combat.state.phase = "won"
	g.show_reward()
	await _settle(1)
	assert_eq(g.current_screen_name, "reward", "show_reward() sets current_screen_name == 'reward'")
	g.show_reward_details()
	await _settle(1)
	assert_eq(g.current_screen_name, "reward", "show_reward_details() sets current_screen_name == 'reward'")
	g._rewards_screen._finish_reward()
	await _settle(1)
	assert_null(g.combat, "_finish_reward() clears g.combat to null")

	# 7. show_account_setup() sets current_screen_name == "account_setup"
	g.show_account_setup()
	await _settle(1)
	assert_eq(g.current_screen_name, "account_setup", "show_account_setup() sets current_screen_name == 'account_setup'")

	_cleanup_game(g)

func test_pillar1_realm_aura_true_perspective_ellipse():
	var g := _make_game("en")
	await _settle(1)
	g.begin_battle(0)
	await _settle(2)

	var aura: Control = g.root.find_child("PlayerRealmAura", true, false) as Control
	assert_not_null(aura, "PlayerRealmAura exists on Battle screen")
	if aura != null:
		assert_eq(aura.size, Vector2(120, 48), "PlayerRealmAura control size is 120x48")
		var radii: Vector2 = aura.call("get_ellipse_radii")
		assert_almost_eq(radii.x, 52.8, 0.1, "RealmAura horizontal radius rx == 52.8")
		assert_almost_eq(radii.y, 18.24, 0.1, "RealmAura vertical radius ry == 18.24")
		assert_true(radii.y <= aura.size.y * 0.5, "RealmAura vertical radius stays strictly within 120x48 control")
		var draw_chip: Control = g.root.find_child("DrawPileChip", true, false) as Control
		assert_not_null(draw_chip, "DrawPileChip exists")
		if draw_chip != null:
			var aura_bottom_y: float = aura.get_global_rect().position.y + aura.size.y
			var hud_top_y: float = draw_chip.get_global_rect().position.y
			assert_true(aura_bottom_y <= hud_top_y + 2.0, "PlayerRealmAura bottom (%.1f) clears Draw/Energy HUD top (%.1f)" % [aura_bottom_y, hud_top_y])

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 2: Loop-Boundary Continuity, IntroCutscene Parity & Tactile SFX Coverage
# ------------------------------------------------------------------------------

func test_pillar2_all_12_looping_wavs_click_free_and_loop_forward():
	var loop_files: Array[String] = [
		"map_biome_0.wav", "map_biome_1.wav", "map_biome_2.wav",
		"map_biome_3.wav", "map_biome_4.wav", "map_biome_5.wav",
		"battle_stage_0.wav", "battle_stage_1.wav", "battle_stage_2.wav",
		"battle_stage_3.wav", "battle_stage_4.wav", "battle_tension_drums.wav",
	]
	for fname in loop_files:
		var path := "res://assets/audio/" + fname
		assert_true(ResourceLoader.exists(path), "%s exists" % fname)
		var stream := load(path) as AudioStreamWAV
		assert_not_null(stream, "%s loads as AudioStreamWAV" % fname)
		if stream != null:
			assert_eq(stream.loop_mode, AudioStreamWAV.LOOP_FORWARD, "%s uses hardware LOOP_FORWARD" % fname)
		var jump: float = _read_wav_boundary_jump(path)
		assert_true(jump >= 0.0 and jump < 0.005, "%s loop-boundary step %.5f < 0.005" % [fname, jump])

	# Verify dead low-fidelity legacy file is removed
	assert_false(FileAccess.file_exists("res://assets/audio/spirit-path-mobile.wav"), "Legacy spirit-path-mobile.wav is removed")

func test_pillar2_intro_settings_preview_and_newly_wired_tactile_sfx():
	var g := _make_game("en")
	await _settle(1)

	# 1. IntroCutscene loads map_biome_0.wav and IntroSkipBtn fires button SFX
	var intro: IntroCutscene = g.play_intro_cutscene()
	await _settle(1)
	var intro_audio: AudioStreamPlayer = intro.find_child("IntroAudioPlayer", true, false) as AudioStreamPlayer
	assert_not_null(intro_audio, "IntroAudioPlayer exists")
	if intro_audio != null and intro_audio.stream != null:
		assert_true(intro_audio.stream.resource_path.ends_with("map_biome_0.wav"), "IntroCutscene uses high-fidelity map_biome_0.wav")
	var skip_btn: Button = intro.find_child("IntroSkipBtn", true, false) as Button
	assert_not_null(skip_btn, "IntroSkipBtn exists")
	var before_idx: int = g._sfx_pool_index
	if skip_btn != null:
		skip_btn.pressed.emit()
	await _settle(1)
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "IntroSkipBtn fires exactly 1 button SFX")

	# 2. Settings SFX preview: unmuting SfxToggleBtn and pressing 40% fire EXACTLY 1 SFX at new volume
	g.sfx_muted = true
	g.profile.sfx_muted = true
	g.profile.sfx_volume = 0.0
	g._close_settings()
	g.show_settings()
	await _settle(2)
	var modal: Control = g.overlay.get_node_or_null("SettingsModal") as Control
	var sfx_toggle: Button = modal.find_child("SfxToggleBtn", true, false) as Button
	assert_not_null(sfx_toggle, "SfxToggleBtn exists")
	before_idx = g._sfx_pool_index
	sfx_toggle.pressed.emit()
	await _settle(1)
	assert_false(g.sfx_muted, "SfxToggleBtn unmutes SFX")
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "Unmuting SfxToggleBtn fires exactly 1 preview chime (zero double-SFX)")

	# Find 40% SFX button in refreshed SettingsModal
	modal = g.overlay.get_node_or_null("SettingsModal") as Control
	var sfx_40_btn: Button = null
	var all_btns := modal.find_children("*", "Button", true, false)
	for b in all_btns:
		var btn := b as Button
		if btn != null and btn.text == "40%":
			# Second 40% button is in SFX row (first is Music row)
			sfx_40_btn = btn
	assert_not_null(sfx_40_btn, "40% SFX volume button exists")
	before_idx = g._sfx_pool_index
	sfx_40_btn.pressed.emit()
	await _settle(1)
	assert_almost_eq(float(g.profile.sfx_volume), 0.4, 0.01, "40% SFX button updates sfx_volume to 0.4")
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "40% SFX button fires exactly 1 preview chime")
	assert_lt(_last_sfx_player(g).volume_db, -10.0, "40% SFX preview chime plays attenuated at new volume")
	g._close_settings()

	# 3. DeleteAccountConfirmBtn fires exactly 1 SFX
	g.profile.sfx_volume = 1.0
	g.show_delete_account_modal()
	await _settle(1)
	var del_btn: Button = g.overlay.find_child("DeleteAccountConfirmBtn", true, false) as Button
	assert_not_null(del_btn, "DeleteAccountConfirmBtn exists")
	var del_conns: Array = del_btn.pressed.get_connections()
	assert_eq(del_conns.size(), 1, "DeleteAccountConfirmBtn has exactly 1 pressed connection (zero double-SFX)")
	g._free_node_safe(g.overlay.get_node_or_null("DeleteAccountModal"))

	# 4. AuthModal tabs & submit emit tactile SFX
	g.show_auth_modal()
	await _settle(1)
	var auth_signup: Button = g.overlay.find_child("AuthTabSignup", true, false) as Button
	var auth_submit: Button = g.overlay.find_child("AuthSubmitBtn", true, false) as Button
	before_idx = g._sfx_pool_index
	auth_signup.pressed.emit()
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "AuthTabSignup fires tab_switch SFX")
	before_idx = g._sfx_pool_index
	auth_submit.pressed.emit()
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "AuthSubmitBtn fires button SFX")
	g._close_auth_modal()

	# 5. Battle DrawPileChip fires tactile SFX
	g.begin_battle(0)
	await _settle(1)
	var draw_chip: Control = g.root.find_child("DrawPileChip", true, false) as Control
	var chip_btn: Button = draw_chip.find_children("*", "Button", true, false)[0] as Button
	before_idx = g._sfx_pool_index
	chip_btn.pressed.emit()
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "Battle DrawPileChip fires button SFX")
	g._leave_battle()
	await _settle(1)

	# 6. Camp Leaderboard tabs/refresh/scope, Meridian branch tab & Card Fusion option emit tactile SFX
	g._camp_screen.show_leaderboard_modal()
	await _settle(1)
	var lb_tab: Button = g.overlay.find_child("LeaderboardTab_daily_trial", true, false) as Button
	var lb_refresh: Button = g.overlay.find_child("LeaderboardRefreshBtn", true, false) as Button
	var lb_scope: Button = g.overlay.find_child("LeaderboardScope_friends", true, false) as Button
	assert_not_null(lb_tab, "LeaderboardTab_daily_trial exists")
	assert_not_null(lb_refresh, "LeaderboardRefreshBtn exists")
	assert_not_null(lb_scope, "LeaderboardScope_friends exists")
	before_idx = g._sfx_pool_index
	lb_tab.pressed.emit()
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "LeaderboardTab fires tab_switch SFX")
	before_idx = g._sfx_pool_index
	lb_refresh.pressed.emit()
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "LeaderboardRefreshBtn fires button SFX")
	before_idx = g._sfx_pool_index
	lb_scope.pressed.emit()
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "LeaderboardScope fires tab_switch SFX")
	g._free_node_safe(g.overlay.get_node_or_null("LeaderboardModal"))

	g._camp_screen.show_meridian_modal()
	await _settle(1)
	var du_tab: Button = g.overlay.find_child("MeridianTab_du", true, false) as Button
	assert_not_null(du_tab, "MeridianTab_du exists")
	before_idx = g._sfx_pool_index
	du_tab.pressed.emit()
	assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "MeridianTab_du fires tab_switch SFX")
	g._camp_screen._close_meridian_modal()

	g._camp_screen.show_card_fusion_modal()
	await _settle(1)
	var fusion_btns := g.overlay.find_children("CardFusionOptBtn_*", "Button", true, false)
	assert_gt(fusion_btns.size(), 0, "CardFusionOptBtn exists")
	if not fusion_btns.is_empty():
		before_idx = g._sfx_pool_index
		(fusion_btns[0] as Button).pressed.emit()
		assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "CardFusionOptBtn fires button SFX")
	g._free_node_safe(g.overlay.get_node_or_null("CardFusionModal"))

	# 7. Rewards Open Chest button fires tactile SFX immediately
	g.show_reward()
	await _settle(1)
	var open_btn: Button = null
	for b in g.root.find_children("*", "Button", true, false):
		var btn := b as Button
		if btn != null and btn.text == g.t("ui.open_chest"):
			open_btn = btn
			break
	assert_not_null(open_btn, "Rewards Open Chest button exists")
	if open_btn != null:
		before_idx = g._sfx_pool_index
		open_btn.pressed.emit()
		assert_eq(_sfx_delta(before_idx, g._sfx_pool_index, g._sfx_pool.size()), 1, "Rewards Open Chest button fires immediate tactile button SFX")

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 3: Typography Pairing, InkTransition Dual Fonts, Compact Deck & Zero <=9pt
# ------------------------------------------------------------------------------

func test_pillar3_font_pairing_ink_transition_deck_scroll_and_no_sub10pt():
	# 1. Body vs. Display font pairing
	var body_font: Font = SpiritContent.load_body_font()
	var display_font: Font = SpiritContent.load_display_font()
	var game_font: Font = SpiritContent.load_game_font()
	assert_not_null(body_font, "load_body_font() returns valid font")
	assert_not_null(display_font, "load_display_font() returns valid font")
	assert_true(body_font.resource_path.ends_with("LXGWWenKai-Medium.ttf"), "Body font is mixed-case LXGWWenKai-Medium.ttf")
	assert_true(game_font.resource_path.ends_with("LXGWWenKai-Medium.ttf"), "load_game_font() delegates to LXGWWenKai-Medium.ttf")
	assert_true(display_font.resource_path.ends_with("Cinzel-SemiBold.ttf"), "Display font is Cinzel-SemiBold.ttf")
	assert_gt((display_font as FontFile).fallbacks.size(), 0, "Display font carries CJK fallback")

	# 2. InkTransition uses Cinzel on title & LXGW on seal/sub even when passed only load_game_font()
	var ink_legacy: Control = InkTransitionScript.new(2, "Mistwood Peak", "Ascend the Ridge", "en", SpiritContent.load_game_font())
	add_child(ink_legacy)
	await _settle(1)
	var t_lbl: Label = ink_legacy.find_child("InkTransitionTitle", true, false) as Label
	var s_lbl: Label = ink_legacy.find_child("InkTransitionSeal", true, false) as Label
	var sub_lbl: Label = ink_legacy.find_child("InkTransitionSub", true, false) as Label
	assert_true(t_lbl.get_theme_font("font").resource_path.ends_with("Cinzel-SemiBold.ttf"), "InkTransitionTitle uses Cinzel-SemiBold even with legacy 5-arg call")
	assert_true(s_lbl.get_theme_font("font").resource_path.ends_with("LXGWWenKai-Medium.ttf"), "InkTransitionSeal uses LXGWWenKai-Medium")
	assert_true(sub_lbl.get_theme_font("font").resource_path.ends_with("LXGWWenKai-Medium.ttf"), "InkTransitionSub uses LXGWWenKai-Medium")
	ink_legacy.queue_free()
	await _settle(1)

	# 3. Compact DeckElementScroll + zero <=9pt on Battle + Settings fold in both locales
	for lang_code in ["zh-Hans", "en"]:
		var g := _make_game(lang_code)
		await _settle(1)

		# Deck expanded tools drawer (show_deck resets expanded state on initial screen entry)
		g.show_deck()
		g.deck_tools_expanded = true
		g.show_deck()
		await _settle(2)
		var elem_scroll: TouchScrollContainer = g.root.find_child("DeckElementScroll", true, false) as TouchScrollContainer
		var elem_grid: GridContainer = g.root.find_child("DeckElementChips", true, false) as GridContainer
		assert_not_null(elem_scroll, "[%s] DeckElementScroll exists" % lang_code)
		assert_not_null(elem_grid, "[%s] DeckElementChips exists" % lang_code)
		if elem_scroll != null and elem_grid != null:
			assert_true(elem_scroll.is_ancestor_of(elem_grid), "[%s] DeckElementScroll wraps DeckElementChips" % lang_code)
			assert_eq(elem_grid.columns, 9, "[%s] DeckElementChips uses single row (9 columns)" % lang_code)
			assert_true(elem_scroll.custom_minimum_size.y <= 52.0, "[%s] DeckElementScroll height <= 52px" % lang_code)
			for ch in elem_grid.get_children():
				var btn := ch as Button
				assert_not_null(btn, "[%s] Element chip is a Button" % lang_code)
				if btn != null:
					assert_true(btn.custom_minimum_size.y >= 44.0, "[%s] %s height >= 44pt" % [lang_code, btn.name])

		# Battle screen: 0 labels <= 9pt
		g.begin_battle(0)
		await _settle(2)
		var sub10_nodes: Array[String] = []
		for lbl in g.root.find_children("*", "Label", true, false):
			var l := lbl as Label
			if l == null or not l.visible or l.text.strip_edges().is_empty():
				continue
			var fs: int = l.get_theme_font_size("font_size")
			if fs > 0 and fs <= 9:
				sub10_nodes.append("%s(%dpt)" % [l.name, fs])
		assert_eq(sub10_nodes.size(), 0, "[%s] Battle screen has 0 labels <= 9pt (found: %s)" % [lang_code, ", ".join(sub10_nodes)])
		g._leave_battle()
		await _settle(1)

		# SettingsModal above-the-fold verification (linked account includes DeleteAccountBtn)
		g.profile.account = {
			"id": "acc-m30", "name": "M30Tester", "provider": "apple",
			"user_id": "uid-m30", "email": "m30@example.com", "linked_at": 1700000000
		}
		g._close_settings()
		g.show_settings()
		await _settle(3)
		var modal: Control = g.overlay.get_node_or_null("SettingsModal") as Control
		var scroll: TouchScrollContainer = modal.find_child("SettingsScroll", true, false) as TouchScrollContainer
		assert_eq(scroll.scroll_vertical, 0, "[%s] SettingsScroll starts at 0" % lang_code)
		_assert_in_scroll_viewport(modal.find_child("MusicToggleBtn", true, false) as Control, scroll, "[%s] MusicToggleBtn" % lang_code)
		_assert_in_scroll_viewport(modal.find_child("SfxToggleBtn", true, false) as Control, scroll, "[%s] SfxToggleBtn" % lang_code)
		_assert_in_scroll_viewport(modal.find_child("PrivacyPolicyBtn", true, false) as Control, scroll, "[%s] PrivacyPolicyBtn" % lang_code)
		_assert_in_scroll_viewport(modal.find_child("TermsOfServiceBtn", true, false) as Control, scroll, "[%s] TermsOfServiceBtn" % lang_code)
		_assert_in_scroll_viewport(modal.find_child("DeleteAccountBtn", true, false) as Control, scroll, "[%s] DeleteAccountBtn" % lang_code)

		_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 4: Grounded Xianxia Staging, Crisp Shadows, Familiar %, Camp Dais & Palette
# ------------------------------------------------------------------------------

func test_pillar4_staging_layering_familiar_charge_camp_dais_and_palette():
	var g := _make_game("en")
	await _settle(1)

	# 1. BATTLE_BACKGROUNDS mapping & legacy files retained on disk
	assert_eq(SpiritGame.BATTLE_BACKGROUNDS, ["battle_arena_0.jpg", "battle_arena_1.jpg", "battle_arena_2.jpg", "battle_arena_3.jpg", "battle_arena_4.jpg"],
		"BATTLE_BACKGROUNDS uses 5 distinct horizon-grounded Xianxia battle arenas")
	assert_true(ResourceLoader.exists("res://assets/backgrounds/battle_stage_0.png"), "battle_stage_0.png retained on disk")
	assert_true(ResourceLoader.exists("res://assets/backgrounds/battle_stage_4.png"), "battle_stage_4.png retained on disk")

	# 2. Enemy layering (Pedestal 0 < ContactShadow 1 < MonsterSprite 2) & FamiliarChargeLabel
	g.begin_battle(0)
	g.combat.state["familiar_qi"] = 45
	g.show_battle()
	await _settle(2)
	var enemy_unit: Control = g.root.find_child("Enemy_0", true, false) as Control
	var ped: CanvasItem = enemy_unit.get_node_or_null("EnemyPedestalAura") as CanvasItem
	var shad: CanvasItem = enemy_unit.get_node_or_null("EnemyContactShadow") as CanvasItem
	var spr: CanvasItem = enemy_unit.get_node_or_null("MonsterSprite") as CanvasItem
	assert_eq(ped.z_index, 0, "EnemyPedestalAura z_index == 0")
	assert_eq(shad.z_index, 1, "EnemyContactShadow z_index == 1")
	assert_eq(spr.z_index, 2, "MonsterSprite z_index == 2")

	var fam_lbl: Label = g.root.find_child("FamiliarChargeLabel", true, false) as Label
	assert_not_null(fam_lbl, "FamiliarChargeLabel exists on FamiliarCompanion")
	if fam_lbl != null:
		assert_true(fam_lbl.visible, "FamiliarChargeLabel visible when familiar_qi < 100")
		assert_eq(fam_lbl.text, "45%", "FamiliarChargeLabel displays live charge '%'")
	g.combat.state["familiar_qi"] = 100
	g.show_battle()
	await _settle(2)
	fam_lbl = g.root.find_child("FamiliarChargeLabel", true, false) as Label
	assert_false(fam_lbl.visible, "FamiliarChargeLabel hides when FamiliarReadyBadge is active at 100%")
	assert_not_null(g.root.find_child("FamiliarReadyBadge", true, false), "FamiliarReadyBadge shows at 100%")
	g._leave_battle()
	await _settle(1)

	# 3. Camp HeroSpotlightPedestalRing is a TextureRect beneath HeroSpotlightContactShadow
	g.camp_tab = "character"
	g.show_camp()
	await _settle(2)
	var dais := g.root.find_child("HeroSpotlightPedestalRing", true, false)
	var shadow := g.root.find_child("HeroSpotlightContactShadow", true, false)
	assert_true(dais is TextureRect, "HeroSpotlightPedestalRing is an organic TextureRect ink-wash dais")
	assert_not_null(shadow, "HeroSpotlightContactShadow exists")
	if dais != null and shadow != null:
		assert_lt(dais.get_index(), shadow.get_index(), "HeroSpotlightPedestalRing layers beneath HeroSpotlightContactShadow")

	# 4. Title & Account Setup use unified Mistwood ScreenAtmosphere + radial jade halo
	g.show_title_screen()
	await _settle(1)
	assert_not_null(g.root.get_node_or_null("ScreenAtmosphere"), "Title screen uses ScreenAtmosphere")
	assert_not_null(g.root.find_child("TitleCrestHalo", true, false), "Title screen has TitleCrestHalo")

	g.show_account_setup()
	await _settle(1)
	assert_not_null(g.root.get_node_or_null("ScreenAtmosphere"), "Account setup uses ScreenAtmosphere")
	assert_not_null(g.root.find_child("AccountCrestHalo", true, false), "Account setup has AccountCrestHalo")

	# 5. Palette contrast WCAG AA (>= 4.5:1 against ivory ink)
	var jade_contrast: float = g.contrast_ratio(SpiritGame.BTN_ACTIVE_JADE, Color("fff5dc"))
	var lacquer_contrast: float = g.contrast_ratio(SpiritGame.BTN_PRIMARY_LACQUER, SpiritGame.TEXT)
	assert_true(jade_contrast >= 4.5, "BTN_ACTIVE_JADE contrast (%.2f:1) >= 4.5:1" % jade_contrast)
	assert_true(lacquer_contrast >= 4.5, "BTN_PRIMARY_LACQUER contrast (%.2f:1) >= 4.5:1" % lacquer_contrast)

	_cleanup_game(g)
