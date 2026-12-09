extends GutTest

# ==============================================================================
# Milestone #006 Launch Polish Regression Suite
# Covers:
#   1. ShopPurgeBtn & ShopPackBtn containment (ZH + EN)
#   2. DeckBackBtn safe navigation, snapshot revert & purged-card anti-exploit
#   3. Localized default player names & starter prestige title (zero ZH leaks in EN)
#   4. Version parity between ProjectSettings, export_presets.cfg & TitleVersionLabel
#   5. DoT damage math (direct + dot == damage_dealt) & MVP attribution exclusion
#   6. VictoryRecapCard auto-sizing PanelContainer
#   7. Bilingual UI_TEXT completeness for all new Milestone #006 keys
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390.0, 844.0)

var _saved_save_text: String = ""
var _had_save_file: bool = false

func before_each() -> void:
	_had_save_file = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save_file:
		var f := FileAccess.open(SpiritSave.PATH, FileAccess.READ)
		_saved_save_text = f.get_as_text() if f != null else ""

func after_each() -> void:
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

func _settle_frames(count := 3) -> void:
	for _i: int in count:
		await get_tree().process_frame

func test_shop_service_buttons_containment_zh_and_en() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.shop_tab = "curated"
		game.show_shop()
		await _settle_frames(3)

		for btn_name: String in ["ShopPurgeBtn", "ShopPackBtn"]:
			var btn: Button = game.root.find_child(btn_name, true, false) as Button
			assert_not_null(btn, "[%s] %s exists" % [lang_code, btn_name])
			if btn == null:
				continue
			assert_true(btn.clip_contents, "[%s] %s has clip_contents enabled" % [lang_code, btn_name])
			assert_true(btn.size.y >= 64.0 - 0.5, "[%s] %s height >= 64pt (got %.1f)" % [lang_code, btn_name, btn.size.y])
			var btn_rect := Rect2(btn.global_position, btn.size)
			var labels := btn.find_children("", "Label", true, false)
			assert_gt(labels.size(), 0, "[%s] %s has child Labels" % [lang_code, btn_name])
			for node in labels:
				var lbl: Label = node as Label
				if lbl == null or not lbl.is_visible_in_tree():
					continue
				var lr := Rect2(lbl.global_position, lbl.size)
				assert_true(lr.position.x >= btn_rect.position.x - 1.5,
					"[%s] %s label '%s' stays inside left edge" % [lang_code, btn_name, lbl.text])
				assert_true(lr.end.x <= btn_rect.end.x + 1.5,
					"[%s] %s label '%s' stays inside right edge (%.1f <= %.1f)" % [lang_code, btn_name, lbl.text, lr.end.x, btn_rect.end.x])
				assert_true(lr.position.y >= btn_rect.position.y - 1.5,
					"[%s] %s label '%s' stays inside top edge" % [lang_code, btn_name, lbl.text])
				assert_true(lr.end.y <= btn_rect.end.y + 1.5,
					"[%s] %s label '%s' stays inside bottom edge (%.1f <= %.1f)" % [lang_code, btn_name, lbl.text, lr.end.y, btn_rect.end.y])

