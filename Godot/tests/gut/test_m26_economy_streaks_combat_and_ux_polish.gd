extends GutTest

# ==============================================================================
# Milestone #026 Regression Suite:
#   1. Economy & Win-Streak / Battle-Stats Integrity (upgrade_stone defer/maxed,
#      session-idempotent single-source recording, zero-stakes isolation)
#   2. Combat Engine Integrity (Gale/Water archetypes, Undo invalidation,
#      Familiar/Pill/Epiphany shield_gained stat, elixir_focus multi-bottle scaling)
#   3. Navigation & Screen-State Routing (_change_language preservation,
#      special-mode DefeatReturnBtn / _leave_battle / Sandbox win routing,
#      Draft Arena current_map_chapter preservation)
#   4. Camp & Draft Arena UX, Discoverability & Persistence (localized Draft deck,
#      Astral Roots 40-Dust confirm modal, Spiritual Roots info modal,
#      Alchemy herb costs, Compendium discovery, spiritCompass save, 10pt uplift)
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)

var content: SpiritContent
var _had_save: bool = false
var _save_backup: String = ""
var _had_bak: bool = false
var _bak_backup: String = ""

func before_all() -> void:
	content = SpiritContent.new()
	_had_save = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save:
		_save_backup = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()
	_had_bak = FileAccess.file_exists(SpiritSave.PATH + ".bak")
	if _had_bak:
		_bak_backup = FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.READ).get_as_text()

func after_each() -> void:
	Engine.time_scale = 1.0
	SpiritSave.reset()
	await get_tree().process_frame
	await get_tree().process_frame

func after_all() -> void:
	Engine.time_scale = 1.0
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_save_backup)
	elif FileAccess.file_exists(SpiritSave.PATH):
		DirAccess.remove_absolute(SpiritSave.PATH)
	if _had_bak:
		FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.WRITE).store_string(_bak_backup)
	elif FileAccess.file_exists(SpiritSave.PATH + ".bak"):
		DirAccess.remove_absolute(SpiritSave.PATH + ".bak")

func _create_mounted_game(lang_code: String = "zh-Hans") -> SpiritGame:
	var g := SpiritGame.new()
	g.size = VIEWPORT_SIZE
	g.custom_minimum_size = VIEWPORT_SIZE
	add_child_autofree(g)
	g.profile = SpiritSave.defaults(g.content)
	g.profile.account = SpiritSave.new_account()
	g.profile.account.name = "灵界行者" if lang_code == "zh-Hans" else "Spirit Walker"
	g.profile.language = lang_code
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {
		"shop_overview": true, "deck_synergies": true, "card_exchange": true,
		"rest_purify": true, "abyss": true, "daily_trial": true
	}
	g.profile.unlocked = 25
	g.profile.difficulty = 2
	g.profile.gold = 500
	g.profile.spirit_dust = 200
	g.lang = lang_code
	g.test_seed_override = 2026026
	g.test_day_override = 20260
	return g

func _settle(frames: int = 2) -> void:
	for _i in frames:
		await get_tree().process_frame

func _collect_labels(node: Node, out: Array[Label]) -> void:
	if node is Label:
		out.append(node as Label)
	for child in node.get_children():
		_collect_labels(child, out)

func _find_button_with_text(root_node: Node, needle: String) -> Button:
	if root_node is Button and needle in (root_node as Button).text:
		return root_node as Button
	for child in root_node.get_children():
		var found := _find_button_with_text(child, needle)
		if found != null:
			return found
	return null

# ==============================================================================
# Workstream 1.1: Shop upgrade_stone Deferred Payment & Maxed-Deck Guard
# ==============================================================================

