extends GutTest

# Milestone #019 Regression Suite:
# P0 Save/Cloud Merge, Economy, Account Deletion, OAuth PKCE, IAP Auth Gate & Save Invariants

var content: SpiritContent
var _had_save: bool = false
var _save_backup: String = ""
var _had_bak: bool = false
var _bak_backup: String = ""
var _had_session: bool = false
var _session_backup: String = ""

class CountingBillingProvider extends RefCounted:
	var calls: int = 0
	var result: Dictionary = {}

	func _init(res: Dictionary = {"ok": true, "receipt": "rcpt_m19", "transaction_id": "tx_m19"}) -> void:
		result = res

	func purchase(_product_id: String) -> Dictionary:
		calls += 1
		return result

func before_all() -> void:
	content = SpiritContent.new()
	_had_save = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save:
		_save_backup = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()
	_had_bak = FileAccess.file_exists(SpiritSave.PATH + ".bak")
	if _had_bak:
		_bak_backup = FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.READ).get_as_text()
	_had_session = FileAccess.file_exists(SupabaseClient.SESSION_PATH)
	if _had_session:
		_session_backup = FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.READ).get_as_text()

func after_each() -> void:
	SupabaseClient.clear_delete_auth_user_override()
	SupabaseClient.clear_pkce_verifier()
	SupabaseClient.clear_session()
	SupabaseClient.force_offline_for_test = false
	PurchaseService.clear_provider()
	PurchaseService.clear_verify_override()
	PurchaseService.clear_receipts()

func after_all() -> void:
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_save_backup)
	elif FileAccess.file_exists(SpiritSave.PATH):
		DirAccess.remove_absolute(SpiritSave.PATH)
	if _had_bak:
		FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.WRITE).store_string(_bak_backup)
	elif FileAccess.file_exists(SpiritSave.PATH + ".bak"):
		DirAccess.remove_absolute(SpiritSave.PATH + ".bak")
	if _had_session:
		FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.WRITE).store_string(_session_backup)
	else:
		SupabaseClient.clear_session()

# ------------------------------------------------------------------------------
# B1: Cloud Merge Anti-Duplication & Cloud-Only Progress Preservation
# ------------------------------------------------------------------------------

