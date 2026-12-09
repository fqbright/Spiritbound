extends GutTest

# ==============================================================================
# Apple HIG 44x44pt Touch-Target & Layout Regression Suite (ZH + EN)
# ==============================================================================

const TOUCH_MIN := 44.0
const VIEWPORT_SIZE := Vector2(390.0, 844.0)

var content: SpiritContent

func before_all() -> void:
	content = SpiritContent.new()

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
	game.profile.currencies = {"gold": 420, "spirit_jade": 85, "trial_token": 60, "abyss_shard": 15}
	game.profile.stamina = {"current": 85, "max": 100, "last_regen_time": 1700000000}
	game.profile.tutorial_seen = true
	game.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true}
	game.lang = lang_code
	game.profile.language = lang_code
	game.test_day_override = 20000
	game.test_seed_override = 424242
	return game

func _settle_frames(count := 3) -> void:
	for _i: int in count:
		await get_tree().process_frame

func _assert_all_enabled_buttons_hig(container: Node, label: String) -> int:
	var checked := 0
	var violations: Array[String] = []
	for n: Node in container.find_children("", "Button", true, false):
		var btn: Button = n as Button
		if btn == null or not btn.is_visible_in_tree() or btn.disabled:
			continue
		checked += 1
		var w: float = maxf(btn.size.x, btn.custom_minimum_size.x)
		var h: float = maxf(btn.size.y, btn.custom_minimum_size.y)
		if btn.size.x > 0.0 and btn.size.y > 0.0:
			w = btn.size.x
			h = btn.size.y
		if w < TOUCH_MIN - 0.5 or h < TOUCH_MIN - 0.5:
			violations.append("%s ('%s') = %.1fx%.1f (min %.1fx%.1f)" % [
				btn.name, btn.text.substr(0, 18), btn.size.x, btn.size.y,
				btn.custom_minimum_size.x, btn.custom_minimum_size.y
			])
	assert_eq(violations.size(), 0,
		"[%s] Enabled Button(s) below 44x44pt HIG minimum: %s" % [label, "; ".join(violations)])
	return checked

func test_map_screen_touch_targets_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.show_map()
		await _settle_frames(3)
		var n := _assert_all_enabled_buttons_hig(game.root, "Map/%s" % lang_code)
		assert_gt(n, 5, "[%s] Map screen rendered interactive buttons" % lang_code)
		var gold_row: BoxContainer = game.root.find_child("HeaderGoldRow", true, false) as BoxContainer
		assert_not_null(gold_row, "[%s] HeaderGoldRow exists" % lang_code)
		assert_true(gold_row is HBoxContainer, "[%s] HeaderGoldRow is horizontal HBoxContainer" % lang_code)