func test_ws1_upgrade_stone_defers_payment_on_cancel_and_charges_on_confirm() -> void:
	var g := _create_mounted_game("en")
	g.profile.gold = 500
	g.profile.upgrades = {}
	g.shop_tab = "curated"
	g.show_shop()
	await _settle()

	var shop_quest_before: int = int(g.profile.get("lifetime_stats", {}).get("shop_purchase", 0))
	var upg_btn: Button = g.root.find_child("ShopItemBuyBtn_upgrade_stone", true, false) as Button
	assert_not_null(upg_btn, "ShopItemBuyBtn_upgrade_stone renders in curated shop")
	upg_btn.pressed.emit()
	await _settle()

	var confirm_modal: Node = g.overlay.get_node_or_null("ShopConfirmItem_upgrade_stone")
	assert_not_null(confirm_modal, "Tapping upgrade_stone opens confirmation modal when deck has upgradable cards")
	var ok_btn: Button = confirm_modal.find_child("ShopConfirmItem_upgrade_stoneConfirmBtn", true, false) as Button
	assert_not_null(ok_btn, "Confirmation modal has confirm buy button")
	ok_btn.pressed.emit()
	await _settle()

	# Payment MUST be deferred until a card is actually upgraded
	assert_eq(int(g.profile.gold), 500, "Gold is NOT deducted merely by entering show_deck_upgrade()")
	assert_true(g.profile.upgrades.is_empty(), "No card upgraded yet before picking a branch")

	# Back button cancels cleanly with zero currency spent and no quest progress
	var back_btn := _find_button_with_text(g.root, "←")
	assert_not_null(back_btn, "Upgrade screen has Back button")
	back_btn.pressed.emit()
	await _settle()
	assert_eq(int(g.profile.gold), 500, "Backing out of show_deck_upgrade() preserves Gold")
	assert_true(g.profile.upgrades.is_empty(), "Backing out preserves upgrades")
	var shop_quest_after_cancel: int = int(g.profile.get("lifetime_stats", {}).get("shop_purchase", 0))
	assert_eq(shop_quest_after_cancel, shop_quest_before, "Backing out does not advance shop_purchase quest")

	# Now confirm purchase AND actually pick a Flow upgrade branch
	var upg_btn2: Button = g.root.find_child("ShopItemBuyBtn_upgrade_stone", true, false) as Button
	upg_btn2.pressed.emit()
	await _settle()
	var confirm_modal2: Node = g.overlay.get_node_or_null("ShopConfirmItem_upgrade_stone")
	var ok_btn2: Button = confirm_modal2.find_child("ShopConfirmItem_upgrade_stoneConfirmBtn", true, false) as Button
	ok_btn2.pressed.emit()
	await _settle()

	var flow_btn := _find_button_with_text(g.root, g.t("ui.upgrade_branch_flow"))
	assert_not_null(flow_btn, "Flow upgrade branch button exists")
	flow_btn.pressed.emit()
	await _settle()

	assert_eq(int(g.profile.gold), 500 - 140, "Gold is deducted (140) only after confirming a card upgrade")
	assert_eq(g.profile.upgrades.size(), 1, "Exactly one card upgraded")
	var shop_quest_after_buy: int = int(g.profile.get("lifetime_stats", {}).get("shop_purchase", 0))
	assert_eq(shop_quest_after_buy, shop_quest_before + 1, "shop_purchase quest advances +1 on confirmed upgrade")

func test_ws1_upgrade_stone_blocks_when_all_deck_cards_maxed() -> void:
	var g := _create_mounted_game("en")
	g.profile.gold = 500
	g.profile.relics.append("goldenAbacus")
	for cid in g.profile.deck:
		g.profile.upgrades[str(cid)] = SpiritContent.MAX_CARD_UPGRADE
	assert_false(g._shop_deck_screen._has_upgradable_deck_card(), "_has_upgradable_deck_card() is false when deck is maxed")

	g.shop_tab = "curated"
	g.show_shop()
	await _settle()

	var upg_btn: Button = g.root.find_child("ShopItemBuyBtn_upgrade_stone", true, false) as Button
	assert_not_null(upg_btn, "ShopItemBuyBtn_upgrade_stone still renders when deck is maxed")
	var lbls: Array[Label] = []
	_collect_labels(upg_btn, lbls)
	var saw_105 := false
	for l in lbls:
		if "105" in l.text:
			saw_105 = true
	assert_true(saw_105, "ShopItemBuyBtn_upgrade_stone still displays discounted 105 Gold with goldenAbacus")

	upg_btn.pressed.emit()
	await _settle()
	assert_null(g.overlay.get_node_or_null("ShopConfirmItem_upgrade_stone"), "Maxed deck does not open upgrade_stone confirm modal")
	assert_eq(int(g.profile.gold), 500, "Maxed deck spends 0 Gold via button tap")

	# Direct _buy_consumable call is also guarded
	g._shop_deck_screen._buy_consumable({"id": "upgrade_stone"}, 105, 0, "Upgrade Stone")
	assert_eq(int(g.profile.gold), 500, "Maxed deck spends 0 Gold via direct _buy_consumable()")

# ==============================================================================
# Workstream 1.2: Single-Source Win-Streak, Stats & Zero-Stakes Isolation
# ==============================================================================

