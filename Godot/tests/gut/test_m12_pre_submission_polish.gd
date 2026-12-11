extends GutTest

# ==============================================================================
# Milestone #012 Pre-Submission Polish Regression Tests:
# 1. InkTransition bilingual localization, Cinzel+LXGW font fallback & wrapping
# 2. IntroCutscene UI_TEXT subtitles, Dynamic Island safe area & emoji-free skip
# 3. Quick Sweep Result Modal painted icons & explicit Mastery/Season XP readouts
# 4. ZH Deck Analytics terminology ("战术") & normalized language toggle ("中 / EN")
# 5. HUD & locked-badge polish (MapAutoPushBtn, PillCountBadgeBg, CombatQuickPouchBtn,
#    ✦4x speed, vector LockIcon replacing raw 🔒 on Battle/Camp/Codex/Challenges/Season Pass)
# 6. Apple Guideline 5.1.1(v) 4-table server cleanup contract & zero service_role in Godot
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)

var _had_save := false
var _saved_text := ""
var _had_session := false
var _session_text := ""

func before_all() -> void:
	_had_save = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save:
		_saved_text = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()
	_had_session = FileAccess.file_exists(SupabaseClient.SESSION_PATH)
	if _had_session:
		_session_text = FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.READ).get_as_text()

func after_all() -> void:
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_saved_text)
	else:
		SpiritSave.reset()
	if _had_session:
		FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.WRITE).store_string(_session_text)
	else:
		SupabaseClient.clear_session()

func after_each() -> void:
	await get_tree().process_frame
	await get_tree().process_frame

func _settle_frames(count: int = 2) -> void:
	for _i in range(count):
		await get_tree().process_frame

func _has_cjk(s: String) -> bool:
	for i in range(s.length()):
		var code: int = s.unicode_at(i)
		if (code >= 0x4E00 and code <= 0x9FFF) or (code >= 0x3400 and code <= 0x4DBF) or (code >= 0x3000 and code <= 0x303F):
			return true
	return false

