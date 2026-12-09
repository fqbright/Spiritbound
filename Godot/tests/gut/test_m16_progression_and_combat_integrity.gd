extends GutTest

# ==============================================================================
# Milestone #016: P0 Crash & Progression Fixes, 5-System Combat Wiring,
# 25-Card Deck Purge Integrity, Out-of-Combat HP/Consumable Unification &
# Final UI/Localization Cleanup
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)
const CLEANED_RAW_EMOJIS: Array[String] = [
	"📊", "⚔️", "🛡️", "⚡", "🏷️", "⭐", "🔥", "🐍", "🌪️", "🌸", "☀️", "🍂", "❄️", "⚠️",
	"🕮", "🔔", "💎"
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

func _create_mounted_game(lang_code: String, unlocked_val: int = 25) -> SpiritGame:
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

# ------------------------------------------------------------------------------
# 1. Training Dummy Launch: Zero Crash, Clean Max HP, Preserves Paid Elixirs
# ------------------------------------------------------------------------------

func test_training_dummy_launches_cleanly_without_crash_or_consuming_elixirs():
	var g := _create_mounted_game("zh-Hans", 10)
	g.profile.combat_consumables = {"strength": 2, "focus": 1, "energy": 0, "shield": 0, "max_hp": 0}
	g.begin_training_dummy_battle()
	await _settle_frames(2)

	assert_not_null(g.combat, "Training dummy initialized SpiritCombat")
	assert_eq(g.combat.state.enemies.size(), 1, "Training dummy spawns 1 enemy")
	assert_eq(str(g.combat.state.enemies[0].id), "training_dummy", "Training dummy enemy id is training_dummy")
	assert_eq(int(g.combat.state.enemies[0].health), 99999, "Training dummy HP is 99999")
	assert_eq(int(g.combat.state.player.health), g._computed_max_hp(), "Training dummy player HP matches _computed_max_hp (not 999)")
	assert_eq(int(g.combat.state.player.max_health), g._computed_max_hp(), "Training dummy player max HP matches _computed_max_hp")
	assert_eq(int(g.combat.state.player.strength), 0, "Training dummy does not consume strength elixir")
	assert_eq(int(g.profile.combat_consumables.strength), 2, "Training dummy leaves paid strength elixir untouched")
	assert_eq(int(g.profile.combat_consumables.focus), 1, "Training dummy leaves paid focus elixir untouched")
	assert_eq(g._current_stage_label(), g.t("ui.training_dummy_title"), "Training dummy stage label uses ui.training_dummy_title")

	g._leave_battle()
	await _settle_frames(1)
	assert_false(g.in_sandbox, "Leaving training dummy clears in_sandbox")
	assert_true(g.active_modifier.is_empty(), "Leaving training dummy clears active_modifier")

	# Verify Asura Blood Pact + queued vitality elixir remain clean
	g.profile.pagoda_soul_pacts = ["asura_blood_pact"]
	g.profile.combat_consumables = {"strength": 2, "focus": 0, "energy": 0, "shield": 12, "max_hp": 15}
	g.begin_training_dummy_battle()
	await _settle_frames(2)
	assert_eq(int(g.combat.state.player.health), int(g.combat.state.player.max_health), "Under asura_blood_pact player HP equals max_health")
	assert_eq(int(g.combat.state.player.max_health), 45, "Under asura_blood_pact Training Dummy max_health is 45 (not 999)")
	assert_eq(int(g.profile.combat_consumables.max_hp), 15, "Training dummy preserves queued elixir_vitality max_hp")
	assert_eq(int(g.profile.combat_consumables.shield), 12, "Training dummy preserves queued elixir_vitality shield")
	g._leave_battle()
	await _settle_frames(1)
	assert_false(g.in_sandbox, "Second leave clears in_sandbox")
	assert_true(g.active_modifier.is_empty(), "Second leave clears active_modifier")

	# Defensive SpiritCombat.create() on minimal encounter dict
	var c := SpiritCombat.new(g.content)
	c.create(99, {"name": "Partial"}, g.profile.deck, 60)
	assert_eq(int(c.state.enemies[0].health), 20, "Defensive create defaults encounter health to 20")
	assert_eq(int(c.state.enemies[0].damage), 0, "Defensive create defaults encounter damage to 0")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 2. Fresh SpiritSave.defaults() Completeness & Lethal Puzzle Victory
# ------------------------------------------------------------------------------

func test_fresh_profile_defaults_and_lethal_puzzle_victory():
	var g := _create_mounted_game("en", 0)
	var fresh := SpiritSave.defaults(g.content)
	assert_true(fresh.has("lethal_puzzles_cleared") and fresh.lethal_puzzles_cleared is Array, "defaults() has lethal_puzzles_cleared")
	assert_true(fresh.has("cultivation_realm") and int(fresh.cultivation_realm) == 0, "defaults() has cultivation_realm")
	assert_true(fresh.has("cultivation_exp") and int(fresh.cultivation_exp) == 0, "defaults() has cultivation_exp")
	assert_true(fresh.has("purged_cards_count") and int(fresh.purged_cards_count) == 0, "defaults() has purged_cards_count")
	assert_true(fresh.has("spiritual_roots") and fresh.spiritual_roots is Dictionary, "defaults() has spiritual_roots")
	assert_eq(int(fresh.spiritual_roots.get("water", 0)), 1, "defaults() spiritual_roots water == 1")
	assert_eq(int(fresh.get("spiritual_root_points", 0)), 3, "defaults() spiritual_root_points == 3")
	assert_true(fresh.has("card_inscriptions") and fresh.card_inscriptions is Dictionary, "defaults() has card_inscriptions")
	assert_true(fresh.has("awakened_cards") and fresh.awakened_cards is Array, "defaults() has awakened_cards")
	assert_eq(int(fresh.get("vitality_gourd_hp", -1)), 0, "defaults() vitality_gourd_hp == 0")
	assert_eq(str(fresh.get("one_handed_mode", "")), "off", "defaults() one_handed_mode == off")
	assert_true(fresh.has("map_choices") and fresh.map_choices is Dictionary, "defaults() has map_choices")
	for cc_k in ["strength", "focus", "energy", "shield", "max_hp"]:
		assert_true(fresh.combat_consumables.has(cc_k), "defaults() combat_consumables has %s" % cc_k)

	# Launch & win Lethal Puzzle directly from fresh SpiritSave.defaults() without load_profile()
	g.profile = fresh
	g.profile.account = SpiritSave.new_account()
	g.profile.account.name = "Fresh Tester"
	g.profile.language = "en"
	g.profile.tutorial_seen = true
	g.lang = "en"
	var p: Dictionary = SpiritContent.LETHAL_PUZZLES[0]
	var pid: String = str(p.id)
	g.begin_lethal_puzzle_battle(pid)
	await _settle_frames(2)

	assert_eq(g._current_stage_label(), g.tf("ui.puzzle_stage_label_fmt", str(p.title_en)), "Lethal puzzle uses dedicated puzzle stage label")
	g.combat.state.phase = "won"
	Engine.time_scale = 20.0
	await g._battle_screen._advance_to_reward()
	Engine.time_scale = 1.0
	await _settle_frames(2)

	assert_true(g.profile.lethal_puzzles_cleared.has(pid), "Winning lethal puzzle records puzzle_id on fresh profile")
	assert_false(g.in_sandbox, "Lethal puzzle win clears in_sandbox")
	assert_true(g.active_modifier.is_empty(), "Lethal puzzle win clears active_modifier")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 3. Demon Pagoda Win Advances Floor, Grants Rewards & Updates Challenges UI
# ------------------------------------------------------------------------------

func test_demon_pagoda_win_advances_floor_and_grants_rewards():
	var g := _create_mounted_game("zh-Hans", 15)
	g.profile.pagoda_highest_floor = 1
	g.profile.gold = 100
	g.profile.spirit_dust = 50
	g.begin_pagoda_battle(1)
	await _settle_frames(2)

	assert_eq(g._current_stage_label(), g.tf("ui.pagoda_stage_label_fmt", 1), "Pagoda Floor 1 uses dedicated stage label")
	g.combat.state.phase = "won"
	Engine.time_scale = 20.0
	await g._battle_screen._advance_to_reward()
	Engine.time_scale = 1.0
	await _settle_frames(2)

	assert_eq(int(g.profile.pagoda_highest_floor), 2, "Pagoda win advances pagoda_highest_floor to 2")
	assert_eq(int(g.profile.gold), 125, "Pagoda Floor 1 win awards +25 Gold (20 + 1*5)")
	assert_eq(int(g.profile.spirit_dust), 60, "Pagoda Floor 1 win awards +10 Spirit Dust (8 + 1*2)")
	assert_false(g.in_sandbox, "Pagoda win clears in_sandbox")
	assert_true(g.active_modifier.is_empty(), "Pagoda win clears active_modifier")

	# Verify PagodaEnterBtn displays Floor 2 in both zh-Hans and en
	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.language = lang_code
		g.camp_tab = "challenges"
		g.show_challenges()
		await _settle_frames(2)
		var btn: Node = g.root.find_child("PagodaEnterBtn", true, false)
		assert_true(btn is Button, "[%s] PagodaEnterBtn present on challenges screen" % lang_code)
		assert_eq((btn as Button).text, g.tf("ui.pagoda_enter_btn", 2), "[%s] PagodaEnterBtn reflects Floor 2" % lang_code)

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 4. Heavenly Tribulation: Boss Art Key Fix & Safe active_modifier Teardown
# ------------------------------------------------------------------------------

func test_tribulation_win_clears_active_modifier_and_fixes_boss_art_key():
	var g := _create_mounted_game("zh-Hans", 20)
	g.profile.cultivation_realm = 0
	g.begin_tribulation_battle()
	await _settle_frames(2)

	assert_eq(str(g.combat.state.encounter.get("art_key", "")), "m_s004", "Tribulation encounter sets art_key = m_s004")
	assert_eq(str(g.combat.state.enemies[0].get("art_key", "")), "m_s004", "Tribulation boss enemy uses art_key = m_s004")
	assert_true(ResourceLoader.exists("res://assets/characters/monsters/m_s004.png"), "Monster sprite m_s004.png exists")
	assert_not_null(g._get_character_texture("m_s004"), "Monster texture m_s004 loads cleanly")
	assert_eq(g._current_stage_label(), g.t("ui.tribulation_title"), "Tribulation uses ui.tribulation_title stage label")

	g.combat.state.phase = "won"
	Engine.time_scale = 20.0
	await g._battle_screen._advance_to_reward()
	Engine.time_scale = 1.0
	await _settle_frames(2)

	assert_eq(int(g.profile.cultivation_realm), 1, "Tribulation win advances cultivation_realm to 1")
	assert_false(g.in_sandbox, "Tribulation win clears in_sandbox")
	assert_true(g.active_modifier.is_empty(), "Tribulation win clears active_modifier despite early return")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 5. All 5 Progression Systems Forwarded into SpiritCombat
# ------------------------------------------------------------------------------

func test_five_progression_systems_forwarded_into_combat():
	var g := _create_mounted_game("en", 10)
	var ward_deck: Array = []
	for _i in range(10):
		ward_deck.append("ward")

	# Baseline combat with default profile
	var base_bonuses := g._current_hero_mastery_bonuses()
	var base_combat := SpiritCombat.new(g.content)
	base_combat.create(77, g.content.encounters[0], ward_deck, 60, {}, [], {}, {}, [], base_bonuses, {}, {}, {})
	assert_eq(base_combat.state.hand.size(), 5, "Default opening hand is 5 cards")
	assert_true(base_combat.play(0), "Baseline ward plays cleanly")
	var base_shield: int = int(base_combat.state.player.shield)
	assert_eq(base_shield, 5, "Baseline ward grants 5 shield")

	# Now enable all 5 previously unwired progression systems
	g.profile.spiritual_roots = {"metal": 1, "wood": 1, "water": 4, "fire": 1, "earth": 1} # +3 shield on shield gain
	g.profile.card_inscriptions = {"ward": "rune_iron_wall"} # +4 shield on play
	g.profile.card_affixes = {"ward": "affix_guard"} # +4 shield on play
	g.profile.active_hexagram = "hex_xun" # +1 opening draw
	g.profile.awakened_cards = ["ward"] # +3 shield & +3 taiji_retained_shield

	var wired_bonuses := g._current_hero_mastery_bonuses()
	assert_eq(int(wired_bonuses.get("spiritual_roots", {}).get("water", 0)), 4, "spiritual_roots forwarded")
	assert_eq(str(wired_bonuses.get("card_inscriptions", {}).get("ward", "")), "rune_iron_wall", "card_inscriptions forwarded")
	assert_eq(str(wired_bonuses.get("card_affixes", {}).get("ward", "")), "affix_guard", "card_affixes forwarded")
	assert_eq(str(wired_bonuses.get("active_hexagram", "")), "hex_xun", "active_hexagram forwarded")
	assert_true(wired_bonuses.get("awakened_cards", []).has("ward"), "awakened_cards forwarded")

	var wired_combat := SpiritCombat.new(g.content)
	wired_combat.create(77, g.content.encounters[0], ward_deck, 60, {}, [], {}, {}, [], wired_bonuses, {}, {}, {})
	assert_eq(wired_combat.state.hand.size(), 6, "hex_xun grants +1 opening draw (6 cards)")
	assert_true(wired_combat.play(0), "Wired ward plays cleanly")
	# 5 (base) + 3 (water root 4) + 4 (rune_iron_wall) + 4 (affix_guard) + 3 (awakened ward) = 19
	assert_eq(int(wired_combat.state.player.shield), 19, "All 5 systems stack in combat (5 base + 3 water + 4 rune + 4 affix + 3 awakened = 19)")
	assert_eq(int(wired_combat.state.get("taiji_retained_shield", 0)), 3, "awakened ward grants +3 taiji_retained_shield")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 6. Deck Purge 25-Card Invariant & 50-Gold Altar Gate
# ------------------------------------------------------------------------------

func test_deck_purge_25_card_invariant_and_paid_altar_gate():
	var g := _create_mounted_game("en", 10)
	g.profile.gold = 0
	g.profile.spirit_dust = 0
	g.profile.purged_cards_count = 0
	g.show_deck()
	await _settle_frames(2)
	var toggle_btn: Node = g.root.find_child("DeckToolsToggleBtn", true, false)
	assert_true(toggle_btn is Button, "DeckToolsToggleBtn present on Deck screen")
	(toggle_btn as Button).pressed.emit()
	await _settle_frames(2)

	var altar_btn: Node = g.root.find_child("DeckPurgeAltarBtn", true, false)
	assert_true(altar_btn is Button, "DeckPurgeAltarBtn present in expanded Deck Tools")
	(altar_btn as Button).pressed.emit()
	await _settle_frames(2)

	# 1. At 0 Gold, paid Altar (50g) must reject and grant 0 dust
	var purge_btn := _find_button_containing(g.root, g.t("ui.purge_confirm"))
	assert_not_null(purge_btn, "Purge confirm button rendered")
	purge_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.gold), 0, "0-Gold Altar attempt leaves gold at 0")
	assert_eq(int(g.profile.spirit_dust), 0, "0-Gold Altar attempt grants 0 dust")
	assert_eq(g.profile.deck.size(), 25, "0-Gold Altar attempt preserves 25-card deck")
	assert_eq(int(g.profile.purged_cards_count), 0, "0-Gold Altar attempt does not increment purged_cards_count")

	# 2. Case A (total_owned == 25): Paid purge transmutes Starter strike -> foxfire, +15 Dust, -50 Gold
	g.profile.gold = 100
	var before_strikes: int = g.profile.deck.count("strike")
	var before_foxfire: int = g.profile.deck.count("foxfire")
	g.show_deck_purge(g.show_deck, 50)
	await _settle_frames(2)
	var strike_purge_btn := _find_button_containing(g.root, g.t("ui.purge_confirm"))
	strike_purge_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.gold), 50, "Paid Altar deducts 50 Gold")
	assert_eq(int(g.profile.spirit_dust), 15, "Paid Altar grants +15 Spirit Dust")
	assert_eq(g.profile.deck.size(), 25, "Case A transmutation preserves 25-card deck")
	assert_eq(g.profile.deck.count("strike"), before_strikes - 1, "Case A removed 1 strike")
	assert_eq(g.profile.deck.count("foxfire"), before_foxfire + 1, "Case A added 1 foxfire")
	assert_eq(int(g.profile.purged_cards_count), 1, "Case A incremented purged_cards_count")

	# Free stage purge (cost == 0) at 25 owned transmutes Starter ward -> mirrorWard (Common) without granting extra dust
	var before_ward: int = g.profile.deck.count("ward")
	g.show_deck_purge(g.show_deck, 0)
	await _settle_frames(2)
	var ward_btn: Button = null
	var btns: Array[Button] = []
	_collect_buttons(g.root, btns)
	var ward_name: String = g.content.text(g.content.card("ward").nameKey, "en")
	for b in btns:
		if b.text == g.t("ui.purge_confirm"):
			var row_node: Node = b.get_parent()
			if row_node != null:
				var found_w := false
				for child in row_node.get_children():
					for sub in child.get_children():
						if sub is Label and ward_name in (sub as Label).text:
							found_w = true
				if found_w:
					ward_btn = b
					break
	assert_not_null(ward_btn, "Found ward purge button")
	ward_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(g.profile.deck.count("ward"), before_ward - 1, "Free Starter purge transmuted ward")
	assert_eq(g.profile.deck.count("mirrorWard"), 1, "Free Starter purge transmuted ward -> mirrorWard")
	assert_eq(int(g.profile.spirit_dust), 15, "Free stage purge (cost == 0) grants 0 extra Spirit Dust")

	# Reject purging non-Starter card (mirrorWard, Common) while total_owned == 25
	g.show_deck_purge(g.show_deck, 50)
	await _settle_frames(2)
	btns.clear()
	_collect_buttons(g.root, btns)
	var mirror_btn: Button = null
	var mirror_name: String = g.content.text(g.content.card("mirrorWard").nameKey, "en")
	for b in btns:
		if b.text == g.t("ui.purge_confirm"):
			var row_node: Node = b.get_parent()
			if row_node != null:
				var found_mw := false
				for child in row_node.get_children():
					for sub in child.get_children():
						if sub is Label and mirror_name in (sub as Label).text:
							found_mw = true
				if found_mw:
					mirror_btn = b
					break
	assert_not_null(mirror_btn, "Found mirrorWard (Common) purge button")
	mirror_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.gold), 50, "Non-Starter purge at 25 owned does not deduct gold")
	assert_eq(int(g.profile.spirit_dust), 15, "Non-Starter purge at 25 owned does not grant dust")
	assert_eq(g.profile.deck.count("mirrorWard"), 1, "Non-Starter card preserved at 25 owned")

	# 3. Case B (total_owned > 25): Removes copy & backfills to 25 preferring distinct highest-scoring un-slotted card
	g.profile.collection["strike"] = int(g.profile.collection.get("strike", 0)) + 1
	g.profile.collection["thousandBlades"] = int(g.profile.collection.get("thousandBlades", 0)) + 1
	# Now total_owned == 27; un-slotted cards are 1 extra "strike" and 1 "thousandBlades"
	var strikes_before_b: int = g.profile.deck.count("strike")
	g.profile.gold = 100
	g.show_deck_purge(g.show_deck, 50)
	await _settle_frames(2)
	var case_b_btn: Button = null
	btns.clear()
	_collect_buttons(g.root, btns)
	var strike_name: String = g.content.text(g.content.card("strike").nameKey, "en")
	for b in btns:
		if b.text == g.t("ui.purge_confirm"):
			var row_node: Node = b.get_parent()
			if row_node != null:
				var found_s := false
				for child in row_node.get_children():
					for sub in child.get_children():
						if sub is Label and strike_name in (sub as Label).text:
							found_s = true
				if found_s:
					case_b_btn = b
					break
	assert_not_null(case_b_btn, "Found strike purge button for Case B")
	case_b_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(g.profile.deck.size(), 25, "Case B purge backfills deck to 25")
	assert_eq(g.profile.deck.count("strike"), strikes_before_b - 1, "Case B does not immediately re-insert purged strike")
	assert_eq(g.profile.deck.count("thousandBlades"), 1, "Case B backfilled distinct high-scoring thousandBlades")
	assert_eq(int(g.profile.spirit_dust), 30, "Case B paid purge grants +15 Spirit Dust")
	assert_eq(int(g.profile.gold), 50, "Case B paid purge deducts 50 Gold")

	# Case B free purge (cost == 0) grants 0 extra dust
	g.show_deck_purge(g.show_deck, 0)
	await _settle_frames(2)
	var case_b_free := _find_button_containing(g.root, g.t("ui.purge_confirm"))
	case_b_free.pressed.emit()
	await _settle_frames(2)
	assert_eq(g.profile.deck.size(), 25, "Case B free purge keeps deck at 25")
	assert_eq(int(g.profile.spirit_dust), 30, "Case B free purge (cost == 0) grants 0 extra Spirit Dust")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 7. Vitality Gourd, Cultivation Realm & elixir_vitality Combat HP/Shield