func test_ws1_single_source_win_streak_and_stats_no_double_counting() -> void:
	var g := _create_mounted_game("en")
	g.profile.win_streak = 0
	g.profile.max_win_streak = 0
	g.profile.career_stats.total_battles = 0
	g.profile.career_stats.victories = 0
	g.profile.career_stats.defeats = 0
	g.profile.career_stats.current_win_streak = 0
	g.profile.career_stats.longest_win_streak = 0
	g.profile.career_stats.elites_slain = 0
	g.profile.career_stats.bosses_slain = 0

	# Campaign Boss stage (stage 4) -> _advance_to_reward + _grant_stage_rewards must record ONCE
	g.begin_battle(4)
	await _settle()
	g.combat.state.phase = "won"
	g._battle_screen._advance_to_reward()
	assert_eq(int(g.profile.win_streak), 1, "win_streak increments synchronously to 1 on _advance_to_reward")
	assert_eq(int(g.profile.career_stats.current_win_streak), 1, "career_stats.current_win_streak stays synced at 1")
	assert_eq(int(g.profile.career_stats.bosses_slain), 1, "Campaign Boss increments bosses_slain once")

	# Subsequent _grant_stage_rewards in same battle_session must NOT double-record
	g._rewards_screen._grant_stage_rewards()
	assert_eq(int(g.profile.win_streak), 1, "_grant_stage_rewards does not double-increment win_streak")
	assert_eq(int(g.profile.career_stats.current_win_streak), 1, "_grant_stage_rewards does not double-increment current_win_streak")
	assert_eq(int(g.profile.career_stats.total_battles), 1, "_grant_stage_rewards does not double-count total_battles")
	assert_eq(int(g.profile.career_stats.victories), 1, "_grant_stage_rewards does not double-count victories")
	assert_eq(int(g.profile.career_stats.bosses_slain), 1, "_grant_stage_rewards does not double-count bosses_slain")

	# Boss Rush win must also increment bosses_slain exactly once (1 -> 2)
	g.begin_boss_rush_battle()
	await _settle()
	g.combat.state.phase = "won"
	g._battle_screen._advance_to_reward()
	g._rewards_screen._grant_stage_rewards()
	assert_eq(int(g.profile.win_streak), 2, "Boss Rush win brings win_streak to 2")
	assert_eq(int(g.profile.career_stats.bosses_slain), 2, "Boss Rush win increments bosses_slain exactly once (1 -> 2)")

	# Phantom Arena win while current_stage == 4 must NOT misclassify as Campaign Boss or Campaign HoF
	var bosses_before_pa: int = int(g.profile.career_stats.bosses_slain)
	var hof_before_pa: int = g.profile.career_stats.hall_of_fame.size()
	g.current_stage = 4
	g.begin_phantom_arena()
	g.current_stage = 4
	await _settle()
	g.combat.state.phase = "won"
	g._battle_screen._advance_to_reward()
	g._rewards_screen._grant_stage_rewards()
	assert_eq(int(g.profile.career_stats.bosses_slain), bosses_before_pa, "Phantom Arena never misclassifies stale current_stage=4 as boss kill")
	assert_eq(g.profile.career_stats.hall_of_fame.size(), hof_before_pa, "Phantom Arena never inserts fake Campaign HoF entry")

	# Defeat screen re-render in same session must only record defeat once
	var defs_before: int = int(g.profile.career_stats.defeats)
	g.begin_battle(0)
	await _settle()
	g.combat.state.phase = "lost"
	g.show_battle()
	g.show_battle()
	await _settle()
	assert_eq(int(g.profile.career_stats.defeats), defs_before + 1, "Re-rendering defeat screen never double-counts defeats")
	assert_eq(int(g.profile.win_streak), 0, "Real defeat resets profile.win_streak to 0")
	assert_eq(int(g.profile.career_stats.current_win_streak), 0, "Real defeat resets career_stats.current_win_streak to 0")
	g._leave_battle()

func test_ws1_zero_stakes_battles_isolate_win_streak_and_stats() -> void:
	var g := _create_mounted_game("en")
	g.profile.win_streak = 4
	g.profile.max_win_streak = 4
	g.profile.career_stats.current_win_streak = 4
	g.profile.career_stats.longest_win_streak = 4
	g.profile.career_stats.total_battles = 10
	g.profile.career_stats.victories = 8
	g.profile.career_stats.defeats = 2
	g.profile.health = 22

	# 1. Sandbox Practice win & retreat do not alter streak/stats/health
	g.begin_sandbox_battle(0)
	await _settle()
	assert_true(g._battle_screen._is_zero_stakes_battle(), "Sandbox Practice is zero-stakes")
	g.combat.state.phase = "won"
	g._battle_screen._advance_to_reward()
	assert_eq(int(g.profile.win_streak), 4, "Sandbox win does not inflate win_streak")
	assert_eq(int(g.profile.career_stats.total_battles), 10, "Sandbox win does not alter total_battles")
	g.combat.state.phase = "player"
	g._leave_battle()
	assert_eq(int(g.profile.win_streak), 4, "Sandbox retreat does not wipe real win_streak")
	assert_eq(int(g.profile.health), 22, "Sandbox retreat leaves campaign health untouched")

	# 2. Training Dummy retreat does not wipe win_streak
	g.begin_training_dummy_battle()
	await _settle()
	assert_true(g._battle_screen._is_zero_stakes_battle(), "Training Dummy is zero-stakes")
	g._leave_battle()
	assert_eq(int(g.profile.win_streak), 4, "Training Dummy retreat preserves win_streak")

	# 3. Lethal Puzzle win & defeat do not alter win_streak or defeats
	g.begin_lethal_puzzle_battle(str(SpiritContent.LETHAL_PUZZLES[0].id))
	await _settle()
	assert_true(g._battle_screen._is_zero_stakes_battle(), "Lethal Puzzle is zero-stakes")
	g.combat.state.phase = "lost"
	g.show_battle()
	g._leave_battle()
	assert_eq(int(g.profile.win_streak), 4, "Lethal Puzzle defeat preserves real win_streak")
	assert_eq(int(g.profile.career_stats.defeats), 2, "Lethal Puzzle defeat does not increment career defeats")

	# 4. Demon Pagoda IS real-stakes (win increments streak)
	g.begin_pagoda_battle(1)
	await _settle()
	assert_false(g._battle_screen._is_zero_stakes_battle(), "Demon Pagoda is real-stakes")
	g.combat.state.phase = "won"
	g._battle_screen._advance_to_reward()
	assert_eq(int(g.profile.win_streak), 5, "Demon Pagoda win increments real win_streak (4 -> 5)")
	g._leave_battle()