func test_battle_screen_touch_targets_vertical_budget_and_inspector() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.profile.unlocked = 15
		game.begin_battle(0)
		game.combat.state["weather_affix"] = "solar"
		game.combat.state["turn_combo_count"] = 3
		game.active_modifier = {
			"name": "烈焰领域", "name_en": "Blazing Field",
			"detail": "所有火焰伤害 +2", "detail_en": "All fire damage +2"
		}
		game.combat.state.player.shield = 15
		game.combat.state.player.focus = 2
		game.combat.state.player["strength"] = 2
		game.combat.state.player.burn = 1
		game.combat.state.equipment = ["spiritSword", "ironShield"]
		game.combat.state["relics"] = ["foxCharm", "starShard"]
		game.combat.state["exhaust"] = [{"uid": 88001, "card_id": "strike"}]
		game.combat.state["qi_gauge"] = 100
		game.combat.state["undo_state"] = game.combat.state.duplicate(true)
		if not game.combat.state.enemies.is_empty():
			game.combat.state.enemies[0].shield = 10
			game.combat.state.enemies[0].burn = 3
			game.combat.state.enemies[0].poison = 2
			game.combat.state.enemies[0].stun = 1
			game.combat.state.enemies[0].vulnerable = 2
			game.combat.state.enemies[0].weak = 1
		game.show_battle()
		await _settle_frames(3)

		var n := _assert_all_enabled_buttons_hig(game.root, "Battle/%s" % lang_code)
		assert_gt(n, 5, "[%s] Battle screen rendered interactive buttons" % lang_code)

		# EnemyBadges must be non-interactive chips <= 32px wide
		var enemy_badges: Control = game.root.find_child("EnemyBadges", true, false) as Control
		assert_not_null(enemy_badges, "[%s] EnemyBadges exists" % lang_code)
		if enemy_badges != null:
			assert_eq(enemy_badges.get_child_count(), 6, "[%s] EnemyBadges has 6 status chips" % lang_code)
			for chip: Node in enemy_badges.get_children():
				assert_false(chip is BaseButton, "[%s] Enemy status chip must be non-interactive" % lang_code)
				if chip is Control:
					assert_true((chip as Control).custom_minimum_size.x <= 32.0,
						"[%s] Enemy chip width <= 32px" % lang_code)

		# Weather badge must be non-interactive PanelContainer
		var w_badge: Control = game.root.find_child("BattleWeatherBadge", true, false) as Control
		assert_not_null(w_badge, "[%s] BattleWeatherBadge exists" % lang_code)
		assert_false(w_badge is BaseButton, "[%s] BattleWeatherBadge is non-interactive" % lang_code)

		# CombatEffectsInspectBtn >= 44x44 and opens CombatEffectsModal with >= 44x44 close btn
		var inspect_btn: Button = game.root.find_child("CombatEffectsInspectBtn", true, false) as Button
		assert_not_null(inspect_btn, "[%s] CombatEffectsInspectBtn exists" % lang_code)
		if inspect_btn != null:
			assert_true(inspect_btn.size.x >= TOUCH_MIN and inspect_btn.size.y >= TOUCH_MIN,
				"[%s] CombatEffectsInspectBtn >= 44x44" % lang_code)
			inspect_btn.pressed.emit()
			await _settle_frames(2)
			var modal: Node = game.overlay.find_child("CombatEffectsModal", true, false)
			assert_not_null(modal, "[%s] CombatEffectsModal opens" % lang_code)
			if modal != null:
				_assert_all_enabled_buttons_hig(modal, "CombatEffectsModal/%s" % lang_code)
				var close_btn: Button = modal.find_child("CombatEffectsCloseBtn", true, false) as Button
				assert_not_null(close_btn, "[%s] CombatEffectsCloseBtn exists" % lang_code)
				if close_btn != null:
					close_btn.pressed.emit()
					await _settle_frames(2)
			assert_null(game.overlay.find_child("CombatEffectsModal", true, false),
				"[%s] CombatEffectsModal closes cleanly" % lang_code)

		# Worst-case vertical budget inside _create_page(4) must stay <= 776px
		var speed_btn: Control = game.root.find_child("SpeedToggle", true, false) as Control
		assert_not_null(speed_btn, "[%s] SpeedToggle exists" % lang_code)
		if speed_btn != null:
			var page_node: Node = speed_btn.get_parent().get_parent().get_parent()
			if page_node is VBoxContainer:
				var min_h: float = (page_node as VBoxContainer).get_combined_minimum_size().y
				assert_true(min_h <= 776.0,
					"[%s] Battle worst-case vertical layout (%.1f) <= 776.0" % [lang_code, min_h])

func test_rewards_screen_touch_targets_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.begin_battle(4)
		game.battle_log.entries.append({"kind": "card", "turn": 1, "card": "strike"})
		game._grant_stage_rewards()
		game.pending_rewards["great_boss_kill"] = true
		game.profile["rate_prompted"] = false
		game.profile.unlocked = 5
		game.show_reward_details()
		await _settle_frames(3)
		var n := _assert_all_enabled_buttons_hig(game.root, "Rewards/%s" % lang_code)
		assert_gt(n, 4, "[%s] Rewards screen rendered interactive buttons" % lang_code)