func test_deck_back_btn_safe_revert_persist_and_anti_exploit() -> void:
	var game := _create_mounted_game("en")
	await _settle_frames(2)
	game.show_map()
	await _settle_frames(2)

	var original_deck: Array = game.profile.deck.duplicate()
	assert_eq(original_deck.size(), 25, "Starter deck begins with 25 cards")

	# 1. Enter deck, remove 2 cards (< 25), tap DeckBackBtn -> reverts to snapshot & shows toast
	game.show_deck()
	await _settle_frames(2)
	var back_btn: Button = game.root.find_child("DeckBackBtn", true, false) as Button
	assert_not_null(back_btn, "DeckBackBtn exists on Deck screen")
	assert_true(back_btn.size.x >= 44.0 and back_btn.size.y >= 44.0, "DeckBackBtn >= 44x44pt")

	game.profile.deck.pop_back()
	game.profile.deck.pop_back()
	assert_eq(game.profile.deck.size(), 23, "Deck mutated to 23 cards")
	back_btn.pressed.emit()
	await _settle_frames(2)
	assert_eq(game.current_screen_name, "map", "DeckBackBtn navigates back to map")
	assert_eq(game.profile.deck, original_deck, "Incomplete deck (<25) reverts to entry snapshot")
	var found_toast := false
	var expected_toast: String = game.t("ui.deck_reverted_toast")
	for child in game.overlay.get_children():
		if child is Label and (child as Label).text == expected_toast:
			found_toast = true
	assert_true(found_toast, "Reverting incomplete deck shows ui.deck_reverted_toast")

	# 2. Valid 25-card edit persists when exiting via DeckBackBtn
	game.profile.collection["emberClaw"] = int(game.profile.collection.get("emberClaw", 0)) + 1
	game.show_deck()
	await _settle_frames(2)
	game.profile.deck[0] = "emberClaw"
	assert_eq(game.profile.deck.size(), 25, "Edited deck still has 25 cards")
	var back_btn2: Button = game.root.find_child("DeckBackBtn", true, false) as Button
	back_btn2.pressed.emit()
	await _settle_frames(2)
	assert_eq(game.current_screen_name, "map", "Valid 25-card exit returns to map")
	assert_eq(str(game.profile.deck[0]), "emberClaw", "Valid 25-card edit persists on exit")

	# 3. Purged-card anti-exploit: enter deck owning emberClaw, then purge emberClaw from collection
	#    and shrink deck < 25 -> exiting MUST NOT resurrect unowned emberClaw
	game.profile.collection["strike"] = int(game.profile.collection.get("strike", 0)) + 3
	game.show_deck()
	await _settle_frames(2)
	game.profile.collection["emberClaw"] = 0
	game.profile.deck.erase("emberClaw")
	assert_eq(game.profile.deck.size(), 24, "Deck shrunk to 24 after purging emberClaw")
	var back_btn3: Button = game.root.find_child("DeckBackBtn", true, false) as Button
	back_btn3.pressed.emit()
	await _settle_frames(2)
	assert_eq(game.profile.deck.size(), 25, "Anti-exploit rebuild produces a legal 25-card deck")
	assert_eq(game.profile.deck.count("emberClaw"), 0,
		"Anti-exploit exit MUST NOT resurrect purged card emberClaw")
	for cid in game.profile.deck:
		var card_id: String = str(cid)
		assert_true(game.profile.deck.count(card_id) <= int(game.profile.collection.get(card_id, 0)),
			"Rebuilt deck card '%s' count stays within owned collection" % card_id)

func test_localized_default_names_and_starter_prestige_title() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var expected_name: String = "灵界探险家" if lang_code == "zh-Hans" else "Spirit Explorer"
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		# Primary start CTA on TitleScreen initializes localized guest default player name
		game.profile.account = SpiritSave.new_account()
		game.show_title_screen()
		await _settle_frames(2)
		assert_null(game.root.find_child("TitleGuestBtn", true, false),
			"[%s] Redundant TitleGuestBtn is absent on TitleScreen" % lang_code)
		var start_btn: Button = game.root.find_child("TitleStartBtn", true, false) as Button
		assert_not_null(start_btn, "[%s] TitleStartBtn exists" % lang_code)
		start_btn.pressed.emit()
		await _settle_frames(2)
		assert_eq(str(game.profile.account.name), expected_name,
			"[%s] TitleStartBtn creates localized default player name for guests" % lang_code)

		# Apple simulate with empty name
		SpiritAuth.simulate_mode = true
		game.profile.account = SpiritSave.new_account()
		SpiritAuth.sign_in_with_apple(game)
		assert_eq(str(game.profile.account.name), expected_name,
			"[%s] Apple simulate uses localized default player name" % lang_code)

		# Google simulate with empty name
		game.profile.account = SpiritSave.new_account()
		SpiritAuth.sign_in_with_google(game)
		assert_eq(str(game.profile.account.name), expected_name,
			"[%s] Google simulate uses localized default player name" % lang_code)
		SpiritAuth.simulate_mode = false

		# AuthModal guest path with empty name
		game.profile.account = SpiritSave.new_account()
		game.show_map()
		await _settle_frames(2)
		game.show_auth_modal()
		await _settle_frames(2)
		var auth_guest: Button = game.overlay.find_child("AuthGuestBtn", true, false) as Button
		assert_not_null(auth_guest, "[%s] AuthGuestBtn exists" % lang_code)
		auth_guest.pressed.emit()
		await _settle_frames(2)
		assert_eq(str(game.profile.account.name), expected_name,
			"[%s] AuthGuestBtn creates localized default player name" % lang_code)

		# Camp prestige title defaults to Spirit Initiate / 初入灵途 (NOT Grandmaster Sovereign)
		game.profile.erase("prestige_title")
		game.camp_tab = "character"
		game.show_camp()
		await _settle_frames(2)
		var prestige_sec: Node = game.root.find_child("PrestigeTitlesSection", true, false)
		assert_not_null(prestige_sec, "[%s] PrestigeTitlesSection exists" % lang_code)
		var expected_title: String = game.t("ui.title_initiate")
		var found_initiate := false
		for n in prestige_sec.find_children("", "Label", true, false):
			if (n as Label).text.contains(expected_title):
				found_initiate = true
				break
		assert_true(found_initiate, "[%s] Default starter prestige title is '%s'" % [lang_code, expected_title])

	# Zero Chinese default-name leaks in EN TitleScreen / AuthModal / Leaderboard
	var en_game := _create_mounted_game("en")
	await _settle_frames(2)
	en_game.profile.account = SpiritSave.new_account()
	en_game.show_title_screen()
	await _settle_frames(2)
	for n in en_game.root.find_children("", "Label", true, false):
		var txt: String = (n as Label).text
		assert_false(txt.contains("灵界探险家") or txt.contains("驭灵者"),
			"EN TitleScreen has no hardcoded ZH default name leak: '%s'" % txt)

