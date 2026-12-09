extends GutTest

# ==============================================================================
# Milestone #017: Final Gameplay Integrity & Polish
# - §1: 25-Card Deck & Collection Invariants (Card Fusion, Seven-Day Journey, Shop Recycle)
# - §2: Special-Mode Enemy Sprites & Bilingual Labels
# - §3: Mathematically Verified Lethal Tactical Puzzles & Objective UI
# - §4: Combat & Relic / Hexagram Wiring (_is_defense_card, Awakened IDs, Pagoda 2/3, goldenAbacus, hex_dui)
# - §5: Progression Sources, Hero Skins, One-Handed Settings & Final i18n/Icon Cleanup
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)
const RAW_EMOJIS_FORBIDDEN: Array[String] = [
	"🕮", "💎", "🛡️", "🌱", "⚔️", "⚡", "🌀"
]

var _had_save := false
var _saved_text := ""

func before_all() -> void:
	_had_save = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save:
		_saved_text = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()

func after_all() -> void:
	Engine.time_scale = 1.0
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_saved_text)
	else:
		SpiritSave.reset()

func after_each() -> void:
	Engine.time_scale = 1.0
	await get_tree().process_frame
	await get_tree().process_frame

func _settle_frames(count: int = 2) -> void:
	for _i in range(count):
		await get_tree().process_frame

func _create_mounted_game(lang_code: String = "zh-Hans", unlocked_val: int = 25) -> SpiritGame:
	var g := SpiritGame.new()
	g.size = VIEWPORT_SIZE
	g.custom_minimum_size = VIEWPORT_SIZE
	add_child(g)
	g.profile = SpiritSave.defaults(g.content)
	g.profile.account = SpiritSave.new_account()
	g.profile.account.name = "灵界行者" if lang_code == "zh-Hans" else "Spirit Walker"
	g.profile.language = lang_code
	g.profile.unlocked = unlocked_val
	g.profile.difficulty = 0
	g.profile.gold = 600
	g.profile.spirit_jade = 120
	g.profile.spirit_dust = 200
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true, "rest_purify": true}
	g.lang = lang_code
	g.test_day_override = 20000
	g.test_seed_override = 12345
	return g

func _teardown_game(g: SpiritGame) -> void:
	if g != null and is_instance_valid(g):
		g.shutdown_for_exit()
		if g.get_parent() != null:
			g.get_parent().remove_child(g)
		g.free()

func _collect_labels(node: Node, out: Array[Label]) -> void:
	if node == null or not is_instance_valid(node): return
	if node is Label:
		out.append(node as Label)
	for c in node.get_children():
		_collect_labels(c, out)

func _collect_buttons(node: Node, out: Array[Button]) -> void:
	if node == null or not is_instance_valid(node): return
	if node is Button:
		out.append(node as Button)
	for c in node.get_children():
		_collect_buttons(c, out)

func _find_button_containing(root: Node, substr: String) -> Button:
	var btns: Array[Button] = []
	_collect_buttons(root, btns)
	for b in btns:
		if substr in b.text:
			return b
	return null

func _find_hand_idx(combat: SpiritCombat, card_id: String) -> int:
	for i in range(combat.state.hand.size()):
		if str(combat.state.hand[i].card_id) == card_id:
			return i
	return -1

func _find_stage_for_story_event(content: SpiritContent, event_id: String, difficulty: int = 0) -> int:
	var events: Array = SpiritContent.RANDOM_STORY_EVENTS
	for idx in range(1, content.encounters.size()):
		if idx % 5 == 4: continue
		if idx % 5 == 0: continue
		var ev: Dictionary = events[(idx * 7 + difficulty * 3) % events.size()]
		if str(ev.get("id", "")) == event_id:
			return idx
	return -1

# ==============================================================================
# §1. 25-Card Deck & Collection Invariants
# ==============================================================================

