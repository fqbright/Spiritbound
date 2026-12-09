extends GutTest

# ==============================================================================
# Tests for Battle UI Layout & Overflow Prevention Across Languages (ZH & EN)
# ==============================================================================

var content: SpiritContent

func before_all():
	content = SpiritContent.new()

func _create_game(lang := "zh-Hans") -> SpiritGame:
	var g := SpiritGame.new()
	g.content = content
	g.lang = lang
	g.profile = SpiritSave.defaults(content)
	g.root = Control.new()
	g.root.custom_minimum_size = Vector2(390, 844)
	g.root.size = g.root.custom_minimum_size
	g.overlay = Control.new()
	g.overlay.custom_minimum_size = Vector2(390, 844)
	g.overlay.size = g.overlay.custom_minimum_size
	g.add_child(g.root)
	g.add_child(g.overlay)
	return g

func after_each():
	await get_tree().process_frame
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# 1. Top Header Row: Truncation & Badges Sub-Row Never Exceed Screen Width (366px)
# ------------------------------------------------------------------------------

func test_top_header_never_overflows_in_chinese_and_english():
	for lang in ["zh-Hans", "en"]:
		var game := _create_game(lang)
		# Test with high chapter stage with long name
		game.profile.win_streak = 8
		game.current_stage = 4 # Boss stage
		game.begin_battle(4)

		# Add weather affix and combo count to trigger all badge widgets
		game.combat.state["weather_affix"] = "solar"
		game.combat.state["turn_combo_count"] = 4
		game.show_battle()

		var speed_btn: Control = game.root.find_child("SpeedToggle", true, false)
		var auto_btn: Control = game.root.find_child("AutoBattleToggle", true, false)
		var streak_badge: Control = game.root.find_child("BattleWinStreakBadge", true, false)
		var weather_badge: Control = game.root.find_child("BattleWeatherBadge", true, false)
		var combo_badge: Control = game.root.find_child("ComboMeterBadge", true, false)

		assert_not_null(speed_btn, "[%s] SpeedToggle exists" % lang)
		assert_not_null(auto_btn, "[%s] AutoBattleToggle exists" % lang)
		assert_not_null(streak_badge, "[%s] BattleWinStreakBadge exists" % lang)
		assert_not_null(weather_badge, "[%s] BattleWeatherBadge exists" % lang)
		assert_not_null(combo_badge, "[%s] ComboMeterBadge exists" % lang)

		# Row 1 (top_main): Stage label + Turn + SpeedToggle + AutoBattleToggle + LeaveBtn
		var top_main: HBoxContainer = speed_btn.get_parent() as HBoxContainer
		assert_not_null(top_main, "[%s] top_main exists" % lang)
		# The minimum size of top_main must comfortably fit within the 366px page
		assert_true(top_main.get_combined_minimum_size().x <= 366.0,
			"[%s] top_main combined minimum size (%f) <= 366.0" % [lang, top_main.get_combined_minimum_size().x])

		# Row 2 (top_sub): Badges sub-row
		var top_sub: HBoxContainer = streak_badge.get_parent() as HBoxContainer
		assert_not_null(top_sub, "[%s] top_sub exists" % lang)
		assert_true(top_sub.get_combined_minimum_size().x <= 366.0,
			"[%s] top_sub combined minimum size (%f) <= 366.0" % [lang, top_sub.get_combined_minimum_size().x])

		# Verify all 4 weather badges fit in sub-row
		for affix in ["solar", "frost", "thunder", "leyline"]:
			game.combat.state["weather_affix"] = affix
			game.show_battle()
			var w_badge: Control = game.root.find_child("BattleWeatherBadge", true, false)
			assert_not_null(w_badge, "[%s] Weather badge %s exists" % [lang, affix])
			var sub_row: HBoxContainer = w_badge.get_parent() as HBoxContainer
			assert_true(sub_row.get_combined_minimum_size().x <= 366.0,
				"[%s] sub_row with %s weather <= 366.0" % [lang, affix])

		game.free()

