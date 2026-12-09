extends GutTest

# ==============================================================================
# Milestone #018: Final Pre-Launch Hardening
# - §1: Deck Ownership & 25-Card Invariant Hardening (Import, Presets, Purge, Recycle, Fusion)
# - §2: Unified Player Burn/Poison DoT Death-Defiance & Poison Combat Feedback / Chronicle
# - §3: Zero-Leak Chapter Transition Lifecycle (Skip, Mid-Transition Clear, Immediate Teardown)
# - §4: Clean Bilingual OAuth Provider-Disabled Error Localization & New UI_TEXT Coverage
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)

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
	g.test_seed_override = 18001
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

func _encode_deck(cards: Array) -> String:
	return "SPB1:%s" % Marshalls.utf8_to_base64(JSON.stringify(cards))

func _assert_deck_invariants(g: SpiritGame, deck: Array, context: String) -> void:
	assert_eq(deck.size(), 25, "%s: deck has exactly 25 cards" % context)
	var counts: Dictionary = {}
	for raw_cid in deck:
		var cid: String = str(raw_cid)
		var card_def: Dictionary = g.content.card(cid)
		assert_false(card_def.is_empty(), "%s: card '%s' exists in content" % [context, cid])
		assert_ne(str(card_def.get("rarity", "")), "Curse", "%s: Curse card '%s' not in deck" % [context, cid])
		counts[cid] = int(counts.get(cid, 0)) + 1
	for cid_key in counts.keys():
		var cid_str: String = str(cid_key)
		var in_deck_cnt: int = int(counts[cid_str])
		var owned_cnt: int = int(g.profile.collection.get(cid_str, 0))
		assert_true(in_deck_cnt <= owned_cnt, "%s: '%s' count (%d) <= collection (%d)" % [context, cid_str, in_deck_cnt, owned_cnt])

# ==============================================================================
# §1A. Deck Import Exploit Regression (Unowned, Excess Copies, Curse Cards)
# ==============================================================================

