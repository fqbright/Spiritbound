extends GutTest

# ==============================================================================
# Milestone #029: Flagship Audio Mixing & Tactile Feedback, Grounded Battle
# Staging & Unified Ink-Wash Atmosphere, and Mobile Layout Craft
# ==============================================================================

var content: SpiritContent
var had_real_save: bool
var real_save_text: String

func before_all() -> void:
	content = SpiritContent.new()
	had_real_save = FileAccess.file_exists(SpiritSave.PATH)
	if had_real_save:
		real_save_text = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()

func after_each() -> void:
	content.clear_custom_cards()
	await get_tree().process_frame
	await get_tree().process_frame

func after_all() -> void:
	content.clear_custom_cards()
	if had_real_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(real_save_text)
	else:
		SpiritSave.reset()

func _make_game(lang := "zh-Hans", add_to_tree := true) -> SpiritGame:
	var g := SpiritGame.new()
	g.content = content
	if add_to_tree:
		add_child_autofree(g)
	else:
		g.root = Control.new()
		g.overlay = Control.new()
		g.add_child(g.root)
		g.add_child(g.overlay)
		g._build_audio()
	g.lang = lang
	g.profile = SpiritSave.defaults(content)
	g.profile.language = lang
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true, "rune_resonance": true}
	g.muted = false
	g.sfx_muted = false
	g.test_day_override = 20000
	g.test_seed_override = 29001
	g.custom_minimum_size = Vector2(390, 844)
	g.size = Vector2(390, 844)
	if not add_to_tree:
		g.root.custom_minimum_size = Vector2(390, 844)
		g.root.size = Vector2(390, 844)
		g.overlay.custom_minimum_size = Vector2(390, 844)
		g.overlay.size = Vector2(390, 844)
	return g

func _cleanup_game(g: SpiritGame) -> void:
	if g != null and is_instance_valid(g):
		g.shutdown_for_exit()
		if not g.is_inside_tree():
			g.free()

func _settle(frames := 2) -> void:
	for i in frames:
		await get_tree().process_frame

func _last_sfx_player(g: SpiritGame) -> AudioStreamPlayer:
	if g._sfx_pool.is_empty():
		return null
	var prev_idx: int = posmod(g._sfx_pool_index - 1, g._sfx_pool.size())
	return g._sfx_pool[prev_idx]

func _assert_in_scroll_viewport(ctrl: Control, scroll: ScrollContainer, label_tag: String) -> void:
	assert_not_null(ctrl, "%s exists" % label_tag)
	if ctrl == null:
		return
	var s_rect := Rect2(scroll.global_position, scroll.size)
	var c_rect := Rect2(ctrl.global_position, ctrl.size)
	assert_true(c_rect.position.y >= s_rect.position.y - 2.0,
		"%s top (%.1f) >= scroll top (%.1f)" % [label_tag, c_rect.position.y, s_rect.position.y])
	assert_true(c_rect.end.y <= s_rect.end.y + 2.0,
		"%s bottom (%.1f) <= scroll bottom (%.1f)" % [label_tag, c_rect.end.y, s_rect.end.y])

# ------------------------------------------------------------------------------
# Pillar 1.1: Audio Decoupling (Music Mute != SFX Mute) & Dead Helper Removed
# ------------------------------------------------------------------------------

func test_audio_decoupling_music_mute_does_not_silence_sfx():
	var g := _make_game("en", true)
	await _settle(1)

	# Dead _play_biome_soundscape helper removed
	assert_false(g.has_method("_play_biome_soundscape"), "Dead _play_biome_soundscape() helper is removed")

	# Start playing map music, then mute Music via _toggle_music_settings()
	g._play_music(false, 0)
	g._toggle_music_settings()
	assert_true(g.muted, "Music is muted after _toggle_music_settings()")
	assert_false(g.sfx_muted, "SFX remains unmuted when Music is toggled off")

	var idx_before: int = g._sfx_pool_index
	g.play_sfx("button", 0.0, -7.0)
	assert_ne(g._sfx_pool_index, idx_before, "play_sfx() still fires when Music is muted via toggle")
	var last_p := _last_sfx_player(g)
	assert_not_null(last_p, "SFX pool player exists")
	assert_true(last_p.stream != null and last_p.stream.resource_path.ends_with("sfx_button.wav"),
		"play_sfx('button') played sfx_button.wav while Music is muted")

	# Unmute, then mute Music via _change_music_volume(0.0)
	g._toggle_music_settings()
	g._change_music_volume(0.0)
	assert_true(g.muted, "Music is muted at volume 0.0")
	var idx_before2: int = g._sfx_pool_index
	g.play_sfx("coin", 0.0, -4.0)
	assert_ne(g._sfx_pool_index, idx_before2, "play_sfx() still fires when music_volume == 0.0")

	# Restore music, then mute SFX -> SFX silenced while Music stays unmuted
	g._change_music_volume(1.0)
	g._toggle_sfx_settings()
	assert_true(g.sfx_muted, "SFX is muted")
	assert_false(g.muted, "Music remains unmuted when SFX is muted")
	var idx_before3: int = g._sfx_pool_index
	g.play_sfx("button", 0.0, -7.0)
	assert_eq(g._sfx_pool_index, idx_before3, "play_sfx() does NOT fire when sfx_muted == true")

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 1.2: Global Tactile UI Audio & Zero Double-SFX on Tabs
# ------------------------------------------------------------------------------

