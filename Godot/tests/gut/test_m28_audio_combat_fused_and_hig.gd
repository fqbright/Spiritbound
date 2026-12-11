extends GutTest

# ==============================================================================
# Milestone #028: Xianxia Audio/SFX Overhaul, Fused-Card & Combat Engine Parity,
# and Unaudited-Surface HIG & Localization Polish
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

func _make_game(lang := "zh-Hans", add_to_tree := false) -> SpiritGame:
	var g := SpiritGame.new()
	g.content = content
	g.lang = lang
	g.profile = SpiritSave.defaults(content)
	g.profile.language = lang
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true, "rune_resonance": true}
	g.root = Control.new()
	g.root.custom_minimum_size = Vector2(390, 844)
	g.root.size = Vector2(390, 844)
	g.overlay = Control.new()
	g.overlay.custom_minimum_size = Vector2(390, 844)
	g.overlay.size = Vector2(390, 844)
	g.add_child(g.root)
	g.add_child(g.overlay)
	g._build_audio()
	if add_to_tree:
		add_child_autofree(g)
	return g

func _cleanup_game(g: SpiritGame) -> void:
	if g != null and is_instance_valid(g):
		g.shutdown_for_exit()
		if not g.is_inside_tree():
			g.free()

func _simple_encounter(hp := 100, dmg := 5, mechanics := {}, extra := {}) -> Dictionary:
	var enc := {
		"id": "m28_enc",
		"name": "测试木偶",
		"name_en": "Test Target",
		"art_key": "m_s001",
		"health": hp,
		"damage": dmg,
		"mechanics": mechanics,
		"kind": "normal",
	}
	for k in extra:
		enc[k] = extra[k]
	return enc

# ------------------------------------------------------------------------------
# 1. Static Audio Integrity Audit (Zero Silent play_sfx Calls)
# ------------------------------------------------------------------------------

func test_static_audio_integrity_all_play_sfx_literals_exist():
	var dir := DirAccess.open("res://scripts")
	assert_not_null(dir, "res://scripts directory opens")
	var rx := RegEx.new()
	rx.compile('play_sfx\\(\\s*"([a-zA-Z0-9_]+)"')
	var found_names: Dictionary = {}
	var missing: Array[String] = []
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".gd"):
			var f := FileAccess.open("res://scripts/" + fname, FileAccess.READ)
			if f != null:
				var src := f.get_as_text()
				for m in rx.search_all(src):
					var sfx_name: String = m.get_string(1)
					found_names[sfx_name] = true
		fname = dir.get_next()
	dir.list_dir_end()
	assert_gt(found_names.size(), 15, "Found >15 distinct play_sfx literals in Godot/scripts/")
	for sfx_name in found_names:
		var path := "res://assets/audio/sfx/sfx_%s.wav" % sfx_name
		if not ResourceLoader.exists(path):
			missing.append(path)
		else:
			var stream: AudioStream = load(path)
			assert_not_null(stream, "SFX stream loads cleanly: %s" % path)
	assert_eq(missing.size(), 0, "All referenced play_sfx WAV assets exist on disk; missing: %s" % str(missing))

# ------------------------------------------------------------------------------
# 2. Dynamic Music State Machine & Headless Safety
# ------------------------------------------------------------------------------