func test_card_fusion_cost_gating_no_recursion_canonical_element_and_backfill_order():
	var g := _create_mounted_game("en", 25)
	# Seed exact 25-card deck where deck[0] = "strike", deck[1] = "foxfire", and player owns
	# 2 copies of "foxfire" (1 in deck, 1 un-decked) — vacating idx2 before scanning collection
	# MUST select the extra owned "foxfire" rather than granting a free "strike".
	g.profile.deck = []
	g.profile.collection = {}
	g.profile.deck.append("strike")
	g.profile.deck.append("foxfire")
	for _i in range(23):
		g.profile.deck.append("ward")
	g.profile.collection["strike"] = 1
	g.profile.collection["foxfire"] = 2
	g.profile.collection["ward"] = 23
	g.profile.deck_presets["1"] = g.profile.deck.duplicate()
	g.profile.active_deck_preset = 1

	# 1. Insufficient funds blocks fusion without mutating state
	g.profile.gold = 30
	g.profile.spirit_dust = 10
	g.show_camp()
	await _settle_frames(2)
	g._camp_screen.show_card_fusion_modal()
	await _settle_frames(2)
	var modal: Node = g.overlay.get_node_or_null("CardFusionModal")
	assert_not_null(modal, "CardFusionModal opened")
	var cost_lbl: Label = modal.find_child("CardFusionCostLabel", true, false) as Label
	assert_not_null(cost_lbl, "CardFusionCostLabel displays cost")
	assert_true("60" in cost_lbl.text and "20" in cost_lbl.text, "CardFusionCostLabel shows 60 Gold and 20 Dust")

	var opt0: Button = modal.find_child("CardFusionOptBtn_0", true, false) as Button
	var opt1: Button = modal.find_child("CardFusionOptBtn_1", true, false) as Button
	var synth_btn: Button = modal.find_child("CardFusionSynthesizeBtn", true, false) as Button
	assert_not_null(opt0)
	assert_not_null(opt1)
	assert_not_null(synth_btn)
	opt0.pressed.emit()
	opt1.pressed.emit()
	await _settle_frames(1)
	synth_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.gold), 30, "Insufficient funds does not deduct Gold")
	assert_eq(int(g.profile.spirit_dust), 10, "Insufficient funds does not deduct Spirit Dust")
	assert_eq(g.profile.deck.size(), 25, "Deck stays 25 cards on blocked fusion")
	assert_true(g.profile.fused_cards.is_empty(), "No fused card created when funds insufficient")

	# 2. Affordable fusion deducts 60G / 20D, uses canonical element, vacates idx2 before scan
	g.profile.gold = 100
	g.profile.spirit_dust = 50
	synth_btn.pressed.emit()
	await _settle_frames(2)

	assert_eq(int(g.profile.gold), 40, "Fusion deducts 60 Gold (100 -> 40)")
	assert_eq(int(g.profile.spirit_dust), 30, "Fusion deducts 20 Spirit Dust (50 -> 30)")
	assert_eq(g.profile.deck.size(), 25, "Deck preserves exact 25-card invariant after fusion")
	var fused_id := "fused_strike_foxfire"
	assert_true(g.profile.fused_cards.has(fused_id), "Fused card registered in profile.fused_cards")
	var fused_def: Dictionary = g.content.card(fused_id)
	assert_false(fused_def.is_empty(), "Fused card registered in content catalog")
	assert_eq(str(fused_def.get("element", "")), "stone", "Fused card uses canonical primary element from c1 (not composite)")
	assert_false(str(fused_def.get("element", "")).contains("_"), "Fused card element has no underscore composite")
	assert_eq(int(g.profile.collection.get("strike", -1)), 0, "Consumed c1 decremented in collection")
	assert_eq(int(g.profile.collection.get("foxfire", -1)), 1, "Consumed c2 decremented in collection (2 -> 1)")
	assert_eq(int(g.profile.collection.get(fused_id, 0)), 1, "Fused card incremented in collection")
	assert_eq(str(g.profile.deck[0]), fused_id, "idx1 replaced with fused card")
	assert_eq(str(g.profile.deck[1]), "foxfire", "idx2 backfilled with extra un-decked copy of c2 (foxfire) rather than granting free strike")
	assert_eq(g.profile.deck_presets["1"], g.profile.deck, "Active deck preset synced after fusion")

	# Verify collection invariant: deck.count(cid) <= collection[cid] for all cards
	for cid in g.profile.deck:
		var cid_s: String = str(cid)
		assert_true(g.profile.deck.count(cid_s) <= int(g.profile.collection.get(cid_s, 0)),
			"Deck copy count <= collection ownership for %s" % cid_s)

	# 3. No recursive fusion: fused_* card skipped in modal
	g._camp_screen.show_card_fusion_modal()
	await _settle_frames(2)
	var modal2: Node = g.overlay.get_node_or_null("CardFusionModal")
	assert_not_null(modal2)
	assert_null(modal2.find_child("CardFusionOptBtn_0", true, false), "Fused card at index 0 is skipped (no recursive fusion)")
	assert_not_null(modal2.find_child("CardFusionOptBtn_1", true, false), "Non-fused card at index 1 is selectable")

	# 4. Fewer than 2 non-fused cards shows ui.card_fusion_no_eligible
	var only_one_deck: Array = [fused_id, fused_id, fused_id, "foxfire"]
	g.profile.deck = only_one_deck
	g._camp_screen.show_card_fusion_modal()
	await _settle_frames(2)
	var modal3: Node = g.overlay.get_node_or_null("CardFusionModal")
	assert_not_null(modal3)
	var lbls: Array[Label] = []
	_collect_labels(modal3, lbls)
	var saw_no_elig := false
	for l in lbls:
		if l.text == g.t("ui.card_fusion_no_eligible"):
			saw_no_elig = true
	assert_true(saw_no_elig, "CardFusionModal displays ui.card_fusion_no_eligible when < 2 non-fused cards exist")

	_teardown_game(g)

func test_seven_day_journey_preserves_25_card_invariant_and_no_double_collection():
	var g := _create_mounted_game("zh-Hans", 10)
	var task1: Dictionary = g.content.seven_day_journey_day(1)
	var reward_cid: String = str(task1.get("reward_card", ""))
	assert_false(reward_cid.is_empty(), "Day 1 task has a reward_card")

	g.show_camp()
	await _settle_frames(2)
	var before_coll: int = int(g.profile.collection.get(reward_cid, 0))
	assert_eq(g.profile.deck.size(), 25, "Deck starts at 25 cards")

	g._camp_screen._claim_seven_day_reward(1, task1)
	await _settle_frames(1)

	assert_eq(g.profile.deck.size(), 25, "Seven-day reward keeps deck at exactly 25 cards")
	assert_eq(int(g.profile.collection.get(reward_cid, 0)), before_coll + 1, "Reward card added to collection exactly once (no double count)")
	assert_true(g.profile.deck.has(reward_cid), "Reward card smart-swapped into deck")
	assert_eq(g.profile.deck_presets[str(g.profile.active_deck_preset)], g.profile.deck, "Active deck preset synced")
	assert_not_null(g.root.find_child("HeroSpotlightPanel", true, false), "Claiming seven-day reward stays on Camp screen without navigating away")

	_teardown_game(g)