func test_b1_cloud_merge_prevents_currency_duplication_and_preserves_cloud_progress() -> void:
	# Player bought items locally (newer timestamp 2000, spent gold/jade/dust).
	# Older cloud snapshot (timestamp 1000) still has higher currency balances AND cloud-only progress.
	var local_p: Dictionary = SpiritSave.defaults(content)
	local_p.updated_at = 2000
	local_p.gold = 50
	local_p.spirit_jade = 5
	local_p.spirit_dust = 10
	local_p.unlocked = 25
	local_p.deck = local_p.deck.duplicate()
	local_p.collection["emberClaw"] = 2
	local_p.relics = ["foxCharm"]
	local_p.achievements_unlocked = {"local_ach": true}
	local_p.achievements_claimed = {"local_ach": true}
	local_p.card_mastery = {"strike": 15}
	local_p.foil_cards = ["strike"]
	local_p.awakened_cards = ["strike"]
	local_p.claimed_stage_events = ["stage_5"]
	local_p.hero_masteries = {"fox_spirit": {"xp": 400}}

	var cloud_p: Dictionary = SpiritSave.defaults(content)
	cloud_p.updated_at = 1000
	cloud_p.gold = 900
	cloud_p.spirit_jade = 300
	cloud_p.spirit_dust = 250
	cloud_p["card_dust"] = 99
	cloud_p.unlocked = 40
	cloud_p.cultivation_realm = 3
	cloud_p.samsara_count = 2
	cloud_p.collection["samadhiFire"] = 3
	cloud_p.collection["emberClaw"] = 1
	cloud_p.relics = ["windChime"]
	cloud_p.rune_inventory = {"rune_burn": 4}
	cloud_p.equipment_owned = ["jade_pendant"]
	cloud_p.equipment_tiers = {"jade_pendant": 3}
	cloud_p.achievements_unlocked = {"cloud_ach": true}
	cloud_p.achievements_claimed = {"cloud_ach": true}
	cloud_p.card_mastery = {"strike": 10, "foxfire": 45}
	cloud_p.foil_cards = ["foxfire"]
	cloud_p.awakened_cards = ["foxfire"]
	cloud_p.bestiary_kills = {"m_s001": 12}
	cloud_p.claimed_stage_events = ["stage_10"]
	cloud_p.compendium_milestones_claimed = ["milestone_1"]
	cloud_p.lethal_puzzles_cleared = ["puzzle_01"]
	cloud_p.hero_masteries = {"fox_spirit": {"xp": 200}, "stone_sentinel": {"xp": 600}}
	cloud_p.season_pass = {"season_id": 1, "xp": 1200, "claimed_free": [1, 2], "claimed_premium": [1], "is_premium": true}
	cloud_p.seven_day_journey = {"unlocked_day": 5, "claimed": ["day1", "day2"], "progress": {}}
	cloud_p.novice_journey = {"claimed": ["n1"]}
	cloud_p.curse_run = {"selected": "", "floors": {}, "records": {"c1": 8}, "cleared": ["c1"]}
	cloud_p.world_event_record = {"period": 3, "claimed": true, "badges": ["badge_a"]}
	cloud_p.daily_trial_record = {"day": 10, "stage": 5, "badges": 2, "best_stage": 14, "streak": 3, "streak_claimed": [3], "history": []}
	cloud_p.account.provider = "apple"
	cloud_p.account.user_id = "apple_cloud_uid"
	cloud_p.account.email = "cloud@icloud.com"

	var merged: Dictionary = SpiritSave.merge_profiles(local_p, cloud_p)

	# Anti-duplication: spent currencies stay at newer local balance, NEVER restored from older cloud
	assert_eq(int(merged.gold), 50, "Newer local gold is authoritative; older cloud gold is not restored")
	assert_eq(int(merged.spirit_jade), 5, "Newer local spirit_jade is authoritative; older cloud jade is not restored")
	assert_eq(int(merged.spirit_dust), 10, "Newer local spirit_dust is authoritative; older cloud dust is not restored")
	assert_false(merged.has("card_dust"), "Legacy card_dust key erased on merge")

	# Cloud-only permanent progression is preserved monotonically
	assert_eq(int(merged.unlocked), 40, "Higher unlocked stage preserved from cloud")
	assert_eq(int(merged.cultivation_realm), 3, "Higher cultivation_realm preserved from cloud")
	assert_eq(int(merged.samsara_count), 2, "Higher samsara_count preserved from cloud")
	assert_eq(int(merged.collection.get("samadhiFire", 0)), 3, "Cloud-only collection cards preserved")
	assert_eq(int(merged.collection.get("emberClaw", 0)), 2, "Higher local collection count kept")
	assert_true(merged.relics.has("foxCharm") and merged.relics.has("windChime"), "Relics unioned from both profiles")
	assert_eq(int(merged.rune_inventory.get("rune_burn", 0)), 4, "Cloud-only rune_inventory preserved")
	assert_true(merged.equipment_owned.has("jade_pendant"), "Cloud-only equipment_owned preserved")
	assert_eq(int(merged.equipment_tiers.get("jade_pendant", 0)), 3, "Cloud-only equipment_tiers preserved")
	assert_true(merged.achievements_unlocked.has("local_ach") and merged.achievements_unlocked.has("cloud_ach"), "achievements_unlocked unioned")
	assert_true(merged.achievements_claimed.has("local_ach") and merged.achievements_claimed.has("cloud_ach"), "achievements_claimed unioned")
	assert_eq(int(merged.card_mastery.get("strike", 0)), 15, "Higher card_mastery count kept")
	assert_eq(int(merged.card_mastery.get("foxfire", 0)), 45, "Cloud-only card_mastery preserved")
	assert_true(merged.foil_cards.has("strike") and merged.foil_cards.has("foxfire"), "foil_cards unioned")
	assert_true(merged.awakened_cards.has("strike") and merged.awakened_cards.has("foxfire"), "awakened_cards unioned")
	assert_eq(int(merged.bestiary_kills.get("m_s001", 0)), 12, "Cloud-only bestiary_kills preserved")
	assert_true(merged.claimed_stage_events.has("stage_5") and merged.claimed_stage_events.has("stage_10"), "claimed_stage_events unioned")
	assert_true(merged.compendium_milestones_claimed.has("milestone_1"), "compendium_milestones_claimed preserved")
	assert_true(merged.lethal_puzzles_cleared.has("puzzle_01"), "lethal_puzzles_cleared preserved")
	assert_eq(int(merged.hero_masteries.get("fox_spirit", {}).get("xp", 0)), 400, "Higher hero mastery XP kept")
	assert_eq(int(merged.hero_masteries.get("stone_sentinel", {}).get("xp", 0)), 600, "Cloud-only hero mastery preserved")
	assert_eq(int(merged.season_pass.get("xp", 0)), 1200, "Season pass XP takes maxi")
	assert_false(bool(merged.season_pass.get("is_premium", false)), "Newer local non-premium is authoritative; stale cloud is_premium is not resurrected")
	assert_true(merged.season_pass.claimed_free.has(2), "Season pass claimed_free unioned")
	assert_eq(int(merged.seven_day_journey.get("unlocked_day", 1)), 5, "seven_day_journey unlocked_day takes maxi")
	assert_true(merged.seven_day_journey.claimed.has("day2"), "seven_day_journey claimed unioned")
	assert_true(merged.novice_journey.claimed.has("n1"), "novice_journey claimed unioned")
	assert_true(merged.curse_run.cleared.has("c1") and int(merged.curse_run.records.get("c1", 0)) == 8, "curse_run cleared & records merged")
	assert_true(merged.world_event_record.badges.has("badge_a"), "world_event_record badges unioned")
	assert_eq(int(merged.daily_trial_record.get("best_stage", 0)), 14, "daily_trial_record best_stage takes maxi")
	assert_true(merged.daily_trial_record.streak_claimed.has(3), "daily_trial_record streak_claimed unioned")
	assert_true(SpiritSave.is_cloud_linked(merged), "Linked cloud account metadata preserved on merge")
	assert_eq(str(merged.account.user_id), "apple_cloud_uid", "Cloud account user_id preserved")