func test_title_screen_version_parity_with_project_and_export_presets() -> void:
	var proj_ver: String = str(ProjectSettings.get_setting("application/config/version", ""))
	var proj_build: String = str(ProjectSettings.get_setting("spiritbound/build_number", ""))
	assert_ne(proj_ver, "", "ProjectSettings application/config/version is set")
	assert_ne(proj_build, "", "ProjectSettings spiritbound/build_number is set")

	var cfg_file := FileAccess.open("res://export_presets.cfg", FileAccess.READ)
	assert_not_null(cfg_file, "res://export_presets.cfg is readable")
	var cfg_text: String = cfg_file.get_as_text() if cfg_file != null else ""
	assert_true(cfg_text.contains('application/short_version="%s"' % proj_ver),
		"export_presets.cfg short_version matches project.godot (%s)" % proj_ver)
	assert_true(cfg_text.contains('application/version="%s"' % proj_build),
		"export_presets.cfg version matches project.godot (%s)" % proj_build)

	var game := _create_mounted_game("en")
	await _settle_frames(2)
	game.show_title_screen()
	await _settle_frames(2)
	var ver_lbl: Label = game.root.find_child("TitleVersionLabel", true, false) as Label
	assert_not_null(ver_lbl, "TitleVersionLabel exists on TitleScreen")
	if ver_lbl != null:
		assert_eq(ver_lbl.text, "v%s · Build %s" % [proj_ver, proj_build],
			"TitleVersionLabel renders exact ProjectSettings version & build")

	# OAuth icons on TitleScreen, AccountSetup, and AuthModal must stay 16x16 (never revert to native texture size)
	for btn_name: String in ["TitleAppleBtn", "TitleGoogleBtn"]:
		var btn: Control = game.root.find_child(btn_name, true, false) as Control
		assert_not_null(btn, "%s exists on TitleScreen" % btn_name)
		var icon: TextureRect = btn.find_child("OAuthIcon", true, false) as TextureRect if btn != null else null
		assert_not_null(icon, "%s has OAuthIcon" % btn_name)
		if icon != null:
			assert_true(icon.size.x <= 18.0 and icon.size.y <= 18.0,
				"%s OAuthIcon stays 16x16 (got %.1fx%.1f)" % [btn_name, icon.size.x, icon.size.y])

	game.show_account_setup()
	await _settle_frames(2)
	for btn_name: String in ["SignInWithAppleBtn", "SignInWithGoogleBtn"]:
		var btn: Control = game.root.find_child(btn_name, true, false) as Control
		assert_not_null(btn, "%s exists on AccountSetup" % btn_name)
		var icon: TextureRect = btn.find_child("OAuthIcon", true, false) as TextureRect if btn != null else null
		assert_not_null(icon, "%s has OAuthIcon" % btn_name)
		if icon != null:
			assert_true(icon.size.x <= 18.0 and icon.size.y <= 18.0,
				"%s OAuthIcon stays 16x16 (got %.1fx%.1f)" % [btn_name, icon.size.x, icon.size.y])

	game.show_map()
	await _settle_frames(2)
	game.show_auth_modal()
	await _settle_frames(2)
	for btn_name: String in ["AuthAppleBtn", "AuthGoogleBtn"]:
		var btn: Control = game.overlay.find_child(btn_name, true, false) as Control
		assert_not_null(btn, "%s exists on AuthModal" % btn_name)
		var icon: TextureRect = btn.find_child("OAuthIcon", true, false) as TextureRect if btn != null else null
		assert_not_null(icon, "%s has OAuthIcon" % btn_name)
		if icon != null:
			assert_true(icon.size.x <= 18.0 and icon.size.y <= 18.0,
				"%s OAuthIcon stays 16x16 (got %.1fx%.1f)" % [btn_name, icon.size.x, icon.size.y])
	game._close_auth_modal()
	await _settle_frames(1)