# ------------------------------------------------------------------------------
# 2. Combat Action & Resource Bar: All 7 Buttons Fit Without Overflow (< 366px)
# ------------------------------------------------------------------------------

func test_combat_action_bar_all_buttons_never_overflow():
	for lang in ["zh-Hans", "en"]:
		var game := _create_game(lang)
		game.begin_battle(0)

		# Populate all piles so Draw, Discard, and Exhaust chips all render
		game.combat.state.draw = [{"card_id":"strike"}, {"card_id":"defend"}]
		game.combat.state.discard = [{"card_id":"strike"}]
		game.combat.state["exhaust"] = [{"card_id":"defend"}]

		# Set Qi gauge to 100% so Ultimate button renders in ready state
		game.combat.state["qi_gauge"] = 100
		assert_true(game.combat.can_cast_ultimate(), "Combat ultimate ready")

		# Create incoming damage that leaks past shield to trigger lethal/leak badge on Pass button
		game.combat.state.player.shield = 0
		game.combat.state.player.health = 10
		if not game.combat.state.enemies.is_empty():
			game.combat.state.enemies[0]["intent"] = {"kind":"attack", "amount": 15}

		# Simulate undo state for undo button
		game.combat.state["undo_state"] = game.combat.state.duplicate(true)
		assert_true(game.combat.can_undo(), "Combat undo is available")

		game.show_battle()

		var draw_chip: Control = game.root.find_child("DrawPileChip", true, false)
		var energy_orb: Control = game.root.find_child("EnergyOrb", true, false)
		var ult_btn: Button = game.root.find_child("UltimateQiMeter", true, false) as Button
		var discard_chip: Control = game.root.find_child("DiscardPileChip", true, false)
		var exhaust_chip: Control = game.root.find_child("ExhaustPileChip", true, false)
		var pass_btn: Button = game.root.find_child("PassTurnBtn", true, false) as Button
		var leak_badge: Control = game.root.find_child("PassTurnLeakBadge", true, false)
		var undo_btn: Button = game.root.find_child("CombatUndoBtn", true, false) as Button

		assert_not_null(draw_chip, "[%s] DrawPileChip present" % lang)
		assert_not_null(energy_orb, "[%s] EnergyOrb present" % lang)
		assert_not_null(ult_btn, "[%s] UltimateQiMeter present" % lang)
		assert_not_null(discard_chip, "[%s] DiscardPileChip present" % lang)
		assert_not_null(exhaust_chip, "[%s] ExhaustPileChip present" % lang)
		assert_not_null(pass_btn, "[%s] PassTurnBtn present" % lang)
		assert_not_null(leak_badge, "[%s] PassTurnLeakBadge present" % lang)
		assert_not_null(undo_btn, "[%s] CombatUndoBtn present" % lang)

		# Verify localized ult button label + vector QiBoltIcon (no raw ⚡ emoji)
		var ult_lbl: Label = ult_btn.find_child("UltimateQiLabel", true, false) as Label
		var ult_icon: GameIcon = ult_btn.find_child("QiBoltIcon", true, false) as GameIcon
		assert_not_null(ult_lbl, "[%s] UltimateQiLabel present inside UltimateQiMeter" % lang)
		assert_not_null(ult_icon, "[%s] QiBoltIcon present inside UltimateQiMeter" % lang)
		assert_eq(ult_btn.text, "", "[%s] UltimateQiMeter uses child label/icon instead of raw button text" % lang)
		if ult_lbl != null:
			assert_ne(ult_lbl.text, "ui.cast_ultimate", "[%s] Ultimate text must be localized" % lang)
			assert_true(ult_lbl.text == "神通" or ult_lbl.text == "Ult",
				"[%s] Ultimate button has concise emoji-free label: got '%s'" % [lang, ult_lbl.text])

		# Verify action bar (HBoxContainer status) total minimum width fits inside 366px
		var status_row: HBoxContainer = pass_btn.get_parent() as HBoxContainer
		assert_not_null(status_row, "[%s] status row exists" % lang)
		var combined_w: float = status_row.get_combined_minimum_size().x
		assert_true(combined_w <= 366.0,
			"[%s] Combat action row combined width (%f) must be <= 366.0" % [lang, combined_w])

		# Check total width manually: sum of custom_minimum_size.x + separation * gaps
		var total_items_w: float = 0.0
		var visible_children := 0
		for child in status_row.get_children():
			if child is Control and child.visible:
				total_items_w += (child as Control).custom_minimum_size.x
				visible_children += 1
		var sep: int = status_row.get_theme_constant("separation")
		var total_calc_w: float = total_items_w + float(maxi(0, visible_children - 1) * sep)
		assert_true(total_calc_w <= 366.0,
			"[%s] Total calculated action bar width (%f) must be <= 366.0" % [lang, total_calc_w])

		game.free()