# ------------------------------------------------------------------------------

func test_vitality_gourd_cultivation_realm_and_elixir_vitality_combat_hp():
	var g := _create_mounted_game("en", 10)
	g.profile.relics = ["vitalityGourd"]
	g.profile.vitality_gourd_hp = 0
	g.profile.cultivation_realm = 0

	# 1. Full-HP victory increments vitality_gourd_hp while preserving profile.health == 60
	g.begin_battle(0)
	await _settle_frames(1)
	g.combat.state.player.health = g.combat.state.player.max_health
	g.combat.state.phase = "won"
	g._grant_stage_rewards()
	assert_eq(int(g.profile.vitality_gourd_hp), 1, "Vitality Gourd full-HP victory increments vitality_gourd_hp")
	assert_eq(int(g.profile.health), 60, "Battle-end contract keeps profile.health == 60")
	assert_eq(g._computed_max_hp(), 61, "_computed_max_hp includes vitality_gourd_hp (+1)")

	# 2. Cultivation Realm adds +10 Max HP and +5 Shield per tier
	g.profile.cultivation_realm = 2
	assert_eq(g._computed_max_hp(), 81, "_computed_max_hp includes cultivation_realm (+20)")

	# 3. elixir_vitality safely upgrades legacy 3-key combat_consumables dict
	g.profile.combat_consumables = {"strength": 0, "focus": 0, "energy": 0}
	g.profile.gold = 200
	g._shop_deck_screen._buy_consumable({"id": "elixir_vitality"}, 45, 0, "Elixir of Vitality")
	assert_eq(int(g.profile.combat_consumables.get("max_hp", 0)), 15, "elixir_vitality sets max_hp = 15 on legacy 3-key dict")
	assert_eq(int(g.profile.combat_consumables.get("shield", 0)), 12, "elixir_vitality sets shield = 12 on legacy 3-key dict")
	assert_eq(g._computed_max_hp(), 96, "_computed_max_hp includes queued elixir_vitality (+15)")

	# 4. Zero-stakes Sandbox & Training Dummy do not consume elixir_vitality
	g.begin_sandbox_battle(0)
	await _settle_frames(1)
	assert_eq(int(g.profile.combat_consumables.get("max_hp", 0)), 15, "Sandbox preserves queued elixir_vitality max_hp")
	assert_eq(int(g.profile.combat_consumables.get("shield", 0)), 12, "Sandbox preserves queued elixir_vitality shield")
	g._leave_battle()
	await _settle_frames(1)

	g.begin_training_dummy_battle()
	await _settle_frames(1)
	assert_eq(int(g.profile.combat_consumables.get("max_hp", 0)), 15, "Training dummy preserves queued elixir_vitality max_hp")
	g._leave_battle()
	await _settle_frames(1)

	# 5. Next real battle applies +1 (gourd) +20 (realm) +15 (elixir) = 96 Max HP and +10 (realm) +12 (elixir) = 22 Shield, then resets all 5 keys
	g.begin_battle(0)
	await _settle_frames(1)
	assert_eq(int(g.combat.state.player.max_health), 96, "Real battle applies Vitality Gourd + Cultivation Realm + elixir_vitality Max HP")
	assert_eq(int(g.combat.state.player.health), 96, "Real battle starts at full 96 HP")
	assert_gte(int(g.combat.state.player.shield), 22, "Real battle applies Cultivation Realm (+10) + elixir_vitality (+12) starting shield")
	for cc_k in ["strength", "focus", "energy", "shield", "max_hp"]:
		assert_eq(int(g.profile.combat_consumables.get(cc_k, -1)), 0, "Real battle resets combat_consumables.%s to 0" % cc_k)

	# Verify merge_profiles preserves higher vitality_gourd_hp
	var merged := SpiritSave.merge_profiles({"vitality_gourd_hp": 1}, {"vitality_gourd_hp": 4})
	assert_eq(int(merged.get("vitality_gourd_hp", 0)), 4, "merge_profiles keeps maxi(vitality_gourd_hp)")

	g._leave_battle()
	_teardown_game(g)

