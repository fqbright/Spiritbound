extends GutTest

# ==============================================================================
# Milestone #015: Gameplay Integrity & Hero Identity — Story Event Fixes,
# Unified Max HP, 4-Hero Ultimates & Portraits, MVP Card Names, Battle HUD Row,
# and Modal/Icon/Localization Unity
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)
const VALID_GAME_ICON_KINDS: Array[String] = [
	"none", "shield", "pendant", "staff", "spear", "bow", "sigil",
	"crossed_swords", "crown", "grand_crown", "orb", "coin_stack",
	"campfire", "card_stack", "arrow", "pine", "boulder", "hill",
	"star", "scroll", "quest", "profile", "lock", "search", "bolt",
	"skull", "warning", "leaf", "friends", "copy", "flame",
	"snowflake", "drop", "eye", "mist", "sword"
]
const FORBIDDEN_EMOJIS: Array[String] = [
	"✅", "🔄", "🌟", "🔒", "⚡", "🌱", "💧", "🔥", "🌪️", "☠", "🗡",
	"❄", "🎯", "💢", "🌀", "🛡", "🦊", "🔮", "⚔️", "🎴", "👑", "📈",
	"ℹ️", "⛩️", "🍵", "🏺", "🩸", "♨️", "🎲", "🌳", "☄️", "🧳", "🪞",
	"🧘", "🦴", "⛏️", "♟️", "🍄", "📖", "💎", "⚖️", "🐒", "💨", "🌋", "🐾"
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

func _collect_labels(node: Node, out: Array[Label]) -> void:
	if node == null or not is_instance_valid(node): return
	if node is Label:
		out.append(node as Label)
	for c in node.get_children():
		_collect_labels(c, out)

func _collect_texts(node: Node, out: Array[String]) -> void:
	if node == null or not is_instance_valid(node): return
	if node is Label:
		out.append((node as Label).text)
	elif node is Button:
		out.append((node as Button).text)
	for c in node.get_children():
		_collect_texts(c, out)

func _find_stage_for_story_event(content: SpiritContent, event_id: String, unlocked_val: int) -> int:
	for idx in range(0, 250):
		var ev: Dictionary = content.random_story_event(idx, unlocked_val)
		if str(ev.get("id", "")) == event_id:
			return idx
	return -1

func _find_button_containing(root: Node, substr: String) -> Button:
	var btns: Array[Button] = []
	_collect_buttons(root, btns)
	for b in btns:
		if substr in b.text:
			return b
	return null

# ------------------------------------------------------------------------------
# 1. Canonical CAPSTONE_CARD_IDS, LETHAL_PUZZLES & FATE_ENCOUNTERS Integrity
# ------------------------------------------------------------------------------

func test_capstone_ids_and_puzzle_fate_references_exist_in_core_json():
	var content := SpiritContent.new()
	assert_eq(SpiritContent.CAPSTONE_CARD_IDS.size(), 8, "CAPSTONE_CARD_IDS has exactly 8 canonical IDs")
	for cid in SpiritContent.CAPSTONE_CARD_IDS:
		var c: Dictionary = content.card(cid)
		assert_false(c.is_empty(), "Capstone card '%s' exists in core.json" % cid)
		assert_eq(str(c.get("rarity", "")), "Rare", "Capstone card '%s' has rarity == 'Rare'" % cid)

	# Verify LETHAL_PUZZLES puzzle_03 uses canonical camelCase capstone IDs
	var p3: Dictionary = content.lethal_puzzle("puzzle_03")
	assert_false(p3.is_empty(), "puzzle_03 exists")
	for cid in p3.get("deck", []):
		assert_false(content.card(str(cid)).is_empty(), "puzzle_03 card '%s' exists in core.json" % str(cid))

	# Verify FATE_ENCOUNTERS reward_card IDs exist in core.json
	for f in SpiritContent.FATE_ENCOUNTERS:
		for ch in f.get("choices", []):
			if ch.has("reward_card"):
				var rcid: String = str(ch.get("reward_card", ""))
				assert_false(content.card(rcid).is_empty(), "FATE_ENCOUNTERS reward_card '%s' exists in core.json" % rcid)

# ------------------------------------------------------------------------------
# 2. Story Events: blood_pact, gain_capstone, purge_for_gold, relics, upgrade_two
# ------------------------------------------------------------------------------

func test_story_events_blood_pact_and_gain_capstone_preserve_25_card_invariant():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 0)

		# blood_pact (black_market)
		var bm_idx := _find_stage_for_story_event(g.content, "black_market", 0)
		assert_true(bm_idx >= 0, "[%s] found black_market stage" % lang_code)
		g.profile.health = 50
		g.show_event(bm_idx, "event")
		await _settle_frames(2)
		var bp_btn := _find_button_containing(g.root, "太古血契" if lang_code == "zh-Hans" else "Blood Pact")
		assert_not_null(bp_btn, "[%s] blood_pact button found" % lang_code)
		bp_btn.pressed.emit()
		await _settle_frames(2)
		assert_eq(g.profile.deck.size(), 25, "[%s] blood_pact preserves 25-card deck invariant" % lang_code)
		assert_eq(int(g.profile.health), 35, "[%s] blood_pact deducted 15 HP" % lang_code)
		var has_rare := false
		for cid in g.profile.deck:
			var c: Dictionary = g.content.card(str(cid))
			assert_false(c.is_empty(), "[%s] every card in deck after blood_pact is valid" % lang_code)
			if str(c.get("rarity", "")) == "Rare":
				has_rare = true
				assert_true(g._rewards_screen._card_discovered(str(cid)), "[%s] granted rare card marked discovered" % lang_code)
		assert_true(has_rare, "[%s] blood_pact added a Rare card to deck" % lang_code)
		g._leave_battle()
		await _settle_frames(1)

		# gain_capstone (immortal_wukong)
		g.profile.deck = g.content.raw.startingDeck.duplicate()
		g.profile.claimed_stage_events = []
		var wk_idx := _find_stage_for_story_event(g.content, "immortal_wukong", 0)
		assert_true(wk_idx >= 0, "[%s] found immortal_wukong stage" % lang_code)
		g.show_event(wk_idx, "event")
		await _settle_frames(2)
		var cap_btn := _find_button_containing(g.root, "大圣神通" if lang_code == "zh-Hans" else "Capstone")
		assert_not_null(cap_btn, "[%s] gain_capstone button found" % lang_code)
		cap_btn.pressed.emit()
		await _settle_frames(2)
		assert_eq(g.profile.deck.size(), 25, "[%s] gain_capstone preserves 25-card deck invariant" % lang_code)
		var has_cap := false
		for cid in g.profile.deck:
			assert_false(g.content.card(str(cid)).is_empty(), "[%s] deck card '%s' after gain_capstone is valid" % [lang_code, str(cid)])
			if SpiritContent.CAPSTONE_CARD_IDS.has(str(cid)):
				has_cap = true
				assert_true(g._rewards_screen._card_discovered(str(cid)), "[%s] capstone card marked discovered" % lang_code)
		assert_true(has_cap, "[%s] gain_capstone added a canonical CAPSTONE_CARD_IDS card" % lang_code)
		g._leave_battle()
		_teardown_game(g)