func test_tactile_ui_audio_button_and_tab_bar_single_sfx():
	var g := _make_game("en", true)
	await _settle(1)

	# Pressing _button() triggers sfx_button
	var clicked := [false]
	var btn := g._button("Test", func(): clicked[0] = true)
	g.root.add_child(btn)
	var idx_before: int = g._sfx_pool_index
	btn.pressed.emit()
	assert_true(clicked[0], "_button callback fired")
	assert_eq(g._sfx_pool_index, (idx_before + 1) % g._sfx_pool.size(), "_button fires exactly 1 SFX")
	var p_btn := _last_sfx_player(g)
	assert_true(p_btn.stream != null and p_btn.stream.resource_path.ends_with("sfx_button.wav"),
		"_button plays sfx_button.wav")

	# Pressing an inactive _tab_bar() tab triggers sfx_tab_switch ONLY (zero double-play!)
	var picked := [""]
	var bar := g._shop_deck_screen._tab_bar([["a", "Tab A"], ["b", "Tab B"]], "a", func(id): picked[0] = id)
	g.root.add_child(bar)
	var tab_b: Button = bar.find_child("TabBtn_b", true, false) as Button
	assert_not_null(tab_b, "Inactive TabBtn_b exists")
	var idx_tab_before: int = g._sfx_pool_index
	tab_b.pressed.emit()
	assert_eq(picked[0], "b", "Tab callback fired for 'b'")
	assert_eq(g._sfx_pool_index, (idx_tab_before + 1) % g._sfx_pool.size(),
		"Inactive tab fires exactly 1 SFX (no button + tab_switch double-SFX)")
	var p_tab := _last_sfx_player(g)
	assert_true(p_tab.stream != null and p_tab.stream.resource_path.ends_with("sfx_tab_switch.wav"),
		"Inactive tab plays sfx_tab_switch.wav")

	# Pressing the already-active tab plays zero SFX
	var tab_a: Button = bar.find_child("TabBtn_a", true, false) as Button
	var idx_active_before: int = g._sfx_pool_index
	tab_a.pressed.emit()
	assert_eq(g._sfx_pool_index, idx_active_before, "Active tab tap fires 0 SFX")

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 1.3: Dual-Player A/B Crossfade, Stranded-Loop Guard & IntroCutscene
# ------------------------------------------------------------------------------

