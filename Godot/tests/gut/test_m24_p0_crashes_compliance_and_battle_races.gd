extends GutTest

# ==============================================================================
# Milestone #024 Regression Suite:
#   1. Deck Builder search crash fix (zh-Hans & en)
#   2. Rune-socketed card detail modal crash fix & bilingual UI_TEXT
#   3. Chapter transition cutscene toast format fix
#   4. Hitstop re-entrancy & Engine.time_scale reset defense-in-depth
#   5. Privacy Policy, ToS & UI_TEXT parity
#   6. .bak PII hygiene & DeleteAccountModal/CloudConflictModal Escape/B guards
#   7. Samsara (unlocked == 250) reachability & bounds safety
#   8. Friends UUID input max_length >= 36
#   9. Realm Ceremony preview read-only vs real breakthrough single-pick lock
#  10. Turn-banner spam suppression & battle coroutine/input-race guards
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)

var content: SpiritContent
var _had_save: bool = false
var _save_backup: String = ""
var _had_bak: bool = false
var _bak_backup: String = ""
var _had_session: bool = false
var _session_backup: String = ""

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
	Engine.time_scale = 1.0
	SupabaseClient.clear_http_request_override()
	SupabaseClient.clear_delete_auth_user_override()
	SupabaseClient.clear_pkce_verifier()
	SupabaseClient.clear_session()
	SupabaseClient.force_offline_for_test = false
	PurchaseService.clear_provider()
	PurchaseService.clear_verify_override()
	PurchaseService.clear_receipts()
	SpiritAuth._delete_account_in_flight = false
	SpiritAuth._reset_apple_signin_in_flight()
	SpiritAuth._reset_google_signin_in_flight()
	SpiritAuth._cleanup_auth_ipc_files(false)
	SpiritSave.reset()
	await get_tree().process_frame
	await get_tree().process_frame

func after_all() -> void:
	Engine.time_scale = 1.0
	SupabaseClient.clear_http_request_override()
	SupabaseClient.clear_delete_auth_user_override()
	SpiritAuth._delete_account_in_flight = false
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

func _create_mounted_game(lang_code: String = "zh-Hans") -> SpiritGame:
	var g := SpiritGame.new()
	g.size = VIEWPORT_SIZE
	g.custom_minimum_size = VIEWPORT_SIZE
	add_child(g)
	g.profile = SpiritSave.defaults(g.content)
	g.profile.account = SpiritSave.new_account()
	g.profile.account.name = "灵界行者" if lang_code == "zh-Hans" else "Spirit Walker"
	g.profile.language = lang_code
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true, "rest_purify": true}
	g.lang = lang_code
	g.test_day_override = 20000
	g.test_seed_override = 24001
	return g

func _teardown_game(g: SpiritGame) -> void:
	if g != null and is_instance_valid(g):
		if g.combat != null:
			g._leave_battle()
		g._battle_screen._reset_hitstop()
		if g.get_parent() != null:
			g.get_parent().remove_child(g)
		g.queue_free()

func _collect_label_texts(node: Node) -> Array[String]:
	var out: Array[String] = []
	if node == null or not is_instance_valid(node):
		return out
	if node is Label:
		out.append((node as Label).text)
	elif node is RichTextLabel:
		out.append((node as RichTextLabel).text)
	for child in node.get_children():
		out.append_array(_collect_label_texts(child))
	return out

func _collect_buttons_with_prefix(node: Node, prefix: String) -> Array[Button]:
	var out: Array[Button] = []
	if node == null or not is_instance_valid(node):
		return out
	if node is Button and str(node.name).begins_with(prefix):
		out.append(node as Button)
	for child in node.get_children():
		out.append_array(_collect_buttons_with_prefix(child, prefix))
	return out

func _count_grid_children(node: Node) -> int:
	if node == null or not is_instance_valid(node):
		return 0
	var total: int = 0
	if node is GridContainer:
		total += node.get_child_count()
	for child in node.get_children():
		total += _count_grid_children(child)
	return total

# ------------------------------------------------------------------------------
# 1. Deck Builder Search Crash Fix
# ------------------------------------------------------------------------------

