extends GutTest

# ==============================================================================
# Milestone #007 App Store Compliance & Bilingual UX Regression Suite
# Covers:
#   1. Guideline 5.1.1(v): SettingsModal pinned header, visible scrollbar,
#      above-the-fold Account/Delete/Legal buttons, cloud-linked sync layout
#      with zero overflow/truncation, and LegalModal scrollbar + padding.
#   2. Guideline 4.8: Unified Apple HIG Sign in with Apple / Google buttons
#      across TitleScreen, AccountSetup, AuthModal, and SettingsModal.
#   3. AccountSetup: no auto-focus caret bisecting empty placeholder.
#   4. Guideline 2.1: Season Pass provider gating (no placeholder notice or
#      permanently locked premium columns when unconfigured; fail-closed intact).
#   5. Bilingual currency terminology, Audio/SFX copy, Victory Recap rank,
#      Season Pass EN subtitle, Archetype EN naming, and Deck preset defaults.
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390.0, 844.0)

var _saved_save_text: String = ""
var _had_save_file: bool = false

func before_each() -> void:
	PurchaseService.clear_provider()
	_had_save_file = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save_file:
		var f := FileAccess.open(SpiritSave.PATH, FileAccess.READ)
		_saved_save_text = f.get_as_text() if f != null else ""

func after_each() -> void:
	PurchaseService.clear_provider()
	SpiritAuth.simulate_mode = false
	if _had_save_file:
		var f := FileAccess.open(SpiritSave.PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_saved_save_text)
	elif FileAccess.file_exists(SpiritSave.PATH):
		DirAccess.remove_absolute(SpiritSave.PATH)

func _create_mounted_game(lang_code: String) -> SpiritGame:
	var scene: PackedScene = load("res://Main.tscn")
	var game: SpiritGame = scene.instantiate() as SpiritGame
	game.set_anchors_preset(Control.PRESET_TOP_LEFT)
	game.custom_minimum_size = VIEWPORT_SIZE
	game.size = VIEWPORT_SIZE
	add_child_autofree(game)
	game.profile = SpiritSave.defaults(game.content)
	game.profile.gold = 420
	game.profile.spirit_jade = 85
	game.profile.spirit_dust = 120
	game.profile.tutorial_seen = true
	game.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true}
	game.lang = lang_code
	game.profile.language = lang_code
	game.test_day_override = 20000
	game.test_seed_override = 13579
	return game

func _settle_frames(count: int = 3) -> void:
	for _i: int in count:
		await get_tree().process_frame

func _assert_in_scroll_viewport(ctrl: Control, scroll: ScrollContainer, ctx: String) -> void:
	assert_not_null(ctrl, "%s exists" % ctx)
	if ctrl == null:
		return
	var s_rect := Rect2(scroll.global_position, scroll.size)
	var c_rect := Rect2(ctrl.global_position, ctrl.size)
	assert_true(c_rect.position.y >= s_rect.position.y - 1.5,
		"%s top (%.1f) >= scroll top (%.1f)" % [ctx, c_rect.position.y, s_rect.position.y])
	assert_true(c_rect.end.y <= s_rect.end.y + 1.5,
		"%s bottom (%.1f) <= scroll bottom (%.1f) at scroll_vertical=0" % [ctx, c_rect.end.y, s_rect.end.y])
	assert_true(ctrl.size.y >= 44.0 - 0.5,
		"%s height >= 44pt (got %.1f)" % [ctx, ctrl.size.y])