func test_deck_import_blocks_unowned_excess_and_curse_cards_and_syncs_preset():
	var g := _create_mounted_game("zh-Hans", 25)
	g.profile.collection = {"strike": 15, "ward": 12, "foxfire": 1}
	var initial_deck: Array = []
	for _i in range(13): initial_deck.append("strike")
	for _i in range(12): initial_deck.append("ward")
	g.profile.deck = initial_deck.duplicate()
	g.profile.active_deck_preset = 2
	g.profile.deck_presets = {
		"1": initial_deck.duplicate(),
		"2": initial_deck.duplicate(),
		"3": initial_deck.duplicate()
	}

	g.show_deck()
	await _settle_frames(2)
	g._show_import_deck_dialog()
	await _settle_frames(2)

	var modal: Node = g.overlay.get_node_or_null("DeckImportModal")
	assert_not_null(modal, "DeckImportModal opened")

	# Verify localized description (no inline English fallback)
	var modal_labels: Array[Label] = []
	_collect_labels(modal, modal_labels)
	var has_zh_desc := false
	for lbl in modal_labels:
		assert_false("Paste deck share code below:" in lbl.text, "No hardcoded English fallback in ZH DeckImportModal")
		if g.t("ui.deck_code_import_desc") in lbl.text:
			has_zh_desc = true
	assert_true(has_zh_desc, "DeckImportModal renders localized ui.deck_code_import_desc")

	var code_input: LineEdit = modal.find_child("DeckCodeInput", true, false) as LineEdit
	var confirm_btn: Button = modal.find_child("DeckImportConfirmBtn", true, false) as Button
	assert_not_null(code_input)
	assert_not_null(confirm_btn)

	# 1. Unowned Rare/Capstone card minting blocked
	var unowned_deck: Array = ["samadhiFire"]
	for _i in range(12): unowned_deck.append("strike")
	for _i in range(12): unowned_deck.append("ward")
	code_input.text = _encode_deck(unowned_deck)
	confirm_btn.pressed.emit()
	await _settle_frames(2)
	assert_not_null(g.overlay.get_node_or_null("DeckImportModal"), "Modal stays open on unowned card import")
	assert_eq(int(g.profile.collection.get("samadhiFire", 0)), 0, "Unowned capstone card is NOT minted into collection")
	assert_eq(g.profile.deck, initial_deck, "Profile deck remains unchanged on unowned card import")

	# 2. Excess copies beyond owned count blocked (owns 1 foxfire, tries to import 2)
	var excess_deck: Array = ["foxfire", "foxfire"]
	for _i in range(11): excess_deck.append("strike")
	for _i in range(12): excess_deck.append("ward")
	code_input.text = _encode_deck(excess_deck)
	confirm_btn.pressed.emit()
	await _settle_frames(2)
	assert_not_null(g.overlay.get_node_or_null("DeckImportModal"), "Modal stays open on excess copies import")
	assert_eq(int(g.profile.collection.get("foxfire", 0)), 1, "Excess copies are NOT minted into collection")
	assert_eq(g.profile.deck, initial_deck, "Profile deck remains unchanged on excess copies import")

	# 3. Curse card blocked even if collection artificially had it
	g.profile.collection["void_curse"] = 1
	var curse_deck: Array = ["void_curse"]
	for _i in range(12): curse_deck.append("strike")
	for _i in range(12): curse_deck.append("ward")
	code_input.text = _encode_deck(curse_deck)
	confirm_btn.pressed.emit()
	await _settle_frames(2)
	assert_not_null(g.overlay.get_node_or_null("DeckImportModal"), "Modal stays open on Curse card import")
	assert_eq(g.profile.deck, initial_deck, "Profile deck remains unchanged on Curse card import")
	g.profile.collection.erase("void_curse")

	# 4. Valid owned deck imports cleanly and syncs active preset + entry snapshot
	var valid_deck: Array = ["foxfire"]
	for _i in range(14): valid_deck.append("strike")
	for _i in range(10): valid_deck.append("ward")
	code_input.text = _encode_deck(valid_deck)
	confirm_btn.pressed.emit()
	await _settle_frames(2)
	assert_null(g.overlay.get_node_or_null("DeckImportModal"), "Modal closes on valid owned import")
	assert_eq(g.profile.deck, valid_deck, "Valid owned deck applied to profile.deck")
	assert_eq(g.profile.deck_presets["2"], valid_deck, "Valid import syncs active preset slot 2")
	assert_eq(g._deck_entry_snapshot, valid_deck, "Valid import updates _deck_entry_snapshot")
	_assert_deck_invariants(g, g.profile.deck, "post-valid-import")

	_teardown_game(g)

# ==============================================================================
# §1B. Cross-Preset Reconciliation (Preset Switching, Purge, Recycle, Fusion, Confirm/Exit/Auto/Hero)
# ==============================================================================