func test_01_deck_builder_search_zh_and_en_no_crash() -> void:
	var g := _create_mounted_game("zh-Hans")
	var sample_card: Dictionary = g.content.cards[0]
	var sample_id: String = str(sample_card.id)
	g.profile.collection[sample_id] = maxi(1, int(g.profile.collection.get(sample_id, 0)))

	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.language = lang_code
		var expected_name: String = g._card_name(sample_card)
		var expected_desc: String = g._card_description(sample_card)

		# Search by card name
		g.deck_search_query = expected_name.substr(0, mini(2, expected_name.length()))
		g.show_deck()
		await get_tree().process_frame
		assert_gt(_count_grid_children(g.root), 0, "[%s] deck search by card name renders matching tiles" % lang_code)

		# Search by description substring
		if expected_desc.length() >= 2:
			g.deck_search_query = expected_desc.substr(0, 2)
			g.show_deck()
			await get_tree().process_frame
			assert_gt(_count_grid_children(g.root), 0, "[%s] deck search by description renders matching tiles" % lang_code)

		# Search by card ID
		g.deck_search_query = sample_id
		g.show_deck()
		await get_tree().process_frame
		assert_gt(_count_grid_children(g.root), 0, "[%s] deck search by card ID renders matching tiles" % lang_code)

	g.deck_search_query = ""
	_teardown_game(g)

# ------------------------------------------------------------------------------
# 2. Rune-Socketed Card Detail Modal Crash Fix
# ------------------------------------------------------------------------------

func test_02_rune_socketed_card_detail_modal_zh_and_en() -> void:
	var g := _create_mounted_game("zh-Hans")
	var card: Dictionary = g.content.cards[0]
	var rune_id: String = str(SpiritContent.RUNES[0].id)
	var rune_info: Dictionary = g.content.rune(rune_id)
	g.profile.card_runes[str(card.id)] = rune_id

	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.language = lang_code
		g.show_deck()
		await get_tree().process_frame
		g._shop_deck_screen._show_card_detail_modal(card)
		await get_tree().process_frame
		var modal: Node = g.overlay.get_node_or_null("CardDetailModal")
		assert_not_null(modal, "[%s] CardDetailModal opens cleanly with socketed rune" % lang_code)
		var joined: String = "\n".join(_collect_label_texts(modal))
		var r_name: String = g.content.rune_name(rune_info, lang_code)
		var r_detail: String = g.content.rune_detail(rune_info, lang_code)
		assert_true(joined.contains(r_name), "[%s] CardDetailModal displays rune_name (%s)" % [lang_code, r_name])
		assert_true(joined.contains(r_detail), "[%s] CardDetailModal displays rune_detail (%s)" % [lang_code, r_detail])
		if modal != null:
			modal.queue_free()
			await get_tree().process_frame

	# Also verify unsocketed empty rune line in both locales
	g.profile.card_runes.erase(str(card.id))
	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.language = lang_code
		g._shop_deck_screen._show_card_detail_modal(card)
		await get_tree().process_frame
		var modal_empty: Node = g.overlay.get_node_or_null("CardDetailModal")
		assert_not_null(modal_empty, "[%s] CardDetailModal opens cleanly without rune" % lang_code)
		var joined_empty: String = "\n".join(_collect_label_texts(modal_empty))
		assert_true(joined_empty.contains(g.t("ui.card_detail_rune_empty")), "[%s] empty rune line uses UI_TEXT" % lang_code)
		if modal_empty != null:
			modal_empty.queue_free()
			await get_tree().process_frame

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 3. Chapter Transition Cutscene Toast Format Fix
# ------------------------------------------------------------------------------

func test_03_chapter_transition_toast_format_and_cutscene() -> void:
	var g := _create_mounted_game("zh-Hans")
	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.language = lang_code
		var next_ch_name: String = g.content.chapter_name(1, lang_code)
		var formatted: String = g.tf("ui.chapter_enter_toast", [2, next_ch_name])
		assert_false(formatted.contains("%"), "[%s] chapter_enter_toast has no unformatted placeholders: %s" % [lang_code, formatted])
		assert_true(formatted.contains("2") and formatted.contains(next_ch_name), "[%s] chapter_enter_toast includes chapter num and name" % lang_code)

	# Drive show_chapter_transition and verify skip & completion callback work without crash
	g.lang = "zh-Hans"
	var completed := [false]
	g._map_screen.show_chapter_transition(0, 1, func() -> void: completed[0] = true)
	await get_tree().process_frame
	var skip_btn: Button = g.root.find_child("ChapterTransitionSkipBtn", true, false) as Button
	assert_not_null(skip_btn, "ChapterTransitionSkipBtn mounted")
	if skip_btn != null:
		skip_btn.pressed.emit()
		await get_tree().process_frame
	assert_true(completed[0], "Chapter transition finishes cleanly and invokes callback")
	assert_eq(g.current_map_chapter, 1, "Chapter transition updates current_map_chapter to 1")
	_teardown_game(g)