func test_shop_recycle_backfills_from_collection_without_phantom_strikes():
	var g := _create_mounted_game("en", 25)
	# Setup 25-card deck with 1 copy of moonfang (only 1 owned) and 1 un-decked copy of foxfire
	g.profile.deck = []
	g.profile.collection = {}
	g.profile.deck.append("moonfang")
	for _i in range(24):
		g.profile.deck.append("ward")
	g.profile.collection["moonfang"] = 1
	g.profile.collection["ward"] = 24
	g.profile.collection["foxfire"] = 1
	g.profile.collection["strike"] = 0
	g.profile.deck_presets["1"] = g.profile.deck.duplicate()
	g.profile.active_deck_preset = 1
	g.shop_tab = "exchange"

	g.show_shop()
	await _settle_frames(2)
	var recycle_btn: Button = g.root.find_child("RecycleBtn_moonfang", true, false) as Button
	assert_not_null(recycle_btn, "RecycleBtn_moonfang exists in Exchange tab")
	recycle_btn.pressed.emit()
	await _settle_frames(2)
	var confirm_modal: Node = g.overlay.find_child("ShopConfirmRecycle", true, false)
	assert_not_null(confirm_modal, "ShopConfirmRecycle modal opens")
	var ok_btn: Button = confirm_modal.find_child("ShopConfirmRecycleConfirmBtn", true, false) as Button
	assert_not_null(ok_btn, "ShopConfirmRecycleConfirmBtn exists")
	ok_btn.pressed.emit()
	await _settle_frames(2)

	assert_eq(g.profile.deck.size(), 25, "Deck remains 25 cards after recycle")
	assert_eq(int(g.profile.collection.get("moonfang", 0)), 0, "moonfang decremented to 0")
	assert_eq(str(g.profile.deck[0]), "foxfire", "Recycled slot backfilled from un-decked owned foxfire")
	assert_eq(int(g.profile.collection.get("strike", 0)), 0, "No phantom strike granted when owned un-decked card exists")
	assert_eq(g.profile.deck_presets["1"], g.profile.deck, "Active deck preset synced after recycle")

	# Case 2: Recycle when NO un-decked cards exist -> grants 1 owned strike so deck.count <= collection
	var recycle_btn2: Button = g.root.find_child("RecycleBtn_foxfire", true, false) as Button
	assert_not_null(recycle_btn2, "RecycleBtn_foxfire exists")
	recycle_btn2.pressed.emit()
	await _settle_frames(2)
	var confirm_modal2: Node = g.overlay.find_child("ShopConfirmRecycle", true, false)
	var ok_btn2: Button = confirm_modal2.find_child("ShopConfirmRecycleConfirmBtn", true, false) as Button
	ok_btn2.pressed.emit()
	await _settle_frames(2)

	assert_eq(g.profile.deck.size(), 25, "Deck stays 25 cards when total owned drops below 25")
	assert_eq(str(g.profile.deck[0]), "strike", "Fallback strike inserted when no un-decked card available")
	assert_eq(int(g.profile.collection.get("strike", 0)), 1, "Fallback strike granted as owned in collection (zero phantom copy)")

	_teardown_game(g)

# ==============================================================================
# §2. Special-Mode Sprites & Localization
# ==============================================================================

func test_special_mode_sprites_and_bilingual_encounters():
	var g := _create_mounted_game("en", 25)
	var c := g.content

	# Daily Trial
	var dt_enc: Dictionary = c.daily_trial_encounter(1)
	assert_false(str(dt_enc.get("art_key", "")).is_empty(), "daily_trial_encounter sets explicit art_key")
	var dt_combat := SpiritCombat.new(c)
	dt_combat.create(1, dt_enc, Array(c.raw.startingDeck), 60)
	var dt_key: String = g._art_key_for_enemy(dt_combat.state.enemies[0])
	assert_eq(dt_key, "m_s001", "daily_trial_encounter resolves to monster sprite m_s001")
	assert_not_null(g._get_character_texture(dt_key))

	# Weekly Challenge
	var wc_enc: Dictionary = c.weekly_challenge_encounter(2)
	assert_false(str(wc_enc.get("art_key", "")).is_empty(), "weekly_challenge_encounter sets explicit art_key")
	var wc_combat := SpiritCombat.new(c)
	wc_combat.create(2, wc_enc, Array(c.raw.startingDeck), 60)
	var wc_key: String = g._art_key_for_enemy(wc_combat.state.enemies[0])
	assert_eq(wc_key, "m_s002", "weekly_challenge_encounter resolves to monster sprite m_s002")

	# Lethal Puzzle
	var lp_enc: Dictionary = c.lethal_puzzle_encounter(c.lethal_puzzle("puzzle_01"))
	assert_eq(str(lp_enc.get("art_key", "")), "m_s003", "lethal_puzzle_encounter sets basename art_key m_s003")
	var lp_combat := SpiritCombat.new(c)
	lp_combat.create(3, lp_enc, Array(c.raw.startingDeck), 60)
	assert_eq(g._art_key_for_enemy(lp_combat.state.enemies[0]), "m_s003", "lethal_puzzle resolves without .png suffix")

	# Endless Abyss
	var ab_enc: Dictionary = c.abyss_encounter(3)
	assert_eq(str(ab_enc.get("name_en", "")), "Abyss Guardian · Floor 3", "abyss_encounter includes localized English name_en")
	assert_eq(str(ab_enc.get("art_key", "")), "m_s003", "abyss_encounter resolves monster sprite from ENEMIES")
	var ab_combat := SpiritCombat.new(c)
	ab_combat.create(4, ab_enc, Array(c.raw.startingDeck), 60)
	assert_eq(g._art_key_for_enemy(ab_combat.state.enemies[0]), "m_s003", "abyss enemy resolves to m_s003, not sentinel-v1.jpg")

	# Ghost Arena
	for hero_pair in [["fox_spirit", "hero_fox_spirit"], ["stone_sentinel", "hero_stone_sentinel"], ["shadow_stalker", "hero_shadow_stalker"], ["miasma_witch", "hero_miasma_witch"]]:
		var gh_enc: Dictionary = c.ghost_arena_encounter("Rival", str(hero_pair[0]), "abyss", 10)
		assert_eq(str(gh_enc.get("art_key", "")), str(hero_pair[0]), "ghost_arena_encounter sets art_key to ghost_char_id")
		var gh_combat := SpiritCombat.new(c)
		gh_combat.create(5, gh_enc, Array(c.raw.startingDeck), 60)
		var gh_key: String = g._art_key_for_enemy(gh_combat.state.enemies[0])
		assert_eq(gh_key, str(hero_pair[1]), "Ghost opponent %s resolves to hero portrait %s" % [hero_pair[0], hero_pair[1]])

	# Legacy sentinel-v1.jpg normalization
	assert_eq(g._art_key_for_enemy({"art_key": "sentinel-v1.jpg"}), "sentinel", "Legacy sentinel-v1.jpg normalizes to sentinel")

	# Pagoda EN affix tags
	assert_true("[Thorns]" in str(c.pagoda_encounter(4).get("name_en", "")), "Pagoda affix 0 has [Thorns] EN tag")
	assert_true("[Enrage]" in str(c.pagoda_encounter(1).get("name_en", "")), "Pagoda affix 1 has [Enrage] EN tag")
	assert_true("[Aegis]" in str(c.pagoda_encounter(2).get("name_en", "")), "Pagoda affix 2 has [Aegis] EN tag")
	assert_true("[Venom]" in str(c.pagoda_encounter(3).get("name_en", "")), "Pagoda affix 3 has [Venom] EN tag")

	_teardown_game(g)