func test_deck_preset_switching_and_consumption_reconcile_all_presets():
	var g := _create_mounted_game("en", 25)
	g.profile.collection = {"strike": 15, "ward": 15, "foxfire": 1, "samadhiFire": 1, "cinderHex": 1}
	var shared_deck: Array = ["foxfire", "samadhiFire", "cinderHex"]
	for _i in range(11): shared_deck.append("strike")
	for _i in range(11): shared_deck.append("ward")

	g.profile.active_deck_preset = 1
	g.profile.deck = shared_deck.duplicate()
	g.profile.deck_presets = {
		"1": shared_deck.duplicate(),
		"2": ["strike", "ward", "foxfire"], # Deliberately <12 cards to verify bypass removal
		"3": shared_deck.duplicate() + ["void_curse", "phantomSlash", "strike"] # Deliberately >25 + Curse + unowned
	}

	# 1. Preset switching reconciles <12, >25, Curse, and unowned cards unconditionally
	g.show_deck()
	await _settle_frames(2)
	var toggle_btn: Button = g.root.find_child("DeckToolsToggleBtn", true, false) as Button
	if toggle_btn != null and g.root.find_child("DeckToolsDrawer", true, false) == null:
		toggle_btn.pressed.emit()
		await _settle_frames(2)
	var p2_btn: Button = g.root.find_child("PresetBtn_2", true, false) as Button
	assert_not_null(p2_btn, "PresetBtn_2 exists")
	p2_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.active_deck_preset), 2, "Switched to Preset 2")
	_assert_deck_invariants(g, g.profile.deck, "preset-2-under-12-reconciled")
	assert_eq(g.profile.deck_presets["2"], g.profile.deck, "Preset 2 persisted reconciled 25-card deck")

	var p3_btn: Button = g.root.find_child("PresetBtn_3", true, false) as Button
	assert_not_null(p3_btn, "PresetBtn_3 exists")
	p3_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.active_deck_preset), 3, "Switched to Preset 3")
	_assert_deck_invariants(g, g.profile.deck, "preset-3-over-25-curse-unowned-reconciled")
	assert_false(g.profile.deck.has("void_curse"), "Curse stripped on preset switch")
	assert_false(g.profile.deck.has("phantomSlash"), "Unowned card stripped on preset switch")

	# Reset all 3 presets to contain foxfire + samadhiFire + cinderHex
	g.profile.active_deck_preset = 1
	g.profile.deck = shared_deck.duplicate()
	g.profile.deck_presets["1"] = shared_deck.duplicate()
	g.profile.deck_presets["2"] = shared_deck.duplicate()
	g.profile.deck_presets["3"] = shared_deck.duplicate()

	# 2. Deck Purge on Preset 1 reconciles inactive Preset 2 & 3 (no ghost card resurrection)
	g.show_deck_purge(func(): pass, 0)
	await _settle_frames(2)
	var purge_buttons: Array[Button] = []
	_collect_buttons(g.root, purge_buttons)
	# Find the purge button on the foxfire row
	var foxfire_name: String = g.content.text(g.content.card("foxfire").nameKey, g.lang)
	var foxfire_purge_btn: Button = null
	for b in purge_buttons:
		if b.text == g.t("ui.purge_confirm") and b.get_parent() != null:
			var row_labels: Array[Label] = []
			_collect_labels(b.get_parent(), row_labels)
			for rl in row_labels:
				if foxfire_name in rl.text:
					foxfire_purge_btn = b
					break
		if foxfire_purge_btn != null:
			break
	assert_not_null(foxfire_purge_btn, "Found purge button for foxfire")
	foxfire_purge_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.collection.get("foxfire", 0)), 0, "foxfire removed from collection after purge")
	for slot_key in ["1", "2", "3"]:
		var slot_deck: Array = g.profile.deck_presets[slot_key]
		assert_false(slot_deck.has("foxfire"), "Preset %s does not retain purged foxfire" % slot_key)
		_assert_deck_invariants(g, slot_deck, "post-purge-preset-%s" % slot_key)

	# 3. Shop Card Exchange Recycle reconciles inactive Preset 2 & 3
	g.shop_tab = "exchange"
	g.show_shop()
	await _settle_frames(2)
	var recycle_btn: Button = g.root.find_child("RecycleBtn_samadhiFire", true, false) as Button
	assert_not_null(recycle_btn, "RecycleBtn_samadhiFire exists in shop exchange tab")
	recycle_btn.pressed.emit()
	await _settle_frames(2)
	var recycle_modal: Node = g.overlay.get_node_or_null("ShopConfirmRecycle")
	assert_not_null(recycle_modal, "ShopConfirmRecycle modal opened")
	var recycle_btns: Array[Button] = []
	_collect_buttons(recycle_modal, recycle_btns)
	var recycle_ok: Button = null
	for b in recycle_btns:
		if b.text == g.t("ui.confirm_ok"):
			recycle_ok = b
			break
	assert_not_null(recycle_ok, "ShopConfirmRecycle confirm button found")
	recycle_ok.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.collection.get("samadhiFire", 0)), 0, "samadhiFire removed from collection after recycle")
	for slot_key in ["1", "2", "3"]:
		var slot_deck: Array = g.profile.deck_presets[slot_key]
		assert_false(slot_deck.has("samadhiFire"), "Preset %s does not retain recycled samadhiFire" % slot_key)
		_assert_deck_invariants(g, slot_deck, "post-recycle-preset-%s" % slot_key)

	# 4. Camp Card Fusion reconciles inactive Preset 2 & 3
	g.profile.gold = 300
	g.profile.spirit_dust = 100
	# Ensure cinderHex is at index 0 and strike at index 1 in Preset 1, and cinderHex is also in Preset 2 & 3
	g.profile.collection["cinderHex"] = 1
	var pre_fuse_deck: Array = ["cinderHex"]
	for _i in range(12): pre_fuse_deck.append("strike")
	for _i in range(12): pre_fuse_deck.append("ward")
	g.profile.deck = pre_fuse_deck.duplicate()
	g.profile.deck_presets["1"] = pre_fuse_deck.duplicate()
	g.profile.deck_presets["2"] = pre_fuse_deck.duplicate()
	g.profile.deck_presets["3"] = pre_fuse_deck.duplicate()
	g.show_camp()
	await _settle_frames(2)
	g._camp_screen.show_card_fusion_modal()
	await _settle_frames(2)
	var fuse_modal: Node = g.overlay.get_node_or_null("CardFusionModal")
	assert_not_null(fuse_modal, "CardFusionModal opened")
	var opt0: Button = fuse_modal.find_child("CardFusionOptBtn_0", true, false) as Button
	var opt1: Button = fuse_modal.find_child("CardFusionOptBtn_1", true, false) as Button
	var synth_btn: Button = fuse_modal.find_child("CardFusionSynthesizeBtn", true, false) as Button
	assert_not_null(opt0)
	assert_not_null(opt1)
	assert_not_null(synth_btn)
	opt0.pressed.emit()
	opt1.pressed.emit()
	await _settle_frames(1)
	synth_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(int(g.profile.collection.get("cinderHex", 0)), 0, "cinderHex consumed by fusion")
	for slot_key in ["1", "2", "3"]:
		var slot_deck: Array = g.profile.deck_presets[slot_key]
		assert_false(slot_deck.has("cinderHex"), "Preset %s does not retain fused cinderHex" % slot_key)
		_assert_deck_invariants(g, slot_deck, "post-fusion-preset-%s" % slot_key)

	# 5. _is_valid_deck_snapshot rejects Curse cards; _auto_build_deck & _confirm_deck sync active preset
	var curse_snap: Array = ["void_curse"]
	for _i in range(24): curse_snap.append("strike")
	g.profile.collection["void_curse"] = 1
	assert_false(g._shop_deck_screen._is_valid_deck_snapshot(curse_snap), "_is_valid_deck_snapshot rejects Curse cards")
	g.profile.collection.erase("void_curse")

	g.profile.active_deck_preset = 2
	g._auto_build_deck()
	await _settle_frames(2)
	assert_eq(g.profile.deck_presets["2"], g.profile.deck, "_auto_build_deck syncs active preset")
	_assert_deck_invariants(g, g.profile.deck, "post-auto-build")

	_teardown_game(g)