# ==============================================================================
# Workstream 2: Combat Archetypes, Undo Invalidation, Shield Stats & Elixir Focus
# ==============================================================================

func test_ws2_gale_and_water_archetypes_and_preset_localization() -> void:
	var c := SpiritCombat.new(content)
	var gale_deck: Array = ["gale_barrier", "windReverb", "zephyr_blade", "cyclone_veil", "strike", "ward"]
	c.create(123, content.encounters[0], gale_deck, 60)
	assert_eq(str(c.state.get("deck_archetype", "")), "archetype_wind", "4+ gale non-Starter cards trigger archetype_wind in combat.gd")

	var g := _create_mounted_game("zh-Hans")
	var gale_eval_zh: Dictionary = g._shop_deck_screen._evaluate_deck_archetype(gale_deck)
	assert_eq(str(gale_eval_zh.get("name", "")), g.t("ui.archetype_gale"), "Gale deck resolves to ui.archetype_gale (zh-Hans)")
	assert_eq(str(gale_eval_zh.get("icon_path", "")), "res://assets/icons/rune_chain.png", "Gale deck uses rune_chain icon")

	var water_deck: Array = ["frost_surge", "frost_javelin", "glacial_barrier", "tidal_surge"]
	var water_eval_zh: Dictionary = g._shop_deck_screen._evaluate_deck_archetype(water_deck)
	assert_eq(str(water_eval_zh.get("name", "")), g.t("ui.archetype_water"), "Water deck resolves to ui.archetype_water (zh-Hans)")
	assert_eq(str(water_eval_zh.get("icon_path", "")), "res://assets/icons/rune_cleanse.png", "Water deck uses rune_cleanse icon")

	assert_eq(g._shop_deck_screen._calc_preset_archetype(gale_deck), g.t("ui.preset_arch_wind"), "Preset archetype uses UI_TEXT (zh-Hans)")
	g.lang = "en"
	assert_eq(g._shop_deck_screen._evaluate_deck_archetype(gale_deck).name, g.t("ui.archetype_gale"), "Gale deck resolves to ui.archetype_gale (en)")
	assert_eq(g._shop_deck_screen._evaluate_deck_archetype(water_deck).name, g.t("ui.archetype_water"), "Water deck resolves to ui.archetype_water (en)")
	assert_eq(g._shop_deck_screen._calc_preset_archetype(water_deck), g.t("ui.preset_arch_water"), "Preset archetype uses UI_TEXT (en)")

func test_ws2_undo_invalidation_and_shield_gained_stat_consistency() -> void:
	# 1. Alchemy pill invalidates undo & tracks shield_gained
	var c1 := SpiritCombat.new(content)
	c1.create(11, content.encounters[0], content.raw.startingDeck, 60)
	c1.state.hand = [{"uid": 1001, "card_id": "strike"}]
	c1.state.energy = 3
	assert_true(c1.play(0, 0), "Play card populates undo_state")
	assert_true(c1.can_undo(), "can_undo() is true right after play()")
	var sh_before_pill: int = int(c1.state.stats.get("shield_gained", 0))
	assert_true(c1.use_alchemy_pill("iron_shield_pill"), "iron_shield_pill succeeds")
	assert_false(c1.can_undo(), "use_alchemy_pill() clears undo_state")
	assert_false(c1.undo_last_card(), "undo_last_card() fails after pill use")
	assert_eq(int(c1.state.stats.get("shield_gained", 0)), sh_before_pill + 25, "iron_shield_pill increments stats.shield_gained by +25")

	# 2. Epiphany invalidates undo & tracks shield_gained
	var c2 := SpiritCombat.new(content)
	c2.create(12, content.encounters[0], content.raw.startingDeck, 60)
	c2.state.hand = [{"uid": 1002, "card_id": "strike"}]
	c2.state.energy = 3
	c2.play(0, 0)
	assert_true(c2.can_undo(), "can_undo() is true before claim_epiphany")
	c2.state.epiphany_triggered = true
	c2.state.epiphany_claimed = false
	var sh_before_ep: int = int(c2.state.stats.get("shield_gained", 0))
	assert_true(c2.claim_epiphany("shield"), "claim_epiphany('shield') succeeds")
	assert_false(c2.can_undo(), "claim_epiphany() clears undo_state")
	assert_eq(int(c2.state.stats.get("shield_gained", 0)), sh_before_ep + 15, "claim_epiphany('shield') increments stats.shield_gained by +15")

	# 3. Hero Ultimate invalidates undo
	var c3 := SpiritCombat.new(content)
	c3.create(13, content.encounters[0], content.raw.startingDeck, 60)
	c3.state.hand = [{"uid": 1003, "card_id": "strike"}]
	c3.state.energy = 3
	c3.play(0, 0)
	assert_true(c3.can_undo(), "can_undo() is true before cast_ultimate")
	c3.state.qi_gauge = 100
	assert_true(c3.cast_ultimate(0), "cast_ultimate() succeeds")
	assert_false(c3.can_undo(), "cast_ultimate() clears undo_state")

	# 4. Familiar Ultimate invalidates undo & tracks shield_gained (+14)
	var c4 := SpiritCombat.new(content)
	c4.create(14, content.encounters[0], content.raw.startingDeck, 60)
	c4.state.hand = [{"uid": 1004, "card_id": "strike"}]
	c4.state.energy = 3
	c4.play(0, 0)
	assert_true(c4.can_undo(), "can_undo() is true before activate_familiar_ultimate")
	c4.state.familiar_qi = 100
	var sh_before_fam: int = int(c4.state.stats.get("shield_gained", 0))
	var fam_res: Dictionary = c4.activate_familiar_ultimate()
	assert_true(bool(fam_res.get("ok", false)), "activate_familiar_ultimate() succeeds")
	assert_false(c4.can_undo(), "activate_familiar_ultimate() clears undo_state")
	assert_eq(int(c4.state.stats.get("shield_gained", 0)), sh_before_fam + 14, "activate_familiar_ultimate() increments stats.shield_gained by +14")