func test_dynamic_music_state_machine_and_headless_safety():
	var g := _make_game("en", false)
	# Tension stream loads battle_tension_drums.wav (not battle_stage_0.wav)
	assert_not_null(g.battle_tension_music.stream, "battle_tension_music stream is loaded")
	assert_true(g.battle_tension_music.stream.resource_path.ends_with("battle_tension_drums.wav"),
		"battle_tension_music uses battle_tension_drums.wav (got %s)" % g.battle_tension_music.stream.resource_path)

	g._play_music(true, 0)
	assert_almost_eq(g.battle_music.volume_db, SpiritGame.MUSIC_HEADROOM_DB, 0.05, "Normal battle music sits at MUSIC_HEADROOM_DB (-8 dB)")
	assert_almost_eq(g.battle_music.pitch_scale, 1.0, 0.001, "Normal battle music pitch_scale == 1.0")

	# Boss Phase 2 keeps pitch at 1.0 (zero detuning), lifts battle mix +1.0 dB, and raises tension drums to -2.5 dB
	g._set_boss_phase_music(true)
	assert_almost_eq(g.battle_music.pitch_scale, 1.0, 0.001, "Boss Phase 2 pitch_scale == 1.0 (zero detuning)")
	assert_almost_eq(g.battle_music.volume_db, SpiritGame.MUSIC_HEADROOM_DB + 1.0, 0.05, "Boss Phase 2 lifts battle music by +1.0 dB")
	assert_almost_eq(g.battle_tension_music.volume_db, SpiritGame.MUSIC_HEADROOM_DB - 2.5, 0.05, "Boss Phase 2 enables tension drums at -2.5 dB")

	# Low HP + Boss Phase 2 are decoupled: pitch stays 1.0, battle music ducks -2.5 dB, tension layer sits at base - 4.5 dB
	g._set_low_hp_tension_audio(true)
	assert_almost_eq(g.battle_music.pitch_scale, 1.0, 0.001, "Low HP + Boss Phase 2 keeps pitch at 1.0 (no detune)")
	assert_almost_eq(g.battle_music.volume_db, g._music_base_db() - 2.5, 0.05, "Low HP ducks battle music by -2.5 dB")
	assert_almost_eq(g.battle_tension_music.volume_db, g._music_base_db() - 4.5, 0.05, "Low HP tucks tension layer at base - 4.5 dB")

	# Clearing Boss Phase 2 while Low HP remains active keeps pitch at 1.0 (never 0.92!)
	g._set_boss_phase_music(false)
	assert_almost_eq(g.battle_music.pitch_scale, 1.0, 0.001, "Low HP alone keeps pitch_scale == 1.0 (never detuned)")
	assert_almost_eq(g.battle_music.volume_db, g._effective_battle_music_db(), 0.05, "Low HP alone keeps -2.5 dB ducking")

	# _change_music_volume(0.5) during Low HP preserves the -2.5 dB ducking (uses _effective_battle_music_db)
	g.combat = SpiritCombat.new(content)
	g.combat.create(101, _simple_encounter(), content.raw.startingDeck, 60)
	g._change_music_volume(0.5)
	assert_almost_eq(g.battle_music.volume_db, g._effective_battle_music_db(), 0.05,
		"_change_music_volume(0.5) during Low HP sets battle_music to _effective_battle_music_db()")
	assert_almost_eq(g.battle_tension_music.volume_db, g._music_base_db() - 4.5, 0.05,
		"_change_music_volume(0.5) rescales battle_tension_music")

	# Volume 0.0 and muted = true silence all three players
	g._change_music_volume(0.0)
	assert_true(g.muted, "music_volume == 0 sets muted")
	assert_almost_eq(g.map_music.volume_db, SpiritGame.MUSIC_SILENT_DB, 0.05, "map_music silenced at 0 volume")
	assert_almost_eq(g.battle_music.volume_db, SpiritGame.MUSIC_SILENT_DB, 0.05, "battle_music silenced at 0 volume")
	assert_almost_eq(g.battle_tension_music.volume_db, SpiritGame.MUSIC_SILENT_DB, 0.05, "battle_tension_music silenced at 0 volume")

	g._toggle_music_settings()
	assert_false(g.muted, "Unmuting restores music")
	# Boss Phase 2 music is preserved across mute -> unmute mid-combat
	g._set_boss_phase_music(true)
	assert_true(g._boss_phase_music_active, "Boss Phase 2 active before mute")
	g._toggle_music_settings()
	assert_true(g.muted, "Muting silences all three players")
	assert_almost_eq(g.battle_tension_music.volume_db, SpiritGame.MUSIC_SILENT_DB, 0.05, "Muted tension player at -80 dB")
	g._toggle_music_settings()
	assert_false(g.muted, "Unmuting mid-Boss Phase 2 restores music")
	assert_true(g._boss_phase_music_active, "Unmuting mid-Boss Phase 2 preserves Boss Phase 2 state")
	assert_almost_eq(g.battle_music.pitch_scale, 1.0, 0.001, "Unmuting mid-Boss Phase 2 preserves 1.0 pitch_scale")

	_cleanup_game(g)