# ==============================================================================
# §2. Unified DoT Death-Defiance & Poison Combat HUD / Chronicle Feedback
# ==============================================================================

func test_lethal_burn_and_poison_dot_trigger_death_defiance_and_preserve_semantics():
	var content := SpiritContent.new()
	var dummy_enc := {
		"id": "m18_dot_test",
		"chapter": 0,
		"nameKey": "enemy.shadowImp",
		"tier": "normal",
		"enemies": [{"id": "shadowImp", "nameKey": "enemy.shadowImp", "health": 80, "damage": 0, "mechanics": {}, "pattern": ["defend"]}]
	}

	for dot_kind in ["burn", "poison"]:
		# phoenixMail revival (and Shield bypass / no player_hit event)
		var c1 := SpiritCombat.new(content)
		var events1: Array = []
		c1.event.connect(func(k: String, p: Dictionary): events1.append({"kind": k, "payload": p}))
		c1.create(1810, dummy_enc, content.raw.startingDeck, 60, {}, ["phoenixMail"])
		c1.state.enemies[0].intent = {"kind": "defend", "amount": 0}
		c1.state.player.health = 4
		c1.state.player.shield = 20
		c1.state.player[dot_kind] = 5
		c1.end_turn()
		assert_eq(c1.state.phase, "player", "Lethal %s revives via phoenixMail" % dot_kind)
		assert_eq(int(c1.state.player.health), 15, "phoenixMail restores 15 HP on lethal %s" % dot_kind)
		assert_true(bool(c1.state.phoenix_used), "phoenix_used marked true after lethal %s" % dot_kind)
		var saw_dot := false
		var saw_pm := false
		var saw_player_hit := false
		for ev in events1:
			if ev.kind == "player_%s" % dot_kind: saw_dot = true
			if ev.kind == "equipment" and str(ev.payload.get("id", "")) == "phoenixMail": saw_pm = true
			if ev.kind == "player_hit": saw_player_hit = true
		assert_true(saw_dot, "player_%s event emitted" % dot_kind)
		assert_true(saw_pm, "phoenixMail equipment event emitted on lethal %s" % dot_kind)
		assert_false(saw_player_hit, "DoT %s does not emit player_hit" % dot_kind)

		# phoenixFeather revival
		var c2 := SpiritCombat.new(content)
		var events2: Array = []
		c2.event.connect(func(k: String, p: Dictionary): events2.append({"kind": k, "payload": p}))
		c2.create(1811, dummy_enc, content.raw.startingDeck, 60, {}, [], {}, {}, ["phoenixFeather"])
		c2.state.enemies[0].intent = {"kind": "defend", "amount": 0}
		c2.state.player.health = 3
		c2.state.player[dot_kind] = 4
		c2.end_turn()
		assert_eq(c2.state.phase, "player", "Lethal %s revives via phoenixFeather" % dot_kind)
		assert_eq(int(c2.state.player.health), 12, "phoenixFeather restores 20%% max HP (12) on lethal %s" % dot_kind)
		assert_true(events2.any(func(e): return e.kind == "relic" and str(e.payload.get("id", "")) == "phoenixFeather"),
			"phoenixFeather relic event emitted on lethal %s" % dot_kind)

		# phoenix_rebirth Destiny Boon revival
		var c3 := SpiritCombat.new(content)
		var events3: Array = []
		c3.event.connect(func(k: String, p: Dictionary): events3.append({"kind": k, "payload": p}))
		c3.create(1812, dummy_enc, content.raw.startingDeck, 60, {}, [], {}, {}, [], {"destiny_boons": ["phoenix_rebirth"]})
		c3.state.enemies[0].intent = {"kind": "defend", "amount": 0}
		c3.state.player.health = 2
		c3.state.player[dot_kind] = 4
		c3.end_turn()
		assert_eq(c3.state.phase, "player", "Lethal %s revives via phoenix_rebirth" % dot_kind)
		assert_eq(int(c3.state.player.health), 15, "phoenix_rebirth restores 15 HP on lethal %s" % dot_kind)
		assert_true(bool(c3.state.phoenix_rebirth_used), "phoenix_rebirth_used marked true")
		assert_true(events3.any(func(e): return e.kind == "destiny_boon_proc" and str(e.payload.get("id", "")) == "phoenix_rebirth"),
			"phoenix_rebirth destiny_boon_proc event emitted on lethal %s" % dot_kind)