# ==============================================================================
# §3. Mathematically Verified Lethal Tactical Puzzles & Objective UI
# ==============================================================================

func _start_puzzle_combat(c: SpiritContent, pid: String) -> SpiritCombat:
	var p: Dictionary = c.lethal_puzzle(pid)
	var enc: Dictionary = c.lethal_puzzle_encounter(p)
	var combat := SpiritCombat.new(c)
	combat.create(42, enc, p.deck, int(p.get("player_hp", 30)), {}, [], {}, {"is_puzzle": true, "puzzle_id": pid}, [], {})
	combat.state.energy = int(p.get("energy", 3))
	return combat

func test_lethal_puzzle_01_solution_and_decoys():
	var c := SpiritContent.new()
	# Winning line: blaze_tempest -> samadhiFire = exact Turn-1 lethal
	var win_c := _start_puzzle_combat(c, "puzzle_01")
	assert_eq(int(win_c.state.enemies[0].health), 18, "puzzle_01 enemy starts at 18 HP")
	assert_eq(int(win_c.state.enemies[0].shield), 8, "puzzle_01 enemy starts with 8 Shield")
	assert_true(win_c.play(_find_hand_idx(win_c, "blaze_tempest"), 0), "Play blaze_tempest first")
	assert_eq(int(win_c.state.energy), 2, "blaze_tempest refunds +1 energy (3 - 2 + 1 = 2)")
	assert_true(win_c.play(_find_hand_idx(win_c, "samadhiFire"), 0), "Play samadhiFire second")
	assert_eq(str(win_c.state.phase), "won", "puzzle_01 winning sequence achieves exact Turn-1 lethal")

	# Decoy 1: samadhiFire first fails (0 burn -> no burst, 1 energy left)
	var dec1 := _start_puzzle_combat(c, "puzzle_01")
	assert_true(dec1.play(_find_hand_idx(dec1, "samadhiFire"), 0))
	assert_true(dec1.play(_find_hand_idx(dec1, "cinder_slash"), 0))
	assert_eq(str(dec1.state.phase), "player", "Decoy samadhiFire -> cinder_slash does not kill enemy")
	dec1.end_turn()
	assert_eq(str(dec1.state.phase), "lost", "Decoy 1 loses when enemy swings for 20 lethal (Burn tick must NOT override lost)")

	# Decoy 2: cinder_slash -> blaze_tempest fails
	var dec2 := _start_puzzle_combat(c, "puzzle_01")
	assert_true(dec2.play(_find_hand_idx(dec2, "cinder_slash"), 0))
	assert_true(dec2.play(_find_hand_idx(dec2, "blaze_tempest"), 0))
	assert_eq(str(dec2.state.phase), "player", "Decoy cinder_slash -> blaze_tempest leaves enemy alive")
	dec2.end_turn()
	assert_eq(str(dec2.state.phase), "lost", "Decoy 2 loses on enemy counterattack")

func test_lethal_puzzle_02_solution_and_decoy():
	var c := SpiritContent.new()
	# Winning line: venom_fang -> catalyst -> strike -> end_turn = exact lethal via 16 Poison
	var win_c := _start_puzzle_combat(c, "puzzle_02")
	assert_eq(int(win_c.state.enemies[0].health), 28, "puzzle_02 enemy starts at 28 HP")
	assert_eq(int(win_c.state.enemies[0].poison), 4, "puzzle_02 enemy starts with 4 Poison")
	assert_true(win_c.play(_find_hand_idx(win_c, "venom_fang"), 0))
	assert_true(win_c.play(_find_hand_idx(win_c, "catalyst"), 0))
	assert_eq(int(win_c.state.enemies[0].poison), 16, "venom_fang before catalyst stacks to 16 Poison")
	assert_true(win_c.play(_find_hand_idx(win_c, "strike"), 0))
	win_c.end_turn()
	assert_eq(str(win_c.state.phase), "won", "puzzle_02 winning sequence achieves exact lethal via Poison tick while player survives at 7 HP")

	# Decoy: catalyst BEFORE venom_fang yields 14 Poison -> enemy survives at 2 HP
	var dec := _start_puzzle_combat(c, "puzzle_02")
	assert_true(dec.play(_find_hand_idx(dec, "catalyst"), 0))
	assert_true(dec.play(_find_hand_idx(dec, "venom_fang"), 0))
	assert_eq(int(dec.state.enemies[0].poison), 14, "catalyst before venom_fang yields only 14 Poison")
	assert_true(dec.play(_find_hand_idx(dec, "strike"), 0))
	dec.end_turn()
	assert_ne(str(dec.state.phase), "won", "puzzle_02 decoy leaves enemy alive at 2 HP")
	assert_eq(int(dec.state.enemies[0].health), 2, "Enemy survives with exactly 2 HP on wrong ordering")