func test_low_hp_danger_vignette_unified_trigger_and_rebuild_persistence():
	var g := _make_game("zh-Hans", true)
	g.test_seed_override = 4242
	g.begin_battle(0)
	# 17 / 60 = 28.3% HP (between 25% and 30%): must turn Low-HP tension ON and stay ON across show_battle()!
	g.combat.state.player.max_health = 60
	g.combat.state.player.health = 17
	g.show_battle()
	assert_true(g._low_hp_tension_active, "17/60 HP (28.3%) activates Low-HP tension audio")
	assert_not_null(g.overlay.get_node_or_null("DangerVignette"), "DangerVignette is shown at 17/60 HP")

	# Second show_battle() rebuild must keep it ON (no conflicting 25% check turning it off)
	g.show_battle()
	assert_true(g._low_hp_tension_active, "show_battle() rebuild keeps Low-HP tension ON at 17/60 HP")

	# Defeat at 0/60 HP turns Low-HP tension OFF
	g.combat.state.player.health = 0
	g._battle_screen._update_danger_vignette()
	assert_false(g._low_hp_tension_active, "0/60 HP turns Low-HP tension OFF")

	g._leave_battle()
	assert_false(g._boss_phase_music_active, "_leave_battle resets _boss_phase_music_active")
	assert_false(g._low_hp_tension_active, "_leave_battle resets _low_hp_tension_active")
	_cleanup_game(g)

# ------------------------------------------------------------------------------
# 3. Fused Cards Visibility, Curse Exclusion, Auto-Build & custom_cards Lifecycle
# ------------------------------------------------------------------------------

func test_fused_cards_deck_builder_autobuild_curse_exclusion_and_lifecycle():
	var g := _make_game("en", false)
	var fused_id := "fused_m28_test"
	var fused_card := {
		"id": fused_id,
		"nameKey": "card." + fused_id,
		"name": "天罡秘剑",
		"name_en": "Celestial Test Blade",
		"rarity": "Rare",
		"pool": "Universal",
		"cost": 1,
		"exhaust": false,
		"kind": "Attack",
		"element": "fire",
		"effects": [
			{"operation": "damage", "target": "opponent", "amount": 14}
		]
	}
	g.profile.fused_cards = {fused_id: fused_card}
	g._sync_custom_cards_from_profile()
	assert_true(g.content.custom_cards.has(fused_id), "_sync_custom_cards_from_profile registers fused card")

	# Build a 24 base + 1 fused collection (+ 1 Curse to verify Curse exclusion!)
	g.profile.collection = {"strike": 12, "ward": 12, fused_id: 1, "curse_decay": 1}
	g.profile.deck = []
	for i in 12: g.profile.deck.append("strike")
	for i in 12: g.profile.deck.append("ward")
	g.profile.deck.append(fused_id)

	g.show_deck()
	var found_fused_tile := false
	var found_curse_tile := false
	var queue: Array = [g.root]
	while not queue.is_empty():
		var n: Node = queue.pop_front()
		if n is Button and n.name == "InspectBtn_" + fused_id:
			found_fused_tile = true
		if n is Button and n.name == "InspectBtn_curse_decay":
			found_curse_tile = true
		for ch in n.get_children():
			queue.append(ch)
	assert_true(found_fused_tile, "show_deck() renders a full deck tile for owned fused card")
	assert_false(found_curse_tile, "show_deck() excludes Curse cards even if present in collection")

	# Auto-Build includes the fused card on a 24 base + 1 fused collection
	var auto_deck: Array = g._shop_deck_screen._compute_auto_build_deck()
	assert_eq(auto_deck.size(), 25, "_compute_auto_build_deck succeeds with 24 base + 1 fused")
	assert_true(auto_deck.has(fused_id), "_compute_auto_build_deck includes owned fused card")
	assert_false(auto_deck.has("curse_decay"), "_compute_auto_build_deck excludes Curse cards")

	# Lifecycle: _replace_profile_with_remote with a clean save clears stale custom_cards
	var clean_remote := SpiritSave.defaults(content)
	SpiritAuth._replace_profile_with_remote(g, clean_remote)
	assert_false(g.content.custom_cards.has(fused_id), "_replace_profile_with_remote clears stale custom_cards")

	# Re-register, then verify guest delete_account clears custom_cards
	g.profile.fused_cards = {fused_id: fused_card}
	g._sync_custom_cards_from_profile()
	assert_true(g.content.custom_cards.has(fused_id), "Fused card re-registered before delete_account")
	SpiritAuth.delete_account(g)
	assert_false(g.content.custom_cards.has(fused_id), "SpiritAuth.delete_account clears stale custom_cards")

	_cleanup_game(g)