func test_battle_hud_poison_and_burn_feedback_and_chronicle_bilingual():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 25)
		g.begin_battle(0)
		await _settle_frames(2)

		g._battle_screen._combat_event("player_burn", {"amount": 4})
		g._battle_screen._combat_event("player_poison", {"amount": 3})
		g._battle_screen._combat_event("boss_mechanic", {"enemy": 0, "kind": "poison_on_hit", "amount": 2})
		await _settle_frames(1)

		var overlay_labels: Array[Label] = []
		_collect_labels(g.overlay, overlay_labels)
		var texts: Array[String] = []
		for lbl in overlay_labels:
			texts.append(lbl.text)
			assert_false("♨" in lbl.text, "[%s] No raw ♨ symbol in battle toast/floating text" % lang_code)

		var expected_burn: String = g.tf("ui.combat_player_burn_toast", 4)
		var expected_poison: String = g.tf("ui.combat_player_poison_toast", 3)
		var expected_float_poison: String = g.tf("ui.combat_float_poison_fmt", 2)
		var expected_poison_hit: String = g.tf("ui.combat_poison_on_hit_toast", 2)

		assert_true(texts.has(expected_burn), "[%s] player_burn displays localized text '%s'" % [lang_code, expected_burn])
		assert_true(texts.has(expected_poison), "[%s] player_poison displays localized text '%s'" % [lang_code, expected_poison])
		assert_true(texts.has(expected_float_poison), "[%s] poison_on_hit displays floating text '%s'" % [lang_code, expected_float_poison])
		assert_true(texts.has(expected_poison_hit), "[%s] poison_on_hit displays toast '%s'" % [lang_code, expected_poison_hit])

		# Battle Chronicle formatting for player_poison
		var log_line: String = g._rewards_screen._format_battle_log_entry({"kind": "player_poison", "payload": {"amount": 3}})
		assert_eq(log_line, g.tf("ui.log_player_poison_fmt", 3), "[%s] Battle Chronicle formats player_poison" % lang_code)
		assert_false(log_line.is_empty(), "[%s] Battle Chronicle player_poison line non-empty" % lang_code)

		_teardown_game(g)