func test_lethal_puzzle_03_solution_and_decoys():
	var c := SpiritContent.new()
	# Winning line: ironHide -> bastionForm -> shieldSlam = exact 28 dmg Turn-1 lethal
	var win_c := _start_puzzle_combat(c, "puzzle_03")
	assert_eq(int(win_c.state.enemies[0].health), 28, "puzzle_03 enemy starts at 28 HP")
	assert_true(win_c.play(_find_hand_idx(win_c, "ironHide"), 0))
	assert_true(win_c.play(_find_hand_idx(win_c, "bastionForm"), 0))
	assert_eq(int(win_c.state.player.shield), 20, "ironHide + bastionForm + Fortify = 20 Shield")
	assert_true(win_c.play(_find_hand_idx(win_c, "shieldSlam"), 0))
	assert_eq(str(win_c.state.phase), "won", "puzzle_03 winning sequence deals exact 28 Turn-1 lethal")

	# Decoy 1: ward -> bastionForm -> shieldSlam leaves enemy at 1 HP
	var dec1 := _start_puzzle_combat(c, "puzzle_03")
	assert_true(dec1.play(_find_hand_idx(dec1, "ward"), 0))
	assert_true(dec1.play(_find_hand_idx(dec1, "bastionForm"), 0))
	assert_true(dec1.play(_find_hand_idx(dec1, "shieldSlam"), 0))
	assert_eq(str(dec1.state.phase), "player", "ward -> bastionForm -> shieldSlam is 1 dmg short")
	assert_eq(int(dec1.state.enemies[0].health), 1, "Enemy survives with exactly 1 HP")

	# Decoy 2: early shieldSlam fails
	var dec2 := _start_puzzle_combat(c, "puzzle_03")
	assert_true(dec2.play(_find_hand_idx(dec2, "shieldSlam"), 0))
	assert_eq(int(dec2.state.enemies[0].health), 23, "Early shieldSlam deals only 5 dmg (4 base + 1 min slam)")

func test_lethal_puzzle_objective_ui_in_challenges_and_battle():
	var g := _create_mounted_game("en", 25)
	g.show_challenges()
	await _settle_frames(2)
	var desc1: Label = g.root.find_child("PuzzleDesc_puzzle_01", true, false) as Label
	assert_not_null(desc1, "Puzzle description label rendered in Challenges screen")
	assert_true("18 HP" in desc1.text and "8 Shield" in desc1.text, "Puzzle 1 description matches updated spec")

	g.begin_lethal_puzzle_battle("puzzle_01")
	await _settle_frames(2)
	assert_eq(str(g.active_modifier.get("name_en", "")), "Riddle I · Raging Flames", "Battle active_modifier carries puzzle title")
	assert_true("18 HP" in str(g.active_modifier.get("detail_en", "")), "Battle active_modifier carries puzzle objective detail")

	_teardown_game(g)

# ==============================================================================
# §4. Combat & Relic / Hexagram Wiring
# ==============================================================================

func test_is_defense_card_gates_ten_thousand_swords():
	var c := SpiritContent.new()
	var combat := SpiritCombat.new(c)
	var enc := {"name": "Dummy", "health": 100, "damage": 0, "chapter": 1, "level": 1, "adds": 0, "mechanics": {}}
	combat.create(101, enc, ["ward", "ironHide", "bastionForm", "strike", "cinderHex"], 60, {}, [], {}, {}, [], {"pagoda_soul_pacts": ["ten_thousand_swords"]})

	assert_true(combat._is_defense_card(c.card("ward")), "ward is a defense card")
	assert_true(combat._is_defense_card(c.card("ironHide")), "ironHide is a defense card")
	assert_true(combat._is_defense_card(c.card("bastionForm")), "bastionForm is a defense card")
	assert_false(combat._is_defense_card(c.card("strike")), "strike is NOT a defense card")
	assert_false(combat._is_defense_card(c.card("cinderHex")), "cinderHex is NOT a defense card")

	# Without playing defense, strike damage is doubled by ten_thousand_swords (6 * 2 = 12)
	combat.state.hand = [{"card_id": "strike"}, {"card_id": "ward"}, {"card_id": "strike"}]
	combat.state.energy = 5
	combat.play(0, 0)
	assert_eq(int(combat.state.enemies[0].health), 88, "ten_thousand_swords doubles strike to 12 dmg before defense played")
	assert_false(bool(combat.state.defense_played_this_turn), "defense_played_this_turn still false after strike")

	# Playing ward toggles defense_played_this_turn = true, disabling doubling on subsequent strike (6 dmg)
	combat.play(0, 0) # ward
	assert_true(bool(combat.state.defense_played_this_turn), "Playing ward sets defense_played_this_turn = true")
	combat.play(0, 0) # second strike
	assert_eq(int(combat.state.enemies[0].health), 82, "After ward played, strike deals normal 6 dmg (88 -> 82)")

func test_awakened_canonical_camel_case_capstones():
	var c := SpiritContent.new()
	assert_true(SpiritContent.AWAKENED_CARDS.has("spiritSurge"), "AWAKENED_CARDS keyed by canonical spiritSurge")
	assert_true(SpiritContent.AWAKENED_CARDS.has("samadhiFire"), "AWAKENED_CARDS keyed by canonical samadhiFire")
	assert_true(SpiritContent.AWAKENED_CARDS.has("shieldSlam"), "AWAKENED_CARDS keyed by canonical shieldSlam")

	var enc := {"name": "Boss", "health": 100, "damage": 0, "chapter": 1, "level": 1, "adds": 1, "mechanics": {}}
	var combat := SpiritCombat.new(c)
	combat.create(202, enc, ["spiritSurge", "samadhiFire", "shieldSlam"], 60, {}, [], {}, {}, [], {"awakened_cards": ["spiritSurge", "samadhiFire", "shieldSlam"]})

	# 1. Awakened spiritSurge grants +1 energy & +1 focus
	combat.state.hand = [{"card_id": "spiritSurge"}]
	combat.state.energy = 3
	combat.play(0, 0)
	assert_eq(int(combat.state.energy), 3, "Awakened spiritSurge costs 1 and refunds +1 energy (3 - 1 + 1 = 3)")
	assert_eq(int(combat.state.player.focus), 1, "Awakened spiritSurge grants +1 Focus")

	# 2. Awakened samadhiFire applies +3 Burn to ALL living enemies
	combat.state.spirit_surge_active = false
	combat.state.player.focus = 0
	combat.state.hand = [{"card_id": "samadhiFire"}]
	combat.state.energy = 3
	combat.play(0, 0)
	assert_true(int(combat.state.enemies[0].burn) >= 3, "Awakened samadhiFire applies +3 Burn to primary target")
	assert_eq(int(combat.state.enemies[1].burn), 3, "Awakened samadhiFire applies +3 AoE Burn to add")

	# 3. Awakened shieldSlam deals 1.5x shield damage and stuns target
	combat.state.enemies[0].health = 100
	combat.state.enemies[0].stun = 0
	combat.state.player.shield = 20
	combat.state.last_element = ""
	combat.state.hand = [{"card_id": "shieldSlam"}]
	combat.state.energy = 3
	combat.play(0, 0)
	# 4 base dmg + 30 (20 * 1.5) slam dmg = 34 total dmg
	assert_eq(int(combat.state.enemies[0].health), 66, "Awakened shieldSlam deals 4 + 30 (1.5x shield) = 34 damage")
	assert_eq(int(combat.state.enemies[0].stun), 1, "Awakened shieldSlam stuns target for 1 turn")

