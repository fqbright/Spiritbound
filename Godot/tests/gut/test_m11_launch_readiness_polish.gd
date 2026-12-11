extends GutTest

# ==============================================================================
# Milestone #011 Regression Tests:
# 1. Deck Element Filters Cover All 8 core.json Elements (spirit/thunder/void)
# 2. Deck Analytics Tactic/Curse Counts, Distinct ZH Dominant Element Label & Void Synergy Compass
# 3. Zero English Tokens in ZH Monster Lore & Localized Device Auth Default Name
# 4. OAuth Cancel/Failure Gating on Title Screen, Account Setup & Settings
# 5. Offline Cloud Sync Honest Failure Semantics (No Fake Success)
# 6. Title/Account-Setup Hierarchy, Battle Compact EN Separator, Icon & Emoji Polish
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
	SpiritAuth.simulate_mode = false
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_saved_text)
	else:
		SpiritSave.reset()
	if _had_session:
		FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.WRITE).store_string(_session_text)
	else:
		SupabaseClient.clear_session()

func after_each() -> void:
	SpiritAuth.simulate_mode = false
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
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true}
	g.lang = lang_code
	g.test_day_override = 20000
	g.test_seed_override = 12345
	return g

func _collect_labels(node: Node, out: Array[String]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		_collect_labels(child, out)

func test_deck_element_filters_cover_all_core_json_elements() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		var core_data: Dictionary = JSON.parse_string(FileAccess.open("res://data/core.json", FileAccess.READ).get_as_text())
		var core_elements := {}
		var sample_by_elem := {}
		for c_var in core_data.get("cards", []):
			var card: Dictionary = c_var
			var el: String = str(card.get("element", ""))
			assert_false(el.is_empty(), "[%s] core.json card %s has non-empty element" % [lang_code, str(card.get("id", ""))])
			core_elements[el] = int(core_elements.get(el, 0)) + 1
			if not sample_by_elem.has(el) and str(card.get("kind", "")) != "Curse":
				sample_by_elem[el] = str(card.get("id", ""))

		assert_eq(core_elements.size(), 8, "[%s] core.json has exactly 8 elements" % lang_code)
		for expected_el: String in ["spirit", "fire", "water", "gale", "stone", "poison", "thunder", "void"]:
			assert_true(core_elements.has(expected_el), "[%s] core.json contains element %s" % [lang_code, expected_el])

		# Ensure the player owns at least one card of spirit, thunder, and void
		for test_el: String in ["spirit", "thunder", "void"]:
			var cid: String = str(sample_by_elem.get(test_el, ""))
			assert_false(cid.is_empty(), "[%s] Found collectible card for %s" % [lang_code, test_el])
			game.profile.collection[cid] = maxi(1, int(game.profile.collection.get(cid, 0)))

		game.deck_filter_kind = "all"
		game.deck_filter_element = "all"
		game.show_deck()
		game.deck_tools_expanded = true
		game.show_deck()
		await _settle_frames(2)

		var elem_grid: GridContainer = game.root.find_child("DeckElementChips", true, false) as GridContainer
		assert_not_null(elem_grid, "[%s] DeckElementChips GridContainer exists" % lang_code)
		if elem_grid != null:
			assert_eq(elem_grid.columns, 9, "[%s] DeckElementChips uses 9 columns in compact horizontal scroll for 9 chips" % lang_code)
			assert_eq(elem_grid.get_child_count(), 9, "[%s] DeckElementChips renders 9 element chips" % lang_code)
			assert_null(elem_grid.find_child("DeckElemChip_", true, false), "[%s] Broken empty '' filter chip is removed" % lang_code)
			for chip_id: String in ["all", "spirit", "fire", "water", "gale", "stone", "poison", "thunder", "void"]:
				var chip_btn: Button = elem_grid.find_child("DeckElemChip_%s" % chip_id, true, false) as Button
				assert_not_null(chip_btn, "[%s] DeckElemChip_%s exists" % [lang_code, chip_id])
				if chip_btn != null:
					assert_true(chip_btn.custom_minimum_size.y >= 44.0, "[%s] DeckElemChip_%s meets 44pt HIG height" % [lang_code, chip_id])

		# Filtering by spirit, thunder, and void must return owned cards (not empty placeholder)
		for filter_el: String in ["spirit", "thunder", "void"]:
			var btn: Button = game.root.find_child("DeckElemChip_%s" % filter_el, true, false) as Button
			assert_not_null(btn, "[%s] Can find DeckElemChip_%s to tap" % [lang_code, filter_el])
			if btn != null:
				btn.pressed.emit()
				await _settle_frames(1)
				assert_eq(game.deck_filter_element, filter_el, "[%s] deck_filter_element updated to %s" % [lang_code, filter_el])
				var texts: Array[String] = []
				_collect_labels(game.root, texts)
				assert_false(texts.has(game.t("ui.deck_need_cards")),
					"[%s] Filtering by '%s' displays matching owned cards instead of empty message" % [lang_code, filter_el])

		game.shutdown_for_exit()
		await _settle_frames(1)

func test_deck_analytics_tactic_and_unique_zh_dominant_element_label() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		var tactic_ids: Array[String] = []
		var void_ids: Array[String] = []
		var curse_ids: Array[String] = []
		for c_var in game.content.cards:
			var card: Dictionary = c_var
			if str(card.get("kind", "")) == "Tactic":
				tactic_ids.append(str(card.id))
			if str(card.get("element", "")) == "void" and str(card.get("kind", "")) != "Curse":
				void_ids.append(str(card.id))
			if str(card.get("kind", "")) == "Curse":
				curse_ids.append(str(card.id))

		assert_true(tactic_ids.size() >= 2, "[%s] Found Tactic cards in core.json" % lang_code)
		assert_true(void_ids.size() >= 3, "[%s] Found Void cards in core.json" % lang_code)

		# Construct a 25-card deck with 6 void cards (dominant), 3 tactic cards, 2 strike (stone), rest ward (spirit)
		var deck: Array = []
		for i in range(6):
			deck.append(void_ids[i % void_ids.size()])
		for i in range(3):
			deck.append(tactic_ids[i % tactic_ids.size()])
		deck.append("strike")
		deck.append("strike")
		while deck.size() < 25:
			deck.append("ward")

		var expected_counts := {"Attack": 0, "Skill": 0, "Power": 0, "Tactic": 0, "Curse": 0}
		for cid in deck:
			var k: String = str(game.content.card(str(cid)).get("kind", "Attack"))
			expected_counts[k] = int(expected_counts.get(k, 0)) + 1

		game.profile.deck = deck
		game.show_deck()
		game.deck_tools_expanded = true
		game.show_deck()
		await _settle_frames(2)

		var tactic_pair: Control = game.root.find_child("DeckTypeTacticPair", true, false) as Control
		var skill_pair: Control = game.root.find_child("DeckTypeSkillPair", true, false) as Control
		var curse_pair: Control = game.root.find_child("DeckTypeCursePair", true, false) as Control
		assert_not_null(tactic_pair, "[%s] DeckTypeTacticPair renders in deck analytics" % lang_code)
		assert_not_null(skill_pair, "[%s] DeckTypeSkillPair renders in deck analytics" % lang_code)
		assert_null(curse_pair, "[%s] DeckTypeCursePair hidden when Curse count == 0" % lang_code)

		if tactic_pair != null:
			var t_texts: Array[String] = []
			_collect_labels(tactic_pair, t_texts)
			var expected_t: String = "%s: %d" % [game.t("ui.deck_type_tactic"), expected_counts["Tactic"]]
			assert_true(t_texts.has(expected_t), "[%s] Tactic count displays '%s' (got %s)" % [lang_code, expected_t, str(t_texts)])
		if skill_pair != null:
			var s_texts: Array[String] = []
			_collect_labels(skill_pair, s_texts)
			var expected_s: String = "%s: %d" % [game.t("ui.deck_type_skill"), expected_counts["Skill"]]
			assert_true(s_texts.has(expected_s), "[%s] Skill count excludes Tactics: '%s' (got %s)" % [lang_code, expected_s, str(s_texts)])

		# Verify ZH dominant element label uses "主修灵属" (distinct from "主修流派")
		var dom_lbl: Label = game.root.find_child("DeckDominantElementLabel", true, false) as Label
		var arch_lbl: Label = game.root.find_child("DeckArchetypeLabel", true, false) as Label
		assert_not_null(dom_lbl, "[%s] DeckDominantElementLabel exists" % lang_code)
		assert_not_null(arch_lbl, "[%s] DeckArchetypeLabel exists" % lang_code)
		if lang_code == "zh-Hans" and dom_lbl != null and arch_lbl != null:
			assert_true("主修灵属" in dom_lbl.text, "ZH DeckDominantElementLabel uses '主修灵属' (got '%s')" % dom_lbl.text)
			assert_false("主修流派" in dom_lbl.text, "ZH DeckDominantElementLabel does not duplicate '主修流派'")
			assert_true("主修流派" in arch_lbl.text, "ZH DeckArchetypeLabel retains '主修流派'")

		# Verify DeckSynergyCompass recognizes Void stance and shows Void element pill
		var compass: Control = game.root.find_child("DeckSynergyCompass", true, false) as Control
		assert_not_null(compass, "[%s] DeckSynergyCompass exists" % lang_code)
		if compass != null:
			var c_texts: Array[String] = []
			_collect_labels(compass, c_texts)
			assert_true(c_texts.has(game.t("ui.stance_void")),
				"[%s] DeckSynergyCompass displays ui.stance_void '%s' (got %s)" % [lang_code, game.t("ui.stance_void"), str(c_texts)])
			var pills: Control = compass.find_child("DeckSynergyElementPills", true, false) as Control
			assert_not_null(pills, "[%s] DeckSynergyElementPills exists" % lang_code)
			if pills != null:
				var p_texts: Array[String] = []
				_collect_labels(pills, p_texts)
				var has_void_pill := false
				var void_prefix: String = game.t("ui.elem_pill_void").split("%d")[0]
				for pt in p_texts:
					if pt.begins_with(void_prefix):
						has_void_pill = true
				assert_true(has_void_pill, "[%s] DeckSynergyElementPills renders void pill (got %s)" % [lang_code, str(p_texts)])

		# Verify Curse pair appears when a Curse card is in deck
		if not curse_ids.is_empty():
			game.profile.deck[deck.size() - 1] = curse_ids[0]
			game.show_deck()
			await _settle_frames(1)
			assert_not_null(game.root.find_child("DeckTypeCursePair", true, false),
				"[%s] DeckTypeCursePair renders when deck contains a Curse card" % lang_code)

		# Verify DeckLensModal uses localized text without raw lightning emoji
		game._shop_deck_screen._show_deck_lens_modal()
		await _settle_frames(1)
		var lens_modal: Node = game.overlay.get_node_or_null("DeckLensModal")
		assert_not_null(lens_modal, "[%s] DeckLensModal opens" % lang_code)
		if lens_modal != null:
			var lens_texts: Array[String] = []
			_collect_labels(lens_modal, lens_texts)
			for lt in lens_texts:
				assert_false("⚡" in lt, "[%s] DeckLensModal has no raw ⚡ emoji in '%s'" % [lang_code, lt])
			lens_modal.queue_free()

		game.shutdown_for_exit()
		await _settle_frames(1)

func test_zh_monster_lore_has_no_english_ids_and_device_name_localized() -> void:
	var ascii_rx := RegEx.new()
	ascii_rx.compile("[A-Za-z]+")
	var offenders: Array[String] = []
	for en_var in SpiritContent.ENEMIES:
		var en: Dictionary = en_var
		var lore_zh: String = str(en.get("lore", ""))
		assert_false(lore_zh.is_empty(), "Enemy %s has non-empty ZH lore" % str(en.get("id", "")))
		var m := ascii_rx.search(lore_zh)
		if m != null:
			offenders.append("%s: %s" % [str(en.get("id", "")), m.get_string()])
	assert_eq(offenders.size(), 0, "Zero ENEMIES ZH lore entries contain raw English ASCII tokens (offenders: %s)" % str(offenders.slice(0, 5)))

	var creds_zh: Dictionary = SupabaseClient.get_device_credentials("zh-Hans")
	var creds_en: Dictionary = SupabaseClient.get_device_credentials("en")
	var name_zh: String = str(creds_zh.get("display_name", ""))
	var name_en: String = str(creds_en.get("display_name", ""))
	assert_true(name_zh.begins_with("驭灵仙友_"), "zh-Hans device default name uses '驭灵仙友_' prefix (got '%s')" % name_zh)
	assert_true(name_en.begins_with("SpiritTamer_"), "en device default name uses 'SpiritTamer_' prefix (got '%s')" % name_en)
	assert_ne(name_zh, name_en, "Device display name differs between zh-Hans and en")

func test_oauth_cancel_stays_on_title_and_account_setup() -> void:
	var game := _create_mounted_game("en")
	await _settle_frames(2)

	# 1. Headless mode with simulate_mode = false -> OAuth callbacks receive ok == false
	SpiritAuth.simulate_mode = false
	game.show_title_screen()
	await _settle_frames(2)

	var title_apple: Button = game.root.find_child("TitleAppleBtn", true, false) as Button
	var title_google: Button = game.root.find_child("TitleGoogleBtn", true, false) as Button
	assert_not_null(title_apple, "TitleAppleBtn present on Title Screen")
	assert_not_null(title_google, "TitleGoogleBtn present on Title Screen")

	title_apple.pressed.emit()
	await _settle_frames(2)
	assert_not_null(game.root.find_child("TitleStartBtn", true, false), "Cancelled Apple OAuth stays on Title Screen")
	assert_null(game.root.find_child("MapAutoPushBtn", true, false), "Cancelled Apple OAuth does not navigate to Map")

	title_google.pressed.emit()
	await _settle_frames(2)
	assert_not_null(game.root.find_child("TitleStartBtn", true, false), "Cancelled Google OAuth stays on Title Screen")
	assert_null(game.root.find_child("MapAutoPushBtn", true, false), "Cancelled Google OAuth does not navigate to Map")

	# 2. Account Setup with simulate_mode = false -> does NOT create account or leave Account Setup
	game.profile.account = SpiritSave.new_account()
	game.show_account_setup()
	await _settle_frames(2)

	var setup_apple: Button = game.root.find_child("SignInWithAppleBtn", true, false) as Button
	var setup_google: Button = game.root.find_child("SignInWithGoogleBtn", true, false) as Button
	assert_not_null(setup_apple, "SignInWithAppleBtn present on Account Setup")
	assert_not_null(setup_google, "SignInWithGoogleBtn present on Account Setup")

	setup_apple.pressed.emit()
	await _settle_frames(2)
	assert_false(SpiritSave.has_account_name(game.profile), "Failed Apple OAuth on Account Setup does not mutate account name")
	assert_false(SpiritSave.is_cloud_linked(game.profile), "Failed Apple OAuth on Account Setup does not link account")
	assert_not_null(game.root.find_child("SignInWithAppleBtn", true, false), "Failed Apple OAuth remains on Account Setup")
	assert_null(game.root.find_child("MapAutoPushBtn", true, false), "Failed Apple OAuth does not navigate to Map")

	setup_google.pressed.emit()
	await _settle_frames(2)
	assert_false(SpiritSave.has_account_name(game.profile), "Failed Google OAuth on Account Setup does not mutate account name")
	assert_not_null(game.root.find_child("SignInWithGoogleBtn", true, false), "Failed Google OAuth remains on Account Setup")

	# 3. Account Setup with simulate_mode = true -> succeeds, preserves typed name, and navigates to Map
	SpiritAuth.simulate_mode = true
	var name_input: LineEdit = null
	for child in game.root.find_children("*", "LineEdit", true, false):
		name_input = child as LineEdit
		break
	if name_input != null:
		name_input.text = "AzureFox"

	setup_apple.pressed.emit()
	await _settle_frames(2)
	assert_true(SpiritSave.is_cloud_linked(game.profile), "Successful simulated Apple OAuth links account")
	assert_eq(str(game.profile.account.get("name", "")), "AzureFox", "Successful Account Setup OAuth preserves typed name")
	assert_not_null(game.root.find_child("MapAutoPushBtn", true, false), "Successful Account Setup OAuth navigates to Map")

	SpiritAuth.simulate_mode = false
	game.shutdown_for_exit()
	await _settle_frames(1)

func test_offline_cloud_sync_returns_false_without_fake_success() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		SupabaseClient.clear_session()
		assert_false(SupabaseClient.is_authenticated(), "[%s] SupabaseClient starts unauthenticated" % lang_code)

		game.profile.account.cloud_synced_at = 0
		var result_box: Array = [null]
		SpiritAuth.sync_cloud_save(game, func(ok: bool):
			result_box[0] = ok
		)
		await _settle_frames(2)

		assert_eq(result_box[0], false, "[%s] Offline sync_cloud_save invokes on_done(false)" % lang_code)
		assert_eq(int(game.profile.account.get("cloud_synced_at", -1)), 0,
			"[%s] Offline sync_cloud_save does NOT bump cloud_synced_at" % lang_code)

		var overlay_texts: Array[String] = []
		_collect_labels(game.overlay, overlay_texts)
		assert_true(overlay_texts.has(game.t("ui.auth_sync_offline_error")),
			"[%s] Offline sync_cloud_save shows ui.auth_sync_offline_error toast" % lang_code)
		assert_false(overlay_texts.has(game.t("ui.auth_cloud_success")),
			"[%s] Offline sync_cloud_save does NOT show fake ui.auth_cloud_success toast" % lang_code)

		game.shutdown_for_exit()
		await _settle_frames(1)

func test_title_account_setup_battle_and_camp_polish() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		# 1. Title Screen decluttered (TitleDeviceAuthBtn removed; AuthDeviceBtn lives inside AuthModal)
		game.show_title_screen()
		await _settle_frames(2)
		assert_null(game.root.find_child("TitleDeviceAuthBtn", true, false),
			"[%s] Redundant TitleDeviceAuthBtn removed from Title Screen" % lang_code)
		assert_not_null(game.root.find_child("TitleAuthBtn", true, false),
			"[%s] TitleAuthBtn remains on Title Screen" % lang_code)

		game.show_auth_modal()
		await _settle_frames(1)
		var auth_modal: Node = game.overlay.get_node_or_null("AuthModal")
		assert_not_null(auth_modal, "[%s] AuthModal opens" % lang_code)
		if auth_modal != null:
			assert_not_null(auth_modal.find_child("AuthDeviceBtn", true, false),
				"[%s] AuthDeviceBtn exists inside AuthModal" % lang_code)
			game._close_auth_modal()

		# 2. Account Setup displays painted TitleScreenLogo
		game.show_account_setup()
		await _settle_frames(2)
		var setup_logo: TextureRect = game.root.find_child("TitleScreenLogo", true, false) as TextureRect
		assert_not_null(setup_logo, "[%s] Account Setup renders TitleScreenLogo" % lang_code)
		if setup_logo != null:
			assert_not_null(setup_logo.texture, "[%s] Account Setup TitleScreenLogo has valid texture" % lang_code)
			assert_eq(setup_logo.custom_minimum_size, Vector2(240, 62),
				"[%s] Account Setup TitleScreenLogo uses 240x62 sizing" % lang_code)

		# 3. Battle compact line uses clean Title-Case element in EN ('Stone') and '·' in ZH
		var strike: Dictionary = game.content.card("strike")
		var compact: String = game._kind_element_compact_line(strike)
		if lang_code == "en":
			assert_eq(compact, "Stone", "EN _kind_element_compact_line returns clean Title-Case Element (got '%s')" % compact)
			assert_false("/" in compact or "·" in compact, "EN _kind_element_compact_line has no cryptic slash-abbreviation (got '%s')" % compact)
		else:
			assert_true("·" in compact, "ZH _kind_element_compact_line retains '·' separator (got '%s')" % compact)

		# 4. Camp celestial info never returns rune_burning.png; Hero Spotlight has painted realm icon without ☯
		var cel_info: Dictionary = game._camp_screen._get_celestial_info()
		assert_ne(str(cel_info.get("icon_path", "")), "res://assets/icons/rune_burning.png",
			"[%s] _get_celestial_info() does not use rune_burning.png" % lang_code)
		var camp_src: String = FileAccess.open("res://scripts/game_camp_screen.gd", FileAccess.READ).get_as_text()
		var cel_fn_idx := camp_src.find("func _get_celestial_info()")
		assert_true(cel_fn_idx >= 0, "Found _get_celestial_info() in game_camp_screen.gd")
		if cel_fn_idx >= 0:
			var cel_body := camp_src.substr(cel_fn_idx, 700)
			assert_false("rune_burning.png" in cel_body,
				"[%s] _get_celestial_info() has no rune_burning.png for Dawn or Noon" % lang_code)

		game.camp_tab = "character"
		game.show_camp()
		await _settle_frames(2)
		var realm_icon: TextureRect = game.root.find_child("HeroSpotlightRealmIcon", true, false) as TextureRect
		var realm_lbl: Label = game.root.find_child("HeroSpotlightRealmLabel", true, false) as Label
		assert_not_null(realm_icon, "[%s] HeroSpotlightRealmIcon renders painted icon" % lang_code)
		assert_not_null(realm_lbl, "[%s] HeroSpotlightRealmLabel exists" % lang_code)
		if realm_lbl != null:
			assert_false("☯" in realm_lbl.text, "[%s] HeroSpotlightRealmLabel has no raw ☯ glyph" % lang_code)

		# 5. Map Auto Push button has no raw 🔒 emoji; Settings EcoModeBtn has no raw 🌱 emoji
		game.profile.unlocked = 0
		game.show_map()
		await _settle_frames(2)
		var auto_btn: Control = game.root.find_child("MapAutoPushBtn", true, false) as Control
		assert_not_null(auto_btn, "[%s] MapAutoPushBtn exists on Map" % lang_code)
		if auto_btn != null:
			var auto_texts: Array[String] = []
			_collect_labels(auto_btn, auto_texts)
			for at in auto_texts:
				assert_false("🔒" in at, "[%s] MapAutoPushBtn has no raw 🔒 emoji" % lang_code)

		game._close_settings()
		game.show_settings()
		await _settle_frames(1)
		var eco_btn: Button = game.overlay.find_child("EcoModeBtn", true, false) as Button
		assert_not_null(eco_btn, "[%s] EcoModeBtn exists in Settings" % lang_code)
		if eco_btn != null:
			assert_false("🌱" in eco_btn.text, "[%s] EcoModeBtn has no raw 🌱 emoji (got '%s')" % [lang_code, eco_btn.text])
		game._close_settings()

		game.shutdown_for_exit()
		await _settle_frames(1)