# ------------------------------------------------------------------------------
# 4. Hitstop Re-Entrancy & Engine.time_scale Reset
# ------------------------------------------------------------------------------

func test_04_hitstop_reentrancy_and_reset_paths() -> void:
	var g := _create_mounted_game("zh-Hans")
	g.profile["reduce_motion"] = false
	g.begin_battle(0)
	await get_tree().process_frame

	# Call _trigger_finisher_hitstop() twice back-to-back on the same frame
	g._battle_screen._trigger_finisher_hitstop()
	assert_almost_eq(Engine.time_scale, 0.2, 0.001, "First hitstop sets Engine.time_scale to 0.2")
	g._battle_screen._trigger_finisher_hitstop()
	assert_almost_eq(Engine.time_scale, 0.2, 0.001, "Second re-entrant hitstop keeps Engine.time_scale at 0.2")

	# Wait for real-time 0.12s recovery (ignore time_scale)
	await get_tree().create_timer(0.22, true, false, true).timeout
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "Re-entrant hitstop unconditionally restores Engine.time_scale to 1.0")

	# Defense-in-depth resets: begin_battle(), _leave_battle(), _advance_to_reward()
	g._battle_screen._trigger_finisher_hitstop()
	assert_almost_eq(Engine.time_scale, 0.2, 0.001, "Hitstop active before begin_battle reset")
	g.begin_battle(0)
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "begin_battle() resets Engine.time_scale to 1.0")

	g._battle_screen._trigger_finisher_hitstop()
	assert_almost_eq(Engine.time_scale, 0.2, 0.001, "Hitstop active before _leave_battle reset")
	g._leave_battle()
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "_leave_battle() resets Engine.time_scale to 1.0")

	g.begin_battle(0)
	await get_tree().process_frame
	g.combat.state.phase = "won"
	g.in_sandbox = true
	g._battle_screen._trigger_finisher_hitstop()
	assert_almost_eq(Engine.time_scale, 0.2, 0.001, "Hitstop active before _advance_to_reward reset")
	g._battle_screen._advance_to_reward()
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "_advance_to_reward() immediately resets Engine.time_scale to 1.0")
	await get_tree().create_timer(0.05, true, false, true).timeout

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 5. Privacy Policy, ToS & UI_TEXT Parity
# ------------------------------------------------------------------------------

func test_05_privacy_policy_tos_and_ui_text_parity() -> void:
	var pp_zh: String = content.ui("ui.privacy_policy_content", "zh-Hans")
	var pp_en: String = content.ui("ui.privacy_policy_content", "en")
	assert_true(pp_zh.contains("删除账号"), "ZH Privacy Policy uses exact button label '删除账号'")
	assert_false(pp_zh.contains("注销账号"), "ZH Privacy Policy no longer says '注销账号'")
	assert_true(pp_zh.contains("entitlements") and pp_zh.contains("client_events"), "ZH Privacy Policy documents entitlements and client_events")
	assert_true(pp_en.contains("Delete Account"), "EN Privacy Policy references Delete Account")
	assert_true(pp_en.contains("entitlements") and pp_en.contains("client_events"), "EN Privacy Policy documents entitlements and client_events")

	var tos_zh: String = content.ui("ui.terms_of_service_content", "zh-Hans")
	var tos_en: String = content.ui("ui.terms_of_service_content", "en")
	assert_true(tos_zh.contains("Apple App Store") and tos_zh.contains("恢复购买") and tos_zh.contains("support@spiritbound.game"), "ZH ToS covers IAP, Restore Purchases, and support contact")
	assert_true(tos_en.contains("Apple App Store") and tos_en.contains("Restore Purchases") and tos_en.contains("support@spiritbound.game"), "EN ToS covers IAP, Restore Purchases, and support contact")

	var new_keys: Array[String] = [
		"ui.card_detail_rune_inscribed_fmt",
		"ui.card_detail_rune_empty",
		"ui.breakthrough_preview_boon_hint",
		"ui.breakthrough_attuned_boons_title",
	]
	for k in new_keys:
		assert_true(SpiritContent.UI_TEXT.has(k), "UI_TEXT defines %s" % k)
		var entry: Dictionary = SpiritContent.UI_TEXT[k]
		assert_false(str(entry.get("zh-Hans", "")).is_empty(), "%s has zh-Hans" % k)
		assert_false(str(entry.get("en", "")).is_empty(), "%s has en" % k)