func test_pagoda_floor_2_shield_and_floor_3_poison_on_hit_and_cleanse():
	var c := SpiritContent.new()
	# Floor 2: shield_per_turn
	var p2_enc: Dictionary = c.pagoda_encounter(2)
	assert_true(int(p2_enc.mechanics.get("shield_per_turn", 0)) >= 8, "Pagoda Floor 2 sets shield_per_turn")
	var c2 := SpiritCombat.new(c)
	c2.create(301, p2_enc, Array(c.raw.startingDeck), 60)
	assert_eq(int(c2.state.enemies[0].shield), int(p2_enc.mechanics.shield_per_turn), "Pagoda Floor 2 enemy spawns with starting shield")

	# Floor 3: poison_on_hit from Turn 1 + player poison ticks + cleanse clears it
	var p3_enc: Dictionary = c.pagoda_encounter(3)
	assert_eq(int(p3_enc.mechanics.get("poison_on_hit", 0)), 2, "Pagoda Floor 3 sets poison_on_hit = 2")
	var c3 := SpiritCombat.new(c)
	c3.create(302, p3_enc, Array(c.raw.startingDeck), 60)
	c3.state.enemies[0].intent = {"kind": "attack", "amount": 5}
	var hp_before: int = int(c3.state.player.health)
	c3.end_turn()
	# Enemy deals 5 attack dmg + inflicts 2 poison -> end_turn ticks 2 poison dmg -> poison decays to 1
	assert_eq(int(c3.state.player.health), hp_before - 5 - 2, "Pagoda Floor 3 inflicts poison_on_hit on Turn 1 and ticks player poison")
	assert_eq(int(c3.state.player.poison), 1, "Player poison decays by 1 after ticking (2 -> 1)")

	# Cleanse via alchemy pill clears player poison
	c3.state.player.poison = 4
	assert_true(c3.use_alchemy_pill("nine_turn_pill"))
	assert_eq(int(c3.state.player.poison), 0, "nine_turn_pill cleanse clears player poison")

	# Cleanse via cleanse rune clears player poison
	c3.state.player.poison = 3
	c3.state.runes = {"strike": "cleanse"}
	c3.state.hand = [{"card_id": "strike"}]
	c3.state.energy = 3
	c3.play(0, 0)
	assert_eq(int(c3.state.player.poison), 0, "cleanse rune clears player poison")

func test_golden_abacus_and_hex_dui_wiring():
	var g := _create_mounted_game("en", 25)
	# goldenAbacus discounts upgrade_stone (140 -> 105) and upgrade_two (40 -> 30)
	assert_eq(g._card_upgrade_gold_cost(140), 140, "Without goldenAbacus, upgrade cost is 140")
	g.profile.relics.append("goldenAbacus")
	assert_eq(g._card_upgrade_gold_cost(140), 105, "With goldenAbacus, 140 -> 105 Gold (-25%)")
	assert_eq(g._card_upgrade_gold_cost(40), 30, "With goldenAbacus, 40 -> 30 Gold (-25%)")

	# Verify rendered shop specialty upgrade_stone button reflects discounted 105 cost
	g.shop_tab = "curated"
	g.show_shop()
	await _settle_frames(2)
	var upg_btn: Button = g.root.find_child("ShopItemBuyBtn_upgrade_stone", true, false) as Button
	assert_not_null(upg_btn, "ShopItemBuyBtn_upgrade_stone exists")
	var shop_lbls: Array[Label] = []
	_collect_labels(upg_btn, shop_lbls)
	var saw_105 := false
	for l in shop_lbls:
		if "105" in l.text:
			saw_105 = true
	assert_true(saw_105, "ShopItemBuyBtn_upgrade_stone renders discounted 105 Gold with goldenAbacus")

	# Verify upgrade_two story event button renders discounted 30 Gold
	var laojun_stage := _find_stage_for_story_event(g.content, "immortal_laojun", 0)
	assert_true(laojun_stage >= 0, "Found immortal_laojun event stage")
	g.profile.unlocked = 0
	g.profile.claimed_stage_events = []
	g.show_event(laojun_stage, "event")
	await _settle_frames(2)
	var upg_two_btn := _find_button_containing(g.root, "Crucible Smelt")
	assert_not_null(upg_two_btn, "upgrade_two story event button rendered")
	assert_true("30" in upg_two_btn.text and not ("40" in upg_two_btn.text), "upgrade_two button shows discounted 30 Gold instead of 40")

	# hex_dui (+20% Gold & Spirit Dust battle spoils)
	assert_eq(g._apply_hex_dui_spoils(100), 100, "Without hex_dui, spoils unchanged")
	g.profile.active_hexagram = "hex_dui"
	assert_eq(g._apply_hex_dui_spoils(100), 120, "With hex_dui, 100 -> 120 (+20%)")
	assert_eq(g._apply_hex_dui_spoils(15), 18, "With hex_dui, reward skip dust 15 -> 18")

	# Verify campaign reward applies hex_dui to gold + inscription dust, and reward skip button shows 18
	g.current_stage = 0
	g.active_modifier = {}
	g.profile.win_streak = 0
	g.profile.equipment_slots = {"weapon": "emberBlade"}
	g.profile.equipment_inscriptions = {"emberBlade": [{"id": "inscr_dust", "val": 10}]}
	var base_rew: int = int(g.content.encounters[0].reward)
	var dust_before: int = int(g.profile.spirit_dust)
	g._rewards_screen._grant_stage_rewards()
	assert_eq(int(g.pending_rewards.get("gold", 0)), int(round(float(base_rew) * 1.2)), "Campaign gold boosted +20% by hex_dui")
	assert_eq(int(g.profile.spirit_dust), dust_before + 12, "Campaign inscription dust boosted +20% by hex_dui (10 -> 12)")
	g._rewards_screen.show_reward_details()
	await _settle_frames(2)
	var skip_btn: Button = g.root.find_child("RewardSkipBtn", true, false) as Button
	assert_not_null(skip_btn, "RewardSkipBtn rendered")
	assert_true("18" in skip_btn.text, "RewardSkipBtn displays boosted 18 Spirit Dust with hex_dui")

	_teardown_game(g)