# ------------------------------------------------------------------------------
# B2: Schema Validation on Load (.bak Fallback) & Corrupt-Primary Protection in write()
# ------------------------------------------------------------------------------

func test_b2_malformed_parseable_save_falls_back_to_bak_and_write_preserves_valid_bak() -> void:
	# Seed a valid backup save with gold=777
	var good_save: Dictionary = SpiritSave.defaults(content)
	good_save.gold = 777
	good_save.unlocked = 18
	var bak_f := FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.WRITE)
	bak_f.store_string(JSON.stringify(good_save))
	bak_f.close()

	# Case 1: Parseable JSON with malformed collection type (Array instead of Dictionary)
	var bad1 := FileAccess.open(SpiritSave.PATH, FileAccess.WRITE)
	bad1.store_string(JSON.stringify({"gold": 10, "collection": ["strike", "ward"]}))
	bad1.close()

	var recovered1: Dictionary = SpiritSave.load_profile(content)
	assert_eq(int(recovered1.gold), 777, "Malformed collection:[] falls back to valid .bak")
	assert_eq(int(recovered1.unlocked), 18, "Recovered .bak retains unlocked stage")

	# Case 2: Parseable JSON with malformed numeric field (gold: {})
	var bad2 := FileAccess.open(SpiritSave.PATH, FileAccess.WRITE)
	bad2.store_string(JSON.stringify({"gold": {"nested": 1}, "unlocked": 99}))
	bad2.close()

	var recovered2: Dictionary = SpiritSave.load_profile(content)
	assert_eq(int(recovered2.gold), 777, "Malformed gold:{} falls back to valid .bak")

	# Case 3: write() MUST NOT overwrite a valid .bak with the corrupt primary save on disk
	var next_save: Dictionary = SpiritSave.defaults(content)
	next_save.gold = 888
	SpiritSave.write(next_save)

	var bak_after_txt: String = FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.READ).get_as_text()
	var bak_after: Variant = JSON.parse_string(bak_after_txt)
	assert_true(bak_after is Dictionary, ".bak remains valid JSON Dictionary after write()")
	assert_eq(int((bak_after as Dictionary).get("gold", -1)), 777, "write() refused to overwrite valid .bak with corrupt primary save")

# ------------------------------------------------------------------------------
# B3: Herb Harvest Cooldown Enforcement
# ------------------------------------------------------------------------------