# ------------------------------------------------------------------------------
# 4. Combat Mechanics: hex_kan, no_heal (all 18 sites), energy_cap, preview parity, pills
# ------------------------------------------------------------------------------

func test_hex_kan_water_hexagram_case_insensitive():
	var c := SpiritCombat.new(content)
	var deck := ["cloud_mist", "cloud_mist", "strike", "strike", "strike", "strike", "strike", "strike", "strike", "strike"]
	c.create(2801, _simple_encounter(100, 5), deck, 60, {}, [], {}, {}, [], {"active_hexagram": "hex_kan"})
	c.state.hand = [
		{"uid": 1, "card_id": "cloud_mist"},
		{"uid": 2, "card_id": "cloud_mist"},
		{"uid": 3, "card_id": "strike"},
	]
	c.state.energy = 5
	var hand_before: int = c.state.hand.size()
	c.play(0, 0)
	# Played 1 card (-1), hex_kan drew 1 (+1) -> size stays equal to hand_before
	assert_eq(c.state.hand.size(), hand_before, "hex_kan draws +1 card on lowercase 'water' card")
	# Playing second water card same turn does NOT trigger hex_kan again
	c.play(0, 0)
	assert_eq(c.state.hand.size(), hand_before - 1, "hex_kan triggers only once per turn")

func test_no_heal_blocks_all_non_card_heal_sources():
	# Helper to build a combat with no_heal = true and player HP = 30 / 60
	var make_no_heal := func(relics := [], equip := [], extra_bonuses := {}, mod_extra := {}) -> SpiritCombat:
		var mod := {"no_heal": true}
		for k in mod_extra: mod[k] = mod_extra[k]
		var cb := SpiritCombat.new(content)
		cb.create(2802, _simple_encounter(50, 0), content.raw.startingDeck, 60, {}, equip, {}, mod, relics, extra_bonuses)
		cb.state.player.max_health = 60
		cb.state.player.health = 30
		cb.state.energy = 10
		return cb

	# 1. nine_turn_pill
	var c1: SpiritCombat = make_no_heal.call()
	assert_true(c1.use_alchemy_pill("nine_turn_pill"), "nine_turn_pill activates")
	assert_eq(int(c1.state.player.health), 30, "no_heal blocks nine_turn_pill heal")

	# 2. pure_mind exhaust boon
	var c2: SpiritCombat = make_no_heal.call([], [], {"destiny_boons": ["pure_mind"]})
	c2.state.hand = [{"uid": 1, "card_id": "spiritSurge"}]
	c2.play(0, -1)
	assert_eq(int(c2.state.player.health), 30, "no_heal blocks pure_mind exhaust heal")

	# 3. season_spring_rain + 4. rune_vampire + 5. wood spiritual root + 6. rain weather
	var c3: SpiritCombat = make_no_heal.call([], [], {
		"spiritual_roots": {"wood": 4},
		"card_inscriptions": {"strike": "rune_vampire"}
	})
	c3.state.season = "season_spring_rain"
	c3.state.weather_affix = "rain"
	c3.state.hand = [{"uid": 1, "card_id": "cloud_mist"}, {"uid": 2, "card_id": "strike"}]
	c3.play(0, 0) # water card triggers spring_rain & rain
	c3.play(0, 0) # attack triggers rune_vampire
	assert_eq(int(c3.state.player.health), 30, "no_heal blocks spring_rain, rain weather, rune_vampire")

	# wood root with poison card
	c3.state.hand = [{"uid": 3, "card_id": "venomDart"}]
	c3.play(0, 0)
	assert_eq(int(c3.state.player.health), 30, "no_heal blocks wood Spiritual Root heal")

	# 7. metal_water Five Elements Cycle
	var c4: SpiritCombat = make_no_heal.call()
	c4.state.last_element = "metal"
	c4.state.hand = [{"uid": 1, "card_id": "cloud_mist"}]
	c4.play(0, 0)
	assert_eq(int(c4.state.player.health), 30, "no_heal blocks metal_water Five Elements Cycle heal")

	# 8. res_blood_seed (including overheal shield), 9. ancientSeed, 10. heal_per_turn, 11. inscr_heal
	var c5: SpiritCombat = make_no_heal.call(["bloodJade", "ancientSeed"], [], {"heal_per_turn": 3})
	c5.state.inscr_bonuses["heal"] = 3
	c5.state.enemies[0].stun = 1
	c5.state.player.health = 58
	c5.state.player.shield = 0
	c5.end_turn()
	assert_eq(int(c5.state.player.health), 58, "no_heal blocks res_blood_seed, mastery heal_per_turn, inscr_heal")
	assert_eq(int(c5.state.player.shield), 0, "no_heal blocks res_blood_seed overheal shield")

	var c5b: SpiritCombat = make_no_heal.call(["ancientSeed"])
	c5b.state.enemies[0].stun = 1
	c5b.end_turn()
	assert_eq(int(c5b.state.player.health), 30, "no_heal blocks ancientSeed heal")

	# 13. asura_blood_pact + 14. res_abyssal_drain + 15. affix_leech + 16. soulPendant + 17. bloodJade + 18. boon_blood_lust
	var c6: SpiritCombat = make_no_heal.call(["bloodJade", "serpentFang", "venomFlask"], ["soulPendant"], {
		"pagoda_soul_pacts": ["asura_blood_pact"],
		"card_affixes": {"strike": "affix_leech"}
	})
	c6.state.boons = ["boon_blood_lust"]
	c6.state.enemies[0].health = 5
	c6.state.enemies[0].poison = 3
	c6.state.hand = [{"uid": 1, "card_id": "strike"}]
	c6.play(0, 0)
	assert_eq(int(c6.state.player.health), 30, "no_heal blocks asura_blood_pact, res_abyssal_drain, affix_leech, soulPendant, bloodJade, boon_blood_lust")
	assert_eq(int(c6.state.soul_heals), 0, "no_heal does not consume soulPendant heal charges when 0 HP healed")