func test_ws2_elixir_focus_multi_bottle_draw_scaling() -> void:
	var g := _create_mounted_game("en")
	g.profile.samsara_count = 0
	g.profile.meridians = {}
	g.profile.hero_masteries = {}
	g.profile.combat_consumables = {"strength": 0, "focus": 2, "energy": 2, "shield": 0, "max_hp": 0}
	var bonuses: Dictionary = g._rewards_screen._current_hero_mastery_bonuses(true)
	assert_eq(int(bonuses.get("energy_turn1", 0)), 2, "2 bottles of elixir_focus grant +2 Turn-1 Energy")
	assert_eq(int(bonuses.get("draw_turn1", 0)), 4, "2 bottles of elixir_focus grant +4 Turn-1 Draw (2 * c_eng)")

# ==============================================================================
# Workstream 3: Navigation & Screen-State Routing Accuracy
# ==============================================================================

func test_ws3_change_language_preserves_title_challenges_and_season_pass() -> void:
	var g := _create_mounted_game("zh-Hans")

	# 1. Title screen
	g.show_title_screen()
	await _settle()
	assert_eq(g.current_screen_name, "title", "Title screen sets current_screen_name = 'title'")
	await g._change_language("en")
	await _settle()
	assert_eq(g.current_screen_name, "title", "_change_language preserves title screen")
	assert_eq(g.lang, "en", "Language switched to en on title screen")
	g._close_settings()

	# 2. Challenges screen (via CampScreen direct call too)
	g._camp_screen.show_challenges()
	await _settle()
	assert_eq(g.current_screen_name, "challenges", "CampScreen.show_challenges() sets current_screen_name = 'challenges'")
	await g._change_language("zh-Hans")
	await _settle()
	assert_eq(g.current_screen_name, "challenges", "_change_language preserves challenges screen")
	assert_not_null(g.root.find_child("ChallengeBandDock", true, false), "Challenges UI remains rendered after language switch")
	g._close_settings()

	# 3. Season Pass screen
	g._camp_screen.show_season_pass()
	await _settle()
	assert_eq(g.current_screen_name, "season_pass", "CampScreen.show_season_pass() sets current_screen_name = 'season_pass'")
	await g._change_language("en")
	await _settle()
	assert_eq(g.current_screen_name, "season_pass", "_change_language preserves season_pass screen")
	g._close_settings()