func test_story_events_purge_for_gold_relic_discovery_and_upgrade_two_refund():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 0)

		# 1. purge_for_gold (celestial_merchant)
		var cm_idx := _find_stage_for_story_event(g.content, "celestial_merchant", 0)
		assert_true(cm_idx >= 0, "[%s] found celestial_merchant stage" % lang_code)
		# Pre-discover stage monster so begin_battle() doesn't add +20 first-discovery bestiary gold
		g._rewards_screen._mark_discovered("bestiary", str(g.content.encounters[cm_idx].name))
		g.profile.gold = 100
		var before_strikes: int = g.profile.deck.count("strike")
		var before_foxfire: int = g.profile.deck.count("foxfire")
		g.show_event(cm_idx, "event")
		await _settle_frames(2)
		var pfg_btn := _find_button_containing(g.root, "出售秘宝" if lang_code == "zh-Hans" else "Sell Card")
		assert_not_null(pfg_btn, "[%s] purge_for_gold button found" % lang_code)
		pfg_btn.pressed.emit()
		await _settle_frames(2)
		var purge_confirm := _find_button_containing(g.root, g.t("ui.purge_confirm"))
		assert_not_null(purge_confirm, "[%s] purge confirm button opened" % lang_code)
		assert_true(purge_confirm.custom_minimum_size.y >= 44.0, "[%s] purge confirm button meets 44pt HIG" % lang_code)
		purge_confirm.pressed.emit()
		await _settle_frames(2)
		assert_eq(int(g.profile.gold), 135, "[%s] purge_for_gold granted +35 Gold" % lang_code)
		assert_eq(g.profile.deck.size(), 25, "[%s] purge_for_gold preserves 25-card deck invariant" % lang_code)
		assert_eq(g.profile.deck.count("strike"), before_strikes - 1, "[%s] purge_for_gold transmuted 1 strike" % lang_code)
		assert_eq(g.profile.deck.count("foxfire"), before_foxfire + 1, "[%s] purge_for_gold added 1 foxfire replacement" % lang_code)
		assert_true(g.profile.claimed_stage_events.has(cm_idx), "[%s] purge_for_gold marked stage event claimed" % lang_code)
		g._leave_battle()
		await _settle_frames(1)

		# 2. damage_for_relic & buy_relic mark relic discovered
		g.profile.relics = []
		g.profile.compendium_discovered = {}
		var sanctum_idx := _find_stage_for_story_event(g.content, "ancient_sanctum", 0)
		g.show_event(sanctum_idx, "event")
		await _settle_frames(2)
		var dmg_rel_btn := _find_button_containing(g.root, "取走法宝" if lang_code == "zh-Hans" else "Take Relic")
		assert_not_null(dmg_rel_btn, "[%s] damage_for_relic button found" % lang_code)
		dmg_rel_btn.pressed.emit()
		await _settle_frames(2)
		assert_eq(g.profile.relics.size(), 1, "[%s] damage_for_relic granted 1 relic" % lang_code)
		assert_true(bool(g._rewards_screen._compendium_dict("relics").get(g.profile.relics[0], false)), "[%s] damage_for_relic marked relic discovered in compendium" % lang_code)
		g._leave_battle()
		await _settle_frames(1)

		var well_idx := _find_stage_for_story_event(g.content, "wishing_well", 0)
		g.profile.gold = 200
		g.show_event(well_idx, "event")
		await _settle_frames(2)
		var buy_rel_btn := _find_button_containing(g.root, "祈愿法宝" if lang_code == "zh-Hans" else "Gain 1 Relic")
		assert_not_null(buy_rel_btn, "[%s] buy_relic button found" % lang_code)
		buy_rel_btn.pressed.emit()
		await _settle_frames(2)
		assert_eq(g.profile.relics.size(), 2, "[%s] buy_relic granted 2nd relic" % lang_code)
		assert_true(bool(g._rewards_screen._compendium_dict("relics").get(g.profile.relics[1], false)), "[%s] buy_relic marked relic discovered in compendium" % lang_code)
		g._leave_battle()
		await _settle_frames(1)

		# 3. upgrade_two: cancel refunds 0 gold; confirming upgrades 2 distinct cards and deducts 40 gold once
		var laojun_idx := _find_stage_for_story_event(g.content, "immortal_laojun", 0)
		g._rewards_screen._mark_discovered("bestiary", str(g.content.encounters[laojun_idx].name))
		g.profile.gold = 100
		g.profile.relics = []
		g.profile.upgrades = {}
		g.show_event(laojun_idx, "event")
		await _settle_frames(2)
		var up2_btn := _find_button_containing(g.root, "强化牌组中 2 张" if lang_code == "zh-Hans" else "Upgrade 2 Cards")
		assert_not_null(up2_btn, "[%s] upgrade_two button found" % lang_code)
		up2_btn.pressed.emit()
		await _settle_frames(2)
		var back_btn := _find_button_containing(g.root, "←")
		assert_not_null(back_btn, "[%s] upgrade screen #1 has back button" % lang_code)
		back_btn.pressed.emit()
		await _settle_frames(2)
		assert_eq(int(g.profile.gold), 100, "[%s] cancelling upgrade_two on #1 loses 0 Gold" % lang_code)

		# Now actually perform both upgrades
		up2_btn = _find_button_containing(g.root, "强化牌组中 2 张" if lang_code == "zh-Hans" else "Upgrade 2 Cards")
		up2_btn.pressed.emit()
		await _settle_frames(2)
		var flow_btn1 := _find_button_containing(g.root, g.t("ui.upgrade_branch_flow"))
		assert_not_null(flow_btn1, "[%s] upgrade #1 flow button present" % lang_code)
		flow_btn1.pressed.emit()
		await _settle_frames(2)
		assert_eq(int(g.profile.gold), 60, "[%s] gold deducted once (40) after upgrade #1" % lang_code)
		var surge_btn2 := _find_button_containing(g.root, g.t("ui.upgrade_branch_surge"))
		assert_not_null(surge_btn2, "[%s] upgrade #2 screen opened automatically" % lang_code)
		surge_btn2.pressed.emit()
		await _settle_frames(2)
		assert_eq(int(g.profile.gold), 60, "[%s] gold still 60 after upgrade #2" % lang_code)
		var total_ups := 0
		for k in g.profile.upgrades:
			total_ups += int(g.profile.upgrades[k])
		assert_eq(total_ups, 2, "[%s] upgrade_two actually applied 2 upgrades" % lang_code)
		g._leave_battle()
		_teardown_game(g)