func test_turn1_energy_cap_and_draw_penalty_contract():
	# Fox Mastery Lv1 grants +1 energy_turn1 (would be 3), but energy_cap: 2 must cap Turn 1 at 2!
	var cb := SpiritCombat.new(content)
	cb.create(2803, _simple_encounter(100, 0), content.raw.startingDeck, 60, {}, [], {}, {"energy_cap": 2}, [], {"energy_turn1": 1})
	assert_eq(int(cb.state.energy), 2, "energy_cap caps Turn-1 energy at 2 even with Fox Mastery +1 energy_turn1")

	# draw_penalty preserves base 5-card opening hand on Turn 1 and reduces Turn-2 draw to 1
	var cb2 := SpiritCombat.new(content)
	cb2.create(2804, _simple_encounter(100, 0), content.raw.startingDeck, 60, {}, [], {}, {"draw_penalty": 1})
	assert_eq(cb2.state.hand.size(), 5, "draw_penalty preserves base 5-card opening hand on Turn 1")
	cb2.end_turn()
	assert_eq(cb2.state.hand.size(), 6, "draw_penalty reduces Turn-2 draw from 2 to 1")

func test_preview_card_damage_breakdown_parity():
	# Helper that compares preview_card_damage_breakdown(card, 0) with actual HP lost in play(0, 0)
	var assert_preview_matches_play := func(label: String, card_id: String, setup_fn: Callable) -> void:
		var cb := SpiritCombat.new(content)
		cb.create(2810, _simple_encounter(200, 0), content.raw.startingDeck, 60)
		cb.state.energy = 10
		cb.state.hand = [{"uid": 1, "card_id": card_id}]
		setup_fn.call(cb)
		var card: Dictionary = content.card(card_id)
		var preview: Dictionary = cb.preview_card_damage_breakdown(card, 0)
		var hp_before: int = int(cb.state.enemies[0].health)
		cb.play(0, 0)
		var actual_lost: int = hp_before - int(cb.state.enemies[0].health)
		assert_eq(int(preview.damage), actual_lost, "%s: preview (%d) == actual HP lost (%d)" % [label, int(preview.damage), actual_lost])

	# 1. shieldSlam (base)
	assert_preview_matches_play.call("shieldSlam base", "shieldSlam", func(cb: SpiritCombat):
		cb.state.player.shield = 18
		cb.state.enemies[0].shield = 6
	)
	# 2. shieldSlam (awakened 1.5x)
	assert_preview_matches_play.call("shieldSlam awakened", "shieldSlam", func(cb: SpiritCombat):
		cb.state.player.shield = 16
		cb.state.awakened_cards = ["shieldSlam"]
	)
	# 3. samadhiFire (with burn on enemy)
	assert_preview_matches_play.call("samadhiFire burn burst", "samadhiFire", func(cb: SpiritCombat):
		cb.state.enemies[0].burn = 5
	)
	# 4. thousandBlades (with 3 other cards in hand)
	assert_preview_matches_play.call("thousandBlades hand bonus", "thousandBlades", func(cb: SpiritCombat):
		cb.state.hand.append({"uid": 2, "card_id": "strike"})
		cb.state.hand.append({"uid": 3, "card_id": "ward"})
		cb.state.hand.append({"uid": 4, "card_id": "strike"})
	)
	# 5. cloud_mist (dual_vaporize with enemy burn)
	assert_preview_matches_play.call("cloud_mist dual_vaporize", "cloud_mist", func(cb: SpiritCombat):
		cb.state.enemies[0].burn = 3
	)
	# 6. magma_burst (dual_magma_molten triggered by its own shield gain when starting at 0 shield)
	assert_preview_matches_play.call("magma_burst dual_magma_molten", "magma_burst", func(cb: SpiritCombat):
		cb.state.player.shield = 0
	)
	# 7. five_elements_transcendence resonance_bonus on earth -> metal cycle (gale_thunder has element "thunder" -> "metal")
	assert_preview_matches_play.call("earth_metal + five_elements_transcendence", "gale_thunder", func(cb: SpiritCombat):
		cb.state.last_element = "stone"
		cb.state.destiny_boons = ["five_elements_transcendence"]
	)
	# 8. Classical sunder (water -> stone) stripping shield & applying vuln before shieldSlam special!
	assert_preview_matches_play.call("sunder + shieldSlam + resonance_bonus", "shieldSlam", func(cb: SpiritCombat):
		cb.state.last_element = "water"
		cb.state.destiny_boons = ["five_elements_transcendence"]
		cb.state.player.shield = 12
		cb.state.enemies[0].shield = 10
	)
	# 9. Water -> Wood cycle poison + serpentFang + shadow_clone
	var wood_test_id := "fused_m28_wood_preview"
	content.register_custom_card({
		"id": wood_test_id,
		"name": "青木剑",
		"name_en": "Verdant Blade",
		"rarity": "Rare",
		"cost": 1,
		"kind": "Attack",
		"element": "wood",
		"effects": [{"operation": "damage", "target": "opponent", "amount": 10}]
	})
	assert_preview_matches_play.call("water_wood poison + serpentFang + shadow_clone", wood_test_id, func(cb: SpiritCombat):
		cb.state.last_element = "water"
		cb.state.relics = ["serpentFang"]
		cb.state.shadow_clone_active = true
		cb.state.enemies[0].poison = 0
	)
	# 10. dual_frost_tempest vulnerable +2 before shadow_clone
	assert_preview_matches_play.call("frost_tempest + shadow_clone", "frost_tempest", func(cb: SpiritCombat):
		cb.state.shadow_clone_active = true
	)
	# 11. Mixed-case classical sunder ("Water" -> "Stone") parity
	assert_preview_matches_play.call("mixed-case sunder + shieldSlam", "shieldSlam", func(cb: SpiritCombat):
		cb.state.last_element = "Water"
		cb.state.player.shield = 12
		cb.state.enemies[0].shield = 10
	)