# ==============================================================================
# §5. Progression Sources, Hero Skins, One-Handed Settings & i18n/Icon Cleanup
# ==============================================================================

func test_progression_sources_astral_sparks_and_spiritual_root_points():
	var g := _create_mounted_game("zh-Hans", 25)
	g.profile.astral_sparks = 0

	# Regular Campaign Boss (stage 4, chapter 1 boss) -> +1 Astral Spark
	g.current_stage = 4
	g.active_modifier = {}
	g._rewards_screen._grant_stage_rewards()
	assert_eq(int(g.profile.astral_sparks), 1, "Regular Campaign Boss grants +1 Astral Spark")

	# Great Boss (stage 49, chapter 10 great boss) -> +2 Astral Sparks
	g.current_stage = 49
	g.active_modifier = {}
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(10, g.content.encounters[49], g.profile.deck, 60)
	g._rewards_screen._grant_stage_rewards()
	assert_eq(int(g.profile.astral_sparks), 3, "Great Boss grants +2 Astral Sparks (1 -> 3)")

	# Abyss Floor 5 -> +1 Astral Spark
	g.in_abyss = true
	g.profile.abyss_floor = 5
	g._rewards_screen._grant_stage_rewards()
	assert_eq(int(g.profile.astral_sparks), 4, "Abyss Floor 5 grants +1 Astral Spark (3 -> 4)")

	# Pagoda Floor 5 -> +1 Astral Spark
	g.in_sandbox = true
	g.active_modifier = {"is_pagoda": true, "pagoda_floor": 5}
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(9, g.content.pagoda_encounter(5), g.profile.deck, 60)
	g.combat.state.phase = "won"
	await g._battle_screen._advance_to_reward()
	assert_eq(int(g.profile.astral_sparks), 5, "Pagoda Floor 5 grants +1 Astral Spark (4 -> 5)")

	# Realm Breakthrough -> +2 spiritual_root_points
	g.profile.cultivation_realm = 0
	g.profile.spiritual_root_points = 3
	assert_true(SpiritSave.advance_cultivation_realm(g.profile))
	assert_eq(int(g.profile.spiritual_root_points), 5, "Realm breakthrough grants +2 spiritual_root_points (3 -> 5)")

	# Samsara -> +3 spiritual_root_points
	g.profile.unlocked = 250
	g.profile.difficulty = 5
	g.profile.samsara_count = 0
	g.enter_samsara()
	assert_eq(int(g.profile.spiritual_root_points), 8, "Samsara reincarnation grants +3 spiritual_root_points (5 -> 8)")

	_teardown_game(g)

func test_hero_skins_render_across_battle_camp_and_map():
	var g := _create_mounted_game("en", 25)
	# Default skin returns exact Color.WHITE (preserves Pixel-Diff baselines)
	assert_eq(g._active_hero_skin_tint("fox_spirit"), Color.WHITE, "Default skin returns Color.WHITE")

	# Alternate skin for Fox Spirit (rig branch)
	g.profile.hero_class = "fox_spirit"
	g.profile.hero_skins["fox_spirit"] = "nether_flame"
	var fox_tint: Color = g._active_hero_skin_tint("fox_spirit")
	assert_ne(fox_tint, Color.WHITE, "Equipped alternate fox skin produces non-white tint")

	g.show_camp()
	await _settle_frames(2)
	var camp_portrait: TextureRect = g.root.find_child("HeroSpotlightPortrait", true, false) as TextureRect
	assert_not_null(camp_portrait)
	assert_eq(camp_portrait.modulate, fox_tint, "Camp HeroSpotlightPortrait applies equipped skin tint")

	g.show_map()
	await _settle_frames(2)
	assert_not_null(g.traveler)
	assert_eq(g.traveler.modulate, fox_tint, "Map traveler applies equipped skin tint")

	g.begin_battle(0)
	await _settle_frames(2)
	var fox_body: Sprite2D = g.root.find_child("PlayerSprite", true, false) as Sprite2D
	var fox_tail: Sprite2D = g.root.find_child("PlayerTail", true, false) as Sprite2D
	assert_not_null(fox_body)
	assert_eq(fox_body.modulate, fox_tint, "Battle fox body applies skin tint")
	if fox_tail != null:
		assert_eq(fox_tail.modulate, fox_tint, "Battle fox tail applies skin tint")

	# Non-fox hero (else branch)
	g.profile.hero_class = "stone_sentinel"
	g.profile.hero_skins["stone_sentinel"] = "golden_radiance"
	var stone_tint: Color = g._active_hero_skin_tint("stone_sentinel")
	assert_ne(stone_tint, Color.WHITE, "Alternate stone_sentinel skin produces non-white tint")
	g.begin_battle(0)
	await _settle_frames(2)
	var stone_body: Sprite2D = g.root.find_child("PlayerSprite", true, false) as Sprite2D
	assert_not_null(stone_body)
	assert_eq(stone_body.modulate, stone_tint, "Battle non-fox hero sprite applies skin tint")

	# Map chapter transition preserves alpha == 0.0 for fade-in tween while applying skin tint
	g._map_screen.show_chapter_transition(0, 1, func(): pass)
	var trans_layer: Node = g.root.find_child("ChapterTransitionLayer", true, false)
	if trans_layer != null:
		var found_trans_spr := false
		for ch in trans_layer.get_children():
			if ch is Sprite2D:
				var spr2: Sprite2D = ch as Sprite2D
				found_trans_spr = true
				assert_almost_eq(spr2.modulate.r, stone_tint.r * 1.3, 0.02, "Chapter transition sprite preserves skin tint R")
				assert_almost_eq(spr2.modulate.a, 0.0, 0.05, "Chapter transition sprite starts at alpha 0.0 for fade-in tween")
				break
		assert_true(found_trans_spr, "Chapter transition creates traveler Sprite2D")
		var skip_btn: Button = trans_layer.find_child("ChapterTransitionSkipBtn", true, false) as Button
		assert_not_null(skip_btn, "ChapterTransitionSkipBtn exists on chapter transition layer")
		skip_btn.pressed.emit()
		await _settle_frames(1)

	_teardown_game(g)