func test_shop_curated_and_exchange_touch_targets_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.profile.collection["emberClaw"] = 2
		game.shop_tab = "curated"
		game.show_shop()
		await _settle_frames(3)
		var n_cur := _assert_all_enabled_buttons_hig(game.root, "ShopCurated/%s" % lang_code)
		assert_gt(n_cur, 4, "[%s] Curated Shop rendered interactive buttons" % lang_code)

		game.shop_tab = "exchange"
		game.show_shop()
		await _settle_frames(3)
		var n_ex := _assert_all_enabled_buttons_hig(game.root, "ShopExchange/%s" % lang_code)
		assert_gt(n_ex, 3, "[%s] Exchange Shop rendered interactive buttons" % lang_code)

func test_deck_drawer_lifecycle_card_controls_and_detail_modal_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.show_map()
		await _settle_frames(2)

		# Fresh navigation collapses DeckToolsDrawer
		game.show_deck()
		await _settle_frames(3)
		assert_null(game.root.find_child("DeckToolsDrawer", true, false),
			"[%s] DeckToolsDrawer defaults to collapsed on fresh navigation" % lang_code)
		_assert_all_enabled_buttons_hig(game.root, "DeckCollapsed/%s" % lang_code)

		# Expanding drawer shows all tool controls >= 44pt and persists across in-deck filter rebuilds
		var toggle_btn: Button = game.root.find_child("DeckToolsToggleBtn", true, false) as Button
		assert_not_null(toggle_btn, "[%s] DeckToolsToggleBtn exists" % lang_code)
		toggle_btn.pressed.emit()
		await _settle_frames(3)
		assert_not_null(game.root.find_child("DeckToolsDrawer", true, false),
			"[%s] DeckToolsDrawer expands on tap" % lang_code)
		_assert_all_enabled_buttons_hig(game.root, "DeckExpanded/%s" % lang_code)

		# Filter rebuild keeps drawer expanded
		var kind_chips: Control = game.root.find_child("DeckKindChips", true, false) as Control
		assert_not_null(kind_chips, "[%s] DeckKindChips exists in drawer" % lang_code)
		if kind_chips != null and kind_chips.get_child_count() > 1:
			(kind_chips.get_child(1) as Button).pressed.emit()
			await _settle_frames(2)
			assert_not_null(game.root.find_child("DeckToolsDrawer", true, false),
				"[%s] DeckToolsDrawer stays expanded after in-deck filter rebuild" % lang_code)
			# Reset filter
			var reset_chips: Control = game.root.find_child("DeckKindChips", true, false) as Control
			if reset_chips != null and reset_chips.get_child_count() > 0:
				(reset_chips.get_child(0) as Button).pressed.emit()
				await _settle_frames(2)

		# Card Detail Modal buttons >= 44pt including FoilBtn
		var inspect_btn: Button = game.root.find_child("InspectBtn_strike", true, false) as Button
		assert_not_null(inspect_btn, "[%s] InspectBtn_strike exists on card tile" % lang_code)
		if inspect_btn != null:
			inspect_btn.pressed.emit()
			await _settle_frames(3)
			var detail_modal: Node = game.overlay.find_child("CardDetailModal", true, false)
			assert_not_null(detail_modal, "[%s] CardDetailModal opens" % lang_code)
			if detail_modal != null:
				assert_not_null(detail_modal.find_child("FoilBtn_strike", true, false),
					"[%s] FoilBtn_strike resides inside CardDetailModal" % lang_code)
				_assert_all_enabled_buttons_hig(detail_modal, "CardDetailModal/%s" % lang_code)

		# Navigating away and back resets drawer to collapsed
		game.show_map()
		await _settle_frames(2)
		game.show_deck()
		await _settle_frames(2)
		assert_null(game.root.find_child("DeckToolsDrawer", true, false),
			"[%s] Navigating away and back collapses DeckToolsDrawer again" % lang_code)