# ------------------------------------------------------------------------------
# 8. Card Inscribe Modal Card Picker & Bilingual Emoji-Free Text Audit
# ------------------------------------------------------------------------------

func test_card_inscribe_modal_card_picker_and_bilingual_emoji_free_text():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 10)
		g.profile.card_inscriptions = {}
		g._shop_deck_screen._show_card_inscribe_modal()
		await _settle_frames(2)

		var modal: Node = g.overlay.get_node_or_null("CardInscribeModal")
		assert_not_null(modal, "[%s] CardInscribeModal opened" % lang_code)

		var ward_pick: Node = modal.find_child("InscribeCardPickBtn_ward", true, false)
		assert_true(ward_pick is Button, "[%s] InscribeCardPickBtn_ward exists" % lang_code)
		assert_true((ward_pick as Button).custom_minimum_size.y >= 44.0, "[%s] Card picker chip meets 44pt HIG" % lang_code)
		(ward_pick as Button).pressed.emit()
		await _settle_frames(2)

		modal = g.overlay.get_node_or_null("CardInscribeModal")
		assert_not_null(modal, "[%s] CardInscribeModal refreshed on chip click" % lang_code)
		var btns: Array[Button] = []
		_collect_buttons(modal, btns)
		for b in btns:
			if b.name.begins_with("InscribeCardPickBtn_") or b.name.begins_with("RuneOptBtn_"):
				assert_true(b.custom_minimum_size.y >= 44.0, "[%s] Modal button %s meets 44pt HIG" % [lang_code, b.name])
			if b.name.begins_with("RuneOptBtn_"):
				assert_true(b.custom_minimum_size.y >= 56.0, "[%s] Rune option button %s >= 56pt height" % [lang_code, b.name])

		var iron_btn: Node = modal.find_child("RuneOptBtn_rune_iron_wall", true, false)
		assert_true(iron_btn is Button, "[%s] RuneOptBtn_rune_iron_wall present" % lang_code)
		(iron_btn as Button).pressed.emit()
		await _settle_frames(2)

		assert_eq(str(g.profile.card_inscriptions.get("ward", "")), "rune_iron_wall", "[%s] Inscribe modal applied rune_iron_wall to ward" % lang_code)

		# Verify aligned positional arg order [card_name, rune_name] in both locales
		var card_name: String = g.content.text(g.content.card("ward").nameKey, lang_code)
		var rune_meta: Dictionary = SpiritContent.CARD_INSCRIPTIONS["rune_iron_wall"]
		var rune_name: String = str(rune_meta.get("name_zh" if lang_code != "en" else "name_en", ""))
		var toast_msg: String = g.tf("ui.card_inscribe_done_toast_fmt", [card_name, rune_name])
		assert_true(card_name in toast_msg and rune_name in toast_msg, "[%s] Inscribe toast contains card and rune names" % lang_code)
		assert_true(toast_msg.find(card_name) < toast_msg.find(rune_name), "[%s] Inscribe toast keeps [card_name, rune_name] order" % lang_code)

		_teardown_game(g)

	# Verify zero raw color emojis remain in cleaned UI_TEXT keys & RELICS icons
	var content := SpiritContent.new()
	var cleaned_keys := [
		"ui.draw_forecast_fmt", "ui.shop_bargain_badge", "ui.rate_prompt_btn",
		"ui.battle_arch_fire", "ui.battle_arch_stone", "ui.battle_arch_poison", "ui.battle_arch_wind",
		"ui.battle_season_spring", "ui.battle_season_summer", "ui.battle_season_autumn", "ui.battle_season_winter",
		"ui.combat_boss_enraged_float", "ui.pagoda_enter_btn", "ui.pagoda_victory_toast_fmt",
		"ui.pagoda_stage_label_fmt", "ui.pagoda_short_record_fmt", "ui.puzzle_stage_label_fmt",
		"ui.realm_ceremony_btn", "ui.spiritual_root_pts_fmt", "ui.spiritual_root_upgraded_toast",
		"ui.vitality_gourd_proc_toast", "ui.purge_min_collection_toast",
		"ui.card_purged_dust_toast_fmt", "ui.card_transmuted_toast_fmt", "ui.card_transmuted_dust_toast_fmt",
		"ui.card_inscribe_target_fmt", "ui.card_inscribe_done_toast_fmt"
	]
	for key in cleaned_keys:
		for lang_code in ["zh-Hans", "en"]:
			var val: String = content.ui(key, lang_code)
			assert_false(val.is_empty(), "[%s] UI_TEXT key '%s' non-empty" % [lang_code, key])
			assert_ne(val, key, "[%s] UI_TEXT key '%s' resolved (not missing)" % [lang_code, key])
			for em in CLEANED_RAW_EMOJIS:
				assert_false(em in val, "[%s] UI_TEXT '%s' has no raw emoji '%s'" % [lang_code, key, em])

	for relic in SpiritContent.RELICS:
		var ic: String = str(relic.get("icon", ""))
		for em in CLEANED_RAW_EMOJIS:
			assert_false(em in ic, "Relic '%s' icon has no raw emoji '%s'" % [str(relic.id), em])