# ==============================================================================
# §3. Zero-Leak Chapter Transition Lifecycle (Skip, Mid-Clear, Immediate Teardown)
# ==============================================================================

func test_chapter_transition_skip_mid_clear_and_unskipped_teardown():
	# Case A: Skip button completes cleanly
	var g1 := _create_mounted_game("en", 25)
	var completed := [false]
	g1.show_chapter_transition(0, 1, func(): completed[0] = true)
	await _settle_frames(1)
	var skip_btn: Button = g1.root.find_child("ChapterTransitionSkipBtn", true, false) as Button
	assert_not_null(skip_btn, "ChapterTransitionSkipBtn rendered")
	skip_btn.pressed.emit()
	await _settle_frames(1)
	assert_true(completed[0], "Chapter transition Skip invokes on_complete callback")
	assert_eq(g1.current_map_chapter, 1, "Chapter transition Skip advances current_map_chapter")
	_teardown_game(g1)

	# Case B: Unskipped immediate teardown (tweens active -> tree_exiting cleans up without leak)
	var g2 := _create_mounted_game("zh-Hans", 25)
	g2.show_chapter_transition(1, 2, func(): pass)
	await _settle_frames(1)
	assert_not_null(g2.root.find_child("ChapterTransitionLayer", true, false), "ChapterTransitionLayer active before immediate teardown")
	_teardown_game(g2)

	# Case C: Mid-transition external screen rebuild (_clear()) cancels cleanly without firing callback
	var g3 := _create_mounted_game("en", 25)
	var stale_called := [false]
	g3.show_chapter_transition(1, 2, func(): stale_called[0] = true)
	await _settle_frames(1)
	await g3.show_map()
	await _settle_frames(2)
	assert_false(stale_called[0], "External screen rebuild cancels chapter transition callback")
	_teardown_game(g3)

# ==============================================================================
# §4. Clean Bilingual OAuth Provider-Disabled Error Localization & New UI_TEXT Keys
# ==============================================================================