func _collect_texts(node: Node, out: Array[String]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Label:
		out.append((node as Label).text)
	elif node is Button:
		out.append((node as Button).text)
	for child in node.get_children():
		_collect_texts(child, out)

func _collect_texture_paths(node: Node, out: Array[String]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is TextureRect:
		var tex: Texture2D = (node as TextureRect).texture
		if tex != null:
			out.append(tex.resource_path)
	for child in node.get_children():
		_collect_texture_paths(child, out)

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
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true}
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

func test_ink_transition_bilingual_font_and_wrapping() -> void:
	var font: Font = SpiritContent.load_game_font()
	assert_not_null(font, "SpiritContent.load_game_font() returns a valid font")

	for lang_code: String in ["zh-Hans", "en"]:
		var host := Control.new()
		host.size = VIEWPORT_SIZE
		host.custom_minimum_size = VIEWPORT_SIZE
		add_child(host)

		var title_arg: String = "万魂殿堂" if lang_code == "zh-Hans" else "Chamber of Ten Thousand Souls"
		var ink := InkTransition.new(38, title_arg, "", lang_code, font)
		host.add_child(ink)
		await _settle_frames(2)

		var seal_lbl: Label = ink.find_child("InkTransitionSeal", true, false) as Label
		var title_lbl: Label = ink.find_child("InkTransitionTitle", true, false) as Label
		var sub_lbl: Label = ink.find_child("InkTransitionSub", true, false) as Label

		assert_not_null(seal_lbl, "[%s] InkTransitionSeal exists" % lang_code)
		assert_not_null(title_lbl, "[%s] InkTransitionTitle exists" % lang_code)
		assert_not_null(sub_lbl, "[%s] InkTransitionSub exists" % lang_code)

		assert_eq(seal_lbl.text, SpiritContent.ui_text("ui.ink_transition_seal", lang_code), "[%s] seal localized" % lang_code)
		assert_eq(sub_lbl.text, SpiritContent.ui_text("ui.ink_transition_default_sub", lang_code), "[%s] default sub localized" % lang_code)
		assert_true(title_arg in title_lbl.text, "[%s] title includes chapter name" % lang_code)

		if lang_code == "en":
			assert_false(_has_cjk(seal_lbl.text), "EN InkTransitionSeal has zero CJK")
			assert_false(_has_cjk(title_lbl.text), "EN InkTransitionTitle has zero CJK")
			assert_false(_has_cjk(sub_lbl.text), "EN InkTransitionSub has zero CJK")
			var title_fs: int = title_lbl.get_theme_font_size("font_size")
			assert_true(title_fs >= 20 and title_fs <= 28, "EN long title font size stays in [20, 28], got %d" % title_fs)

		assert_true(seal_lbl.has_theme_font_override("font"), "[%s] seal has Cinzel+LXGW font override" % lang_code)
		assert_true(title_lbl.has_theme_font_override("font"), "[%s] title has Cinzel+LXGW font override" % lang_code)
		assert_true(sub_lbl.has_theme_font_override("font"), "[%s] sub has Cinzel+LXGW font override" % lang_code)
		assert_ne(title_lbl.autowrap_mode, TextServer.AUTOWRAP_OFF, "[%s] title autowrap enabled" % lang_code)
		assert_ne(sub_lbl.autowrap_mode, TextServer.AUTOWRAP_OFF, "[%s] sub autowrap enabled" % lang_code)
		assert_true(title_lbl.custom_minimum_size.x <= 342.0, "[%s] title constrained to <= 342px" % lang_code)
		assert_true(title_lbl.size.x <= 342.5, "[%s] title rendered width fits <= 342px (got %.1f)" % [lang_code, title_lbl.size.x])

		host.remove_child(ink)
		ink.free()
		remove_child(host)
		host.free()

func test_intro_cutscene_subtitles_safe_area_and_emoji_free() -> void:
	var font: Font = SpiritContent.load_game_font()
	for lang_code: String in ["zh-Hans", "en"]:
		var host := Control.new()
		host.size = VIEWPORT_SIZE
		host.custom_minimum_size = VIEWPORT_SIZE
		add_child(host)

		var cutscene := IntroCutscene.new()
		cutscene.setup(lang_code, Callable(), 59, font)
		host.add_child(cutscene)
		await _settle_frames(1)

		var act_lbl: Label = cutscene.find_child("IntroActLabel", true, false) as Label
		var skip_btn: Button = cutscene.find_child("IntroSkipBtn", true, false) as Button
		assert_not_null(act_lbl, "[%s] IntroActLabel exists" % lang_code)
		assert_not_null(skip_btn, "[%s] IntroSkipBtn exists" % lang_code)

		assert_true(act_lbl.offset_left >= 24.0, "[%s] IntroActLabel left padding >= 24" % lang_code)
		assert_true(act_lbl.offset_right <= -24.0, "[%s] IntroActLabel right padding <= -24" % lang_code)
		assert_ne(act_lbl.autowrap_mode, TextServer.AUTOWRAP_OFF, "[%s] IntroActLabel autowrap enabled" % lang_code)
		assert_true(act_lbl.has_theme_font_override("font"), "[%s] IntroActLabel font override present" % lang_code)
		assert_true(act_lbl.get_theme_constant("outline_size") >= 3, "[%s] IntroActLabel outline_size >= 3" % lang_code)

		assert_true(skip_btn.offset_top >= 64.0, "[%s] IntroSkipBtn clears >= 64pt" % lang_code)
		assert_true(skip_btn.offset_top >= 67.0, "[%s] IntroSkipBtn clears safe_top(59) + 8 = 67pt" % lang_code)
		assert_true((skip_btn.offset_bottom - skip_btn.offset_top) >= 44.0, "[%s] IntroSkipBtn height >= 44pt" % lang_code)
		assert_true(skip_btn.has_theme_font_override("font"), "[%s] IntroSkipBtn font override present" % lang_code)
		assert_false("⏭" in skip_btn.text, "[%s] Initial IntroSkipBtn has zero ⏭ emoji" % lang_code)

		# Verify all 4 timeline acts pull from UI_TEXT and have zero CJK in EN
		var act_checks := [
			[1.0, "ui.intro_timeline_act1"],
			[6.0, "ui.intro_timeline_act2"],
			[11.0, "ui.intro_timeline_act3"],
			[16.0, "ui.intro_timeline_act4"],
		]
		for pair in act_checks:
			cutscene._elapsed = float(pair[0]) - 0.1
			cutscene._process(0.1)
			var expected: String = SpiritContent.ui_text(str(pair[1]), lang_code)
			assert_eq(act_lbl.text, expected, "[%s] %s subtitle matches UI_TEXT" % [lang_code, str(pair[1])])
			assert_false("⏭" in skip_btn.text, "[%s] Skip countdown has zero ⏭ emoji" % lang_code)
			if lang_code == "en":
				assert_false(_has_cjk(act_lbl.text), "EN %s has zero CJK" % str(pair[1]))
				assert_false(_has_cjk(skip_btn.text), "EN skip countdown has zero CJK")

		# Verify zero-remaining skip label has no ⏭ emoji
		cutscene._elapsed = IntroCutscene.DURATION - 0.05
		cutscene._process(0.06)
		assert_false("⏭" in skip_btn.text, "[%s] Final skip label has zero ⏭ emoji" % lang_code)

		if cutscene.get_parent() != null:
			cutscene.get_parent().remove_child(cutscene)
		if is_instance_valid(cutscene):
			cutscene.free()
		remove_child(host)
		host.free()

func test_sweep_result_modal_and_purified_btn_painted_icons() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code, 10)
		await _settle_frames(2)

		await game.show_map()
		await _settle_frames(1)

		game._show_replay_mode_prompt(0)
		await _settle_frames(1)
		var replay_modal: Node = game.overlay.get_node_or_null("ReplayModal")
		assert_not_null(replay_modal, "[%s] ReplayModal opened" % lang_code)
		var sweep_btn: Button = replay_modal.find_child("PurifiedSweepBtn", true, false) as Button
		assert_not_null(sweep_btn, "[%s] PurifiedSweepBtn exists" % lang_code)
		assert_false("⚡" in sweep_btn.text, "[%s] PurifiedSweepBtn has zero ⚡ emoji" % lang_code)

		game._show_sweep_result_modal(0, 45, 5, 12, 35)
		await _settle_frames(1)
		var sweep_modal: Node = game.overlay.get_node_or_null("SweepResultModal")
		assert_not_null(sweep_modal, "[%s] SweepResultModal opened" % lang_code)

		var cur_row: Node = sweep_modal.find_child("SweepCurrencyRow", true, false)
		var xp_row: Node = sweep_modal.find_child("SweepXpRow", true, false)
		assert_not_null(cur_row, "[%s] SweepCurrencyRow exists" % lang_code)
		assert_not_null(xp_row, "[%s] SweepXpRow exists" % lang_code)

		var tex_paths: Array[String] = []
		_collect_texture_paths(cur_row, tex_paths)
		var has_gold_icon := false
		var has_dust_icon := false
		for p in tex_paths:
			if "hud_gold.png" in p: has_gold_icon = true
			if "hud_dust.png" in p: has_dust_icon = true
		assert_true(has_gold_icon, "[%s] SweepCurrencyRow uses painted hud_gold.png" % lang_code)
		assert_true(has_dust_icon, "[%s] SweepCurrencyRow uses painted hud_dust.png" % lang_code)

		var xp_texts: Array[String] = []
		_collect_texts(xp_row, xp_texts)
		assert_true(xp_texts.has(game.tf("ui.sweep_mastery_xp_fmt", 12)), "[%s] SweepXpRow shows Mastery +12 XP" % lang_code)
		assert_true(xp_texts.has(game.tf("ui.sweep_season_xp_fmt", 35)), "[%s] SweepXpRow shows Season +35 XP" % lang_code)

		var all_texts: Array[String] = []
		_collect_texts(sweep_modal, all_texts)
		for txt in all_texts:
			for forbidden in ["🪙", "🔮", "🌟", "⚡"]:
				assert_false(forbidden in txt, "[%s] SweepResultModal has no '%s' emoji in '%s'" % [lang_code, forbidden, txt])

		_teardown_game(game)