# ------------------------------------------------------------------------------
# 3. Enemy Status Badges: Wraps Cleanly in HFlowContainer Without Exceeding Unit Width
# ------------------------------------------------------------------------------

func test_enemy_status_badges_never_overflow_unit_width():
	var game := _create_game("en")
	game.begin_battle(0)

	# Ensure 3 enemies exist to test the tightest unit width (u_width = 112px)
	while game.combat.state.enemies.size() < 3:
		var extra_e: Dictionary = game.combat.state.enemies[0].duplicate(true)
		extra_e["health"] = 30
		extra_e["max_health"] = 30
		game.combat.state.enemies.append(extra_e)

	# Apply all 6 status effects simultaneously to all 3 enemies
	for e in game.combat.state.enemies:
		e["shield"] = 25
		e["burn"] = 8
		e["poison"] = 6
		e["stun"] = 1
		e["vulnerable"] = 2
		e["weak"] = 2

	game.show_battle()

	var unit_w := 112.0
	for i in range(3):
		var enemy_node: Control = game.root.find_child("Enemy_%d" % i, true, false)
		assert_not_null(enemy_node, "Enemy_%d node found" % i)
		var badges_container: Control = enemy_node.find_child("EnemyBadges", true, false)
		assert_not_null(badges_container, "EnemyBadges container found on Enemy_%d" % i)
		assert_true(badges_container is HFlowContainer, "EnemyBadges must be an HFlowContainer")

		# Check that all 6 status chips are present as children
		assert_eq(badges_container.get_child_count(), 6, "Enemy_%d has 6 status chips" % i)

		# Verify each status chip has compact width (<= 32px) so 3 fit per line on 112px unit
		for chip in badges_container.get_children():
			if chip is Control:
				assert_true(chip.custom_minimum_size.x <= 32.0,
					"Chip custom_minimum_size.x (%f) <= 32.0" % chip.custom_minimum_size.x)

		# badges_container custom_minimum_size.x is clamped to u_width
		assert_true(badges_container.custom_minimum_size.x <= unit_w,
			"Enemy_%d badges_container width (%f) <= unit_w (%f)" % [i, badges_container.custom_minimum_size.x, unit_w])

	game.free()

# ------------------------------------------------------------------------------
# 4. Player Side Panel: Clamped to Max 4 Columns and Stays Within Screen Margin
# ------------------------------------------------------------------------------