func test_oauth_provider_disabled_error_localization_and_m18_ui_text_keys():
	var apple_zh: String = SupabaseClient._format_provider_disabled_error("apple", "zh-Hans")
	var google_zh: String = SupabaseClient._format_provider_disabled_error("google", "zh-Hans")
	var apple_en: String = SupabaseClient._format_provider_disabled_error("apple", "en")
	var google_en: String = SupabaseClient._format_provider_disabled_error("google", "en")
	var custom_en: String = SupabaseClient._format_provider_disabled_error("discord", "en")

	for msg in [apple_zh, google_zh, apple_en, google_en, custom_en]:
		assert_false("Supabase" in msg, "Localized auth error never leaks internal 'Supabase' jargon: %s" % msg)
		assert_false("Provider not enabled" in msg, "Localized auth error never leaks raw mixed English suffix: %s" % msg)

	assert_true("Apple" in apple_zh and "暂未开启" in apple_zh, "ZH Apple provider error formatted cleanly")
	assert_true("Google" in google_zh and "暂未开启" in google_zh, "ZH Google provider error formatted cleanly")
	assert_true("Apple" in apple_en and "unavailable" in apple_en, "EN Apple provider error formatted cleanly")
	assert_true("Google" in google_en and "unavailable" in google_en, "EN Google provider error formatted cleanly")
	assert_true("Discord" in custom_en and "unavailable" in custom_en, "EN custom provider capitalized cleanly")

	# EN strings must contain zero CJK characters
	for en_msg in [apple_en, google_en, custom_en]:
		for i in range(en_msg.length()):
			var code: int = en_msg.unicode_at(i)
			assert_false(code >= 0x4E00 and code <= 0x9FFF, "EN auth error contains no CJK characters: %s" % en_msg)

	# All 8 new M18 UI_TEXT keys exist in both zh-Hans and en
	var required_keys: Array[String] = [
		"ui.deck_import_unowned_toast",
		"ui.deck_import_curse_blocked",
		"ui.combat_player_burn_toast",
		"ui.combat_player_poison_toast",
		"ui.combat_float_poison_fmt",
		"ui.combat_poison_on_hit_toast",
		"ui.log_player_poison_fmt",
		"ui.auth_provider_disabled_fmt"
	]
	for key in required_keys:
		assert_true(SpiritContent.UI_TEXT.has(key), "UI_TEXT contains key '%s'" % key)
		var entry: Dictionary = SpiritContent.UI_TEXT[key]
		var zh_val: String = str(entry.get("zh-Hans", ""))
		var en_val: String = str(entry.get("en", ""))
		assert_false(zh_val.is_empty(), "UI_TEXT['%s']['zh-Hans'] non-empty" % key)
		assert_false(en_val.is_empty(), "UI_TEXT['%s']['en'] non-empty" % key)
		assert_eq(zh_val.count("%"), en_val.count("%"), "UI_TEXT['%s'] format placeholder count matches" % key)

func test_celestial_badge_deterministic_when_pinned_and_bestiary_localized():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 20)
		g.test_day_override = 20000
		var info: Dictionary = g._camp_screen._get_celestial_info()
		assert_eq(str(info.get("name", "")), g.t("ui.celestial_noon"), "[%s] Pinned test_day_override deterministically selects Noon" % lang_code)
		var tier_str: String = g.tf("ui.bestiary_tier_fmt", 2)
		var slain_str: String = g.tf("ui.bestiary_slain_fmt", 5)
		var bonus_str: String = g.t("ui.bestiary_bonus_dmg")
		assert_false(tier_str.is_empty() or slain_str.is_empty() or bonus_str.is_empty(), "[%s] Bestiary UI_TEXT strings non-empty" % lang_code)
		if lang_code == "zh-Hans":
			assert_false("Tier" in tier_str, "ZH bestiary tier does not leak English 'Tier'")
			assert_false("DMG" in bonus_str, "ZH bestiary mastery bonus does not leak English 'DMG'")
		_teardown_game(g)