# ------------------------------------------------------------------------------
# 6. .bak PII Hygiene & Modal Dismissal Guards (Escape / Gamepad B)
# ------------------------------------------------------------------------------

func _assert_bak_has_no_pii(old_email: String, old_uid: String, context: String) -> void:
	if not FileAccess.file_exists(SpiritSave.PATH + ".bak"):
		assert_true(true, "%s: .bak removed cleanly" % context)
		return
	var bak_txt: String = FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.READ).get_as_text()
	assert_false(bak_txt.contains(old_email), "%s: .bak does not retain old email" % context)
	assert_false(bak_txt.contains(old_uid), "%s: .bak does not retain old user_id" % context)

func test_06a_bak_pii_hygiene_across_delete_signout_and_cross_account_sync() -> void:
	var g := _create_mounted_game("en")
	var old_email := "alice.secret@example.com"
	var old_uid := "11111111-2222-3333-4444-555555555555"

	# Helper to seed both PATH and .bak with Alice's linked save
	var seed_alice := func() -> void:
		g.profile = SpiritSave.defaults(content)
		SpiritSave.link_account(g.profile, "apple", old_uid, old_email, "Alice")
		SpiritSave.write(g.profile, true) # writes .bak containing Alice

	# Case A: sign_out() / unlink_account()
	seed_alice.call()
	assert_true(FileAccess.file_exists(SpiritSave.PATH + ".bak"), "Setup created .bak before sign_out")
	SpiritAuth.sign_out(g)
	_assert_bak_has_no_pii(old_email, old_uid, "sign_out")

	# Case B: guest delete_account()
	seed_alice.call()
	g.profile.account.provider = "guest"
	SpiritSave.write(g.profile, true)
	await SpiritAuth.delete_account(g)
	_assert_bak_has_no_pii(old_email, old_uid, "guest delete_account")

	# Case C: cloud-linked delete_account()
	seed_alice.call()
	SupabaseClient.set_delete_auth_user_override(func(_game: Node) -> Dictionary: return {"ok": true})
	await SpiritAuth.delete_account(g)
	SupabaseClient.clear_delete_auth_user_override()
	_assert_bak_has_no_pii(old_email, old_uid, "cloud delete_account")

	# Case D: cross-account _apply_sync_result() -> downloaded
	seed_alice.call()
	var bob_uid := "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
	var bob_profile: Dictionary = SpiritSave.defaults(content)
	bob_profile.gold = 777
	await SpiritAuth._apply_sync_result(
		g,
		{"ok": true, "action": "downloaded", "profile": bob_profile},
		"apple", bob_uid, "bob@example.com", "Bob", old_uid, true, "ui.auth_signed_in", Callable()
	)
	_assert_bak_has_no_pii(old_email, old_uid, "cross-account downloaded")

	# Case E: cross-account _apply_sync_result() -> reset_for_new_account
	seed_alice.call()
	SupabaseClient._current_session = {
		"access_token": "tok_bob",
		"refresh_token": "ref_bob",
		"user_id": bob_uid,
		"email": "bob@example.com",
		"expires_at": int(Time.get_unix_time_from_system()) + 3600,
	}
	SupabaseClient._session_loaded = true
	SupabaseClient.set_http_request_override(func(_u: String, _m: int, _h: PackedStringArray, _b: Variant, _n: Node) -> Dictionary:
		return {"ok": true, "code": 200, "data": []}
	)
	await SpiritAuth._apply_sync_result(
		g,
		{"ok": true, "action": "reset_for_new_account"},
		"apple", bob_uid, "bob@example.com", "Bob", old_uid, true, "ui.auth_signed_in", Callable()
	)
	SupabaseClient.clear_http_request_override()
	_assert_bak_has_no_pii(old_email, old_uid, "cross-account reset_for_new_account")

	_teardown_game(g)