func test_alchemy_pills_gated_off_in_practice_dummy_and_puzzle():
	var g := _make_game("en", false)
	g.profile.alchemy_pills = {"qi_pill": 3, "iron_shield_pill": 2, "nine_turn_pill": 1}

	# Sandbox Practice
	g.begin_sandbox_battle(0)
	assert_false(g._battle_screen._pills_allowed_in_current_battle(), "Sandbox Practice disallows Alchemy Pills")
	var p_btn: Button = g.root.find_child("CombatPillBtn", true, false) as Button
	var q_btn: Button = g.root.find_child("CombatQuickPouchBtn", true, false) as Button
	assert_not_null(p_btn, "CombatPillBtn exists in Sandbox Practice")
	assert_true(p_btn.disabled, "CombatPillBtn disabled in Sandbox Practice")
	assert_eq(p_btn.tooltip_text, g.t("ui.pill_disabled_practice"), "CombatPillBtn shows disabled practice tooltip")
	assert_true(q_btn != null and q_btn.disabled, "CombatQuickPouchBtn disabled in Sandbox Practice")
	g._battle_screen._show_combat_pill_modal()
	assert_null(g.overlay.get_node_or_null("CombatPillModal"), "CombatPillModal refuses to open in Sandbox Practice")
	g._battle_screen._show_combat_quick_pill_confirm_modal("qi_pill")
	assert_null(g.overlay.get_node_or_null("CombatQuickPillConfirmModal"), "Quick pill confirm refuses to open in Sandbox Practice")
	assert_eq(int(g.profile.alchemy_pills["qi_pill"]), 3, "Zero pills consumed in Sandbox Practice")

	# Training Dummy
	g.begin_training_dummy_battle()
	assert_false(g._battle_screen._pills_allowed_in_current_battle(), "Training Dummy disallows Alchemy Pills")
	g._battle_screen._show_combat_pill_modal()
	assert_null(g.overlay.get_node_or_null("CombatPillModal"), "CombatPillModal refuses to open in Training Dummy")

	# Lethal Puzzle
	g.begin_lethal_puzzle_battle(SpiritContent.LETHAL_PUZZLES[0].id)
	assert_false(g._battle_screen._pills_allowed_in_current_battle(), "Lethal Puzzle disallows Alchemy Pills")
	g._battle_screen._show_combat_pill_modal()
	assert_null(g.overlay.get_node_or_null("CombatPillModal"), "CombatPillModal refuses to open in Lethal Puzzle")
	assert_eq(int(g.profile.alchemy_pills["qi_pill"]), 3, "Zero pills consumed in Lethal Puzzle")

	_cleanup_game(g)