func test_terminology_and_language_toggle() -> void:
	assert_eq(SpiritContent.ui_text("ui.deck_type_tactic", "zh-Hans"), "战术", "ZH ui.deck_type_tactic unified to 战术")
	assert_eq(SpiritContent.ui_text("ui.deck_type_tactic", "en"), "Tactic", "EN ui.deck_type_tactic is Tactic")
	assert_eq(SpiritContent.ui_text("ui.lang_toggle", "zh-Hans"), "中 / EN", "ZH ui.lang_toggle normalized to 中 / EN")
	assert_eq(SpiritContent.ui_text("ui.lang_toggle", "en"), "中 / EN", "EN ui.lang_toggle normalized to 中 / EN")

	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code, 10)
		await _settle_frames(1)

		game.show_title_screen()
		await _settle_frames(1)
		var title_lang: Button = game.root.find_child("TitleLangBtn", true, false) as Button
		assert_not_null(title_lang, "[%s] TitleLangBtn exists" % lang_code)
		assert_eq(title_lang.text, "中 / EN", "[%s] TitleLangBtn renders '中 / EN'" % lang_code)

		game.show_account_setup()
		await _settle_frames(1)
		var acc_lang: Button = game.root.find_child("AccountLangBtn", true, false) as Button
		assert_not_null(acc_lang, "[%s] AccountLangBtn exists" % lang_code)
		assert_eq(acc_lang.text, "中 / EN", "[%s] AccountLangBtn renders '中 / EN'" % lang_code)

		_teardown_game(game)