func test_b3_herb_harvest_cooldown_enforced() -> void:
	var p: Dictionary = SpiritSave.defaults(content)
	var t0: int = 1700000000
	assert_eq(SpiritSave.herb_harvest_remaining_seconds(p, t0), 0, "Fresh save has 0 cooldown")

	var first: Dictionary = SpiritSave.harvest_herbs(p, t0)
	assert_eq(int(first.get("purple_lingzhi", 0)), 2, "First harvest succeeds immediately")
	var lingzhi_after_first: int = int(p.herb_garden.purple_lingzhi)

	# Immediate repeat blocked
	assert_eq(SpiritSave.herb_harvest_remaining_seconds(p, t0 + 10), SpiritSave.HERB_HARVEST_COOLDOWN_SECONDS - 10, "Remaining cooldown reports accurate seconds")
	var second: Dictionary = SpiritSave.harvest_herbs(p, t0 + 10)
	assert_true(second.is_empty(), "Immediate repeat harvest returns empty dict")
	assert_eq(int(p.herb_garden.purple_lingzhi), lingzhi_after_first, "Blocked harvest grants zero herbs")

	# After 3600s succeeds again
	assert_eq(SpiritSave.herb_harvest_remaining_seconds(p, t0 + 3600), 0, "Cooldown expires after 3600s")
	var third: Dictionary = SpiritSave.harvest_herbs(p, t0 + 3600)
	assert_eq(int(third.get("purple_lingzhi", 0)), 2, "Harvest succeeds again after 1 hour")
	assert_eq(int(p.herb_garden.purple_lingzhi), lingzhi_after_first + 2, "Herbs incremented after cooldown")

	# Verify bilingual UI_TEXT keys
	for k in ["ui.herb_harvest_cooldown_btn_fmt", "ui.herb_harvest_cooldown_toast_fmt"]:
		var zh: String = content.ui(k, "zh-Hans")
		var en: String = content.ui(k, "en")
		assert_true(zh != k and not zh.is_empty(), "%s exists in zh-Hans" % k)
		assert_true(en != k and not en.is_empty(), "%s exists in en" % k)

	# Verify Camp HarvestHerbsBtn cooldown rendering & >=44pt touch target in both zh-Hans and en on 390x844
	for lang_code in ["zh-Hans", "en"]:
		var game := SpiritGame.new()
		game.content = content
		add_child_autofree(game)
		game.lang = lang_code
		game.profile = SpiritSave.defaults(content)
		game.profile.language = lang_code
		game.profile.herb_garden.last_harvest_time = int(Time.get_unix_time_from_system()) - 120
		var sec: Control = game._camp_screen._herb_garden_and_cauldron_section()
		sec.custom_minimum_size = Vector2(358, 0)
		add_child_autofree(sec)
		await get_tree().process_frame
		var btn: Button = sec.find_child("HarvestHerbsBtn", true, false) as Button
		assert_not_null(btn, "HarvestHerbsBtn renders in %s" % lang_code)
		if btn != null:
			assert_true(btn.custom_minimum_size.y >= 44.0, "HarvestHerbsBtn height >= 44pt in %s" % lang_code)
			var lbls: Array = btn.find_children("*", "Label", true, false)
			assert_gt(lbls.size(), 0, "HarvestHerbsBtn contains cooldown label in %s" % lang_code)
			if not lbls.is_empty():
				var lbl: Label = lbls[0] as Label
				var expected_prefix: String = "灵草生长中" if lang_code == "zh-Hans" else "Growing ("
				assert_true(lbl.text.contains(expected_prefix), "Cooldown button label localized in %s (got '%s')" % [lang_code, lbl.text])
				assert_true(lbl.get_minimum_size().x <= 340.0, "Cooldown label fits within 390px viewport in %s (min_w=%.1f)" % [lang_code, lbl.get_minimum_size().x])
		sec.queue_free()
		game.queue_free()
		await get_tree().process_frame

# ------------------------------------------------------------------------------
# B4: Starter wildSpark Self-Replacement No-Op Purge Fix
# ------------------------------------------------------------------------------