# ------------------------------------------------------------------------------
# 3. Unified True Max-HP Computation & All 7 Heal Clamps
# ------------------------------------------------------------------------------

func test_computed_max_hp_matches_combat_and_preserves_consumables_and_7_heal_paths():
	var g := _create_mounted_game("en", 0)
	g.profile.hero_class = "stone_sentinel"
	g.profile.hero_masteries = {"stone_sentinel": {"xp": 9999}}
	g.profile.samsara_count = 2
	g.profile.meridians = {"ren_1": 3}
	g.profile.astral_roots = {"metal": 0, "wood": 2, "water": 0, "fire": 0, "earth": 0}
	g.profile.pagoda_soul_pacts = ["asura_blood_pact"]
	g.profile.relics = ["titanBell", "chaosPrism"] # titanBell (+20) + res_chaos_titan (+15)
	g.profile.equipment_owned = ["jadePlate"]
	g.profile.equipment_slots = {"armor": "jadePlate"}
	g.profile.equipment_inscriptions = {"jadePlate": ["hp_5"]}
	g.profile.combat_consumables = {"strength": 2, "focus": 1, "energy": 1}

	var expected_max: int = g._computed_max_hp()
	assert_gt(expected_max, 60, "Stacked bonuses push true max HP well above 60 (got %d)" % expected_max)
	# Verify _computed_max_hp() did NOT consume combat_consumables
	assert_eq(int(g.profile.combat_consumables.strength), 2, "_computed_max_hp() does not clear strength consumable")
	assert_eq(int(g.profile.combat_consumables.focus), 1, "_computed_max_hp() does not clear focus consumable")
	assert_eq(int(g.profile.combat_consumables.energy), 1, "_computed_max_hp() does not clear energy consumable")

	# Verify SpiritCombat.create() produces the exact same max_health
	var c := SpiritCombat.new(g.content)
	var bonuses: Dictionary = g._current_hero_mastery_bonuses()
	c.create(99, g.content.encounters[0], g.profile.deck, 60, {}, g.profile.equipment_slots.values(), {}, {}, g.profile.relics, bonuses, {}, g.profile.equipment_inscriptions, {})
	assert_eq(int(c.state.player.max_health), expected_max, "_computed_max_hp() matches combat.state.player.max_health exactly")

	# Now verify all 7 heal paths can heal above 60 up to expected_max
	# 1. Story event "heal" (ancient_sanctum +20)
	g.profile.health = 65
	var s_idx := _find_stage_for_story_event(g.content, "ancient_sanctum", 0)
	g.show_event(s_idx, "event")
	await _settle_frames(2)
	_find_button_containing(g.root, "Drink Spring").pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.health), mini(expected_max, 85), "Heal path #1 (event heal) exceeds 60")
	g._leave_battle()
	await _settle_frames(1)

	# 2. Story event "buy_heal" (wishing_well +22)
	g.profile.health = 65
	g.profile.gold = 500
	var w_idx := _find_stage_for_story_event(g.content, "wishing_well", 0)
	g.show_event(w_idx, "event")
	await _settle_frames(2)
	_find_button_containing(g.root, "Heal 22 HP").pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.health), mini(expected_max, 87), "Heal path #2 (buy_heal) exceeds 60")
	g._leave_battle()
	await _settle_frames(1)

	# 3. Story event "upgrade_and_heal" (fox_spirit_shrine +10)
	g.profile.health = 65
	var f_idx := _find_stage_for_story_event(g.content, "fox_spirit_shrine", 0)
	g.show_event(f_idx, "event")
	await _settle_frames(2)
	_find_button_containing(g.root, "Heal 10 HP").pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.health), mini(expected_max, 75), "Heal path #3 (upgrade_and_heal) exceeds 60")

	# 4. Story event "laojun_heal" (immortal_laojun +30)
	g.profile.health = 65
	var l_idx := _find_stage_for_story_event(g.content, "immortal_laojun", 0)
	g.show_event(l_idx, "event")
	await _settle_frames(2)
	_find_button_containing(g.root, "Consume Elixir").pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.health), mini(expected_max, 95), "Heal path #4 (laojun_heal) exceeds 60")
	g._leave_battle()
	await _settle_frames(1)

	# 5. Story event "gain_peaches" (immortal_wukong +20)
	g.profile.health = 65
	var wk_idx := _find_stage_for_story_event(g.content, "immortal_wukong", 0)
	g.show_event(wk_idx, "event")
	await _settle_frames(2)
	_find_button_containing(g.root, "Gather Peaches").pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.health), mini(expected_max, 85), "Heal path #5 (gain_peaches) exceeds 60")
	g._leave_battle()
	await _settle_frames(1)

	# 6. Rest stage heal (+25)
	g.profile.health = 65
	g.show_event(3, "rest")
	await _settle_frames(2)
	_find_button_containing(g.root, g.t("ui.rest_heal_choice")).pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.health), mini(expected_max, 90), "Heal path #6 (rest stage) exceeds 60")
	g._leave_battle()
	await _settle_frames(1)

	# 7. Shop elixir_vitality (+15 Max HP & +12 Starting Shield for next battle)
	g.profile.gold = 500
	g._shop_deck_screen._buy_consumable({"id": "elixir_vitality"}, 20, 0, "Elixir")
	assert_eq(int(g.profile.combat_consumables.get("max_hp", 0)), 15, "elixir_vitality queues +15 Max HP for next battle")
	assert_eq(int(g.profile.combat_consumables.get("shield", 0)), 12, "elixir_vitality queues +12 Starting Shield for next battle")
	assert_eq(g._computed_max_hp(), expected_max + 15, "computed_max_hp reflects queued elixir_vitality +15 Max HP")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 4. All 24 RANDOM_STORY_EVENTS: Valid GameIcon Kinds, Zero Emojis, >= 44pt HIG