func test_hud_and_locked_badge_polish() -> void:
	var first_pill_key: String = str(SpiritContent.ALCHEMY_RECIPES.keys()[0])
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code, 0)
		game.profile.alchemy_pills = {first_pill_key: 3}
		game.battle_speed = 1.0
		game.auto_battle_active = false
		await _settle_frames(1)

		# 1. Map screen: locked MapAutoPushBtn brightened icon + LockIcon
		await game.show_map()
		await _settle_frames(1)
		var ap_btn: Button = game.root.find_child("MapAutoPushBtn", true, false) as Button
		assert_not_null(ap_btn, "[%s] MapAutoPushBtn exists" % lang_code)
		var ap_icon: TextureRect = ap_btn.find_child("MapAutoPushIcon", true, false) as TextureRect
		assert_not_null(ap_icon, "[%s] MapAutoPushIcon exists" % lang_code)
		assert_true(ap_icon.modulate.a >= 0.85 and ap_icon.modulate.r >= 0.70, "[%s] locked MapAutoPushIcon brightened" % lang_code)
		assert_not_null(ap_btn.find_child("LockIcon", true, false), "[%s] locked MapAutoPushBtn renders LockIcon" % lang_code)

		# 2. Battle screen (unlocked=0): SpeedToggle, AutoBattleToggle, PillCountBadgeBg, CombatQuickPouchBtn
		game.begin_battle(0)
		await _settle_frames(1)
		var speed_btn: Button = game.root.find_child("SpeedToggle", true, false) as Button
		var auto_btn: Button = game.root.find_child("AutoBattleToggle", true, false) as Button
		assert_true(bool(speed_btn.get_meta("locked", false)), "[%s] SpeedToggle locked at stage 0" % lang_code)
		assert_not_null(speed_btn.find_child("LockIcon", true, false), "[%s] SpeedToggle has LockIcon" % lang_code)
		assert_true(bool(auto_btn.get_meta("locked", false)), "[%s] AutoBattleToggle locked at stage 0" % lang_code)
		assert_not_null(auto_btn.find_child("LockIcon", true, false), "[%s] AutoBattleToggle has LockIcon" % lang_code)

		var badge_bg: PanelContainer = game.root.find_child("PillCountBadgeBg", true, false) as PanelContainer
		assert_not_null(badge_bg, "[%s] PillCountBadgeBg pill backing exists" % lang_code)
		assert_not_null(badge_bg.find_child("PillCountBadge", true, false), "[%s] PillCountBadge lives inside PillCountBadgeBg" % lang_code)

		var quick_btn: Button = game.root.find_child("CombatQuickPouchBtn", true, false) as Button
		assert_not_null(quick_btn, "[%s] CombatQuickPouchBtn exists" % lang_code)
		var q_icon: GameIcon = quick_btn.find_child("QuickPouchIcon", true, false) as GameIcon
		assert_not_null(q_icon, "[%s] CombatQuickPouchBtn renders vector GameIcon QuickPouchIcon when unused" % lang_code)
		if q_icon != null:
			assert_eq(q_icon.kind, "elixir", "[%s] QuickPouchIcon uses Xianxia 'elixir' gourd silhouette" % lang_code)
		var q_texts: Array[String] = []
		_collect_texts(quick_btn, q_texts)
		for qt in q_texts:
			assert_false("⚡" in qt or "🔒" in qt, "[%s] CombatQuickPouchBtn unused has no raw emoji in '%s'" % [lang_code, qt])

		# Used state of CombatQuickPouchBtn -> LockIcon, no raw emoji
		game.combat.state["pill_used_this_combat"] = true
		game.show_battle()
		await _settle_frames(1)
		var quick_btn_used: Button = game.root.find_child("CombatQuickPouchBtn", true, false) as Button
		assert_not_null(quick_btn_used.find_child("LockIcon", true, false), "[%s] CombatQuickPouchBtn shows LockIcon when used" % lang_code)
		assert_false("🔒" in quick_btn_used.text or "⚡" in quick_btn_used.text, "[%s] CombatQuickPouchBtn used has no raw emoji" % lang_code)

		# Unlocked 4x speed uses ✦4x
		game.profile.unlocked = 20
		game.battle_speed = 4.0
		game.show_battle()
		await _settle_frames(1)
		var speed_4x: Button = game.root.find_child("SpeedToggle", true, false) as Button
		assert_eq(speed_4x.text, "✦4x", "[%s] 4x speed uses ✦4x" % lang_code)
		assert_false("⚡" in speed_4x.text, "[%s] 4x speed has zero ⚡ emoji" % lang_code)
		game._leave_battle()
		await _settle_frames(1)

		# 3. Camp, Codex, Challenges & Season Pass at unlocked=0: zero raw 🔒 & LockIcons present
		game.profile.unlocked = 0
		game.profile.difficulty = 0
		game.show_camp()
		await _settle_frames(1)
		var camp_texts: Array[String] = []
		_collect_texts(game.root, camp_texts)
		for ct in camp_texts:
			assert_false("🔒" in ct, "[%s] Camp has no raw 🔒 emoji in '%s'" % [lang_code, ct])
		assert_not_null(game.root.find_child("LockIcon", true, false), "[%s] Camp renders vector LockIcon" % lang_code)

		game.show_compendium()
		await _settle_frames(1)
		var codex_texts: Array[String] = []
		_collect_texts(game.root, codex_texts)
		for xt in codex_texts:
			assert_false("🔒" in xt, "[%s] Codex has no raw 🔒 emoji in '%s'" % [lang_code, xt])
		var ms50: Button = game.root.find_child("MilestoneBtn_50", true, false) as Button
		assert_not_null(ms50, "[%s] MilestoneBtn_50 exists" % lang_code)
		assert_not_null(ms50.find_child("LockIcon", true, false), "[%s] locked MilestoneBtn_50 renders LockIcon" % lang_code)

		game.show_challenges()
		await _settle_frames(1)
		var chal_texts: Array[String] = []
		_collect_texts(game.root, chal_texts)
		for ht in chal_texts:
			assert_false("🔒" in ht, "[%s] Challenges has no raw 🔒 emoji in '%s'" % [lang_code, ht])
		var dt_btn: Button = game.root.find_child("DailyTrialEnterBtn", true, false) as Button
		assert_not_null(dt_btn, "[%s] DailyTrialEnterBtn exists" % lang_code)
		assert_not_null(dt_btn.find_child("LockIcon", true, false), "[%s] locked DailyTrialEnterBtn renders LockIcon" % lang_code)

		game.show_season_pass()
		await _settle_frames(1)
		var sp_texts: Array[String] = []
		_collect_texts(game.root, sp_texts)
		for st in sp_texts:
			assert_false("🔒" in st, "[%s] Season Pass has no raw 🔒 emoji in '%s'" % [lang_code, st])
		assert_not_null(game.root.find_child("LockIcon", true, false), "[%s] Season Pass renders vector LockIcon" % lang_code)

		_teardown_game(game)