func test_b4_starter_wildspark_purge_never_self_replaces() -> void:
	assert_eq(ShopDeckScreen._starter_transmutation_replacement("strike"), "foxfire", "strike -> foxfire")
	assert_eq(ShopDeckScreen._starter_transmutation_replacement("ward"), "mirrorWard", "ward -> mirrorWard")
	assert_eq(ShopDeckScreen._starter_transmutation_replacement("wildSpark"), "emberClaw", "wildSpark -> emberClaw (never self)")
	assert_ne(ShopDeckScreen._starter_transmutation_replacement("emberClaw"), "emberClaw", "emberClaw never self-replaces")
	assert_ne(ShopDeckScreen._starter_transmutation_replacement("foxfire"), "foxfire", "foxfire never self-replaces")

	# Exercise live show_deck_purge at exactly 25 owned with a Starter-rarity wildSpark entry
	var game := SpiritGame.new()
	game.content = SpiritContent.new()
	add_child_autofree(game)
	var ws_card: Dictionary = game.content.card("wildSpark")
	assert_false(ws_card.is_empty(), "wildSpark card exists in content")
	var orig_rarity: String = str(ws_card.get("rarity", "Common"))
	ws_card["rarity"] = "Starter"

	game.profile = SpiritSave.defaults(game.content)
	game.profile.gold = 200
	game.profile.spirit_dust = 0
	# Swap 1 strike for 1 wildSpark so total_owned == 25
	var s_idx: int = game.profile.deck.find("strike")
	game.profile.deck[s_idx] = "wildSpark"
	game.profile.collection["strike"] = int(game.profile.collection["strike"]) - 1
	game.profile.collection["wildSpark"] = 1

	var done_called := [false]
	game._shop_deck_screen.show_deck_purge(func(): pass, 50, func(): done_called[0] = true)
	var purge_btn: Button = game.root.find_child("PurgeBtn_wildSpark", true, false) as Button
	assert_not_null(purge_btn, "PurgeBtn_wildSpark rendered in deck purge screen")
	if purge_btn != null:
		purge_btn.pressed.emit()

	ws_card["rarity"] = orig_rarity

	assert_true(done_called[0], "Purge callback invoked")
	assert_eq(int(game.profile.collection.get("wildSpark", 0)), 0, "wildSpark count genuinely decremented to 0")
	assert_eq(int(game.profile.collection.get("emberClaw", 0)), 1, "emberClaw granted as distinct replacement")
	assert_true(game.profile.deck.has("emberClaw") and not game.profile.deck.has("wildSpark"), "Deck replaced wildSpark with emberClaw")
	assert_eq(int(game.profile.deck.size()), 25, "Deck remains strictly 25 cards")
	assert_eq(int(game.profile.gold), 150, "Purge gold cost deducted once")
	assert_eq(int(game.profile.spirit_dust), 15, "Purge dust bonus awarded once")
	game.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# B5: Cultivation Realm HP Persistence & 25-Card Deck/Preset Invariants on Load
# ------------------------------------------------------------------------------

func test_b5_cultivation_realm_hp_persists_and_deck_sanitized_on_load() -> void:
	# 1. Cultivation realm HP 70..100 survives round-trip; realm 0 clamped to 60
	for realm in range(0, 5):
		var p: Dictionary = SpiritSave.defaults(content)
		p.cultivation_realm = realm
		p.health = 60 + realm * 10
		SpiritSave.write(p)
		var loaded: Dictionary = SpiritSave.load_profile(content)
		assert_eq(int(loaded.cultivation_realm), realm, "Realm %d persists" % realm)
		assert_eq(int(loaded.health), 60 + realm * 10, "Realm %d max HP %d survives reload" % [realm, 60 + realm * 10])

	# Exceeding cap gets clamped properly
	var over_p: Dictionary = SpiritSave.defaults(content)
	over_p.cultivation_realm = 0
	over_p.health = 95
	SpiritSave.write(over_p)
	var loaded_over: Dictionary = SpiritSave.load_profile(content)
	assert_eq(int(loaded_over.health), 60, "Realm 0 health still clamped to 60")

	# 2. Deck/preset containing Curse cards & unowned cards is sanitized back to 25 owned non-Curse cards
	var dirty_p: Dictionary = SpiritSave.defaults(content)
	dirty_p.collection["emberClaw"] = 2
	dirty_p.collection["decay_blight"] = 3
	var bad_deck: Array = dirty_p.deck.slice(0, 20)
	bad_deck.append("decay_blight") # Curse
	bad_deck.append("void_curse") # Curse
	bad_deck.append("nonexistent_card_xyz") # Invalid ID
	bad_deck.append("samadhiFire") # Unowned
	bad_deck.append("samadhiFire") # Unowned
	dirty_p.deck = bad_deck
	dirty_p.deck_presets["2"] = bad_deck.duplicate()
	SpiritSave.write(dirty_p)

	var clean_loaded: Dictionary = SpiritSave.load_profile(content)
	assert_eq(clean_loaded.deck.size(), 25, "Loaded deck enforced to 25 cards")
	assert_false(clean_loaded.deck.has("decay_blight"), "Curse card stripped from deck on load")
	assert_false(clean_loaded.deck.has("void_curse"), "Void curse stripped from deck on load")
	assert_false(clean_loaded.deck.has("nonexistent_card_xyz"), "Unknown card stripped from deck on load")
	assert_false(clean_loaded.deck.has("samadhiFire"), "Unowned card stripped from deck on load")
	assert_eq(clean_loaded.deck_presets["2"].size(), 25, "Loaded preset 2 enforced to 25 owned non-Curse cards")
	assert_false(clean_loaded.deck_presets["2"].has("decay_blight"), "Curse card stripped from preset 2 on load")