func test_mut_resurrection_affixes_and_seeded_affix_echo():
	# mut_resurrection via enemy.affixes array
	var cb := SpiritCombat.new(content)
	cb.create(2820, _simple_encounter(10, 0), content.raw.startingDeck, 60)
	cb.state.enemies[0]["mutation"] = ""
	cb.state.enemies[0]["affixes"] = ["mut_resurrection"]
	cb.state.hand = [{"uid": 1, "card_id": "strike"}, {"uid": 2, "card_id": "strike"}]
	cb.state.energy = 5
	cb.play(0, 0)
	cb.play(0, 0)
	assert_true(bool(cb.state.enemies[0].get("mutation_revived", false)), "mut_resurrection triggers from enemy.affixes")
	assert_gt(int(cb.state.enemies[0].health), 0, "Enemy revived with positive HP from affixes mut_resurrection")

	# affix_echo produces identical UIDs under identical seeds
	var c_a := SpiritCombat.new(content)
	var c_b := SpiritCombat.new(content)
	c_a.create(998877, _simple_encounter(100, 0), content.raw.startingDeck, 60, {}, [], {}, {}, [], {"card_affixes": {"strike": "affix_echo"}})
	c_b.create(998877, _simple_encounter(100, 0), content.raw.startingDeck, 60, {}, [], {}, {}, [], {"card_affixes": {"strike": "affix_echo"}})
	c_a.state.hand = [{"uid": 1, "card_id": "strike"}]
	c_b.state.hand = [{"uid": 1, "card_id": "strike"}]
	c_a.play(0, 0)
	c_b.play(0, 0)
	assert_eq(int(c_a.state.draw.back().uid), int(c_b.state.draw.back().uid), "affix_echo uses seeded rng.randi() for deterministic UIDs")

# ------------------------------------------------------------------------------
# 5. Battle/Loadout HIG, Localization, Foil Parity & Save Schema
# ------------------------------------------------------------------------------

func test_boss_intro_banner_localized_mutation_badge():
	for l_code in ["zh-Hans", "en"]:
		var g := _make_game(l_code, false)
		g.combat = SpiritCombat.new(content)
		g.combat.create(2830, _simple_encounter(120, 8, {}, {"kind": "boss", "is_boss": true}), content.raw.startingDeck, 60)
		g.combat.state.enemies[0]["mutation"] = "mut_thorns"
		g._battle_screen._show_boss_intro_banner(g.combat.state.enemies[0])
		var banner := g.overlay.get_node_or_null("BossIntroBanner")
		assert_not_null(banner, "[%s] BossIntroBanner created" % l_code)
		var expected_badge: String = str(SpiritContent.MUTATION_AFFIXES["mut_thorns"]["badge_en" if l_code == "en" else "badge"])
		var found_expected := false
		var found_raw := false
		var q: Array = [banner]
		while not q.is_empty():
			var n: Node = q.pop_front()
			if n is Label:
				if expected_badge in n.text: found_expected = true
				if "mut_thorns" in n.text: found_raw = true
			for ch in n.get_children(): q.append(ch)
		assert_true(found_expected, "[%s] BossIntroBanner shows localized badge '%s'" % [l_code, expected_badge])
		assert_false(found_raw, "[%s] BossIntroBanner never leaks raw 'mut_thorns'" % l_code)
		_cleanup_game(g)