func test_camp_treasury_codex_challenges_touch_targets_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		# Camp (character tab)
		game.profile.unlocked = 20
		game.camp_tab = "character"
		game.show_camp()
		await _settle_frames(3)
		assert_null(game.root.find_child("HeroSpotlightPedestal", true, false),
			"[%s] HeroSpotlightPedestal removed from Camp" % lang_code)
		var n_camp := _assert_all_enabled_buttons_hig(game.root, "Camp/%s" % lang_code)
		assert_gt(n_camp, 8, "[%s] Camp rendered interactive buttons" % lang_code)

		# Treasury Inspector modal
		game.show_map()
		await _settle_frames(2)
		game.show_treasury_inspector()
		await _settle_frames(3)
		var tr_modal: Node = game.overlay.find_child("TreasuryInspectorModal", true, false)
		assert_not_null(tr_modal, "[%s] TreasuryInspectorModal opened" % lang_code)
		if tr_modal != null:
			_assert_all_enabled_buttons_hig(tr_modal, "Treasury/%s" % lang_code)

		# Codex screen
		game.compendium_tab = "codex"
		game.show_compendium()
		await _settle_frames(3)
		_assert_all_enabled_buttons_hig(game.root, "Codex/%s" % lang_code)

		# Challenges screen (unlocked = 20)
		game.profile.unlocked = 20
		game.profile.difficulty = 2
		game.camp_tab = "challenges"
		game.show_challenges()
		await _settle_frames(3)
		var n_ch := _assert_all_enabled_buttons_hig(game.root, "Challenges/%s" % lang_code)
		assert_gt(n_ch, 8, "[%s] Challenges rendered interactive buttons" % lang_code)

func test_settings_and_leaderboard_modals_touch_targets_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.show_map()
		await _settle_frames(2)

		# Settings — guest without provider
		PurchaseService.clear_provider()
		game._close_settings()
		game.show_settings()
		await _settle_frames(3)
		var s_modal: Node = game.overlay.find_child("SettingsModal", true, false)
		assert_not_null(s_modal, "[%s] SettingsModal opened (guest)" % lang_code)
		if s_modal != null:
			assert_null(s_modal.find_child("RestorePurchasesBtn", true, false),
				"[%s] Guest without billing provider hides RestorePurchasesBtn" % lang_code)
			_assert_all_enabled_buttons_hig(s_modal, "SettingsGuest/%s" % lang_code)
		game._close_settings()

		# Settings — cloud-linked without provider (still hides RestorePurchasesBtn)
		SpiritSave.link_account(game.profile, "apple", "apple_hig_test", "hig@test.com", "HigUser")
		game.show_settings()
		await _settle_frames(3)
		var s_modal_linked: Node = game.overlay.find_child("SettingsModal", true, false)
		assert_not_null(s_modal_linked, "[%s] SettingsModal opened (linked, no provider)" % lang_code)
		if s_modal_linked != null:
			assert_null(s_modal_linked.find_child("RestorePurchasesBtn", true, false),
				"[%s] Cloud-linked without billing provider still hides RestorePurchasesBtn" % lang_code)
			_assert_all_enabled_buttons_hig(s_modal_linked, "SettingsLinkedNoProv/%s" % lang_code)
		game._close_settings()

		# Settings — cloud-linked WITH provider (shows >= 44pt RestorePurchasesBtn)
		PurchaseService.set_provider(BillingProviderStub.new())
		game.show_settings()
		await _settle_frames(3)
		var s_modal_prov: Node = game.overlay.find_child("SettingsModal", true, false)
		assert_not_null(s_modal_prov, "[%s] SettingsModal opened (linked + provider)" % lang_code)
		if s_modal_prov != null:
			var r_btn: Control = s_modal_prov.find_child("RestorePurchasesBtn", true, false) as Control
			assert_not_null(r_btn, "[%s] RestorePurchasesBtn shown when provider available" % lang_code)
			_assert_all_enabled_buttons_hig(s_modal_prov, "SettingsWithProvider/%s" % lang_code)
		game._close_settings()
		PurchaseService.clear_provider()

		# Leaderboard modal with populated entries
		game.show_leaderboard("abyss")
		await _settle_frames(6)
		var lb_modal: Node = game.overlay.find_child("LeaderboardModal", true, false)
		assert_not_null(lb_modal, "[%s] LeaderboardModal opened" % lang_code)
		if lb_modal != null:
			_assert_all_enabled_buttons_hig(lb_modal, "Leaderboard/%s" % lang_code)
			var duel0: Control = lb_modal.find_child("GhostDuelBtn_0", true, false) as Control
			var insp0: Control = lb_modal.find_child("DeckInspectBtn_0", true, false) as Control
			if duel0 != null:
				assert_true(duel0.size.x >= TOUCH_MIN and duel0.size.y >= TOUCH_MIN,
					"[%s] GhostDuelBtn_0 >= 44x44" % lang_code)
			if insp0 != null:
				assert_true(insp0.size.x >= TOUCH_MIN and insp0.size.y >= TOUCH_MIN,
					"[%s] DeckInspectBtn_0 >= 44x44" % lang_code)