func test_06b_escape_and_gamepad_b_modal_dismissal_guards() -> void:
	var g := _create_mounted_game("en")
	g.show_map()
	await get_tree().process_frame

	var esc_ev := InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.pressed = true
	var joy_b := InputEventJoypadButton.new()
	joy_b.button_index = JOY_BUTTON_B
	joy_b.pressed = true

	# 1. DeleteAccountModal while deletion is in flight cannot be dismissed by Escape or B
	g.show_delete_account_modal()
	await get_tree().process_frame
	SpiritAuth._delete_account_in_flight = true
	g._input(esc_ev)
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("DeleteAccountModal"), "KEY_ESCAPE blocked while delete_account is in flight")
	g._input(joy_b)
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("DeleteAccountModal"), "JOY_BUTTON_B blocked while delete_account is in flight")

	# Once not in flight, DeleteAccountModal can be dismissed
	SpiritAuth._delete_account_in_flight = false
	g._input(esc_ev)
	await get_tree().process_frame
	assert_null(g.overlay.get_node_or_null("DeleteAccountModal"), "KEY_ESCAPE dismisses DeleteAccountModal when not in flight")

	# 2. CloudConflictModal cannot be raw-dismissed by Escape or B
	var local_p: Dictionary = SpiritSave.defaults(content)
	var cloud_p: Dictionary = SpiritSave.defaults(content)
	g.show_cloud_conflict_modal(local_p, cloud_p)
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("CloudConflictModal"), "CloudConflictModal opened")
	g._input(esc_ev)
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("CloudConflictModal"), "KEY_ESCAPE blocked on CloudConflictModal")
	g._input(joy_b)
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("CloudConflictModal"), "JOY_BUTTON_B blocked on CloudConflictModal")
	var ccm: Node = g.overlay.get_node_or_null("CloudConflictModal")
	if ccm != null:
		ccm.queue_free()
		await get_tree().process_frame

	# 3. Normal modal (SettingsModal) IS dismissed by Escape and B
	g.show_settings()
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("SettingsModal"), "SettingsModal opened")
	g._input(esc_ev)
	await get_tree().process_frame
	assert_null(g.overlay.get_node_or_null("SettingsModal"), "KEY_ESCAPE dismisses normal SettingsModal")

	g.show_settings()
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("SettingsModal"), "SettingsModal reopened")
	g._input(joy_b)
	await get_tree().process_frame
	assert_null(g.overlay.get_node_or_null("SettingsModal"), "JOY_BUTTON_B dismisses normal SettingsModal")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 7. Samsara (unlocked == 250) & Bounds Safety
# ------------------------------------------------------------------------------

func test_07_samsara_unlocked_250_and_bounds_safety() -> void:
	var g := _create_mounted_game("en")
	g.profile.unlocked = 249
	g.profile.position = 249
	g.profile.difficulty = 5
	g.current_stage = 249
	g.profile.stamina = 100
	g.begin_battle(249)
	await get_tree().process_frame
	g.combat.state.phase = "won"

	# Grant Stage 249 rewards -> unlocked must reach 250
	g._rewards_screen._grant_stage_rewards()
	assert_eq(int(g.profile.unlocked), 250, "Clearing stage 249 advances profile.unlocked to 250")

	# Persist & reload via SpiritSave.load_profile() -> must stay 250, position <= 249
	SpiritSave.write(g.profile, true)
	var reloaded: Dictionary = SpiritSave.load_profile(content)
	assert_eq(int(reloaded.unlocked), 250, "SpiritSave.load_profile() preserves unlocked == 250")
	assert_lte(int(reloaded.position), 249, "SpiritSave.load_profile() clamps position <= 249")

	# Challenges tab: SamsaraEnterBtn must appear at unlocked == 250 & difficulty == 5
	g.profile = reloaded
	g.camp_tab = "challenges"
	g.show_camp()
	await get_tree().process_frame
	assert_not_null(g.root.find_child("SamsaraEnterBtn", true, false), "SamsaraEnterBtn reachable at unlocked == 250 and difficulty == 5")

	# Bounds safety on map & sandbox at unlocked == 250
	g.current_map_chapter = 49
	g.show_map()
	await get_tree().process_frame
	assert_eq(g.current_map_chapter, 49, "Map chapter stays within 0..49 at unlocked == 250")

	# Swiping left at Chapter 49 must NOT slide to invalid Chapter 50
	g._map_screen._on_map_swipe(Vector2(-120.0, 0.0))
	await get_tree().process_frame
	assert_eq(g.current_map_chapter, 49, "_on_map_swipe() does not slide past Chapter 49")

	# _travel_to(250) must return cleanly without OOB crash
	g._map_screen._travel_to(250)
	await get_tree().process_frame
	assert_eq(int(g.profile.position), 249, "_travel_to(250) safely no-ops")

	# _next_stage() at position == 249, unlocked == 250 must replay stage 249 safely
	g._map_screen._next_stage()
	await get_tree().process_frame
	assert_eq(g.current_stage, 249, "_next_stage() clamps to stage 249 at unlocked == 250")
	g._leave_battle()
	await get_tree().process_frame

	# Sandbox picker & launch must clamp to 249
	g.sandbox_stage = 250
	g.camp_tab = "challenges"
	g.show_camp()
	await get_tree().process_frame
	assert_eq(g.sandbox_stage, 249, "Sandbox picker clamps sandbox_stage to 249 at unlocked == 250")
	g._camp_screen.begin_sandbox_battle(250)
	await get_tree().process_frame
	assert_eq(g.current_stage, 249, "begin_sandbox_battle(250) clamps current_stage to 249")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 8. Friends UUID Input Max Length