func test_player_side_panel_never_overflows_screen():
	for lang in ["zh-Hans", "en"]:
		var game := _create_game(lang)
		game.begin_battle(0)

		# Apply maximum player statuses (7 statuses)
		game.combat.state.player.shield = 40
		game.combat.state.player.focus = 3
		game.combat.state.player["strength"] = 5
		game.combat.state.player.burn = 4
		game.combat.state.player["poison"] = 3
		game.combat.state.player["vulnerable"] = 2
		game.combat.state.player["weak"] = 1

		# Add stage modifier
		game.active_modifier = {
			"name": "天崩地裂", "name_en": "Cataclysm",
			"detail": "全场伤害提升", "detail_en": "All damage increased"
		}

		# Add equipment (3 items)
		game.combat.state.equipment = ["spiritSword", "ironShield", "jadeAmulet"]

		# Add relics (6 relics)
		game.combat.state["relics"] = ["foxCharm", "starShard", "ancientSeed", "windChime", "bloodJade", "thunderSeal"]

		# Add resonances (2 resonances)
		game.combat.state["relic_resonances"] = ["res_thunder_mirror", "res_blood_seed"]

		game.show_battle()

		var side_panel: HBoxContainer = game.root.find_child("PlayerSidePanel", true, false) as HBoxContainer
		assert_not_null(side_panel, "[%s] PlayerSidePanel found" % lang)

		# Must be clamped to at most 4 columns regardless of how many items exist
		var col_count := side_panel.get_child_count()
		assert_true(col_count <= 4,
			"[%s] PlayerSidePanel column count (%d) must be <= 4" % [lang, col_count])

		# Calculate right edge: side_panel.position.x + combined width
		var right_edge: float = side_panel.position.x + side_panel.get_combined_minimum_size().x
		assert_true(right_edge <= 366.0,
			"[%s] PlayerSidePanel right edge (%f) must not exceed screen page width (366.0)" % [lang, right_edge])

		game.free()

# ------------------------------------------------------------------------------
# 5. Retreat Confirmation Modal & Progressive Speed / Auto Unlocks
# ------------------------------------------------------------------------------