# ------------------------------------------------------------------------------

func test_all_24_story_events_vector_icons_and_44pt_hig():
	var g := _create_mounted_game("en", 0)
	assert_eq(SpiritContent.RANDOM_STORY_EVENTS.size(), 24, "24 story events exist")
	for ev in SpiritContent.RANDOM_STORY_EVENTS:
		var ik: String = str(ev.get("icon_kind", ""))
		assert_true(VALID_GAME_ICON_KINDS.has(ik), "Event '%s' has valid GameIcon kind '%s'" % [str(ev.id), ik])

	# Render a story event and assert vector icon, zero emojis, >= 44pt choice buttons
	var idx := _find_stage_for_story_event(g.content, "ancient_sanctum", 0)
	g.show_event(idx, "event")
	await _settle_frames(2)
	var icon_node: Node = g.root.find_child("StoryEventIcon", true, false)
	assert_true(icon_node is GameIcon, "Story event renders GameIcon StoryEventIcon")
	var texts: Array[String] = []
	_collect_texts(g.root, texts)
	for txt in texts:
		for em in FORBIDDEN_EMOJIS:
			assert_false(em in txt, "Story event UI has no raw emoji '%s' in '%s'" % [em, txt])
	var btns: Array[Button] = []
	_collect_buttons(g.root, btns)
	for b in btns:
		assert_true(b.custom_minimum_size.y >= 44.0, "Story event button '%s' meets 44pt HIG (got %.1f)" % [b.text, b.custom_minimum_size.y])
	_teardown_game(g)

# ------------------------------------------------------------------------------
# 5. All 4 Hero Classes: CombatEngine hero_class, Ultimates, HealthBar & Portraits
# ------------------------------------------------------------------------------