func test_ab_crossfade_and_stranded_loop_guard():
	var g := _make_game("en", true)
	await _settle(1)

	assert_almost_eq(SpiritGame.MUSIC_CROSSFADE_SEC, 0.65, 0.001, "MUSIC_CROSSFADE_SEC bumped to 0.65s")
	assert_not_null(g._music_fade_out_player, "_music_fade_out_player created in _build_audio()")

	# Start chapter 0 map music (may already be mid-fade-in from _ready())
	g._play_music(false, 0)
	assert_eq(g.map_music.stream, g.map_music_streams[0], "Initial map stream is biome 0")
	assert_true(g.map_music.playing, "map_music is playing")
	assert_lt(g.map_music.volume_db, g._music_base_db(), "Initial map music fades in below target dB")

	# Scroll to chapter 1 -> A/B crossfade moves biome 0 onto _music_fade_out_player and biome 1 onto map_music synchronously
	var gen_before_switch: int = g._music_fade_gen
	g._play_music(false, 1)
	assert_gt(g._music_fade_gen, gen_before_switch, "Biome crossfade increments _music_fade_gen")
	assert_eq(g.map_music.stream, g.map_music_streams[1], "map_music immediately switches to biome 1")
	assert_true(g.map_music.playing, "map_music plays new biome 1 stream immediately on crossfade")
	assert_almost_eq(g.map_music.volume_db, SpiritGame.MUSIC_SILENT_DB, 0.5, "map_music biome 1 starts equal-power crossfade at MUSIC_SILENT_DB before ramping")
	assert_eq(g._music_fade_out_player.stream, g.map_music_streams[0], "_music_fade_out_player holds outgoing biome 0")
	assert_true(g._music_fade_out_player.playing, "_music_fade_out_player plays during crossfade")

	# Immediately enter battle BEFORE the 0.65s biome crossfade completes!
	var gen_before_battle: int = g._music_fade_gen
	g._play_music(true, 0)
	assert_gt(g._music_fade_gen, gen_before_battle, "Entering battle bumps _music_fade_gen again")
	assert_eq(g.battle_music.stream, g.battle_music_streams[0], "battle_music switches to stage 0")
	assert_true(g.battle_music.playing, "battle_music starts playing")
	assert_almost_eq(g.battle_music.volume_db, SpiritGame.MUSIC_SILENT_DB, 0.5, "battle_music starts equal-power crossfade at MUSIC_SILENT_DB")
	assert_not_null(g._music_fade_tween, "New crossfade tween is active")

	# Wait for the 0.65s crossfade tween to finish and verify _music_fade_out_player is stopped & cleared (never stranded!)
	await get_tree().create_timer(SpiritGame.MUSIC_CROSSFADE_SEC + 0.15).timeout
	await _settle(2)
	assert_false(g._music_fade_out_player.playing, "_music_fade_out_player stopped after transition (never stranded)")
	assert_null(g._music_fade_out_player.stream, "_music_fade_out_player stream cleared after stop")
	assert_almost_eq(g._music_fade_out_player.volume_db, SpiritGame.MUSIC_SILENT_DB, 0.5, "_music_fade_out_player sits at MUSIC_SILENT_DB")
	assert_false(g.map_music.playing, "map_music stopped after battle crossfade completes")
	assert_true(g.battle_music.playing, "battle_music continues playing cleanly")
	assert_almost_eq(g.battle_music.volume_db, g._effective_battle_music_db(), 0.5, "battle_music reaches target dB after crossfade")

	# Battle-to-battle same-player stage switch (stage 0 -> stage 1) also crossfades from -32.0 dB and resets combat tension flags
	g._boss_phase_music_active = true
	g._low_hp_tension_active = true
	g._play_music(true, 1)
	assert_false(g._boss_phase_music_active, "Switching battle stage resets _boss_phase_music_active")
	assert_false(g._low_hp_tension_active, "Switching battle stage resets _low_hp_tension_active")
	assert_eq(g.battle_music.stream, g.battle_music_streams[1], "battle_music switches to stage 1")
	assert_true(g.battle_music.playing, "battle_music plays stage 1 immediately")
	assert_almost_eq(g.battle_music.volume_db, SpiritGame.MUSIC_SILENT_DB, 0.5, "battle_music stage 1 starts equal-power crossfade at MUSIC_SILENT_DB")
	assert_eq(g._music_fade_out_player.stream, g.battle_music_streams[0], "_music_fade_out_player holds outgoing stage 0")
	assert_true(g._music_fade_out_player.playing, "_music_fade_out_player plays outgoing stage 0 during battle switch")
	await get_tree().create_timer(SpiritGame.MUSIC_CROSSFADE_SEC + 0.15).timeout
	await _settle(2)
	assert_false(g._music_fade_out_player.playing, "_music_fade_out_player stopped after battle stage crossfade")
	assert_almost_eq(g.battle_music.volume_db, g._effective_battle_music_db(), 0.5, "battle_music stage 1 reaches target dB")

	# Unmuting via Settings during special-mode combat preserves _current_battle_stage_idx (not profile.position % 5)
	g.profile.position = 0
	g.combat = SpiritCombat.new(content)
	g.combat.create(2901, content.encounters[0], content.raw.startingDeck, 40)
	g._play_music(true, 3)
	assert_eq(g._current_battle_stage_idx, 3, "_current_battle_stage_idx tracks special-mode stage 3")
	g._toggle_music_settings() # mute
	assert_true(g.muted, "Music muted via settings")
	g._toggle_music_settings() # unmute
	assert_false(g.muted, "Music unmuted via settings")
	assert_eq(g.battle_music.stream, g.battle_music_streams[3], "_toggle_music_settings unmute preserves stage 3 track")
	assert_true(g.battle_music.playing, "battle_music resumes playing on unmute")
	g._change_music_volume(0.0) # mute via volume
	g._change_music_volume(0.5) # restore via volume
	assert_eq(g.battle_music.stream, g.battle_music_streams[3], "_change_music_volume restore preserves stage 3 track")
	assert_true(g.battle_music.playing, "battle_music resumes playing on volume restore")

	_cleanup_game(g)