func test_settings_modal_scrollbar_above_the_fold_and_cloud_sync_no_overflow() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		for is_linked: bool in [false, true]:
			var game := _create_mounted_game(lang_code)
			await _settle_frames(2)
			if is_linked:
				game.profile.account = {
					"id": "acc-m7-test",
					"name": "Tester",
					"provider": "apple",
					"user_id": "uid-m7-apple-001",
					"email": "player@privaterelay.appleid.com",
					"linked_at": 1700000000,
					"cloud_synced_at": 1700000000,
					"created_at": 1700000000,
				}
			game.show_map()
			await _settle_frames(2)
			game._close_settings()
			game.show_settings()
			await _settle_frames(3)

			var state_tag := "[%s/%s]" % [lang_code, "linked" if is_linked else "guest"]
			var modal: Control = game.overlay.get_node_or_null("SettingsModal") as Control
			assert_not_null(modal, "%s SettingsModal opened" % state_tag)
			var scroll: TouchScrollContainer = modal.find_child("SettingsScroll", true, false) as TouchScrollContainer if modal != null else null
			assert_not_null(scroll, "%s SettingsScroll exists" % state_tag)
			if scroll != null:
				assert_true(scroll.show_vertical_scrollbar, "%s SettingsScroll.show_vertical_scrollbar is true" % state_tag)
				assert_false(scroll.allow_horizontal, "%s SettingsScroll.allow_horizontal is false" % state_tag)
				assert_eq(scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED,
					"%s SettingsScroll horizontal_scroll_mode is DISABLED" % state_tag)
				assert_eq(scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_AUTO,
					"%s SettingsScroll vertical_scroll_mode is AUTO" % state_tag)
				var v_bar: VScrollBar = scroll.get_v_scroll_bar()
				assert_not_null(v_bar, "%s SettingsScroll has v_scroll_bar" % state_tag)
				if v_bar != null:
					assert_true(v_bar.visible, "%s SettingsScroll vertical scrollbar is visible" % state_tag)
				assert_eq(scroll.scroll_vertical, 0, "%s SettingsScroll starts at scroll_vertical == 0" % state_tag)

				var priv_btn: Control = modal.find_child("PrivacyPolicyBtn", true, false) as Control
				var tos_btn: Control = modal.find_child("TermsOfServiceBtn", true, false) as Control
				_assert_in_scroll_viewport(priv_btn, scroll, "%s PrivacyPolicyBtn" % state_tag)
				_assert_in_scroll_viewport(tos_btn, scroll, "%s TermsOfServiceBtn" % state_tag)

				if is_linked:
					var del_btn: Control = modal.find_child("DeleteAccountBtn", true, false) as Control
					_assert_in_scroll_viewport(del_btn, scroll, "%s DeleteAccountBtn" % state_tag)

					var s_rect := Rect2(scroll.global_position, scroll.size)
					var panel_node: PanelContainer = modal.find_children("", "PanelContainer", true, false)[0] as PanelContainer
					var p_rect := Rect2(panel_node.global_position, panel_node.size)
					for btn_name: String in ["CloudSyncBtn", "SwitchAccountBtn", "SignOutBtn"]:
						var b: Button = modal.find_child(btn_name, true, false) as Button
						assert_not_null(b, "%s %s exists" % [state_tag, btn_name])
						if b != null:
							var b_rect := Rect2(b.global_position, b.size)
							assert_true(b_rect.position.x >= s_rect.position.x - 1.5,
								"%s %s left inside SettingsScroll" % [state_tag, btn_name])
							assert_true(b_rect.end.x <= s_rect.end.x + 1.5,
								"%s %s right (%.1f) <= SettingsScroll right (%.1f)" % [state_tag, btn_name, b_rect.end.x, s_rect.end.x])
							assert_true(b_rect.end.x <= p_rect.end.x + 1.5,
								"%s %s right (%.1f) <= SettingsModal panel right (%.1f)" % [state_tag, btn_name, b_rect.end.x, p_rect.end.x])
							assert_true(b.get_combined_minimum_size().x <= b.size.x + 1.0,
								"%s %s not truncated (min_x=%.1f <= size_x=%.1f)" % [state_tag, btn_name, b.get_combined_minimum_size().x, b.size.x])

			# Open LegalModal and verify scrollbar + MarginContainer padding
			var priv_open_btn: Button = modal.find_child("PrivacyPolicyBtn", true, false) as Button if modal != null else null
			if priv_open_btn != null:
				priv_open_btn.pressed.emit()
				await _settle_frames(3)
				var legal_modal: Control = game.overlay.get_node_or_null("LegalModal") as Control
				assert_not_null(legal_modal, "%s LegalModal opened" % state_tag)
				if legal_modal != null:
					var legal_scroll: TouchScrollContainer = null
					for sc in legal_modal.find_children("", "TouchScrollContainer", true, false):
						legal_scroll = sc as TouchScrollContainer
						break
					assert_not_null(legal_scroll, "%s LegalModal has TouchScrollContainer" % state_tag)
					if legal_scroll != null:
						assert_true(legal_scroll.show_vertical_scrollbar, "%s LegalModal scroll shows vertical scrollbar" % state_tag)
						assert_eq(legal_scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED,
							"%s LegalModal horizontal_scroll_mode is DISABLED" % state_tag)
						var lv_bar: VScrollBar = legal_scroll.get_v_scroll_bar()
						assert_not_null(lv_bar, "%s LegalModal has v_scroll_bar" % state_tag)
						if lv_bar != null:
							assert_true(lv_bar.visible, "%s LegalModal v_scroll_bar is visible" % state_tag)
						var margin_node: MarginContainer = null
						for mc in legal_scroll.get_children():
							if mc is MarginContainer:
								margin_node = mc as MarginContainer
								break
						assert_not_null(margin_node, "%s LegalModal wraps list in MarginContainer" % state_tag)
						if margin_node != null:
							assert_true(margin_node.get_theme_constant("margin_right") >= 8,
								"%s LegalModal MarginContainer margin_right >= 8" % state_tag)
					legal_modal.queue_free()
			game._close_settings()
			await _settle_frames(1)