func test_all_4_hero_classes_ultimates_healthbar_and_portraits():
	var content := SpiritContent.new()
	var expected_heroes := ["fox_spirit", "stone_sentinel", "shadow_stalker", "miasma_witch"]
	for hid in expected_heroes:
		assert_true(SpiritContent.HERO_ULTIMATES.has(hid), "HERO_ULTIMATES defines '%s'" % hid)
		var meta: Dictionary = SpiritContent.HERO_ULTIMATES[hid]
		assert_false(str(meta.get("name_zh", "")).is_empty(), "Ultimate '%s' has name_zh" % hid)
		assert_false(str(meta.get("name_en", "")).is_empty(), "Ultimate '%s' has name_en" % hid)

	# Verify daily challenge hero pool uses canonical 4 heroes
	var seen_daily_heroes := {}
	for d in range(1, 30):
		var info := SpiritContent.get_daily_challenge_info("2026-05-%02d" % d)
		var h: String = str(info.get("hero", ""))
		assert_true(expected_heroes.has(h), "Daily challenge hero '%s' is one of the 4 canonical heroes" % h)
		seen_daily_heroes[h] = true
	assert_gte(seen_daily_heroes.size(), 3, "Daily challenge rotates across multiple canonical heroes")

	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 5)
		for hid in expected_heroes:
			g.profile.hero_class = hid
			g.begin_battle(0)
			await _settle_frames(2)

			# 1. hero_class wired into CombatEngine
			assert_eq(str(g.combat.state.get("hero_class", "")), hid, "[%s] combat.state.hero_class == '%s'" % [lang_code, hid])

			# 2. PlayerHealthBar shows hero name & safe geometry (x=14..176, y=107..128)
			var hp_bar: ProgressBar = g.root.find_child("PlayerHealthBar", true, false) as ProgressBar
			assert_not_null(hp_bar, "[%s/%s] PlayerHealthBar present" % [lang_code, hid])
			assert_eq(hp_bar.position, Vector2(14.0, 107.0), "[%s/%s] PlayerHealthBar anchored at (14, 107)" % [lang_code, hid])
			assert_eq(hp_bar.custom_minimum_size.x, 162.0, "[%s/%s] PlayerHealthBar width == 162" % [lang_code, hid])
			var expected_name: String = g.content.hero_name(g.content.hero_class(hid), lang_code)
			var hp_lbls: Array[Label] = []
			_collect_labels(hp_bar, hp_lbls)
			var found_hero_name := false
			for l in hp_lbls:
				if expected_name in l.text:
					found_hero_name = true
			assert_true(found_hero_name, "[%s/%s] PlayerHealthBar displays '%s'" % [lang_code, hid, expected_name])

			# 3. Cast ultimate: verify shadow_stalker draws 2 on a non-lethal cast, then verify lethal transition to "won"
			if hid == "shadow_stalker":
				g.combat.state.qi_gauge = 100
				g.combat.state.enemies[0].max_health = maxi(100, int(g.combat.state.enemies[0].max_health))
				g.combat.state.enemies[0].health = 100
				var nonlethal_pre_hand: int = g.combat.state.hand.size()
				assert_true(g.combat.cast_ultimate(0), "[%s/%s] non-lethal cast_ultimate succeeds" % [lang_code, hid])
				assert_eq(str(g.combat.state.phase), "player", "Non-lethal shadow_stalker ultimate keeps phase == 'player'")
				assert_eq(g.combat.state.hand.size(), mini(10, nonlethal_pre_hand + 2), "shadow_stalker ultimate draws 2 cards")
				assert_gte(int(g.combat.state.enemies[0].get("vulnerable", 0)), 2, "shadow_stalker ultimate applies 2 vulnerable")
			g.combat.state.qi_gauge = 100
			g.combat.state.enemies[0].health = 10
			var pre_hand: int = g.combat.state.hand.size()
			var pre_shield: int = int(g.combat.state.player.shield)
			var ult_events: Array = []
			var on_ev := func(k: String, p: Dictionary):
				if k == "ultimate_cast": ult_events.append(p)
			g.combat.event.connect(on_ev)
			assert_true(g.combat.cast_ultimate(0), "[%s/%s] cast_ultimate succeeds" % [lang_code, hid])
			g.combat.event.disconnect(on_ev)
			assert_eq(str(g.combat.state.phase), "won", "[%s/%s] lethal ultimate transitions phase to 'won'" % [lang_code, hid])
			assert_eq(ult_events.size(), 1, "[%s/%s] ultimate_cast event emitted" % [lang_code, hid])
			assert_eq(str(ult_events[0].get("hero", "")), hid, "[%s/%s] ultimate_cast payload hero == '%s'" % [lang_code, hid, hid])
			if hid == "stone_sentinel":
				assert_eq(int(g.combat.state.player.shield), pre_shield + 25, "stone_sentinel ultimate grants +25 shield")
			elif hid == "shadow_stalker":
				assert_eq(g.combat.state.hand.size(), pre_hand, "shadow_stalker lethal ultimate skips post-win draw")
				assert_gte(int(g.combat.state.enemies[0].get("vulnerable", 0)), 2, "shadow_stalker ultimate applies 2 vulnerable")
			elif hid == "miasma_witch":
				assert_gte(int(g.combat.state.enemies[0].get("poison", 0)), 6, "miasma_witch ultimate applies 6 poison")

			# 4. Leaderboard ID, portrait key & Ghost Arena enemy portrait resolution
			assert_eq(g._leaderboard_char_id(hid), hid, "_leaderboard_char_id('%s') is canonical" % hid)
			var pkey: String = g._hero_portrait_key(hid)
			assert_true(pkey.begins_with("hero_"), "_hero_portrait_key('%s') resolves to '%s'" % [hid, pkey])
			var ghost_enc: Dictionary = g.content.ghost_arena_encounter("Rival", hid, "abyss", 15)
			assert_true(bool(ghost_enc.get("is_ghost", false)), "ghost_arena_encounter marks is_ghost=true")
			assert_eq(g._art_key_for_enemy(ghost_enc), pkey, "Ghost Arena resolves '%s' to '%s'" % [hid, pkey])

			g._leave_battle()
			await _settle_frames(1)

		# Verify non-ghost campaign enemy never resolves to hero_*
		assert_false(g._art_key_for_enemy({"art": "hero_fox_spirit"}).begins_with("hero_"), "Non-ghost enemy refuses hero_* portrait")

		# Verify Deck Inspector handles all 4 canonical IDs cleanly
		for hid in expected_heroes:
			g._camp_screen._show_player_deck_inspector_modal("Tester", hid, "abyss", 25)
			await _settle_frames(1)
			var insp: Node = g.overlay.get_node_or_null("PlayerDeckInspectorModal")
			assert_not_null(insp, "[%s] Deck inspector opens for '%s'" % [lang_code, hid])
			if insp != null:
				insp.get_parent().remove_child(insp)
				insp.free()

		_teardown_game(g)