func test_m6_title_account_auth_modal_touch_targets_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		# TitleScreen (guest)
		game.show_title_screen()
		await _settle_frames(3)
		var n_title_guest := _assert_all_enabled_buttons_hig(game.root, "TitleGuest/%s" % lang_code)
		assert_gt(n_title_guest, 5, "[%s] TitleScreen guest rendered interactive buttons" % lang_code)

		# TitleScreen (linked)
		SpiritSave.link_account(game.profile, "apple", "apple_m6_title", "m6@test.com", "M6Tester")
		game.show_title_screen()
		await _settle_frames(3)
		var n_title_linked := _assert_all_enabled_buttons_hig(game.root, "TitleLinked/%s" % lang_code)
		assert_gt(n_title_linked, 3, "[%s] TitleScreen linked rendered interactive buttons" % lang_code)

		# AccountSetup
		game.show_account_setup()
		await _settle_frames(3)
		var n_acc := _assert_all_enabled_buttons_hig(game.root, "AccountSetup/%s" % lang_code)
		assert_gt(n_acc, 4, "[%s] AccountSetup rendered interactive buttons" % lang_code)

		# AuthModal (login + signup + signed-in) + bounded viewport height via AuthModalScroll
		game.show_map()
		await _settle_frames(2)
		game.show_auth_modal()
		await _settle_frames(3)
		var auth_modal: Node = game.overlay.find_child("AuthModal", true, false)
		assert_not_null(auth_modal, "[%s] AuthModal opened" % lang_code)
		if auth_modal != null:
			var auth_scroll: ScrollContainer = auth_modal.find_child("AuthModalScroll", true, false) as ScrollContainer
			assert_not_null(auth_scroll, "[%s] AuthModal uses bounded AuthModalScroll" % lang_code)
			_assert_all_enabled_buttons_hig(auth_modal, "AuthModalLogin/%s" % lang_code)
			# Switch to signup mode while signed-in (AuthNameInput + AuthSignOutBtn both visible)
			var tab_signup: Button = auth_modal.find_child("AuthTabSignup", true, false) as Button
			assert_not_null(tab_signup, "[%s] AuthTabSignup exists" % lang_code)
			if tab_signup != null:
				tab_signup.pressed.emit()
				await _settle_frames(3)
				_assert_all_enabled_buttons_hig(auth_modal, "AuthModalSignupSignedIn/%s" % lang_code)
			var auth_panel: PanelContainer = auth_scroll.get_parent() as PanelContainer
			assert_not_null(auth_panel, "[%s] AuthModal panel exists" % lang_code)
			if auth_panel != null:
				assert_true(auth_panel.size.y <= VIEWPORT_SIZE.y,
					"[%s] AuthModal panel height (%.1f) fits within 844px viewport" % [lang_code, auth_panel.size.y])
				assert_true(auth_panel.size.x <= VIEWPORT_SIZE.x,
					"[%s] AuthModal panel width (%.1f) fits within 390px viewport" % [lang_code, auth_panel.size.x])
		game._close_auth_modal()
		await _settle_frames(1)

