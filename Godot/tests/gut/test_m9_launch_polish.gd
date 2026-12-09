extends GutTest

# ==============================================================================
# Milestone #009 Regression Tests:
# 1. Battle 5-Card Hand Uniform Fan Spacing, Left-Aligned Covered Desc & 11pt HP Bars
# 2. Zero Raw OS Color Emojis Across Primary UI Screens (ZH + EN)
# 3. Daily Trial Trend Chart Left Alignment, ChapterPlaque Clearance, EN Copy,
#    App Store Guideline 2.1 OAuth Fallback Copy, & Streamlined Title Screen Auth UX
# 4. Zero-Leak Teardown Contract (shutdown_for_exit)
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)
const BANNED_RAW_EMOJIS: Array[String] = [
	"📊", "📜", "🔥", "👑", "🛡️", "🏆", "🌅", "☀️", "🌄", "🌌",
	"🌿", "✨", "🎴", "🧭", "🧪", "💧", "💠", "🪨", "☁️", "👤",
	"🍄", "🌾", "❄️", "🎋", "📋", "⏱️", "💥", "⚡"
]

var _had_save := false
var _saved_text := ""

func before_all() -> void:
	_had_save = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save:
		_saved_text = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()

func after_all() -> void:
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_saved_text)
	else:
		SpiritSave.reset()

func after_each() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

func _settle_frames(count: int = 2) -> void:
	for _i in range(count):
		await get_tree().process_frame

func _create_mounted_game(lang_code: String) -> SpiritGame:
	var g := SpiritGame.new()
	g.size = VIEWPORT_SIZE
	g.custom_minimum_size = VIEWPORT_SIZE
	add_child_autofree(g)
	g.profile = SpiritSave.defaults(g.content)
	g.profile.account = SpiritSave.new_account()
	g.profile.account.name = "灵界行者" if lang_code == "zh-Hans" else "Spirit Walker"
	g.profile.language = lang_code
	g.profile.unlocked = 25
	g.profile.gold = 600
	g.profile.spirit_jade = 120
	g.profile.spirit_dust = 200
	g.profile.win_streak = 4
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true}
	g.lang = lang_code
	g.test_day_override = 20000
	g.test_seed_override = 12345
	return g

func _collect_emoji_offenders(node: Node) -> Array[String]:
	var offenders: Array[String] = []
	if node == null or not is_instance_valid(node):
		return offenders
	if node is Control:
		var ctrl := node as Control
		if not ctrl.visible:
			return offenders
		var txt := ""
		if ctrl is Label:
			txt = (ctrl as Label).text
		elif ctrl is Button:
			txt = (ctrl as Button).text
		if not txt.is_empty():
			for em in BANNED_RAW_EMOJIS:
				if em in txt:
					offenders.append("%s (%s): '%s'" % [String(ctrl.name), ctrl.get_class(), txt.substr(0, 40)])
					break
	for child in node.get_children():
		offenders.append_array(_collect_emoji_offenders(child))
	return offenders