func test_locked_speed_toggle_clears_overlay_on_cycle_and_settings_change() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code, 0)
		game.battle_speed = 1.0
		await _settle_frames(1)

		game.begin_battle(0)
		await _settle_frames(1)
		var speed_btn: Button = game.root.find_child("SpeedToggle", true, false) as Button
		assert_not_null(speed_btn, "[%s] SpeedToggle exists" % lang_code)
		assert_true(bool(speed_btn.get_meta("locked", false)), "[%s] SpeedToggle initially locked" % lang_code)
		assert_not_null(speed_btn.get_node_or_null("LockedContentHolder"), "[%s] LockedContentHolder initially attached" % lang_code)
		assert_eq(speed_btn.text, "", "[%s] Locked SpeedToggle text is empty" % lang_code)

		# 1. Calling _cycle_speed() (e.g. via KEY_TAB) clears LockedContentHolder so text never overlaps
		game._cycle_speed()
		assert_null(speed_btn.get_node_or_null("LockedContentHolder"), "[%s] _cycle_speed removes LockedContentHolder" % lang_code)
		assert_null(speed_btn.find_child("LockIcon", true, false), "[%s] _cycle_speed removes LockIcon" % lang_code)
		assert_false(bool(speed_btn.get_meta("locked", false)), "[%s] _cycle_speed clears locked meta" % lang_code)
		assert_eq(speed_btn.text, "1.5x", "[%s] _cycle_speed sets speed text" % lang_code)
		assert_eq(speed_btn.get_theme_color("font_color"), game.JADE, "[%s] _cycle_speed sets JADE color for 1.5x" % lang_code)

		# 2. Re-render locked Chapter 1 state, then call _change_battle_speed() from Settings
		game.battle_speed = 1.0
		game.show_battle()
		await _settle_frames(1)
		speed_btn = game.root.find_child("SpeedToggle", true, false) as Button
		assert_true(bool(speed_btn.get_meta("locked", false)), "[%s] SpeedToggle re-locked at 1x" % lang_code)
		assert_not_null(speed_btn.get_node_or_null("LockedContentHolder"), "[%s] LockedContentHolder re-attached" % lang_code)
		assert_eq(speed_btn.get_theme_color("font_color"), game.MUTED, "[%s] Locked SpeedToggle starts MUTED" % lang_code)

		game._change_battle_speed(4.0)
		assert_null(speed_btn.get_node_or_null("LockedContentHolder"), "[%s] _change_battle_speed removes LockedContentHolder" % lang_code)
		assert_null(speed_btn.find_child("LockIcon", true, false), "[%s] _change_battle_speed removes LockIcon" % lang_code)
		assert_false(bool(speed_btn.get_meta("locked", false)), "[%s] _change_battle_speed clears locked meta" % lang_code)
		assert_eq(speed_btn.text, "✦4x", "[%s] _change_battle_speed sets ✦4x text" % lang_code)
		assert_eq(speed_btn.get_theme_color("font_color"), Color("a855f7"), "[%s] _change_battle_speed updates font_color from MUTED to purple" % lang_code)

		game._change_battle_speed(2.0)
		assert_eq(speed_btn.text, "2x", "[%s] _change_battle_speed sets 2x text" % lang_code)
		assert_eq(speed_btn.get_theme_color("font_color"), game.GOLD, "[%s] _change_battle_speed updates font_color to GOLD" % lang_code)

		game._change_battle_speed(3.0)
		assert_eq(speed_btn.text, "3x", "[%s] _change_battle_speed sets 3x text" % lang_code)
		assert_eq(speed_btn.get_theme_color("font_color"), game.EMBER, "[%s] _change_battle_speed updates font_color to EMBER" % lang_code)

		game._close_settings()
		game._leave_battle()
		await _settle_frames(1)
		_teardown_game(game)