func test_big_card_face_keyword_pills_hig_localized_and_accurate_tooltips():
	for l_code in ["zh-Hans", "en"]:
		var g := _make_game(l_code, false)
		var card := content.card("emberBoomerang")
		var face: Panel = g._big_card_face(card, "echo")
		var pills: Array[Button] = []
		for ch in face.get_children():
			if ch is HBoxContainer:
				for b in ch.get_children():
					if b is Button:
						pills.append(b)
		assert_gt(pills.size(), 0, "[%s] Enlarged card face has keyword pills" % l_code)
		var expected_boom := g.t("kw_label.boomerang")
		var expected_echo := g.t("kw_label.echo")
		var saw_boom := false
		var saw_echo := false
		for p in pills:
			assert_true(p.custom_minimum_size.y >= 44.0, "[%s] Keyword pill height >= 44pt" % l_code)
			assert_true(p.get_theme_font_size("font_size") >= 10, "[%s] Keyword pill font_size >= 10pt" % l_code)
			if p.text == expected_boom: saw_boom = true
			if p.text == expected_echo: saw_echo = true
		assert_true(saw_boom, "[%s] Boomerang pill uses localized '%s'" % [l_code, expected_boom])
		assert_true(saw_echo, "[%s] Echo pill uses localized '%s'" % [l_code, expected_echo])
		face.free()
		_cleanup_game(g)

	# Accurate tooltip copy for focus, echo, poison
	assert_true("3" in content.ui("kw.focus", "en") and "3" in content.ui("kw.focus", "zh-Hans"), "kw.focus states +3 damage per stack")
	assert_true("50%" in content.ui("kw.echo", "en") and not ("chance" in content.ui("kw.echo", "en").to_lower()), "kw.echo states guaranteed 50% power (not 50% chance)")
	assert_true(not ("healing" in content.ui("kw.poison", "en").to_lower()), "kw.poison does not falsely say healing clears enemy poison")

func test_epic_foil_save_defaults_and_combat_pill_modal_hig():
	var g := _make_game("en", false)
	# Epic card foil shimmer parity
	var dummy_rect := ColorRect.new()
	g._battle_screen._apply_card_foil(dummy_rect, "Epic", false, false, "holy_flame")
	assert_not_null(dummy_rect.material, "_apply_card_foil applies foil shader to 'Epic' cards")
	dummy_rect.free()

	# SpiritSave.defaults() schema alignment
	var defs := SpiritSave.defaults(content)
	assert_true(defs.get("compendium_discovered") is Dictionary, "SpiritSave.defaults().compendium_discovered is Dictionary")
	assert_true(defs.get("season_pass") is Dictionary and defs.season_pass.has("is_premium") and defs.season_pass.is_premium == false,
		"SpiritSave.defaults().season_pass.is_premium is explicitly false")

	# CombatPillModal description labels wrap and use >= 10pt font
	g.profile.alchemy_pills = {"qi_pill": 2, "iron_shield_pill": 1, "nine_turn_pill": 1}
	g.begin_battle(0)
	g._battle_screen._show_combat_pill_modal()
	var modal := g.overlay.get_node_or_null("CombatPillModal")
	assert_not_null(modal, "CombatPillModal opens in regular campaign battle")
	var desc_checked := 0
	var q: Array = [modal]
	while not q.is_empty():
		var n: Node = q.pop_front()
		if n is Label:
			assert_true(n.get_theme_font_size("font_size") >= 10, "CombatPillModal label '%s' >= 10pt" % n.text)
			if "Energy" in n.text or "Shield" in n.text or "HP" in n.text:
				assert_ne(n.autowrap_mode, TextServer.AUTOWRAP_OFF, "CombatPillModal description '%s' enables autowrap" % n.text)
				desc_checked += 1
		for ch in n.get_children(): q.append(ch)
	assert_gte(desc_checked, 3, "Verified >= 3 pill description labels in CombatPillModal")

	_cleanup_game(g)