func test_m6_season_pass_friends_meridian_fusion_sweep_touch_targets_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.profile.unlocked = 25
		game.profile.season_pass = {"xp": 450, "claimed_free": [], "claimed_premium": [], "is_premium": false}

		# SeasonPass free without billing provider
		PurchaseService.clear_provider()
		game.show_season_pass()
		await _settle_frames(3)
		_assert_all_enabled_buttons_hig(game.root, "SeasonPassFreeNoProv/%s" % lang_code)

		# SeasonPass free with billing provider
		PurchaseService.set_provider(BillingProviderStub.new())
		game.show_season_pass()
		await _settle_frames(3)
		_assert_all_enabled_buttons_hig(game.root, "SeasonPassFreeWithProv/%s" % lang_code)
		PurchaseService.clear_provider()

		# SeasonPass premium
		game.profile.season_pass.is_premium = true
		game.show_season_pass()
		await _settle_frames(3)
		_assert_all_enabled_buttons_hig(game.root, "SeasonPassPremium/%s" % lang_code)

		# FriendsModal (guest & linked with a friend entry)
		game.show_map()
		await _settle_frames(2)
		game.profile.friends = [{"user_id": "friend_m6_1", "name": "AllyFox"}]
		game._camp_screen.show_friends_modal()
		await _settle_frames(3)
		var fr_guest: Node = game.overlay.find_child("FriendsModal", true, false)
		assert_not_null(fr_guest, "[%s] FriendsModal opened (guest)" % lang_code)
		if fr_guest != null:
			_assert_all_enabled_buttons_hig(fr_guest, "FriendsGuest/%s" % lang_code)
		SpiritSave.link_account(game.profile, "apple", "apple_fr_m6", "fr@test.com", "FrTester")
		game._camp_screen.show_friends_modal()
		await _settle_frames(3)
		var fr_linked: Node = game.overlay.find_child("FriendsModal", true, false)
		if fr_linked != null:
			_assert_all_enabled_buttons_hig(fr_linked, "FriendsLinked/%s" % lang_code)
		game._camp_screen._close_friends_modal()

		# MeridianModal
		game.show_meridian_modal()
		await _settle_frames(3)
		var mer_modal: Node = game.overlay.find_child("MeridianModal", true, false)
		assert_not_null(mer_modal, "[%s] MeridianModal opened" % lang_code)
		if mer_modal != null:
			_assert_all_enabled_buttons_hig(mer_modal, "Meridian/%s" % lang_code)
		game._camp_screen._close_meridian_modal()

		# CardFusionModal
		game._camp_screen.show_card_fusion_modal()
		await _settle_frames(3)
		var cf_modal: Node = game.overlay.find_child("CardFusionModal", true, false)
		assert_not_null(cf_modal, "[%s] CardFusionModal opened" % lang_code)
		if cf_modal != null:
			_assert_all_enabled_buttons_hig(cf_modal, "CardFusion/%s" % lang_code)
			cf_modal.queue_free()
			await _settle_frames(2)

		# SweepResultModal
		game._show_sweep_result_modal(0, 45, 5)
		await _settle_frames(3)
		var sw_modal: Node = game.overlay.find_child("SweepResultModal", true, false)
		assert_not_null(sw_modal, "[%s] SweepResultModal opened" % lang_code)
		if sw_modal != null:
			_assert_all_enabled_buttons_hig(sw_modal, "SweepResult/%s" % lang_code)
			sw_modal.queue_free()
			await _settle_frames(2)