func test_battle_five_card_hand_uniform_fan_and_hp_bar_typography() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.profile.one_handed_mode = "off"
		game.begin_battle(0)
		await _settle_frames(2)

		var hand: Array = game.combat.state.hand
		hand.clear()
		for i in range(5):
			hand.append({"uid": 90000 + i, "card_id": "strike" if i % 2 == 0 else "ward"})
		game.selected_card = -1
		game.show_battle()
		await _settle_frames(2)

		var tiles: Array[HandCard] = []
		for child in game.hand_zone.get_children():
			if child is HandCard:
				tiles.append(child as HandCard)
		assert_eq(tiles.size(), 5, "[%s] 5-card hand renders 5 HandCard tiles" % lang_code)

		if tiles.size() == 5:
			var x0: float = tiles[0].home_pos.x
			var x1: float = tiles[1].home_pos.x
			var x2: float = tiles[2].home_pos.x
			var x3: float = tiles[3].home_pos.x
			var x4: float = tiles[4].home_pos.x
			assert_true(absf((x1 - x0) - (x2 - x1)) <= 1.0,
				"[%s] Uniform 5-card spacing x1-x0 (%.2f) == x2-x1 (%.2f)" % [lang_code, x1 - x0, x2 - x1])
			assert_true(absf((x3 - x2) - (x4 - x3)) <= 1.0,
				"[%s] Uniform 5-card spacing x3-x2 (%.2f) == x4-x3 (%.2f)" % [lang_code, x3 - x2, x4 - x3])
			# Card 0 cost badge sits at tile.x - 5.0; must be >= 4px from hand_zone left edge
			assert_true(x0 - 5.0 >= 4.0,
				"[%s] Card 0 cost badge left edge (%.1f) >= 4.0" % [lang_code, x0 - 5.0])
			assert_true(x4 + 116.0 <= 366.0,
				"[%s] Card 4 right edge (%.1f) <= 366.0" % [lang_code, x4 + 116.0])

			# Covered cards 0..3 have left-aligned CardDescLabel; rightmost card 4 is centered
			for idx in range(4):
				var desc_lbl: Label = tiles[idx].find_child("CardDescLabel", true, false) as Label
				assert_not_null(desc_lbl, "[%s] Card %d has CardDescLabel" % [lang_code, idx])
				if desc_lbl != null:
					assert_eq(desc_lbl.horizontal_alignment, HORIZONTAL_ALIGNMENT_LEFT,
						"[%s] Covered card %d desc_lbl is left-aligned" % [lang_code, idx])
			var last_desc: Label = tiles[4].find_child("CardDescLabel", true, false) as Label
			assert_not_null(last_desc, "[%s] Rightmost card 4 has CardDescLabel" % lang_code)
			if last_desc != null:
				assert_eq(last_desc.horizontal_alignment, HORIZONTAL_ALIGNMENT_CENTER,
					"[%s] Rightmost card 4 desc_lbl is center-aligned" % lang_code)

		# Enemy & Player HP bars must have height >= 20px and font size >= 11pt
		var enemy_hp: ProgressBar = game.root.find_child("HealthBar", true, false) as ProgressBar
		assert_not_null(enemy_hp, "[%s] Enemy HealthBar exists" % lang_code)
		if enemy_hp != null:
			assert_true(enemy_hp.custom_minimum_size.y >= 20.0,
				"[%s] Enemy HP bar height (%.1f) >= 20.0" % [lang_code, enemy_hp.custom_minimum_size.y])
			var e_lbl: Label = enemy_hp.get_child(0) as Label
			assert_not_null(e_lbl, "[%s] Enemy HP bar has numeral Label" % lang_code)
			if e_lbl != null:
				assert_true(e_lbl.get_theme_font_size("font_size") >= 11,
					"[%s] Enemy HP font size (%d) >= 11" % [lang_code, e_lbl.get_theme_font_size("font_size")])

		var player_hp: ProgressBar = game.root.find_child("PlayerHealthBar", true, false) as ProgressBar
		assert_not_null(player_hp, "[%s] PlayerHealthBar exists" % lang_code)
		if player_hp != null:
			assert_true(player_hp.custom_minimum_size.y >= 21.0,
				"[%s] Player HP bar height (%.1f) >= 21.0" % [lang_code, player_hp.custom_minimum_size.y])
			var p_lbl: Label = player_hp.get_child(0) as Label
			assert_not_null(p_lbl, "[%s] Player HP bar has numeral Label" % lang_code)
			if p_lbl != null:
				assert_true(p_lbl.get_theme_font_size("font_size") >= 11,
					"[%s] Player HP font size (%d) >= 11" % [lang_code, p_lbl.get_theme_font_size("font_size")])

		game.shutdown_for_exit()
		await _settle_frames(1)

func test_zero_raw_os_emojis_across_primary_screens_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		# 1. Title Screen
		game.profile.account = SpiritSave.new_account()
		game.show_title_screen()
		await _settle_frames(2)
		var title_off := _collect_emoji_offenders(game.root)
		assert_true(title_off.is_empty(), "[%s] TitleScreen has zero raw OS emojis: %s" % [lang_code, str(title_off)])

		# 2. Rewards Screen
		game.pending_rewards = {"gold": 80, "streak_bonus_gold": 15, "cards": ["strike", "ward", "emberClaw"]}
		game.show_reward_details()
		await _settle_frames(2)
		var rew_off := _collect_emoji_offenders(game.root)
		assert_true(rew_off.is_empty(), "[%s] RewardsScreen has zero raw OS emojis: %s" % [lang_code, str(rew_off)])

		# 3. Shop Screen
		game.shop_tab = "curated"
		game.show_shop()
		await _settle_frames(2)
		var shop_off := _collect_emoji_offenders(game.root)
		assert_true(shop_off.is_empty(), "[%s] ShopScreen has zero raw OS emojis: %s" % [lang_code, str(shop_off)])

		# 4. Deck Screen (expanded drawer with presets + compass + inscribe)
		game.deck_tools_expanded = true
		game.show_deck()
		await _settle_frames(2)
		var deck_off := _collect_emoji_offenders(game.root)
		assert_true(deck_off.is_empty(), "[%s] DeckScreen has zero raw OS emojis: %s" % [lang_code, str(deck_off)])

		# 5. Camp Screen (Character tab)
		game.camp_tab = "character"
		game.show_camp()
		await _settle_frames(2)
		var camp_off := _collect_emoji_offenders(game.root)
		assert_true(camp_off.is_empty(), "[%s] CampScreen has zero raw OS emojis: %s" % [lang_code, str(camp_off)])

		# 6. Challenges Screen
		game.camp_tab = "challenges"
		game.show_challenges()
		await _settle_frames(2)
		var chal_off := _collect_emoji_offenders(game.root)
		assert_true(chal_off.is_empty(), "[%s] ChallengesScreen has zero raw OS emojis: %s" % [lang_code, str(chal_off)])

		game.shutdown_for_exit()
		await _settle_frames(1)