# ------------------------------------------------------------------------------
# 6. MVP Card Name Resolution on Victory & Battle Recap Cards
# ------------------------------------------------------------------------------

func test_mvp_card_names_localized_never_blank_or_raw_id():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 2)
		g.begin_battle(0)
		g.battle_telemetry = {
			"turns": 3, "dmg_dealt": 42, "dmg_blocked": 15,
			"card_impact": {"samadhiFire": 36}
		}
		g.combat.state.stats["card_impact"] = {"samadhiFire": 36}
		g.combat.state.stats["damage_dealt"] = 42
		g.combat.state.stats["direct_damage"] = 30
		g.combat.state.stats["dot_damage"] = 12
		g.combat.state.stats["shield_blocked"] = 15
		g.combat.state.stats["shield_gained"] = 18
		g.combat.state.stats["cards_played"] = 6
		var expected_card_name: String = g._card_name(g.content.card("samadhiFire"), "samadhiFire")
		assert_false(expected_card_name.is_empty(), "[%s] expected card name non-empty" % lang_code)
		assert_ne(expected_card_name, "samadhiFire", "[%s] expected card name is localized, not raw ID" % lang_code)

		# 1. Victory screen BattleTelemetryBox
		g.show_reward()
		await _settle_frames(2)
		var tel_box: Node = g.root.find_child("BattleTelemetryBox", true, false)
		assert_not_null(tel_box, "[%s] BattleTelemetryBox present on victory screen" % lang_code)
		var tel_texts: Array[String] = []
		_collect_texts(tel_box, tel_texts)
		var joined_tel := " | ".join(tel_texts)
		assert_true(expected_card_name in joined_tel, "[%s] BattleTelemetryBox displays '%s' (got '%s')" % [lang_code, expected_card_name, joined_tel])
		assert_false("samadhiFire" in joined_tel, "[%s] BattleTelemetryBox does not leak raw ID" % lang_code)

		# 2. _build_victory_recap_card(stats)
		var recap: Control = g._build_victory_recap_card(g.combat.state.stats)
		g.root.add_child(recap)
		var recap_texts: Array[String] = []
		_collect_texts(recap, recap_texts)
		var joined_recap := " | ".join(recap_texts)
		assert_true(expected_card_name in joined_recap, "[%s] Recap card displays '%s' (got '%s')" % [lang_code, expected_card_name, joined_recap])
		assert_false("samadhiFire" in joined_recap, "[%s] Recap card does not leak raw ID" % lang_code)

		_teardown_game(g)

# ------------------------------------------------------------------------------
# 7. Battle HUD Action Row Width Budget (<= 366px) & Widget Geometry
# ------------------------------------------------------------------------------