func test_intro_cutscene_audio_parity_and_settings_replay_resume():
	var g := _make_game("en", true)
	await _settle(1)

	# 1. Muted profile keeps IntroAudioPlayer silent
	g.muted = true
	g.profile.music_muted = true
	g.profile.music_volume = 0.0
	var intro_muted := g.play_intro_cutscene()
	await _settle(2)
	var ap_muted: AudioStreamPlayer = intro_muted.get_node_or_null("IntroAudioPlayer") as AudioStreamPlayer
	assert_not_null(ap_muted, "IntroAudioPlayer exists when muted")
	if ap_muted != null:
		assert_eq(String(ap_muted.bus), "Music", "IntroAudioPlayer routes to Music bus")
		assert_false(ap_muted.playing, "Muted IntroCutscene does not play audio")
		assert_lte(ap_muted.volume_db, -79.0, "Muted IntroAudioPlayer sits at <= -79 dB")
	intro_muted._finish_intro(true)
	await _settle(2)

	# 2. Unmuted profile at 0.5 volume plays on Music bus at proper headroom
	g.muted = false
	g.profile.music_muted = false
	g.profile.music_volume = 0.5
	var intro_loud := g.play_intro_cutscene()
	await _settle(2)
	var ap_loud: AudioStreamPlayer = intro_loud.get_node_or_null("IntroAudioPlayer") as AudioStreamPlayer
	assert_not_null(ap_loud, "IntroAudioPlayer exists when unmuted")
	if ap_loud != null:
		assert_eq(String(ap_loud.bus), "Music", "Unmuted IntroAudioPlayer routes to Music bus")
		assert_true(ap_loud.playing, "Unmuted IntroCutscene plays audio")
		var expected_db: float = SpiritGame.MUSIC_HEADROOM_DB + linear_to_db(0.5)
		assert_almost_eq(ap_loud.volume_db, expected_db, 0.1, "Unmuted IntroAudioPlayer matches MUSIC_HEADROOM_DB + linear_to_db(vol)")
	intro_loud._finish_intro(true)
	await _settle(2)

	# 3. Replaying from SettingsModal stops active music during intro and resumes it on completion
	g.profile.music_volume = 1.0
	g._play_music(false, 0)
	assert_true(g.map_music.playing, "Map music playing before Settings ReplayIntroBtn")
	g.show_settings()
	await _settle(2)
	var replay_btn: Button = g.overlay.find_child("ReplayIntroBtn", true, false) as Button
	assert_not_null(replay_btn, "ReplayIntroBtn exists in SettingsModal")
	replay_btn.pressed.emit()
	await _settle(2)
	assert_false(g.map_music.playing, "Map music stops while IntroCutscene plays")
	var active_intro: IntroCutscene = g.get_node_or_null("IntroCutscene") as IntroCutscene
	assert_not_null(active_intro, "IntroCutscene spawned from ReplayIntroBtn")
	if active_intro != null:
		active_intro._finish_intro(true)
	await _settle(2)
	assert_true(g.map_music.playing, "Map music resumes after Settings ReplayIntroBtn completes")
	g._close_settings()
	await _settle(1)

	# 4. Replaying from SettingsModal during special-mode combat preserves active battle stage track
	g.profile.position = 0
	g.begin_battle(0)
	g._play_music(true, 4)
	assert_eq(g.battle_music.stream, g.battle_music_streams[4], "Boss stage 4 track active before combat ReplayIntroBtn")
	g.show_settings()
	await _settle(2)
	var replay_btn2: Button = g.overlay.find_child("ReplayIntroBtn", true, false) as Button
	assert_not_null(replay_btn2, "ReplayIntroBtn exists in SettingsModal during combat")
	replay_btn2.pressed.emit()
	await _settle(2)
	assert_false(g.battle_music.playing, "Battle music stops while IntroCutscene plays")
	var active_intro2: IntroCutscene = g.get_node_or_null("IntroCutscene") as IntroCutscene
	assert_not_null(active_intro2, "IntroCutscene spawned from ReplayIntroBtn during combat")
	if active_intro2 != null:
		active_intro2._finish_intro(true)
	await _settle(2)
	assert_true(g.battle_music.playing, "Battle music resumes after Settings ReplayIntroBtn completes")
	assert_eq(g.battle_music.stream, g.battle_music_streams[4], "Active battle stage 4 track preserved across intro replay")

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 1.4: Hardware Loop, Bus Layout Limiter, Zero Detune & Dead WAV Removal
# ------------------------------------------------------------------------------