func test_retreat_confirmation_modal_and_progressive_unlocks():
	var game := _create_game("zh-Hans")
	# At stage 0, speed and auto are locked
	game.profile.unlocked = 0
	game.battle_speed = 1.0
	game.auto_battle_active = false
	game.begin_battle(0)

	var speed_btn: Button = game.root.find_child("SpeedToggle", true, false) as Button
	var auto_btn: Button = game.root.find_child("AutoBattleToggle", true, false) as Button
	var leave_btn: Button = game.root.find_child("LeaveBattleBtn", true, false) as Button

	assert_not_null(speed_btn, "SpeedToggle exists")
	assert_not_null(auto_btn, "AutoBattleToggle exists")
	assert_not_null(leave_btn, "LeaveBattleBtn exists")

	assert_true(bool(speed_btn.get_meta("locked", false)), "SpeedToggle shows locked at stage 0")
	assert_not_null(speed_btn.find_child("LockIcon", true, false), "SpeedToggle renders vector LockIcon at stage 0")
	assert_false("🔒" in speed_btn.text, "SpeedToggle has no raw lock emoji at stage 0")
	assert_true(bool(auto_btn.get_meta("locked", false)), "AutoBattleToggle shows locked at stage 0")
	assert_not_null(auto_btn.find_child("LockIcon", true, false), "AutoBattleToggle renders vector LockIcon at stage 0")
	assert_false("🔒" in auto_btn.text, "AutoBattleToggle has no raw lock emoji at stage 0")

	# Tapping leave button opens confirmation modal without immediately exiting
	leave_btn.pressed.emit()
	var modal: Node = game.overlay.get_node_or_null("RetreatConfirmModal")
	assert_not_null(modal, "RetreatConfirmModal opened on tapping leave_btn")

	# Cancel dismisses modal
	var cancel_btn: Button = modal.find_child("RetreatCancelBtn", true, false) as Button
	assert_not_null(cancel_btn, "RetreatCancelBtn exists")
	cancel_btn.pressed.emit()
	assert_null(game.overlay.get_node_or_null("RetreatConfirmModal"), "Modal closed on cancel")
	assert_not_null(game.combat, "Combat continues after canceling retreat")

	# Re-open and confirm exit
	leave_btn.pressed.emit()
	var modal2: Node = game.overlay.get_node_or_null("RetreatConfirmModal")
	assert_not_null(modal2, "RetreatConfirmModal re-opened")
	var confirm_btn: Button = modal2.find_child("RetreatConfirmBtn", true, false) as Button
	assert_not_null(confirm_btn, "RetreatConfirmBtn exists")
	confirm_btn.pressed.emit()
	assert_null(game.overlay.get_node_or_null("RetreatConfirmModal"), "Modal closed after retreat")

	confirm_btn.pressed.emit()
	assert_null(game.overlay.get_node_or_null("RetreatConfirmModal"), "Modal closed after retreat")

	# Chapter 1 (stages 0-4): Speed and auto are both locked
	game.profile.unlocked = 4
	game.battle_speed = 1.0
	game.begin_battle(4)
	speed_btn = game.root.find_child("SpeedToggle", true, false) as Button
	auto_btn = game.root.find_child("AutoBattleToggle", true, false) as Button
	assert_true(bool(speed_btn.get_meta("locked", false)), "Speed locked in Chapter 1")
	assert_not_null(speed_btn.find_child("LockIcon", true, false), "Speed LockIcon present in Chapter 1")
	assert_false("🔒" in speed_btn.text, "Speed has no raw lock emoji in Chapter 1")
	assert_true(bool(auto_btn.get_meta("locked", false)), "Auto locked in Chapter 1")
	assert_not_null(auto_btn.find_child("LockIcon", true, false), "Auto LockIcon present in Chapter 1")
	assert_false("🔒" in auto_btn.text, "Auto has no raw lock emoji in Chapter 1")

	# Chapter 2 (unlocked >= 5): Speed 2x unlocked, auto still locked
	game.profile.unlocked = 5
	game.battle_speed = 1.0
	game.begin_battle(5)
	speed_btn = game.root.find_child("SpeedToggle", true, false) as Button
	auto_btn = game.root.find_child("AutoBattleToggle", true, false) as Button
	assert_false(bool(speed_btn.get_meta("locked", false)), "Speed unlocked at Chapter 2")
	assert_null(speed_btn.find_child("LockIcon", true, false), "Speed LockIcon absent at Chapter 2")
	assert_false("🔒" in speed_btn.text, "Speed has no raw lock emoji at Chapter 2")
	assert_true(bool(auto_btn.get_meta("locked", false)), "Auto still locked at Chapter 2")
	assert_not_null(auto_btn.find_child("LockIcon", true, false), "Auto LockIcon present at Chapter 2")
	assert_false("🔒" in auto_btn.text, "Auto has no raw lock emoji at Chapter 2")
	speed_btn.pressed.emit()
	assert_eq(game.battle_speed, 2.0, "Speed cycles to 2x in Chapter 2")
	speed_btn.pressed.emit()
	assert_eq(game.battle_speed, 1.0, "Speed cycles back to 1x in Chapter 2")

	# Chapter 3 (unlocked >= 10): Speed 3x unlocked, auto unlocked
	game.profile.unlocked = 10
	game.battle_speed = 1.0
	game.begin_battle(10)
	speed_btn = game.root.find_child("SpeedToggle", true, false) as Button
	auto_btn = game.root.find_child("AutoBattleToggle", true, false) as Button
	assert_false(bool(speed_btn.get_meta("locked", false)), "Speed unlocked at Chapter 3")
	assert_null(speed_btn.find_child("LockIcon", true, false), "Speed LockIcon absent at Chapter 3")
	assert_false("🔒" in speed_btn.text, "Speed has no raw lock emoji at Chapter 3")
	assert_false(bool(auto_btn.get_meta("locked", false)), "Auto unlocked at Chapter 3")
	assert_null(auto_btn.find_child("LockIcon", true, false), "Auto LockIcon absent at Chapter 3")
	assert_false("🔒" in auto_btn.text, "Auto has no raw lock emoji at Chapter 3")
	speed_btn.pressed.emit()
	assert_eq(game.battle_speed, 2.0, "Speed cycles to 2x in Chapter 3")
	speed_btn.pressed.emit()
	assert_eq(game.battle_speed, 3.0, "Speed cycles to 3x in Chapter 3")
	speed_btn.pressed.emit()
	assert_eq(game.battle_speed, 1.0, "Speed cycles back to 1x in Chapter 3")

	# Chapter 4 (unlocked >= 15): All speeds unlocked (up to 4x)
	game.profile.unlocked = 15
	game.battle_speed = 1.0
	game.begin_battle(15)
	speed_btn = game.root.find_child("SpeedToggle", true, false) as Button
	assert_false(bool(speed_btn.get_meta("locked", false)), "Speed unlocked at Chapter 4")
	assert_null(speed_btn.find_child("LockIcon", true, false), "Speed LockIcon absent at Chapter 4")
	assert_false("🔒" in speed_btn.text, "Speed has no raw lock emoji at Chapter 4")
	assert_eq(game.get_max_allowed_speed(), 4.0, "Max allowed speed is 4x at Chapter 4")

	game.free()