func test_ws3_special_mode_defeat_retreat_sandbox_win_and_draft_chapter_routing() -> void:
	var g := _create_mounted_game("en")

	# 1. Campaign defeat -> Return to Map -> map
	g.begin_battle(0)
	await _settle()
	assert_eq(g._battle_screen._battle_return_destination(), "map", "Campaign destination is map")
	g.combat.state.phase = "lost"
	g.show_battle()
	await _settle()
	var camp_ret_btn: Button = g.root.find_child("DefeatReturnBtn", true, false) as Button
	assert_not_null(camp_ret_btn, "Campaign DefeatReturnBtn renders")
	assert_eq(camp_ret_btn.text, g.t("ui.return_map"), "Campaign DefeatReturnBtn says Return to Map")
	g._leave_battle()
	await _settle()
	assert_eq(g.current_screen_name, "map", "Campaign _leave_battle routes to map")

	# 2. Tribulation defeat -> Return to Camp -> camp
	g.begin_tribulation_battle()
	await _settle()
	assert_eq(g._battle_screen._battle_return_destination(), "camp", "Tribulation destination is camp")
	g.combat.state.phase = "lost"
	g.show_battle()
	await _settle()
	var trib_ret_btn: Button = g.root.find_child("DefeatReturnBtn", true, false) as Button
	assert_not_null(trib_ret_btn, "Tribulation DefeatReturnBtn renders")
	assert_eq(trib_ret_btn.text, g.t("ui.return_camp"), "Tribulation DefeatReturnBtn says Return to Camp")
	g._leave_battle()
	await _settle()
	assert_eq(g.current_screen_name, "camp", "Tribulation _leave_battle routes to camp")

	# 3. Abyss defeat -> Return to Challenges -> challenges
	g.begin_abyss_battle()
	await _settle()
	assert_eq(g._battle_screen._battle_return_destination(), "challenges", "Abyss destination is challenges")
	g.combat.state.phase = "lost"
	g.show_battle()
	await _settle()
	var abyss_ret_btn: Button = g.root.find_child("DefeatReturnBtn", true, false) as Button
	assert_not_null(abyss_ret_btn, "Abyss DefeatReturnBtn renders")
	assert_eq(abyss_ret_btn.text, g.t("ui.return_challenges"), "Abyss DefeatReturnBtn says Return to Challenges")
	g._leave_battle()
	await _settle()
	assert_eq(g.current_screen_name, "challenges", "Abyss _leave_battle routes to challenges")

	# 4. Sandbox Practice win -> Challenges
	g.battle_speed = 4.0
	g.begin_sandbox_battle(0)
	await _settle()
	g.combat.state.phase = "won"
	await g._battle_screen._advance_to_reward()
	await _settle()
	assert_eq(g.current_screen_name, "challenges", "Sandbox Practice win routes to challenges")

	# 5. Draft Arena battle preserves current_map_chapter
	g.current_map_chapter = 4
	g.profile.draft_arena = {"active": true, "round": 8, "wins": 0, "losses": 0, "deck": g.profile.deck.duplicate(), "current_pool": []}
	g._camp_screen._start_draft_battle()
	await _settle()
	assert_eq(g.current_map_chapter, 4, "_start_draft_battle() preserves player's browsed current_map_chapter")
	g._leave_battle()
	await _settle()
	assert_eq(g.current_screen_name, "challenges", "Draft Arena _leave_battle routes to challenges")

# ==============================================================================
# Workstream 4: Camp & Draft Arena UX, Discoverability & Persistence Polish
# ==============================================================================

func test_ws4_draft_arena_localized_deck_summary() -> void:
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code)
		var sample_deck := ["strike", "ward", "emberClaw", "gale_barrier"]
		var summary: String = g._camp_screen._localized_deck_summary(sample_deck)
		assert_false("emberClaw" in summary, "[%s] Draft deck summary never leaks raw camelCase card ID" % lang_code)
		assert_false("gale_barrier" in summary, "[%s] Draft deck summary never leaks raw snake_case card ID" % lang_code)
		assert_true(g._card_name(g.content.card("emberClaw"), "emberClaw") in summary, "[%s] Draft summary contains localized emberClaw name" % lang_code)
		assert_true(g.t("ui.list_separator") in summary, "[%s] Draft summary uses localized list separator" % lang_code)

		# Verify rendered _show_draft_battle_ready() uses localized summary
		g.profile.draft_arena = {"active": true, "round": 8, "wins": 1, "losses": 0, "deck": sample_deck.duplicate(), "current_pool": []}
		g._camp_screen._show_draft_battle_ready()
		await _settle()
		var lbls: Array[Label] = []
		_collect_labels(g.root, lbls)
		var saw_summary := false
		for l in lbls:
			if summary in l.text:
				saw_summary = true
		assert_true(saw_summary, "[%s] Draft battle ready screen renders localized deck summary" % lang_code)