func test_hardware_loop_bus_layout_limiter_and_dead_wav_cleanup():
	var g := _make_game("en", true)
	await _settle(1)

	# AudioServer bus layout
	var master_idx: int = AudioServer.get_bus_index("Master")
	var music_idx: int = AudioServer.get_bus_index("Music")
	var sfx_idx: int = AudioServer.get_bus_index("SFX")
	assert_eq(master_idx, 0, "Master bus is index 0")
	assert_gt(music_idx, 0, "Music bus exists in default_bus_layout.tres")
	assert_gt(sfx_idx, 0, "SFX bus exists in default_bus_layout.tres")
	assert_eq(String(AudioServer.get_bus_send(music_idx)), "Master", "Music bus sends to Master")
	assert_eq(String(AudioServer.get_bus_send(sfx_idx)), "Master", "SFX bus sends to Master")

	var has_limiter := false
	for i in AudioServer.get_bus_effect_count(master_idx):
		if AudioServer.get_bus_effect(master_idx, i) is AudioEffectLimiter:
			has_limiter = true
	assert_true(has_limiter, "Master bus has AudioEffectLimiter")

	# Player bus routing
	assert_eq(String(g.map_music.bus), "Music", "map_music uses Music bus")
	assert_eq(String(g.battle_music.bus), "Music", "battle_music uses Music bus")
	assert_eq(String(g.battle_tension_music.bus), "Music", "battle_tension_music uses Music bus")
	assert_eq(String(g._music_fade_out_player.bus), "Music", "_music_fade_out_player uses Music bus")
	for p in g._sfx_pool:
		assert_eq(String(p.bus), "SFX", "SFX pool player uses SFX bus")

	# All 12 looping BGM/drum streams have hardware LOOP_FORWARD
	var looping_tracks := [
		"res://assets/audio/map_biome_0.wav",
		"res://assets/audio/map_biome_1.wav",
		"res://assets/audio/map_biome_2.wav",
		"res://assets/audio/map_biome_3.wav",
		"res://assets/audio/map_biome_4.wav",
		"res://assets/audio/map_biome_5.wav",
		"res://assets/audio/battle_stage_0.wav",
		"res://assets/audio/battle_stage_1.wav",
		"res://assets/audio/battle_stage_2.wav",
		"res://assets/audio/battle_stage_3.wav",
		"res://assets/audio/battle_stage_4.wav",
		"res://assets/audio/battle_tension_drums.wav",
	]
	assert_eq(AudioStreamWAV.LOOP_FORWARD, 1, "AudioStreamWAV.LOOP_FORWARD enum constant is 1")
	for tr in looping_tracks:
		var wav := load(tr) as AudioStreamWAV
		assert_not_null(wav, "Loaded WAV: %s" % tr)
		if wav != null:
			assert_eq(wav.loop_mode, AudioStreamWAV.LOOP_FORWARD,
				"Hardware LOOP_FORWARD (1) enabled on %s (via ResourceImporterWAV edit/loop_mode=2)" % tr)

	# Boss Phase 2 keeps pitch_scale == 1.0
	g._play_music(true, 4)
	g._set_boss_phase_music(true)
	assert_almost_eq(g.battle_music.pitch_scale, 1.0, 0.001, "Boss Phase 2 pitch_scale == 1.0 (zero detuning)")

	# All 7 dead/duplicate legacy WAVs are removed
	var deleted_wavs := [
		"res://assets/audio/ember-battle.wav",
		"res://assets/audio/ember-battle-mobile.wav",
		"res://assets/audio/ember-battle-v2.wav",
		"res://assets/audio/spirit-path.wav",
		"res://assets/audio/spirit-path-v2.wav",
		"res://assets/audio/spirit-symphony-mobile.wav",
		"res://assets/audio/map_symphony.wav",
	]
	for dead_path in deleted_wavs:
		assert_false(FileAccess.file_exists(dead_path), "Dead legacy WAV removed: %s" % dead_path)

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 2.1 - 2.3: Grounded Battle Staging & Strict Non-Negative z_index Stack
# ------------------------------------------------------------------------------