func test_layout_copy_compliance_and_title_auth_ux() -> void:
	var content := SpiritContent.new()

	# 1. App Store Guideline 2.1 player-facing OAuth fallback strings (zero dev jargon)
	for key: String in ["ui.auth_apple_unavailable", "ui.auth_google_unavailable"]:
		var zh_s: String = content.ui(key, "zh-Hans")
		var en_s: String = content.ui(key, "en")
		assert_false(zh_s.contains("后台配置"), "%s ZH avoids developer jargon ('后台配置')" % key)
		assert_false(en_s.to_lower().contains("backend"), "%s EN avoids developer jargon ('backend')" % key)
		assert_false(en_s.to_lower().contains("configuration"), "%s EN avoids developer jargon ('configuration')" % key)

	# 2. Concise EN copy
	assert_eq(content.ui("ui.shop_purge_service", "en"), "Purge Card", "EN ui.shop_purge_service tightened")
	assert_eq(content.ui("ui.compendium_sub", "en"), "Discovered cards, relics, runes & beasts", "EN ui.compendium_sub tightened")

	# 3. Daily Trial Trend Chart left-aligned (both empty & populated)
	var game := _create_mounted_game("en")
	await _settle_frames(2)
	game.profile.daily_trial_record = {"day": 20000, "stage": 0, "badges": 0, "history": []}
	var empty_chart: Control = game._camp_screen._daily_trial_trend_chart()
	add_child_autofree(empty_chart)
	var empty_title: Label = empty_chart.find_child("DailyTrialTrendTitle", true, false) as Label
	var empty_lbl: Label = empty_chart.find_child("DailyTrialTrendEmpty", true, false) as Label
	assert_not_null(empty_title, "DailyTrialTrendTitle exists")
	assert_not_null(empty_lbl, "DailyTrialTrendEmpty exists")
	if empty_title != null:
		assert_eq(empty_title.horizontal_alignment, HORIZONTAL_ALIGNMENT_LEFT, "DailyTrialTrendTitle is left-aligned")
	if empty_lbl != null:
		assert_eq(empty_lbl.horizontal_alignment, HORIZONTAL_ALIGNMENT_LEFT, "DailyTrialTrendEmpty is left-aligned")

	game.profile.daily_trial_record = {
		"day": 20000, "stage": 2, "badges": 1,
		"history": [{"day": 19999, "stage": 3}, {"day": 20000, "stage": 2}]
	}
	var filled_chart: Control = game._camp_screen._daily_trial_trend_chart()
	add_child_autofree(filled_chart)
	var trend_row: HBoxContainer = filled_chart.find_child("DailyTrialTrendRow", true, false) as HBoxContainer
	assert_not_null(trend_row, "DailyTrialTrendRow exists when history is populated")
	if trend_row != null:
		assert_eq(trend_row.alignment, BoxContainer.ALIGNMENT_BEGIN, "DailyTrialTrendRow is left-aligned (ALIGNMENT_BEGIN)")

	# 4. Map ChapterPlaque vertical clearance >= 120.0
	game.show_map()
	await _settle_frames(2)
	var plaque: Control = game.root.find_child("ChapterPlaque", true, false) as Control
	assert_not_null(plaque, "ChapterPlaque exists on Map")
	if plaque != null:
		assert_true(plaque.position.y >= 120.0,
			"ChapterPlaque y (%.1f) >= 120.0 for top HUD breathing room" % plaque.position.y)

	# 5. Title Screen has no duplicate TitleGuestBtn and TitleStartBtn initializes localized guest name
	for lang_code: String in ["zh-Hans", "en"]:
		game.lang = lang_code
		game.profile.language = lang_code
		game.profile.account = SpiritSave.new_account()
		game.show_title_screen()
		await _settle_frames(2)
		assert_null(game.root.find_child("TitleGuestBtn", true, false),
			"[%s] TitleScreen has no redundant TitleGuestBtn" % lang_code)
		var start_btn: Button = game.root.find_child("TitleStartBtn", true, false) as Button
		assert_not_null(start_btn, "[%s] TitleStartBtn exists" % lang_code)
		start_btn.pressed.emit()
		await _settle_frames(2)
		var expected_guest: String = "灵界探险家" if lang_code == "zh-Hans" else "Spirit Explorer"
		assert_eq(str(game.profile.account.name), expected_guest,
			"[%s] TitleStartBtn initializes localized guest name" % lang_code)

	game.shutdown_for_exit()
	await _settle_frames(1)