func test_ws4_astral_roots_dust_confirm_spiritual_roots_info_and_alchemy_costs() -> void:
	var g := _create_mounted_game("en")
	g.profile.astral_sparks = 0
	g.profile.spirit_dust = 80
	g.profile.astral_roots = {"metal": 0, "wood": 0, "water": 0, "fire": 0, "earth": 0}
	g.profile.spiritual_root_points = 0
	g.profile.herb_garden = {"purple_lingzhi": 1, "sun_grass": 0, "frost_flower": 0, "last_harvest": int(Time.get_unix_time_from_system())}
	g.camp_tab = "character"
	g.show_camp()
	await _settle()

	# 1. Astral Roots cost subtitle & 40-dust confirmation modal
	var cost_sub: Label = g.root.find_child("AstralRootsCostSub", true, false) as Label
	assert_not_null(cost_sub, "AstralRootsSection renders AstralRootsCostSub subtitle")
	assert_true("40" in cost_sub.text, "AstralRootsCostSub mentions 40 dust fallback cost")

	var att_btn: Button = g.root.find_child("AttuneBtn_metal", true, false) as Button
	assert_not_null(att_btn, "AttuneBtn_metal exists")
	att_btn.pressed.emit()
	await _settle()
	var dust_modal: Node = g.overlay.get_node_or_null("AstralDustConfirmModal")
	assert_not_null(dust_modal, "Tapping AttuneBtn with 0 sparks & >=40 dust opens AstralDustConfirmModal")
	assert_eq(int(g.profile.spirit_dust), 80, "Dust is NOT spent before confirming")

	# Cancel preserves dust & root level
	var dust_cancel: Button = dust_modal.find_child("AstralDustCancelBtn", true, false) as Button
	assert_not_null(dust_cancel, "AstralDustCancelBtn exists")
	assert_true(dust_cancel.custom_minimum_size.y >= 44.0, "AstralDustCancelBtn >= 44pt")
	dust_cancel.pressed.emit()
	await _settle()
	assert_null(g.overlay.get_node_or_null("AstralDustConfirmModal"), "Cancel closes AstralDustConfirmModal")
	assert_eq(int(g.profile.spirit_dust), 80, "Cancel leaves spirit_dust unchanged")
	assert_eq(int(g.profile.astral_roots.metal), 0, "Cancel leaves astral root level unchanged")

	# Confirm deducts 40 dust and levels up root
	att_btn = g.root.find_child("AttuneBtn_metal", true, false) as Button
	att_btn.pressed.emit()
	await _settle()
	dust_modal = g.overlay.get_node_or_null("AstralDustConfirmModal")
	var dust_confirm: Button = dust_modal.find_child("AstralDustConfirmBtn", true, false) as Button
	assert_not_null(dust_confirm, "AstralDustConfirmBtn exists")
	assert_true(dust_confirm.custom_minimum_size.y >= 44.0, "AstralDustConfirmBtn >= 44pt")
	dust_confirm.pressed.emit()
	await _settle()
	assert_eq(int(g.profile.spirit_dust), 40, "Confirming deducts 40 spirit_dust (80 -> 40)")
	assert_eq(int(g.profile.astral_roots.metal), 1, "Confirming raises metal astral root (0 -> 1)")

	# 2. Spiritual Roots info button & 0-point tap modal
	var sr_info_btn: Button = g.root.find_child("SpiritualRootsInfoBtn", true, false) as Button
	assert_not_null(sr_info_btn, "SpiritualRootsInfoBtn exists")
	assert_true(sr_info_btn.custom_minimum_size.x >= 44.0 and sr_info_btn.custom_minimum_size.y >= 44.0, "SpiritualRootsInfoBtn is >= 44x44pt")
	sr_info_btn.pressed.emit()
	await _settle()
	var sr_modal: Node = g.overlay.get_node_or_null("SpiritualRootsInfoModal")
	assert_not_null(sr_modal, "SpiritualRootsInfoBtn opens SpiritualRootsInfoModal")
	for elem in ["metal", "wood", "water", "fire", "earth"]:
		assert_not_null(sr_modal.find_child("SpiritualRootPerkRow_%s" % elem, true, false), "SpiritualRootsInfoModal lists %s perk" % elem)
	var sr_close: Button = sr_modal.find_child("SpiritualRootsInfoCloseBtn", true, false) as Button
	assert_not_null(sr_close, "SpiritualRootsInfoCloseBtn exists")
	sr_close.pressed.emit()
	await _settle()
	assert_null(g.overlay.get_node_or_null("SpiritualRootsInfoModal"), "Close button dismisses SpiritualRootsInfoModal")

	# Tapping RootBtn_metal with 0 points also opens the same info modal
	var root_metal: Button = g.root.find_child("RootBtn_metal", true, false) as Button
	assert_not_null(root_metal, "RootBtn_metal exists")
	root_metal.pressed.emit()
	await _settle()
	assert_not_null(g.overlay.get_node_or_null("SpiritualRootsInfoModal"), "Tapping RootBtn with 0 pts opens SpiritualRootsInfoModal")

	# 3. Alchemy Cauldron renders localized herb ingredient costs & keeps unaffordable button tappable
	for r_id in SpiritContent.ALCHEMY_RECIPES:
		var cost_lbl: Label = g.root.find_child("PillCostLabel_%s" % r_id, true, false) as Label
		assert_not_null(cost_lbl, "PillCostLabel_%s renders in Alchemy Cauldron" % r_id)
		assert_true("×" in cost_lbl.text, "PillCostLabel_%s shows herb count" % r_id)
		var craft_btn: Button = g.root.find_child("CraftPillBtn_%s" % r_id, true, false) as Button
		assert_not_null(craft_btn, "CraftPillBtn_%s exists" % r_id)
		assert_false(craft_btn.disabled, "Unaffordable CraftPillBtn_%s stays tappable for toast feedback" % r_id)