func test_battle_hero_staging_all_4_heroes_and_zero_overlap():
	var g := _make_game("en", true)
	await _settle(1)

	for hero_id in ["fox_spirit", "stone_sentinel", "shadow_stalker", "miasma_witch"]:
		g.profile.hero_class = hero_id
		g.begin_battle(0)
		# Trigger DangerWarningBadge by setting lethal incoming damage
		g.combat.state.player.health = 5
		g.combat.state.player.shield = 0
		g.combat.state.enemies[0].intent = {"kind": "attack", "amount": 25}
		g.show_battle()
		await _settle(2)

		# Horizon-grounded arena backdrop (no overhead BattleMapBackground)
		assert_null(g.root.find_child("BattleMapBackground", true, false), "[%s] Overhead BattleMapBackground removed" % hero_id)
		assert_not_null(g.root.find_child("BattleStageBackground", true, false), "[%s] BattleStageBackground present" % hero_id)
		assert_not_null(g.root.find_child("BattleArenaStageFloor", true, false), "[%s] BattleArenaStageFloor present" % hero_id)

		var shadow := g.root.find_child("PlayerContactShadow", true, false) as CanvasItem
		var realm_aura := g.root.find_child("PlayerRealmAura", true, false) as CanvasItem
		var ground_aura := g.root.find_child("PlayerGroundAura", true, false) as CanvasItem
		var sprite := g.root.find_child("PlayerSprite", true, false) as CanvasItem
		var hp_bar := g.root.find_child("PlayerHealthBar", true, false) as Control
		var fam_btn := g.root.find_child("FamiliarCompanion", true, false) as Control
		var danger := g.root.find_child("DangerWarningBadge", true, false) as Control

		assert_not_null(shadow, "[%s] PlayerContactShadow rendered" % hero_id)
		assert_not_null(realm_aura, "[%s] PlayerRealmAura rendered" % hero_id)
		assert_not_null(ground_aura, "[%s] PlayerGroundAura rendered for all 4 heroes" % hero_id)
		assert_not_null(sprite, "[%s] PlayerSprite rendered" % hero_id)
		assert_not_null(hp_bar, "[%s] PlayerHealthBar rendered" % hero_id)
		assert_not_null(fam_btn, "[%s] FamiliarCompanion rendered" % hero_id)
		assert_not_null(danger, "[%s] DangerWarningBadge rendered" % hero_id)

		assert_gte(shadow.z_index, 0, "[%s] PlayerContactShadow z >= 0" % hero_id)
		assert_gte(realm_aura.z_index, 0, "[%s] PlayerRealmAura z >= 0" % hero_id)
		assert_gte(ground_aura.z_index, 0, "[%s] PlayerGroundAura z >= 0" % hero_id)
		assert_lt(shadow.z_index, ground_aura.z_index, "[%s] Shadow below GroundAura" % hero_id)
		assert_lt(ground_aura.z_index, sprite.z_index, "[%s] GroundAura below PlayerSprite" % hero_id)
		assert_lt(sprite.z_index, hp_bar.z_index, "[%s] PlayerSprite below PlayerHealthBar" % hero_id)

		# DangerWarningBadge clears FamiliarCompanion horizontally (end.x <= fam.position.x)
		var danger_end_x: float = danger.position.x + danger.size.x
		assert_lte(danger_end_x, fam_btn.position.x,
			"[%s] DangerWarningBadge (end.x=%.1f) clears FamiliarCompanion (x=%.1f)" % [hero_id, danger_end_x, fam_btn.position.x])

		if hero_id == "fox_spirit":
			var tail := g.root.find_child("PlayerTail", true, false) as CanvasItem
			var orb := g.root.find_child("PlayerSpiritOrb", true, false) as Sprite2D
			assert_not_null(tail, "Fox PlayerTail rendered")
			assert_not_null(orb, "Fox PlayerSpiritOrb rendered")
			assert_gte(tail.z_index, 0, "Fox PlayerTail z >= 0 (never negative)")
			assert_lt(tail.z_index, sprite.z_index, "PlayerTail.z_index < PlayerSprite.z_index")
			assert_lt(sprite.z_index, hp_bar.z_index, "PlayerSprite.z_index < PlayerHealthBar.z_index")
			# Orb (center y=18, +/-4 hover, radius 19 -> bottom <= 41) clears FamiliarCompanion (y=58)
			var orb_base: Vector2 = orb.get_meta("base_pos", orb.position)
			var orb_eff_r: float = 0.5 * float(orb.texture.get_width()) * orb.scale.x
			assert_lte(orb_base.y + 4.0 + orb_eff_r, fam_btn.position.y,
				"PlayerSpiritOrb bottom (%.1f) clears FamiliarCompanion top (%.1f)" % [orb_base.y + 4.0 + orb_eff_r, fam_btn.position.y])

	g._leave_battle()
	_cleanup_game(g)

func test_battle_enemy_grounding_and_strict_hud_z_layering():
	var g := _make_game("en", true)
	await _settle(1)

	# Test normal shielded enemy + Tier 3/4 Bosses
	for tier_val in [1, 3, 4]:
		g.begin_battle(4)
		var e: Dictionary = g.combat.state.enemies[0]
		e["tier"] = tier_val
		e["element"] = "fire"
		e["shield"] = 12
		e["burn"] = 3
		e["stun"] = 1
		e["rage"] = 50
		e["intent"] = {"kind": "attack", "amount": 20}
		g.show_battle()
		await _settle(2)

		var unit := g.root.find_child("Enemy_0", true, false) as Control
		assert_not_null(unit, "[Tier %d] Enemy_0 exists" % tier_val)
		var shadow := unit.get_node_or_null("EnemyContactShadow") as CanvasItem
		var pedestal := unit.get_node_or_null("EnemyPedestalAura") as CanvasItem
		var sprite := unit.get_node_or_null("MonsterSprite") as CanvasItem
		var barrier := unit.get_node_or_null("SpiritBarrierRing") as CanvasItem
		var burn_fx := unit.get_node_or_null("BurnFx") as CanvasItem
		var dizzy := unit.get_node_or_null("DizzyStars") as CanvasItem

		assert_not_null(shadow, "[Tier %d] EnemyContactShadow exists" % tier_val)
		assert_not_null(pedestal, "[Tier %d] EnemyPedestalAura exists" % tier_val)
		assert_not_null(sprite, "[Tier %d] MonsterSprite exists" % tier_val)
		assert_not_null(barrier, "[Tier %d] SpiritBarrierRing exists" % tier_val)
		assert_not_null(burn_fx, "[Tier %d] BurnFx exists" % tier_val)
		assert_not_null(dizzy, "[Tier %d] DizzyStars exists" % tier_val)

		assert_eq(pedestal.z_index, 0, "[Tier %d] EnemyPedestalAura z == 0" % tier_val)
		assert_eq(shadow.z_index, 1, "[Tier %d] EnemyContactShadow z == 1" % tier_val)
		assert_eq(sprite.z_index, 2, "[Tier %d] MonsterSprite z == 2" % tier_val)
		assert_eq(barrier.z_index, 3, "[Tier %d] SpiritBarrierRing z == 3" % tier_val)
		assert_eq(burn_fx.z_index, 3, "[Tier %d] BurnFx z == 3" % tier_val)
		assert_eq(dizzy.z_index, 3, "[Tier %d] DizzyStars z == 3" % tier_val)

		# Verify ALL enemy HUD overlays sit at z == 4 (strictly above sprite & SpiritBarrierRing)
		var hud_names: Array[String] = [
			"IntentBanner", "LethalExecuteSeal", "EnemyElementLabel",
			"EnemyNameplate", "HealthBar", "EnemyBadges"
		]
		if tier_val >= 3:
			hud_names.append("BossCrownHalo")
			hud_names.append("BossRageBar")
		for h_name in hud_names:
			var hud_node := unit.get_node_or_null(h_name) as CanvasItem
			assert_not_null(hud_node, "[Tier %d] %s exists" % [tier_val, h_name])
			if hud_node != null:
				assert_eq(hud_node.z_index, 4, "[Tier %d] %s z_index == 4 (> SpiritBarrierRing)" % [tier_val, h_name])

	g._leave_battle()
	_cleanup_game(g)