func test_one_handed_settings_ui_keys_and_zero_raw_emojis():
	var g := _create_mounted_game("en", 25)
	g.show_map()
	await _settle_frames(2)
	g._close_settings()
	g.show_settings()
	await _settle_frames(2)

	var btn_off: Button = g.overlay.find_child("OneHandedBtn_off", true, false) as Button
	var btn_left: Button = g.overlay.find_child("OneHandedBtn_left", true, false) as Button
	var btn_right: Button = g.overlay.find_child("OneHandedBtn_right", true, false) as Button
	assert_not_null(btn_off, "OneHandedBtn_off exists in Settings")
	assert_not_null(btn_left, "OneHandedBtn_left exists in Settings")
	assert_not_null(btn_right, "OneHandedBtn_right exists in Settings")
	assert_true(btn_left.custom_minimum_size.y >= 44.0, "OneHandedBtn_left meets 44pt HIG target")

	btn_left.pressed.emit()
	await _settle_frames(2)
	assert_eq(str(g.profile.get("one_handed_mode", "")), "left", "Clicking OneHandedBtn_left persists 'left'")

	var btn_right2: Button = g.overlay.find_child("OneHandedBtn_right", true, false) as Button
	assert_not_null(btn_right2)
	btn_right2.pressed.emit()
	await _settle_frames(2)
	assert_eq(str(g.profile.get("one_handed_mode", "")), "right", "Clicking OneHandedBtn_right persists 'right'")

	# All new/migrated UI_TEXT keys exist in both zh-Hans and en
	var required_keys := [
		"branch.flow_name", "branch.surge_name",
		"ui.card_capstone_badge", "ui.card_resonance_badge",
		"ui.fps_eco", "ui.fps_std", "ui.fps_max",
		"ui.card_fusion_cost_fmt", "ui.card_fusion_need_cost", "ui.card_fusion_no_eligible",
		"ui.settings_one_handed", "ui.settings_one_handed_desc",
		"ui.one_handed_off", "ui.one_handed_left", "ui.one_handed_right",
		"ui.astral_spark_earned_toast", "ui.spiritual_root_point_earned_toast"
	]
	for k in required_keys:
		var entry: Dictionary = SpiritContent.UI_TEXT.get(k, {})
		assert_false(entry.is_empty(), "UI_TEXT has key %s" % k)
		assert_false(str(entry.get("zh-Hans", "")).is_empty(), "UI_TEXT[%s] has zh-Hans" % k)
		assert_false(str(entry.get("en", "")).is_empty(), "UI_TEXT[%s] has en" % k)

	# Zero raw color emojis in RELIC_RESONANCES and DESTINY_BOONS
	for res in SpiritContent.RELIC_RESONANCES:
		var icon_str: String = str(res.get("icon", ""))
		for em in RAW_EMOJIS_FORBIDDEN:
			assert_false(em in icon_str, "RELIC_RESONANCES[%s] contains no raw emoji %s" % [str(res.get("id", "")), em])
	for boon_id in SpiritContent.DESTINY_BOONS:
		var b_icon: String = str(SpiritContent.DESTINY_BOONS[boon_id].get("icon", ""))
		for em in RAW_EMOJIS_FORBIDDEN:
			assert_false(em in b_icon, "DESTINY_BOONS[%s] contains no raw emoji %s" % [str(boon_id), em])

	# Deck Inspector renders localized category & branch tags (no [branch.*] brackets)
	g._camp_screen._show_player_deck_inspector_modal("Rival", "fox_spirit", "abyss", 12)
	await _settle_frames(2)
	var di_modal: Node = g.overlay.get_node_or_null("PlayerDeckInspectorModal")
	assert_not_null(di_modal, "PlayerDeckInspectorModal opened")
	var di_lbls: Array[Label] = []
	_collect_labels(di_modal, di_lbls)
	var saw_abyss_en := false
	var saw_flow_en := false
	for l in di_lbls:
		assert_false("branch." in l.text, "DeckInspector has no raw branch.* key leak: %s" % l.text)
		if "Endless Abyss" in l.text: saw_abyss_en = true
		if "[Flow]" in l.text: saw_flow_en = true
	assert_true(saw_abyss_en, "DeckInspector localizes category 'abyss' to 'Endless Abyss'")
	assert_true(saw_flow_en, "DeckInspector renders localized [Flow] branch tag")

	_teardown_game(g)