func test_dot_damage_accounting_mvp_exclusion_and_recap_card_autosize() -> void:
	var game := _create_mounted_game("en")
	await _settle_frames(2)
	game.profile.relics = ["venomFlask"]
	game.begin_battle(0)
	await _settle_frames(2)

	# Ensure enemy survives direct hit + Burn + Poison + Venom Flask
	if game.combat.state.enemies.size() > 1:
		game.combat.state.enemies.resize(1)
	game.combat.state.enemies[0].health = 200
	game.combat.state.enemies[0].max_health = 200
	game.combat.state.enemies[0].shield = 0
	game.combat.state.enemies[0].burn = 0
	game.combat.state.enemies[0].poison = 0
	game.combat.state.enemies[0].vulnerable = 0
	game.combat.state.enemies[0].mechanics = {}
	game.combat.state.hand = [{"uid": 70001, "card_id": "strike"}]
	game.combat.state.energy = 3
	game.last_played_card_id = "strike"
	game.battle_telemetry = {"turns": 1, "dmg_dealt": 0, "dmg_blocked": 0, "card_impact": {}}

	# Play direct hit (strike)
	game.combat.play(0, 0)
	var direct_after_play: int = int(game.combat.state.stats.direct_damage)
	var total_after_play: int = int(game.combat.state.stats.damage_dealt)
	var tally_after_play: int = int(game.combat.state.stats.get("card_damage_tally", {}).get("strike", 0))
	var impact_after_play: int = int(game.battle_telemetry.card_impact.get("strike", 0))
	assert_gt(direct_after_play, 0, "Direct strike recorded direct_damage")
	assert_eq(total_after_play, direct_after_play, "damage_dealt equals direct_damage before DoTs")
	assert_eq(tally_after_play, direct_after_play, "card_damage_tally credits direct hit to strike")
	assert_eq(impact_after_play, direct_after_play, "battle_telemetry.card_impact credits direct hit to strike")

	# Apply Burn (5) and Poison (6) — Venom Flask adds ceil/round(6*0.5)=3 piercing DoT on end_turn
	game.combat.state.enemies[0].burn = 5
	game.combat.state.enemies[0].poison = 6
	game.combat.state.current_card_id = "strike"
	game.last_played_card_id = "strike"

	game.combat.end_turn()

	var stats: Dictionary = game.combat.state.stats
	var direct_final: int = int(stats.direct_damage)
	var dot_final: int = int(stats.dot_damage)
	var total_final: int = int(stats.damage_dealt)

	assert_eq(direct_final, direct_after_play, "DoT ticks do not inflate direct_damage")
	assert_eq(dot_final, 5 + 6 + 3, "Burn (5) + Poison (6) + Venom Flask (3) == 14 dot_damage")
	assert_eq(total_final, direct_final + dot_final,
		"damage_dealt (%d) == direct_damage (%d) + dot_damage (%d)" % [total_final, direct_final, dot_final])
	assert_eq(int(stats.get("card_damage_tally", {}).get("strike", 0)), tally_after_play,
		"DoT ticks are excluded from combat.state.stats.card_damage_tally")
	assert_eq(int(game.battle_telemetry.card_impact.get("strike", 0)), impact_after_play,
		"DoT ticks are excluded from game.battle_telemetry.card_impact")

	# VictoryRecapCard is an auto-sizing PanelContainer with zero fixed 80/92 height
	var recap_no_mvp: Control = game._build_victory_recap_card({
		"turns_taken": 3, "direct_damage": 48, "dot_damage": 6,
		"damage_dealt": 54, "shield_blocked": 10, "cards_played": 5, "shield_gained": 12
	})
	add_child_autofree(recap_no_mvp)
	await _settle_frames(2)
	assert_true(recap_no_mvp is PanelContainer, "VictoryRecapCard is an auto-sizing PanelContainer")
	assert_eq(recap_no_mvp.custom_minimum_size, Vector2.ZERO,
		"VictoryRecapCard has no hardcoded custom_minimum_size blank space")

func test_m6_bilingual_ui_text_completeness() -> void:
	var keys := [
		"ui.deck_reverted_toast",
		"ui.default_player_name",
		"ui.auth_guest_local",
		"ui.auth_guest_short",
		"ui.auth_cloud_account",
		"ui.title_initiate",
		"ui.shop_purge_service",
	]
	for k: String in keys:
		assert_true(SpiritContent.UI_TEXT.has(k), "UI_TEXT contains key '%s'" % k)
		var entry: Dictionary = SpiritContent.UI_TEXT.get(k, {})
		assert_false(str(entry.get("zh-Hans", "")).strip_edges().is_empty(),
			"UI_TEXT['%s'] has non-empty zh-Hans copy" % k)
		assert_false(str(entry.get("en", "")).strip_edges().is_empty(),
			"UI_TEXT['%s'] has non-empty en copy" % k)