func _assert_oauth_pair(container: Node, apple_name: String, google_name: String, game: SpiritGame, ctx: String) -> void:
	var expected_apple: String = game.t("ui.auth_apple")
	var expected_google: String = game.t("ui.auth_google")
	var specs: Array = [
		[apple_name, expected_apple],
		[google_name, expected_google],
	]
	for spec in specs:
		var btn_name: String = str(spec[0])
		var expected_text: String = str(spec[1])
		var btn: Button = container.find_child(btn_name, true, false) as Button
		assert_not_null(btn, "%s %s exists" % [ctx, btn_name])
		if btn == null:
			continue
		assert_eq(btn.text, expected_text, "%s %s uses full HIG label" % [ctx, btn_name])
		assert_true(btn.size.y >= 44.0 - 0.5, "%s %s height >= 44pt (got %.1f)" % [ctx, btn_name, btn.size.y])
		assert_true(btn.global_position.x >= -1.0 and btn.global_position.x + btn.size.x <= VIEWPORT_SIZE.x + 1.0,
			"%s %s fits inside 390px viewport (x=%.1f..%.1f)" % [ctx, btn_name, btn.global_position.x, btn.global_position.x + btn.size.x])
		assert_true(btn.get_combined_minimum_size().x <= btn.size.x + 1.0,
			"%s %s text not truncated (min_x=%.1f <= size_x=%.1f)" % [ctx, btn_name, btn.get_combined_minimum_size().x, btn.size.x])
		var icon: TextureRect = btn.find_child("OAuthIcon", true, false) as TextureRect
		assert_not_null(icon, "%s %s has OAuthIcon" % [ctx, btn_name])
		if icon != null:
			assert_true(icon.size.x <= 18.0 and icon.size.y <= 18.0,
				"%s %s OAuthIcon <= 18x18 (got %.1fx%.1f)" % [ctx, btn_name, icon.size.x, icon.size.y])

func test_oauth_buttons_hig_labels_and_icons_across_all_four_surfaces() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		# 1. TitleScreen
		game.show_title_screen()
		await _settle_frames(3)
		_assert_oauth_pair(game.root, "TitleAppleBtn", "TitleGoogleBtn", game, "[%s/TitleScreen]" % lang_code)

		# 2. AccountSetup
		game.show_account_setup()
		await _settle_frames(3)
		_assert_oauth_pair(game.root, "SignInWithAppleBtn", "SignInWithGoogleBtn", game, "[%s/AccountSetup]" % lang_code)

		# 3. AuthModal
		game.show_map()
		await _settle_frames(2)
		game.show_auth_modal()
		await _settle_frames(3)
		_assert_oauth_pair(game.overlay, "AuthAppleBtn", "AuthGoogleBtn", game, "[%s/AuthModal]" % lang_code)
		game._close_auth_modal()
		await _settle_frames(1)

		# 4. SettingsModal (guest)
		game._close_settings()
		game.show_settings()
		await _settle_frames(3)
		_assert_oauth_pair(game.overlay, "SignInWithAppleBtn", "SignInWithGoogleBtn", game, "[%s/SettingsModal]" % lang_code)
		game._close_settings()
		await _settle_frames(1)