func test_battle_hud_action_row_dimensions_and_7_widget_width_budget():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 2)
		g.begin_battle(0)
		# Enable all 7 widgets simultaneously: Exhaust non-empty + Undo enabled (via playing 1 card) + 0% Qi
		g.combat.state.energy = 3
		g.combat.state.enemies[0].health = 200
		assert_true(g.combat.play(0, 0), "[%s] played 1 card to enable combat undo" % lang_code)
		assert_true(g.combat.can_undo(), "[%s] combat.can_undo() is true" % lang_code)
		g.combat.state.exhaust = [{"uid": 999, "card_id": "strike"}]
		g.combat.state.qi_gauge = 0
		g.show_battle()
		await _settle_frames(2)

		var energy_orb: Control = g.root.find_child("EnergyOrb", true, false) as Control
		var discard_chip: Control = g.root.find_child("DiscardPileChip", true, false) as Control
		var exhaust_chip: Control = g.root.find_child("ExhaustPileChip", true, false) as Control
		var ult_btn: Button = g.root.find_child("UltimateQiMeter", true, false) as Button
		var undo_btn: Button = g.root.find_child("CombatUndoBtn", true, false) as Button
		assert_not_null(energy_orb, "[%s] EnergyOrb present" % lang_code)
		assert_not_null(discard_chip, "[%s] DiscardPileChip present" % lang_code)
		assert_not_null(exhaust_chip, "[%s] ExhaustPileChip present" % lang_code)
		assert_not_null(ult_btn, "[%s] UltimateQiMeter present" % lang_code)
		assert_not_null(undo_btn, "[%s] CombatUndoBtn present" % lang_code)

		assert_eq(energy_orb.custom_minimum_size, Vector2(54, 54), "[%s] EnergyOrb is 54x54" % lang_code)
		assert_eq(discard_chip.custom_minimum_size, Vector2(56, 46), "[%s] DiscardPileChip is 56x46" % lang_code)
		assert_eq(exhaust_chip.custom_minimum_size, Vector2(50, 46), "[%s] ExhaustPileChip is 50x46" % lang_code)
		assert_eq(ult_btn.custom_minimum_size, Vector2(48, 46), "[%s] UltimateQiMeter is 48x46" % lang_code)

		var bolt: GameIcon = ult_btn.find_child("QiBoltIcon", true, false) as GameIcon
		var tag_lbl: Label = ult_btn.find_child("UltimateQiTag", true, false) as Label
		var pct_lbl: Label = ult_btn.find_child("UltimateQiLabel", true, false) as Label
		assert_not_null(bolt, "[%s] QiBoltIcon present" % lang_code)
		assert_eq(bolt.custom_minimum_size, Vector2(13.0, 13.0), "[%s] QiBoltIcon remains 13x13" % lang_code)
		assert_not_null(tag_lbl, "[%s] UltimateQiTag present when uncharged" % lang_code)
		assert_eq(tag_lbl.text, g.t("ui.cast_ultimate"), "[%s] UltimateQiTag displays localized ultimate tag" % lang_code)
		assert_not_null(pct_lbl, "[%s] UltimateQiLabel present" % lang_code)
		assert_eq(pct_lbl.text, "0%", "[%s] UltimateQiLabel shows 0%%" % lang_code)

		var status_row: HBoxContainer = energy_orb.get_parent() as HBoxContainer
		assert_not_null(status_row, "[%s] status_row found" % lang_code)
		assert_eq(status_row.get_child_count(), 7, "[%s] all 7 HUD widgets present" % lang_code)
		var min_w: float = status_row.get_combined_minimum_size().x
		assert_true(min_w <= 366.0, "[%s] 7-widget status_row width <= 366.0 (got %.1f)" % [lang_code, min_w])

		g._leave_battle()
		_teardown_game(g)

# ------------------------------------------------------------------------------
# 8. Modal/Mid-Run Icon, Typography, Deck Compass & Localization Unity
# ------------------------------------------------------------------------------