# ------------------------------------------------------------------------------
# C1: Account Deletion Fail-Closed (Apple Guideline 5.1.1(v))
# ------------------------------------------------------------------------------

func test_c1_delete_account_fails_hard_on_server_error_and_resets_on_success() -> void:
	SupabaseClient.force_offline_for_test = true
	var game := SpiritGame.new()
	game.content = content
	add_child_autofree(game)
	game.profile = SpiritSave.defaults(content)
	game.profile.gold = 4321
	SpiritSave.link_account(game.profile, "apple", "apple_uid_del", "del@icloud.com", "DelTest")
	SupabaseClient.save_session({"access_token": "live_jwt_del", "user": {"id": "apple_uid_del"}})

	# 1. Hard failure when delete_auth_user fails: NO partial wipe, NO sign-out, profile intact
	SupabaseClient.set_delete_auth_user_override(func(_n): return {"ok": false, "error": "Edge Function 500"})
	var fail_cb := [false, true]
	await SpiritAuth.delete_account(game, func(ok): fail_cb[0] = true; fail_cb[1] = ok)

	assert_true(fail_cb[0], "Failure callback fired")
	assert_false(fail_cb[1], "delete_account reports false when delete_auth_user fails")
	assert_true(SpiritSave.is_cloud_linked(game.profile), "Account remains cloud-linked so user can retry")
	assert_true(SupabaseClient.is_authenticated(), "Supabase session preserved on failed deletion")
	assert_eq(int(game.profile.gold), 4321, "Local profile gold untouched on failed deletion")

	# 2. Clean reset when delete_auth_user succeeds
	SupabaseClient.set_delete_auth_user_override(func(_n): return {"ok": true, "error": ""})
	var ok_cb := [false, false]
	await SpiritAuth.delete_account(game, func(ok): ok_cb[0] = true; ok_cb[1] = ok)

	assert_true(ok_cb[0] and ok_cb[1], "delete_account reports true when server deletion succeeds")
	assert_false(SpiritSave.is_cloud_linked(game.profile), "Account unlinked after verified server deletion")
	assert_false(SupabaseClient.is_authenticated(), "Supabase session cleared after verified deletion")
	assert_eq(int(game.profile.gold), 30, "Local profile reset to defaults after verified deletion")
	game.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# C2: Sign Out Preserves Local Progress
# ------------------------------------------------------------------------------

func test_c2_sign_out_preserves_local_progress_and_clears_cloud_session() -> void:
	SupabaseClient.force_offline_for_test = true
	var game := SpiritGame.new()
	game.content = content
	add_child_autofree(game)
	game.profile = SpiritSave.defaults(content)
	game.profile.gold = 7777
	game.profile.unlocked = 35
	SpiritSave.link_account(game.profile, "google", "goog_uid_keep", "keep@gmail.com", "KeepLocal")
	SupabaseClient.save_session({"access_token": "live_jwt_keep", "user": {"id": "goog_uid_keep"}})

	var done := [false]
	SpiritAuth.sign_out(game, func(ok): done[0] = ok)

	assert_true(done[0], "sign_out callback reports true")
	assert_false(SpiritSave.is_cloud_linked(game.profile), "Cloud linkage cleared on sign_out")
	assert_false(SupabaseClient.is_authenticated(), "Supabase session cleared on sign_out")
	assert_eq(int(game.profile.gold), 7777, "Local gold preserved on sign_out")
	assert_eq(int(game.profile.unlocked), 35, "Local campaign progress preserved on sign_out")
	game.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# C3: PurchaseService Requires Authenticated Session Before Billing