func test_m6_secondary_modals_and_deck_presets_overflow_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.profile.unlocked = 25
		game.profile.highest_ascension = 5
		game.show_map()
		await _settle_frames(2)

		# DeleteAccountModal
		game.show_delete_account_modal()
		await _settle_frames(3)
		var del_m: Node = game.overlay.find_child("DeleteAccountModal", true, false)
		assert_not_null(del_m, "[%s] DeleteAccountModal opened" % lang_code)
		if del_m != null:
			_assert_all_enabled_buttons_hig(del_m, "DeleteAccount/%s" % lang_code)
			del_m.queue_free()
			await _settle_frames(1)

		# SamsaraModal
		game.show_samsara_modal()
		await _settle_frames(3)
		var sam_m: Node = game.overlay.find_child("SamsaraModal", true, false)
		assert_not_null(sam_m, "[%s] SamsaraModal opened" % lang_code)
		if sam_m != null:
			_assert_all_enabled_buttons_hig(sam_m, "Samsara/%s" % lang_code)
			sam_m.queue_free()
			await _settle_frames(1)

		# IdleHarvestModal
		game.show_idle_harvest_modal()
		await _settle_frames(3)
		var idle_m: Node = game.overlay.find_child("IdleHarvestModal", true, false)
		assert_not_null(idle_m, "[%s] IdleHarvestModal opened" % lang_code)
		if idle_m != null:
			_assert_all_enabled_buttons_hig(idle_m, "IdleHarvest/%s" % lang_code)
			idle_m.queue_free()
			await _settle_frames(1)

		# StaminaModal
		game.show_stamina_modal()
		await _settle_frames(3)
		var stam_m: Node = game.overlay.find_child("StaminaModal", true, false)
		assert_not_null(stam_m, "[%s] StaminaModal opened" % lang_code)
		if stam_m != null:
			_assert_all_enabled_buttons_hig(stam_m, "Stamina/%s" % lang_code)
			stam_m.queue_free()
			await _settle_frames(1)

		# MapNodeIntelModal
		game._show_locked_node_intel(30)
		await _settle_frames(3)
		var intel_m: Node = game.overlay.find_child("MapNodeIntelModal", true, false)
		assert_not_null(intel_m, "[%s] MapNodeIntelModal opened" % lang_code)
		if intel_m != null:
			_assert_all_enabled_buttons_hig(intel_m, "MapNodeIntel/%s" % lang_code)
			intel_m.queue_free()
			await _settle_frames(1)

		# AscensionModal
		game._map_screen._show_ascension_modal()
		await _settle_frames(3)
		var asc_m: Node = game.overlay.find_child("AscensionModal", true, false)
		assert_not_null(asc_m, "[%s] AscensionModal opened" % lang_code)
		if asc_m != null:
			_assert_all_enabled_buttons_hig(asc_m, "Ascension/%s" % lang_code)
			asc_m.queue_free()
			await _settle_frames(1)

		# ChapterJumpModal
		game._map_screen._show_chapter_jump_modal()
		await _settle_frames(3)
		var cj_m: Node = game.overlay.find_child("ChapterJumpModal", true, false)
		assert_not_null(cj_m, "[%s] ChapterJumpModal opened" % lang_code)
		if cj_m != null:
			_assert_all_enabled_buttons_hig(cj_m, "ChapterJump/%s" % lang_code)
			cj_m.queue_free()
			await _settle_frames(1)

		# Expanded DeckToolsDrawer with 16-char custom preset names
		game.profile["deck_preset_names"] = {
			"1": "WWWWWWWWWWWWWWWW",
			"2": "MMMMMMMMMMMMMMMM",
			"3": "ThunderFlameDeck"
		}
		game.show_deck()
		game.deck_tools_expanded = true
		game.show_deck()
		await _settle_frames(3)
		_assert_all_enabled_buttons_hig(game.root, "DeckExpandedLongPresets/%s" % lang_code)
		var preset_row: Control = game.root.find_child("DeckPresetRow", true, false) as Control
		assert_not_null(preset_row, "[%s] DeckPresetRow exists" % lang_code)
		if preset_row != null:
			assert_true(preset_row.get_combined_minimum_size().x <= 362.0,
				"[%s] DeckPresetRow min width (%.1f) <= 362px" % [
					lang_code, preset_row.get_combined_minimum_size().x
				])
			assert_true(preset_row.global_position.x + preset_row.size.x <= VIEWPORT_SIZE.x + 1.0,
				"[%s] DeckPresetRow does not overflow 390px viewport (end=%.1f)" % [
					lang_code, preset_row.global_position.x + preset_row.size.x
				])
			for idx: int in [1, 2, 3]:
				var pbtn: Button = preset_row.find_child("PresetBtn_%d" % idx, true, false) as Button
				assert_not_null(pbtn, "[%s] PresetBtn_%d exists" % [lang_code, idx])
				if pbtn != null:
					assert_true(pbtn.clip_text, "[%s] PresetBtn_%d enables clip_text" % [lang_code, idx])
					assert_eq(pbtn.text_overrun_behavior, TextServer.OVERRUN_TRIM_ELLIPSIS,
						"[%s] PresetBtn_%d trims with ellipsis" % [lang_code, idx])