func test_account_setup_no_autofocus_on_empty_name() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		game.profile.account.name = ""
		await _settle_frames(2)
		game.show_account_setup()
		await _settle_frames(3)

		var fields := game.root.find_children("", "LineEdit", true, false)
		assert_gt(fields.size(), 0, "[%s] AccountSetup has name LineEdit" % lang_code)
		if fields.size() > 0:
			var field: LineEdit = fields[0] as LineEdit
			assert_eq(field.text, "", "[%s] AccountSetup LineEdit is empty" % lang_code)
			assert_false(field.has_focus(), "[%s] AccountSetup LineEdit does not auto-focus when empty" % lang_code)

func test_season_pass_provider_gating_and_fail_closed() -> void:
	var game := _create_mounted_game("en")
	await _settle_frames(2)
	game.profile.season_pass.xp = 600
	game.profile.season_pass.is_premium = false

	# Case A: No billing provider + not premium -> clean Free Track only, fail-closed
	PurchaseService.clear_provider()
	game.show_season_pass()
	await _settle_frames(3)
	assert_null(game.root.find_child("SeasonPassStoreUnavailableNotice", true, false),
		"No SeasonPassStoreUnavailableNotice when billing provider is absent")
	assert_null(game.root.find_child("SeasonPassBuyBtn", true, false),
		"No SeasonPassBuyBtn when billing provider is absent")
	assert_null(game.root.find_child("SeasonPassRestoreBtn", true, false),
		"No SeasonPassRestoreBtn when billing provider is absent")
	assert_null(game.root.find_child("SeasonPassPremCol_1", true, false),
		"No SeasonPassPremCol_1 when billing provider is absent and not premium")
	assert_null(game.root.find_child("SeasonPassPremCol_20", true, false),
		"No SeasonPassPremCol_20 when billing provider is absent and not premium")
	assert_not_null(game.root.find_child("SeasonPassTier_1", true, false),
		"Free Track SeasonPassTier_1 renders when no provider")
	assert_not_null(game.root.find_child("SeasonPassTier_20", true, false),
		"Free Track SeasonPassTier_20 renders when no provider")
	assert_false(PurchaseService.has_premium(game.profile),
		"PurchaseService remains fail-closed (has_premium == false)")

	var hint_txt: String = game.t("ui.season_pass_premium_hint")
	var hint_count_no_prov := 0
	for lbl in game.root.find_children("", "Label", true, false):
		if (lbl as Label).text == hint_txt:
			hint_count_no_prov += 1
	assert_eq(hint_count_no_prov, 0, "ui.season_pass_premium_hint does not render when no provider")

	# Case B: BillingProviderStub wired + not premium -> Buy/Restore + locked premium columns
	PurchaseService.set_provider(BillingProviderStub.new())
	game.show_season_pass()
	await _settle_frames(3)
	var buy_btn: Control = game.root.find_child("SeasonPassBuyBtn", true, false) as Control
	var restore_btn: Control = game.root.find_child("SeasonPassRestoreBtn", true, false) as Control
	assert_not_null(buy_btn, "SeasonPassBuyBtn renders with provider")
	assert_not_null(restore_btn, "SeasonPassRestoreBtn renders with provider")
	if buy_btn != null:
		assert_true(buy_btn.size.y >= 44.0 - 0.5, "SeasonPassBuyBtn height >= 44pt")
	if restore_btn != null:
		assert_true(restore_btn.size.y >= 44.0 - 0.5, "SeasonPassRestoreBtn height >= 44pt")
	assert_not_null(game.root.find_child("SeasonPassPremCol_1", true, false),
		"SeasonPassPremCol_1 renders with provider")
	assert_not_null(game.root.find_child("SeasonPassPremCol_20", true, false),
		"SeasonPassPremCol_20 renders with provider")
	var hint_count_with_prov := 0
	for lbl in game.root.find_children("", "Label", true, false):
		if (lbl as Label).text == hint_txt:
			hint_count_with_prov += 1
	assert_eq(hint_count_with_prov, 1, "ui.season_pass_premium_hint renders once with provider")
	for tier_idx: int in range(1, 21):
		assert_null(game.root.find_child("ClaimPremTierBtn_%d" % tier_idx, true, false),
			"No ClaimPremTierBtn_%d while not premium" % tier_idx)

	# Case C: Verified premium owner (even without provider) -> premium columns render
	PurchaseService.clear_provider()
	game.profile.season_pass.is_premium = true
	game.show_season_pass()
	await _settle_frames(3)
	assert_not_null(game.root.find_child("SeasonPassPremCol_1", true, false),
		"SeasonPassPremCol_1 renders for existing premium owner even without provider")