# ------------------------------------------------------------------------------

func test_08_friends_uuid_input_accepts_full_36_char_uuid() -> void:
	var g := _create_mounted_game("en")
	g.profile.account.provider = "apple"
	g.profile.account.user_id = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
	g.show_friends_modal()
	await get_tree().process_frame
	var f_modal: Node = g.overlay.get_node_or_null("FriendsModal")
	assert_not_null(f_modal, "FriendsModal opened")
	var code_input: LineEdit = f_modal.find_child("FriendsCodeInput", true, false) as LineEdit
	assert_not_null(code_input, "FriendsCodeInput exists")
	assert_gte(code_input.max_length, 36, "FriendsCodeInput.max_length >= 36 for full Supabase UUIDs")
	var uuid := "12345678-1234-4abc-9def-0123456789ab"
	code_input.text = uuid
	assert_eq(code_input.text, uuid, "Full 36-char UUID is preserved without truncation")
	_teardown_game(g)

# ------------------------------------------------------------------------------
# 9. Realm Ceremony Preview vs Real Breakthrough Single-Pick Lock
# ------------------------------------------------------------------------------

func test_09_realm_ceremony_preview_readonly_and_breakthrough_single_pick() -> void:
	var g := _create_mounted_game("en")
	g.profile.destiny_boons = []
	g.profile.unlocked = 10
	g.show_camp()
	await get_tree().process_frame

	# Preview button must open read-only modal with zero PickBoonBtn_* and zero profile mutation
	var preview_btn: Button = g.root.find_child("RealmCeremonyPreviewBtn", true, false) as Button
	assert_not_null(preview_btn, "RealmCeremonyPreviewBtn found in Camp")
	if preview_btn != null:
		preview_btn.pressed.emit()
		await get_tree().process_frame
	var modal_prev: Node = g.overlay.get_node_or_null("BreakthroughCeremonyModal")
	assert_not_null(modal_prev, "Preview opens BreakthroughCeremonyModal")
	var prev_pick_btns: Array[Button] = _collect_buttons_with_prefix(modal_prev, "PickBoonBtn_")
	assert_eq(prev_pick_btns.size(), 0, "Preview ceremony has zero PickBoonBtn_* buttons")
	assert_not_null(modal_prev.find_child("BreakthroughPreviewHint", true, false), "Preview ceremony shows read-only hint")
	assert_eq(g.profile.destiny_boons.size(), 0, "Preview ceremony leaves destiny_boons untouched")
	if modal_prev != null:
		modal_prev.queue_free()
		await get_tree().process_frame

	# Real breakthrough (preview_only = false) renders PickBoonBtn_* and enforces single-pick lock on rapid double-tap
	g._camp_screen._show_realm_breakthrough_ceremony(1, false)
	await get_tree().process_frame
	var modal_real: Node = g.overlay.get_node_or_null("BreakthroughCeremonyModal")
	assert_not_null(modal_real, "Real breakthrough opens BreakthroughCeremonyModal")
	var real_pick_btns: Array[Button] = _collect_buttons_with_prefix(modal_real, "PickBoonBtn_")
	assert_gt(real_pick_btns.size(), 1, "Real breakthrough offers multiple PickBoonBtn_* choices")
	if real_pick_btns.size() >= 2:
		real_pick_btns[0].pressed.emit()
		real_pick_btns[1].pressed.emit() # rapid double-tap before queue_free completes
		await get_tree().process_frame
		assert_eq(g.profile.destiny_boons.size(), 1, "Single-pick lock grants at most 1 boon per breakthrough")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 10. Turn-Banner Spam Suppression & Battle Coroutine / Input Guards