# ------------------------------------------------------------------------------
# Pillar 2.4 - 2.5 & Pillar 3: 18-Screen Atmosphere, Camp/Codex/Deck/Settings Craft
# ------------------------------------------------------------------------------

func _assert_screen_atmosphere(g: SpiritGame, screen_tag: String) -> void:
	assert_gt(g.root.get_child_count(), 0, "[%s] root has children" % screen_tag)
	var first := g.root.get_child(0)
	assert_eq(first.name, "ScreenAtmosphere", "[%s] ScreenAtmosphere is root child 0" % screen_tag)
	var bg_node := first.get_node_or_null("AtmoBackdrop") as TextureRect
	assert_not_null(bg_node, "[%s] ScreenAtmosphere has AtmoBackdrop" % screen_tag)
	if bg_node != null:
		assert_gt(bg_node.modulate.a, 0.01, "[%s] AtmoBackdrop opacity > 0" % screen_tag)
		assert_lt(bg_node.modulate.a, 0.5, "[%s] AtmoBackdrop opacity < 0.5" % screen_tag)

func test_all_18_secondary_screens_have_unified_screen_atmosphere():
	var g := _make_game("en", true)
	g.profile.unlocked = 30
	g.profile.gold = 500
	g.pending_rewards = {"gold": 25, "xp": 10, "mode": "campaign", "stage": 0}
	g.battle_log = BattleLog.new()
	await _settle(1)

	# 1-5: ShopDeckScreen (5 screens)
	g.show_shop()
	_assert_screen_atmosphere(g, "show_shop")
	# Ensure show_shop has ONLY one backdrop (no stacked raw TextureRect beside ScreenAtmosphere)
	var shop_root_tex_count := 0
	for ch in g.root.get_children():
		if ch is TextureRect:
			shop_root_tex_count += 1
	assert_eq(shop_root_tex_count, 0, "show_shop() has zero legacy stacked root TextureRect backdrops")

	g.show_deck()
	_assert_screen_atmosphere(g, "show_deck")

	g.show_loadout()
	_assert_screen_atmosphere(g, "show_loadout")

	g.show_deck_purge(g.show_map, 50)
	_assert_screen_atmosphere(g, "show_deck_purge")

	g.show_deck_upgrade(g.show_map)
	_assert_screen_atmosphere(g, "show_deck_upgrade")

	# 6-13: CampScreen (8 screens)
	g.camp_tab = "character"
	g.show_camp()
	_assert_screen_atmosphere(g, "show_camp")

	g.show_compendium()
	_assert_screen_atmosphere(g, "show_compendium")

	g.show_quests()
	_assert_screen_atmosphere(g, "show_quests")

	g.show_challenges()
	_assert_screen_atmosphere(g, "show_challenges")

	g.show_season_pass()
	_assert_screen_atmosphere(g, "show_season_pass")

	g.show_abyss_boon_draft()
	_assert_screen_atmosphere(g, "show_abyss_boon_draft")

	g.profile.draft_arena = {"active": true, "wins": 0, "losses": 0, "round": 1, "deck": ["strike", "ward"], "current_pool": ["strike", "ward", "moonfang"]}
	g.show_spirit_draft()
	_assert_screen_atmosphere(g, "show_spirit_draft")

	g.profile.draft_arena = {"active": true, "wins": 0, "losses": 0, "round": 8, "deck": ["strike", "ward", "moonfang"], "current_pool": []}
	g._camp_screen._show_draft_battle_ready()
	_assert_screen_atmosphere(g, "_show_draft_battle_ready")

	# 14-18: RewardsScreen (5 screens)
	g.show_reward()
	_assert_screen_atmosphere(g, "show_reward")

	g.show_reward_details()
	_assert_screen_atmosphere(g, "show_reward_details")

	g.show_event(1, "rest")
	_assert_screen_atmosphere(g, "show_event")

	g.show_battle_log()
	_assert_screen_atmosphere(g, "show_battle_log")

	g.show_run_recap()
	_assert_screen_atmosphere(g, "show_run_recap")

	_cleanup_game(g)