func test_bilingual_currency_terminology_and_copy_polish() -> void:
	var content := SpiritContent.new()

	# Currency unification: 金币 for Gold, 灵玉 for Jade
	assert_eq(content.ui("ui.gold", "zh-Hans"), "金币", "ui.gold in zh-Hans is 金币")
	assert_eq(content.ui("ui.cloud_stat_jade", "zh-Hans"), "灵玉: %d", "ui.cloud_stat_jade in zh-Hans is 灵玉: %d")

	var currency_keys: Array[String] = [
		"ui.gold", "ui.gold_insufficient", "ui.shop_need_gold", "ui.cloud_stat_jade",
		"ui.gold_reward", "ui.event_opt_potion", "ui.shop_potion",
		"ui.bonus_gold_choice", "ui.rest_heal_choice", "ui.event_blood_pact",
		"ui.abyss_reward_toast", "push.harvest.body", "ui.seven_day_journey_sub",
		"mutator.barren_harvest.desc", "ui.idle_harvest_rate_fmt", "ui.idle_harvest_acc_fmt",
		"ui.idle_harvest_claim", "ui.idle_harvest_toast", "ui.idle_harvest_fast_toast",
		"ui.defeat_diag_general", "ui.phantom_arena_chest_toast", "ui.auto_summary_toast",
		"ui.samsara_blessing_gold", "ui.samsara_modal_lore", "ui.samsara_modal_kept",
		"ui.terms_of_service_content",
	]
	for k: String in currency_keys:
		var zh_val: String = content.ui(k, "zh-Hans")
		assert_false("灵石" in zh_val, "Currency key '%s' has zero '灵石' in zh-Hans (got '%s')" % [k, zh_val])

	var no_diamond_keys: Array[String] = [
		"ui.gold_reward", "ui.event_opt_potion", "ui.bonus_gold_choice",
		"ui.rest_heal_choice", "ui.event_blood_pact", "ui.abyss_reward_toast",
	]
	for k: String in no_diamond_keys:
		for lc: String in ["zh-Hans", "en"]:
			var val: String = content.ui(k, lc)
			assert_false("◆" in val, "Key '%s' [%s] has zero '◆' prefix (got '%s')" % [k, lc, val])

	# Audio header & SFX glyphs
	assert_eq(content.ui("ui.settings_audio", "zh-Hans"), "声音设置", "ui.settings_audio zh-Hans")
	assert_eq(content.ui("ui.settings_audio", "en"), "Audio", "ui.settings_audio en")
	assert_eq(content.ui("ui.settings_sfx_on", "zh-Hans"), "音效 开", "ui.settings_sfx_on zh-Hans")
	assert_eq(content.ui("ui.settings_sfx_off", "zh-Hans"), "音效 关", "ui.settings_sfx_off zh-Hans")
	assert_eq(content.ui("ui.settings_sfx_on", "en"), "SFX On", "ui.settings_sfx_on en")
	assert_eq(content.ui("ui.settings_sfx_off", "en"), "SFX Off", "ui.settings_sfx_off en")
	for k: String in ["ui.settings_sfx_on", "ui.settings_sfx_off"]:
		for lc: String in ["zh-Hans", "en"]:
			assert_false("⚔" in content.ui(k, lc), "No crossed-swords glyph in %s [%s]" % [k, lc])

	# Season Pass EN subtitle & non-developer notice
	var sp_sub_en: String = content.ui("ui.season_pass_sub", "en")
	assert_false("「" in sp_sub_en or "」" in sp_sub_en,
		"ui.season_pass_sub EN has no CJK corner brackets (got '%s')" % sp_sub_en)

	# Archetype EN naming without redundant 'Archetype' suffix
	for arch_key: String in ["ui.archetype_burn", "ui.archetype_poison", "ui.archetype_shield", "ui.archetype_combo", "ui.archetype_balanced"]:
		var arch_en: String = content.ui(arch_key, "en")
		assert_false(arch_en.ends_with("Archetype"),
			"%s EN drops redundant 'Archetype' suffix (got '%s')" % [arch_key, arch_en])

	# Victory recap EN rank formatting: [Dao Rank: S] / [Dao Rank: B] without 【 or Rank S
	var game := _create_mounted_game("en")
	await _settle_frames(2)
	game.profile.health = 60
	var s_recap: Control = game._build_victory_recap_card({"turns_taken": 3, "damage_dealt": 50, "direct_damage": 50, "dot_damage": 0, "cards_played": 5})
	var s_texts := ""
	for lbl in s_recap.find_children("", "Label", true, false):
		s_texts += (lbl as Label).text + " | "
	assert_true("[Dao Rank: S]" in s_texts, "EN victory recap shows '[Dao Rank: S]' (got '%s')" % s_texts)
	assert_false("【" in s_texts or "Rank S" in s_texts, "EN victory recap omits CJK brackets and 'Rank S' (got '%s')" % s_texts)
	s_recap.free()

	var b_recap: Control = game._build_victory_recap_card({"turns_taken": 0, "damage_dealt": 0, "direct_damage": 0, "dot_damage": 0, "cards_played": 0})
	var b_texts := ""
	for lbl in b_recap.find_children("", "Label", true, false):
		b_texts += (lbl as Label).text + " | "
	assert_true("[Dao Rank: B]" in b_texts, "EN zero-telemetry recap shows '[Dao Rank: B]' (got '%s')" % b_texts)
	assert_false("【" in b_texts or "Rank B" in b_texts, "EN zero-telemetry recap omits CJK brackets and 'Rank B' (got '%s')" % b_texts)
	b_recap.free()

	# Deck preset localization: fresh defaults, legacy '预设 1/2/3', and custom user names
	var fresh_prof: Dictionary = SpiritSave.defaults(content)
	assert_eq(fresh_prof.deck_preset_names.get("1", ""), "方案 I", "Fresh default preset 1 is '方案 I'")
	assert_eq(fresh_prof.deck_preset_names.get("2", ""), "方案 II", "Fresh default preset 2 is '方案 II'")
	assert_eq(fresh_prof.deck_preset_names.get("3", ""), "方案 III", "Fresh default preset 3 is '方案 III'")

	game.lang = "en"
	game.profile.deck_preset_names = {"1": "预设 1", "2": "方案 II", "3": "My Fire Deck"}
	assert_eq(game._shop_deck_screen._resolve_preset_name(1), "Preset I", "EN resolves legacy '预设 1' -> 'Preset I'")
	assert_eq(game._shop_deck_screen._resolve_preset_name(2), "Preset II", "EN resolves default '方案 II' -> 'Preset II'")
	assert_eq(game._shop_deck_screen._resolve_preset_name(3), "My Fire Deck", "EN preserves custom preset name")

	game.lang = "zh-Hans"
	game.profile.deck_preset_names = {"1": "预设 1", "2": "Preset II", "3": "九天离火阵"}
	assert_eq(game._shop_deck_screen._resolve_preset_name(1), "方案 I", "zh-Hans resolves legacy '预设 1' -> '方案 I'")
	assert_eq(game._shop_deck_screen._resolve_preset_name(2), "方案 II", "zh-Hans resolves EN default 'Preset II' -> '方案 II'")
	assert_eq(game._shop_deck_screen._resolve_preset_name(3), "九天离火阵", "zh-Hans preserves custom preset name")