func test_apple_511v_delete_account_server_cleanup_contract() -> void:
	var fn_path: String = ProjectSettings.globalize_path("res://").path_join("../supabase/functions/delete-account/index.ts")
	assert_true(FileAccess.file_exists(fn_path), "delete-account Edge Function exists")
	var src: String = FileAccess.open(fn_path, FileAccess.READ).get_as_text()

	for tbl: String in ["\"player_saves\"", "\"leaderboards\"", "\"entitlements\"", "\"client_events\""]:
		assert_true(tbl in src, "delete-account cleans table %s" % tbl)
	assert_true("user_id: null" in src, "delete-account de-identifies client_events with user_id: null")
	var del_user_pos: int = src.find("admin.auth.admin.deleteUser(userId)")
	assert_true(del_user_pos > 0, "delete-account invokes admin.auth.admin.deleteUser(userId)")
	assert_true(src.find("\"entitlements\"") < del_user_pos, "entitlements cleaned before deleteUser")
	assert_true(src.find("\"client_events\"") < del_user_pos, "client_events de-identified before deleteUser")

	# Verify zero service_role tokens in Godot/scripts/
	var dir := DirAccess.open("res://scripts")
	assert_not_null(dir, "res://scripts directory accessible")
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".gd"):
			var content_str: String = FileAccess.open("res://scripts/" + fname, FileAccess.READ).get_as_text()
			assert_false("service_role" in content_str, "Godot/scripts/%s contains zero service_role references" % fname)
			assert_false("SUPABASE_SERVICE_ROLE_KEY" in content_str, "Godot/scripts/%s contains zero SUPABASE_SERVICE_ROLE_KEY references" % fname)
		fname = dir.get_next()
	dir.list_dir_end()