func test_ws4_compendium_discovery_and_9pt_uplift_and_i18n_keys() -> void:
	var g := _create_mounted_game("en")
	g.profile.compendium = {"cards": {}, "equipment": {}, "runes": {}, "relics": {}, "bestiary": {}}
	g.profile.spirit_dust = 500
	g.shop_tab = "exchange"
	g.show_shop()
	await _settle()

	# Craft a card from Shop Card Exchange -> must mark discovered
	var target_card_id: String = ""
	for c in g.content.cards:
		if str(c.get("rarity", "")) == "Common":
			target_card_id = str(c.id)
			break
	assert_ne(target_card_id, "", "Found a Common craftable card")
	var craft_btn: Button = g.root.find_child("CraftBtn_%s" % target_card_id, true, false) as Button
	assert_not_null(craft_btn, "CraftBtn exists in Shop Exchange")
	craft_btn.pressed.emit()
	await _settle()
	var craft_modal: Node = g.overlay.get_node_or_null("ShopConfirmCraft")
	assert_not_null(craft_modal, "Craft confirmation modal opens")
	var craft_ok: Button = craft_modal.find_child("ShopConfirmCraftConfirmBtn", true, false) as Button
	assert_not_null(craft_ok, "ShopConfirmCraftConfirmBtn exists")
	craft_ok.pressed.emit()
	await _settle()
	assert_true(bool(g._rewards_screen._compendium_dict("cards").get(target_card_id, false)), "Shop Card Exchange crafting marks card discovered in Compendium")

	# Hero switch marks every card in target_deck discovered
	g.profile.compendium.cards = {}
	var switch_hero: Dictionary = g.content.hero_class("stone_sentinel")
	g._camp_screen._request_hero_switch(switch_hero)
	await _settle()
	var sw_ok: Button = g.overlay.find_child("HeroSwitchConfirmOkBtn", true, false) as Button
	assert_not_null(sw_ok, "HeroSwitchConfirmOkBtn exists")
	sw_ok.pressed.emit()
	await _settle()
	for cid in switch_hero.get("deck", []):
		assert_true(bool(g._rewards_screen._compendium_dict("cards").get(str(cid), false)), "Hero switch marks '%s' discovered in Compendium" % str(cid))

	# Verify spiritCompass fork bonus awards +15 Gold, advances earn_gold quest, and persists to save file
	g.profile.relics.append("spiritCompass")
	g.profile.gold = 100
	g.profile.unlocked = 10
	g.profile.map_choices = {}
	var earn_before: int = int(g.profile.get("lifetime_stats", {}).get("earn_gold", 0))
	var fork_stage := -1
	for st_i in range(0, 10):
		if g.content.node_branch_options(st_i).size() == 2:
			fork_stage = st_i
			break
	assert_true(fork_stage >= 0, "Found a fork stage for spiritCompass test")
	var fork_opts: Array[String] = g.content.node_branch_options(fork_stage)
	g._map_screen._show_branch_picker(fork_stage, fork_opts)
	await _settle()
	var opt_btn: Button = null
	for btn_node in g.overlay.find_children("*", "Button", true, false):
		if (btn_node as Node).find_child("BranchPickerIcon_%s" % fork_opts[0], true, false) != null:
			opt_btn = btn_node as Button
			break
	assert_not_null(opt_btn, "Branch picker option button rendered")
	if opt_btn != null:
		opt_btn.pressed.emit()
		await _settle()
		assert_eq(int(g.profile.gold), 115, "spiritCompass awards +15 Gold on map fork")
		var earn_after: int = int(g.profile.get("lifetime_stats", {}).get("earn_gold", 0))
		assert_eq(earn_after, earn_before + 15, "spiritCompass advances earn_gold quest by 15")
		var reloaded: Dictionary = SpiritSave.load_profile(g.content)
		assert_eq(int(reloaded.gold), 115, "spiritCompass +15 Gold persisted immediately via SpiritSave.write")

	# Verify new Milestone #026 UI_TEXT keys exist in both zh-Hans and en
	var required_keys := [
		"ui.shop_upgrade_stone_all_maxed",
		"ui.archetype_gale", "ui.archetype_water",
		"ui.preset_arch_fire", "ui.preset_arch_water", "ui.preset_arch_wind",
		"ui.preset_arch_stone", "ui.preset_arch_poison", "ui.preset_arch_balanced",
		"ui.return_camp", "ui.list_separator",
		"ui.astral_roots_cost_sub", "ui.astral_dust_confirm_title",
		"ui.astral_dust_confirm_body_fmt", "ui.astral_dust_confirm_btn",
		"ui.spiritual_roots_info_title", "ui.spiritual_roots_info_earn",
		"ui.spiritual_roots_info_row_fmt", "ui.alchemy_cost_fmt"
	]
	for k in required_keys:
		assert_true(SpiritContent.UI_TEXT.has(k), "UI_TEXT has key %s" % k)
		var entry: Dictionary = SpiritContent.UI_TEXT[k]
		assert_true(str(entry.get("zh-Hans", "")).length() > 0, "UI_TEXT[%s] has zh-Hans" % k)
		assert_true(str(entry.get("en", "")).length() > 0, "UI_TEXT[%s] has en" % k)