func test_modal_icons_typography_spirit_pill_and_emoji_free_ui_text():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 5)

		# 1. Pile Inspector LiveDeckOraclePanel (>= 10pt + vector icons, zero emojis)
		g.begin_battle(0)
		g._battle_screen.show_pile_inspector("ui.pile_draw_title", g.combat.state.draw)
		await _settle_frames(2)
		var inspector: Node = g.overlay.get_node_or_null("PileInspector")
		assert_not_null(inspector, "[%s] PileInspector opened" % lang_code)
		var oracle: Node = inspector.find_child("LiveDeckOraclePanel", true, false)
		assert_not_null(oracle, "[%s] LiveDeckOraclePanel present" % lang_code)
		assert_true(oracle.find_child("OracleOrbIcon", true, false) is GameIcon, "[%s] OracleOrbIcon is GameIcon" % lang_code)
		assert_true(oracle.find_child("OracleAtkIcon", true, false) is GameIcon, "[%s] OracleAtkIcon is GameIcon" % lang_code)
		assert_true(oracle.find_child("OracleDefIcon", true, false) is GameIcon, "[%s] OracleDefIcon is GameIcon" % lang_code)
		var forecast_lbl: Label = inspector.find_child("DrawPileForecastLabel", true, false) as Label
		assert_not_null(forecast_lbl, "[%s] DrawPileForecastLabel present" % lang_code)
		assert_gte(forecast_lbl.get_theme_font_size("font_size"), 10, "[%s] DrawPileForecastLabel >= 10pt" % lang_code)
		var orc_lbls: Array[Label] = []
		_collect_labels(oracle, orc_lbls)
		for l in orc_lbls:
			assert_gte(l.get_theme_font_size("font_size"), 10, "[%s] Oracle label '%s' >= 10pt" % [lang_code, l.text])
			for em in FORBIDDEN_EMOJIS:
				assert_false(em in l.text, "[%s] Oracle label has no emoji '%s'" % [lang_code, em])
		g._battle_screen._clear_pile_inspector()
		g._leave_battle()
		await _settle_frames(1)

		# 2. Deck Upgrade Info Button uses vector eye icon
		g.show_deck_upgrade(func(): pass)
		await _settle_frames(2)
		var diff_btn: Button = g.root.find_child("UpgradeDiffBtn_strike", true, false) as Button
		assert_not_null(diff_btn, "[%s] UpgradeDiffBtn_strike present" % lang_code)
		assert_eq(diff_btn.text, "", "[%s] UpgradeDiffBtn_strike has empty text (no emoji)" % lang_code)
		var eye_icon: GameIcon = diff_btn.find_child("UpgradeDiffIcon", true, false) as GameIcon
		assert_not_null(eye_icon, "[%s] UpgradeDiffIcon is GameIcon" % lang_code)
		assert_eq(eye_icon.kind, "eye", "[%s] UpgradeDiffIcon uses 'eye' kind" % lang_code)

		# 3. Deck Synergy Compass renders Spirit pill (spiritSurge, shadowClone, bloodPact, strike = 4 spirit; ward = 1 stone)
		g.profile.deck = ["spiritSurge", "shadowClone", "bloodPact", "strike", "ward"]
		var holder := VBoxContainer.new()
		g.root.add_child(holder)
		var compass: Control = g._shop_deck_screen._render_archetype_synergy_compass(holder)
		var pills_box: Node = compass.find_child("DeckSynergyElementPills", true, false)
		assert_not_null(pills_box, "[%s] DeckSynergyElementPills present" % lang_code)
		var pill_texts: Array[String] = []
		_collect_texts(pills_box, pill_texts)
		var expected_spirit: String = g.tf("ui.elem_pill_spirit", 4)
		assert_true(pill_texts.has(expected_spirit), "[%s] DeckSynergyElementPills includes '%s' (got %s)" % [lang_code, expected_spirit, str(pill_texts)])

		# 4. BattleChronicleModal renders vector icons & zero emojis
		g.begin_battle(0)
		g.combat.state.stats["turn_damage"] = [12, 18]
		g._rewards_screen._show_battle_chronicle_modal()
		await _settle_frames(2)
		var chron: Node = g.overlay.get_node_or_null("BattleChronicleModal")
		assert_not_null(chron, "[%s] BattleChronicleModal opened" % lang_code)
		for icon_nm in ["ChronicleDmgIcon", "ChronicleBlkIcon", "ChronicleCardsIcon", "ChronicleMvpIcon", "ChronicleTurnsIcon"]:
			assert_true(chron.find_child(icon_nm, true, false) is GameIcon, "[%s] %s is GameIcon" % [lang_code, icon_nm])
		var chron_texts: Array[String] = []
		_collect_texts(chron, chron_texts)
		for t in chron_texts:
			for em in FORBIDDEN_EMOJIS:
				assert_false(em in t, "[%s] BattleChronicleModal has no emoji '%s' in '%s'" % [lang_code, em, t])
		chron.get_parent().remove_child(chron)
		chron.free()
		g._leave_battle()
		await _settle_frames(1)

		# 5. SamsaraModal & UI_TEXT keys free of forbidden emojis
		g.show_samsara_modal()
		await _settle_frames(2)
		var sam: Node = g.overlay.get_node_or_null("SamsaraModal")
		assert_not_null(sam, "[%s] SamsaraModal opened" % lang_code)
		var sam_texts: Array[String] = []
		_collect_texts(sam, sam_texts)
		for t in sam_texts:
			for em in FORBIDDEN_EMOJIS:
				assert_false(em in t, "[%s] SamsaraModal has no emoji '%s' in '%s'" % [lang_code, em, t])
		sam.get_parent().remove_child(sam)
		sam.free()

		var audited_keys: Array[String] = [
			"ui.samsara_modal_kept", "ui.samsara_modal_reset", "ui.samsara_modal_gain",
			"ui.inscribe_slot_locked", "ui.combat_great_wheel_float", "ui.combat_great_wheel_toast",
			"ui.combat_boon_roots", "ui.combat_boon_thunder", "ui.combat_boon_pure_mind",
			"ui.combat_boon_phoenix", "ui.combat_arch_proc_wind", "ui.combat_arch_proc_fire",
			"ui.combat_dmg_lethal_fmt", "ui.combat_dmg_pierce_fmt", "ui.combat_shatter_toast",
			"ui.combat_dodge_toast", "ui.combat_undying_toast", "ui.combat_mark_toast",
			"ui.combat_counterspell_toast", "ui.combat_absorb_burn_toast", "ui.combat_enrage_toast",
			"ui.combat_soul_tide_toast", "ui.combat_mirror_built_toast", "ui.familiar_fox_label",
			"ui.chronicle_stat_dmg", "ui.chronicle_stat_blk", "ui.chronicle_stat_cards",
			"ui.chronicle_stat_mvp", "ui.chronicle_stat_turns", "ui.season_1_name",
			"ui.ultimate_cinematic_banner", "ui.recap_mvp_impact_fmt", "ui.recap_mvp_count_fmt",
			"ui.elem_pill_spirit"
		]
		for k in audited_keys:
			assert_true(SpiritContent.UI_TEXT.has(k), "UI_TEXT defines '%s'" % k)
			var val: String = g.content.ui(k, lang_code)
			assert_false(val.is_empty(), "[%s] UI_TEXT['%s'] is non-empty" % [lang_code, k])
			for em in FORBIDDEN_EMOJIS:
				assert_false(em in val, "[%s] UI_TEXT['%s'] has no raw emoji '%s' (got '%s')" % [lang_code, k, em, val])

		_teardown_game(g)