# ------------------------------------------------------------------------------

func test_10a_turn_banner_only_fires_on_new_player_turn() -> void:
	var g := _create_mounted_game("en")
	g.begin_battle(0)
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("TurnBanner"), "TurnBanner appears on Turn 1 start")

	# Same-turn show_battle() redraw must NOT recreate TurnBanner
	g.show_battle()
	await get_tree().process_frame
	assert_null(g.overlay.get_node_or_null("TurnBanner"), "Same-turn show_battle() redraw does not spam TurnBanner")

	# Advancing to Turn 2 triggers TurnBanner once again
	g.combat.state["turn"] = 2
	g.show_battle()
	await get_tree().process_frame
	assert_not_null(g.overlay.get_node_or_null("TurnBanner"), "TurnBanner fires again on Turn 2")

	# Another Turn 2 redraw suppresses it again
	g.show_battle()
	await get_tree().process_frame
	assert_null(g.overlay.get_node_or_null("TurnBanner"), "Same-turn Turn 2 redraw does not spam TurnBanner")

	_teardown_game(g)

func test_10b_stunned_enemy_skips_action_in_enemy_turn() -> void:
	var g := _create_mounted_game("en")
	g.battle_speed = 4.0
	g.begin_battle(0)
	await get_tree().process_frame
	var start_hp: int = int(g.combat.state.player.health)
	for en in g.combat.state.enemies:
		en["stun"] = 1
		en["intent"] = {"kind": "attack", "amount": 25}
	await g._battle_screen._enemy_turn()
	assert_eq(int(g.combat.state.player.health), start_hp, "Stunned enemy skips attack damage")
	assert_eq(int(g.combat.state.get("turn", 1)), 2, "Enemy turn still advances cleanly to turn 2")
	assert_false(g.resolving, "resolving resets to false after _enemy_turn()")
	_teardown_game(g)

func test_10c_pass_turn_and_maybe_end_turn_session_and_lock_guards() -> void:
	var g := _create_mounted_game("en")
	g.battle_speed = 4.0
	g.begin_battle(0)
	await get_tree().process_frame
	var start_turn: int = int(g.combat.state.get("turn", 1))

	# 1. _pass_turn() sets resolving immediately; second call is ignored; same-session phase change resets resolving
	g._pass_turn()
	assert_true(g.resolving, "_pass_turn() locks resolving = true immediately")
	g._pass_turn() # ignored
	g.combat.state.phase = "won"
	await get_tree().create_timer(g._battle_delay(0.65) + 0.08).timeout
	assert_false(g.resolving, "_pass_turn() resets resolving = false on same-session phase bailout")
	assert_eq(int(g.combat.state.get("turn", 1)), start_turn, "Stale _pass_turn() did not call end_turn()")

	# 2. _pass_turn() aborted cleanly if _leave_battle() bumps battle_session mid-delay
	g.begin_battle(0)
	await get_tree().process_frame
	g._pass_turn()
	assert_true(g.resolving, "_pass_turn() locked resolving before retreat")
	g._leave_battle()
	g.resolving = true # sentinel: stale _pass_turn() must NOT overwrite new session's resolving
	await get_tree().create_timer(g._battle_delay(0.65) + 0.08).timeout
	assert_true(g.resolving, "Stale _pass_turn() did not touch resolving after battle_session bumped")
	assert_null(g.root.find_child("BattleTopBarPanel", true, false), "Stale _pass_turn() did not redraw battle over map")
	g.resolving = false

	# 3. _maybe_end_turn() aborted cleanly if _leave_battle() bumps battle_session mid-delay
	g.begin_battle(0)
	await get_tree().process_frame
	g.combat.state.hand.clear()
	g._battle_screen._maybe_end_turn()
	assert_true(g.resolving, "_maybe_end_turn() locks resolving during auto-handoff delay")
	g._leave_battle()
	await get_tree().create_timer(g._battle_delay(0.65) + 0.08).timeout
	assert_null(g.root.find_child("BattleTopBarPanel", true, false), "Stale _maybe_end_turn() did not run _enemy_turn() over map")

	_teardown_game(g)