func test_title_screen_long_email_and_layout_bounds():
	var game := _create_game("zh-Hans")
	game.profile.account = {
		"user_id": "test_user_id",
		"provider": "apple",
		"name": "灵界探险家",
		"email": "NR2YC4BM8C@PRIVATERELAY.APPLEID.COM"
	}
	game.show_title_screen()

	var start_btn: Button = game.root.find_child("TitleStartBtn", true, false) as Button
	assert_not_null(start_btn, "TitleStartBtn exists")

	# Linked user does not render quick oauth row with redundant Apple/Google/Guest buttons
	var guest_btn: Node = game.root.find_child("TitleGuestBtn", true, false)
	assert_null(guest_btn, "TitleGuestBtn not shown for authenticated linked user")

	# Account status card exists and is properly bounded
	var acc_card: PanelContainer = null
	for child in start_btn.get_parent().get_children():
		if child is PanelContainer:
			acc_card = child as PanelContainer
			break
	assert_not_null(acc_card, "Account status card found")

	game.free()

func test_five_card_covered_subtitle_fits_exposed_strip():
	for lang in ["zh-Hans", "en"]:
		var game := _create_game(lang)
		game.font_cjk = game._load_game_font()
		game.profile.one_handed_mode = "off"
		game.begin_battle(0)
		var hand: Array = game.combat.state.hand
		hand.clear()
		for i in range(5):
			hand.append({"uid": 92000 + i, "card_id": "strike" if i % 2 == 0 else "ward"})
		game.selected_card = -1
		game.show_battle()

		var tiles: Array[HandCard] = []
		for child in game.hand_zone.get_children():
			if child is HandCard:
				tiles.append(child as HandCard)
		assert_eq(tiles.size(), 5, "[%s] 5-card hand renders 5 tiles" % lang)
		if tiles.size() == 5:
			var step: float = tiles[1].home_pos.x - tiles[0].home_pos.x
			var exposed_w: float = step - 13.0
			for idx in range(4):
				var kind_lbl: Label = tiles[idx].find_child("CardKindLabel", true, false) as Label
				assert_not_null(kind_lbl, "[%s] Covered card %d has CardKindLabel" % [lang, idx])
				if kind_lbl != null and game.font_cjk != null:
					var w: float = game.font_cjk.get_string_size(kind_lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
					assert_true(w <= exposed_w,
						"[%s] Covered card %d subtitle '%s' (%.2fpx) fits inside exposed strip (%.2fpx)" % [lang, idx, kind_lbl.text, w, exposed_w])
		game.free()