func test_camp_spotlight_celestial_codex_deck_tile_and_settings_layout_craft():
	var g := _make_game("en", true)
	g.test_day_override = 20000  # Pins _get_celestial_info() to Noon
	g.profile.unlocked = 25
	g.profile.career_stats = {"favorite_cards": {"moonfang": 12}, "hall_of_fame": []}
	await _settle(1)

	# 1. Camp Spotlight pedestal grounding & Noon star.png icon
	g.camp_tab = "character"
	g.show_camp()
	await _settle(2)
	assert_not_null(g.root.find_child("HeroSpotlightBackdropHalo", true, false), "Camp has HeroSpotlightBackdropHalo")
	assert_not_null(g.root.find_child("HeroSpotlightContactShadow", true, false), "Camp has HeroSpotlightContactShadow")
	assert_not_null(g.root.find_child("HeroSpotlightPedestalRing", true, false), "Camp has HeroSpotlightPedestalRing")
	assert_null(g.root.find_child("HeroSpotlightPedestal", true, false), "Legacy HeroSpotlightPedestal stays absent")
	var cel: Dictionary = g._camp_screen._get_celestial_info()
	assert_eq(str(cel.get("icon_path", "")), "res://assets/icons/star.png", "Noon celestial badge uses star.png")
	assert_eq(cel.get("color"), Color("facc15"), "Noon celestial badge uses warm radiant gold")

	# 2. Codex Signature Card miniature art thumbnail
	g.compendium_tab = "codex"
	g.show_compendium()
	await _settle(2)
	var fav_art: Control = g.root.find_child("CodexFavCardArt", true, false) as Control
	assert_not_null(fav_art, "Codex renders CodexFavCardArt when favorite card exists")
	if fav_art != null:
		assert_eq(fav_art.custom_minimum_size, Vector2(36, 44), "CodexFavCardArt is 36x44")

	# 3. Deck tile dimensions (176x304) & info_box.position.y == 152
	g.show_deck()
	await _settle(2)
	var info_box: Control = g.root.find_child("CardInfoBox", true, false) as Control
	assert_not_null(info_box, "Deck card tile has CardInfoBox")
	if info_box != null:
		var tile := info_box.get_parent() as Control
		assert_not_null(tile, "CardInfoBox parent tile exists")
		assert_eq(tile.custom_minimum_size, Vector2(176, 304), "Deck card tile is 176x304")
		assert_almost_eq(info_box.position.y, 152.0, 0.5, "Deck CardInfoBox starts at y == 152")

	# 4. SettingsModal: Audio + Language + Account + Legal above the fold at scroll_vertical == 0
	for is_linked in [false, true]:
		if is_linked:
			g.profile.account = {
				"id": "acc-m29",
				"name": "M29Tester",
				"provider": "apple",
				"user_id": "uid-m29-001",
				"email": "m29@example.com",
				"linked_at": 1700000000,
			}
		else:
			g.profile.account = {}
		g._close_settings()
		g.show_settings()
		await _settle(3)
		var modal: Control = g.overlay.get_node_or_null("SettingsModal") as Control
		var scroll: TouchScrollContainer = modal.find_child("SettingsScroll", true, false) as TouchScrollContainer
		assert_not_null(scroll, "SettingsScroll exists")
		assert_eq(scroll.scroll_vertical, 0, "SettingsScroll starts at 0")
		_assert_in_scroll_viewport(modal.find_child("MusicToggleBtn", true, false) as Control, scroll, "MusicToggleBtn")
		_assert_in_scroll_viewport(modal.find_child("SfxToggleBtn", true, false) as Control, scroll, "SfxToggleBtn")
		_assert_in_scroll_viewport(modal.find_child("PrivacyPolicyBtn", true, false) as Control, scroll, "PrivacyPolicyBtn")
		_assert_in_scroll_viewport(modal.find_child("TermsOfServiceBtn", true, false) as Control, scroll, "TermsOfServiceBtn")
		if is_linked:
			_assert_in_scroll_viewport(modal.find_child("DeleteAccountBtn", true, false) as Control, scroll, "DeleteAccountBtn")

	# 5. phoenixMail clamps revive HP to max_health
	var cb := SpiritCombat.new(content)
	var st := cb.create(2901, content.encounters[0], content.raw.startingDeck, 12, {}, ["phoenixMail"], {}, {}, [], {}, {"phoenixMail": 3}, {})
	st.player.max_health = 12
	st.player.health = 12
	cb._damage_player(99)
	assert_eq(int(st.player.health), 12, "phoenixMail T3 clamps revive HP to max_health (12)")
	assert_eq(str(st.phase), "player", "phoenixMail revive keeps phase == 'player'")

	_cleanup_game(g)