func test_10d_battle_action_input_guards_during_resolving_and_non_player_phase() -> void:
	var g := _create_mounted_game("en")
	var pill_id: String = str(SpiritContent.ALCHEMY_RECIPES.keys()[0])
	g.profile.alchemy_pills = {pill_id: 2}
	g.begin_battle(0)
	await get_tree().process_frame

	# Arm Ultimate, Familiar Ultimate, and Undo
	g.combat.state["qi_gauge"] = 100
	g.combat.state["familiar_qi"] = 100
	# Play 1 card to populate undo snapshot if hand has an affordable card
	if g.combat.state.hand.size() > 0:
		g.combat.state["energy"] = 5
		g.combat.play(0, 0)
	g.show_battle()
	await get_tree().process_frame

	# Guard checks while g.resolving == true
	g.resolving = true
	var qi_before: int = int(g.combat.state.get("qi_gauge", 0))
	g._battle_screen._cast_hero_ultimate(0)
	assert_eq(int(g.combat.state.get("qi_gauge", 0)), qi_before, "_cast_hero_ultimate no-ops when resolving == true")

	var fam_btn: Button = g.root.find_child("FamiliarSkillBtn", true, false) as Button
	if fam_btn != null:
		var fqi_before: int = int(g.combat.state.get("familiar_qi", 0))
		fam_btn.pressed.emit()
		assert_eq(int(g.combat.state.get("familiar_qi", 0)), fqi_before, "FamiliarSkillBtn no-ops when resolving == true")

	var undo_btn: Button = g.root.find_child("CombatUndoBtn", true, false) as Button
	if undo_btn != null:
		var can_undo_before: bool = g.combat.can_undo()
		undo_btn.pressed.emit()
		assert_eq(g.combat.can_undo(), can_undo_before, "CombatUndoBtn no-ops when resolving == true")

	g._battle_screen._show_combat_pill_modal()
	assert_null(g.overlay.get_node_or_null("CombatPillModal"), "_show_combat_pill_modal no-ops when resolving == true")
	g._battle_screen._show_combat_quick_pill_confirm_modal(pill_id)
	assert_null(g.overlay.get_node_or_null("CombatQuickPillConfirmModal"), "_show_combat_quick_pill_confirm_modal no-ops when resolving == true")

	# Open both pill modals legally, then flip resolving = true before tapping Use/Confirm
	g.resolving = false
	g._battle_screen._show_combat_pill_modal()
	await get_tree().process_frame
	var pill_modal: Node = g.overlay.get_node_or_null("CombatPillModal")
	assert_not_null(pill_modal, "CombatPillModal opens when player turn & not resolving")
	var use_btn: Button = pill_modal.find_child("CombatPillUseBtn_%s" % pill_id, true, false) as Button
	g.resolving = true
	if use_btn != null:
		use_btn.pressed.emit()
		await get_tree().process_frame
	assert_eq(int(g.profile.alchemy_pills.get(pill_id, 0)), 2, "CombatPillUseBtn does not consume pill when resolving == true")
	assert_false(bool(g.combat.state.get("pill_used_this_combat", false)), "CombatPillUseBtn does not mark pill used when resolving == true")

	g.resolving = false
	g._battle_screen._show_combat_quick_pill_confirm_modal(pill_id)
	await get_tree().process_frame
	var quick_modal: Node = g.overlay.get_node_or_null("CombatQuickPillConfirmModal")
	assert_not_null(quick_modal, "CombatQuickPillConfirmModal opens when player turn & not resolving")
	var confirm_btn: Button = quick_modal.find_child("CombatQuickPillConfirmBtn", true, false) as Button
	g.combat.state.phase = "lost"
	if confirm_btn != null:
		confirm_btn.pressed.emit()
		await get_tree().process_frame
	assert_eq(int(g.profile.alchemy_pills.get(pill_id, 0)), 2, "CombatQuickPillConfirmBtn does not consume pill when phase != player")
	assert_false(bool(g.combat.state.get("pill_used_this_combat", false)), "CombatQuickPillConfirmBtn does not mark pill used when phase != player")

	# Also verify modal entry blocked when phase != player
	g._battle_screen._show_combat_pill_modal()
	assert_null(g.overlay.get_node_or_null("CombatPillModal"), "_show_combat_pill_modal no-ops when phase != player")
	g._battle_screen._show_combat_quick_pill_confirm_modal(pill_id)
	assert_null(g.overlay.get_node_or_null("CombatQuickPillConfirmModal"), "_show_combat_quick_pill_confirm_modal no-ops when phase != player")

	_teardown_game(g)