# ------------------------------------------------------------------------------

func test_c3_purchase_requires_authenticated_session_before_billing() -> void:
	var prof: Dictionary = SpiritSave.defaults(content)
	var prov := CountingBillingProvider.new()
	PurchaseService.set_provider(prov)
	PurchaseService.set_verify_override(func(_p, _r, _t): return {"ok": true, "premium": true, "error": ""})
	SupabaseClient.clear_session()

	var res: Dictionary = await PurchaseService.purchase(prof)
	assert_false(bool(res.get("ok", false)), "Unauthenticated purchase fails")
	assert_eq(str(res.get("error", "")), "not_authenticated", "Returns not_authenticated error")
	assert_eq(prov.calls, 0, "Billing provider is NEVER invoked when unauthenticated")
	assert_false(PurchaseService.has_premium(prof), "Premium remains locked")

	# Verify bilingual UI_TEXT key exists
	var zh: String = content.ui("ui.season_pass_purchase_auth_required", "zh-Hans")
	var en: String = content.ui("ui.season_pass_purchase_auth_required", "en")
	assert_true(zh != "ui.season_pass_purchase_auth_required" and not zh.is_empty(), "zh-Hans auth required text exists")
	assert_true(en != "ui.season_pass_purchase_auth_required" and not en.is_empty(), "en auth required text exists")

# ------------------------------------------------------------------------------
# C4: Full OAuth 2.0 PKCE (S256) RFC 7636 Compliance
# ------------------------------------------------------------------------------

func test_c4_oauth_pkce_s256_vector_persistence_and_consumption() -> void:
	# 1. Exact RFC 7636 Appendix B S256 test vector
	var rfc_verifier := "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
	var expected_challenge := "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
	assert_eq(SupabaseClient.compute_pkce_challenge(rfc_verifier), expected_challenge, "PKCE S256 matches RFC 7636 Appendix B vector")

	# 2. Authorize URL generates & persists 43-char URL-safe verifier and embeds S256 challenge
	SupabaseClient.clear_pkce_verifier()
	var auth_url: String = SupabaseClient.get_oauth_authorize_url("google", "spiritbound://auth-callback")
	var verifier: String = SupabaseClient.get_pending_pkce_verifier()
	assert_eq(verifier.length(), 43, "Generated 32-byte base64url PKCE verifier is 43 chars")
	assert_false(verifier.contains("+") or verifier.contains("/") or verifier.contains("="), "Verifier is strict base64url")
	var expected_ch: String = SupabaseClient.compute_pkce_challenge(verifier)
	assert_true(auth_url.contains("code_challenge=" + expected_ch), "Authorize URL embeds computed S256 code_challenge")
	assert_true(auth_url.contains("code_challenge_method=s256"), "Authorize URL sets code_challenge_method=s256")
	assert_true(FileAccess.file_exists(SupabaseClient.PKCE_VERIFIER_PATH), "PKCE verifier persisted to disk across app backgrounding")

	# 3. Reloading verifier from disk after in-memory clear still works
	SupabaseClient._pkce_verifier = ""
	assert_eq(SupabaseClient.get_pending_pkce_verifier(), verifier, "PKCE verifier reloads from disk")

	# 4. Exchange consumes verifier (single-use) and fails cleanly when offline/consumed
	SupabaseClient.force_offline_for_test = true
	var ex_res: Dictionary = await SupabaseClient.exchange_code_for_session("dummy_code", "google")
	assert_false(bool(ex_res.get("ok", false)), "Offline exchange fails cleanly")
	assert_ne(str(ex_res.get("error", "")), "Missing PKCE code_verifier", "Exchange found and consumed persisted verifier")
	assert_eq(SupabaseClient.get_pending_pkce_verifier(), "", "PKCE verifier cleared after consumption")
	assert_false(FileAccess.file_exists(SupabaseClient.PKCE_VERIFIER_PATH), "PKCE verifier file removed after consumption")

	# 5. Calling exchange without a pending verifier fails cleanly with explicit error
	var missing_res: Dictionary = await SupabaseClient.exchange_code_for_session("dummy_code_2", "google")
	assert_false(bool(missing_res.get("ok", false)), "Exchange without verifier fails")
	assert_eq(str(missing_res.get("error", "")), "Missing PKCE code_verifier", "Explicit Missing PKCE code_verifier error returned")
