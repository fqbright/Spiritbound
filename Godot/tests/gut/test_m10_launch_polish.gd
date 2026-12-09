extends GutTest

# ==============================================================================
# Milestone #010 Regression Tests:
# 1. All 167 Cards Localization & 5-Card Battle Hand Compact Subtitle Width
# 2. Battle Top-Bar BattleStageLabel Readability & Truncation Safety
# 3. Title Screen Hero Logo Sizing, Tagline Scrim & Clean Tween Teardown
# 4. Expanded Deck Tools Bugfixes (Dominant Element, Painted Archetype Icon,
#    Zero Hollow-Glyph Fallback) & Unified Element Pill Terminology (Gale/Thunder)
# 5. Camp CelestialTimeIcon & Challenges Dock Signifiers / Active State / Width
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)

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

func _find_label_with_font_size(node: Node, max_fs: int) -> Array[String]:
	var hits: Array[String] = []
	if node == null or not is_instance_valid(node):
		return hits
	if node is Label:
		var lbl := node as Label
		if lbl.visible and not lbl.text.strip_edges().is_empty():
			var fs: int = lbl.get_theme_font_size("font_size")
			if fs > 0 and fs <= max_fs:
				hits.append("%s (%dpt): '%s'" % [String(lbl.name), fs, lbl.text.substr(0, 32)])
	for child in node.get_children():
		hits.append_array(_find_label_with_font_size(child, max_fs))
	return hits

func test_all_167_cards_localization_and_compact_battle_fan_subtitles() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		assert_true(game.content.cards.size() >= 167,
			"[%s] core.json exposes all 167+ cards (got %d)" % [lang_code, game.content.cards.size()])

		# 1. Every card kind/element full & compact localization key resolves cleanly
		for c_var in game.content.cards:
			var card: Dictionary = c_var
			var kind_str: String = str(card.get("kind", "Skill"))
			var elem_str: String = str(card.get("element", "spirit"))

			var full_kind_key := "kind.%s" % kind_str
			var full_elem_key := "element.%s" % elem_str
			var short_kind_key := "kind.short.%s" % kind_str
			var short_elem_key := "element.short.%s" % elem_str

			assert_ne(game.t(full_kind_key), full_kind_key,
				"[%s] %s resolves for card %s" % [lang_code, full_kind_key, str(card.get("id", ""))])
			assert_ne(game.t(full_elem_key), full_elem_key,
				"[%s] %s resolves for card %s" % [lang_code, full_elem_key, str(card.get("id", ""))])
			assert_ne(game.t(short_kind_key), short_kind_key,
				"[%s] %s resolves for card %s" % [lang_code, short_kind_key, str(card.get("id", ""))])
			assert_ne(game.t(short_elem_key), short_elem_key,
				"[%s] %s resolves for card %s" % [lang_code, short_elem_key, str(card.get("id", ""))])

			var compact_line: String = game._kind_element_compact_line(card)
			assert_false("kind.short." in compact_line or "element.short." in compact_line,
				"[%s] Compact subtitle has no raw key: %s" % [lang_code, compact_line])
			if game.font_cjk != null:
				var measured_w: float = game.font_cjk.get_string_size(compact_line, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
				assert_true(measured_w <= 44.0,
					"[%s] Card %s compact subtitle '%s' width (%.2f) <= 44.0px" % [lang_code, str(card.get("id", "")), compact_line, measured_w])

		# Also verify map intel elements (including wood/earth/gale/water/thunder/void) resolve in UI_TEXT
		for map_el: String in ["fire", "spirit", "stone", "poison", "gale", "water", "thunder", "void", "wood", "earth"]:
			var ek := "element.%s" % map_el
			assert_true(SpiritContent.UI_TEXT.has(ek), "[%s] UI_TEXT has %s" % [lang_code, ek])
			var resolved: String = game.t(ek)
			assert_ne(resolved, ek, "[%s] %s resolves cleanly" % [lang_code, ek])
			if lang_code == "zh-Hans":
				assert_ne(resolved, map_el.capitalize(), "[%s] %s does not fall back to EN capitalize" % [lang_code, ek])

		# 2. Mount 5-card battle hand across one_handed_mode in ["off", "left", "right"]
		var sample_ids: Array[String] = ["strike", "ward", "foxfire", "galeStep", "ironShell"]
		for oh_mode: String in ["off", "left", "right"]:
			game.profile.one_handed_mode = oh_mode
			game.begin_battle(0)
			await _settle_frames(2)

			var hand: Array = game.combat.state.hand
			hand.clear()
			for i in range(5):
				var cid: String = sample_ids[i]
				if game.content.card(cid).is_empty():
					cid = "strike" if i % 2 == 0 else "ward"
				hand.append({"uid": 91000 + i, "card_id": cid})
			game.selected_card = -1
			game.show_battle()
			await _settle_frames(2)

			var tiles: Array[HandCard] = []
			for child in game.hand_zone.get_children():
				if child is HandCard:
					tiles.append(child as HandCard)
			assert_eq(tiles.size(), 5, "[%s/%s] 5-card hand renders 5 tiles" % [lang_code, oh_mode])

			if tiles.size() == 5:
				var step: float = tiles[1].home_pos.x - tiles[0].home_pos.x
				var exposed_strip: float = step - 13.0
				for idx in range(4):
					var c_dict: Dictionary = game.content.card(str(hand[idx].card_id))
					var kind_lbl: Label = tiles[idx].find_child("CardKindLabel", true, false) as Label
					assert_not_null(kind_lbl, "[%s/%s] Card %d has CardKindLabel" % [lang_code, oh_mode, idx])
					if kind_lbl != null:
						assert_eq(kind_lbl.text, game._kind_element_compact_line(c_dict),
							"[%s/%s] Covered card %d uses compact subtitle" % [lang_code, oh_mode, idx])
						if game.font_cjk != null:
							var kw: float = game.font_cjk.get_string_size(kind_lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
							assert_true(kw <= exposed_strip,
								"[%s/%s] Covered card %d subtitle '%s' (%.2fpx) <= exposed strip (%.2fpx)" % [lang_code, oh_mode, idx, kind_lbl.text, kw, exposed_strip])

				# Uncovered rightmost card 4 retains full kind/element line
				var c4: Dictionary = game.content.card(str(hand[4].card_id))
				var kind4: Label = tiles[4].find_child("CardKindLabel", true, false) as Label
				assert_not_null(kind4, "[%s/%s] Card 4 has CardKindLabel" % [lang_code, oh_mode])
				if kind4 != null:
					assert_eq(kind4.text, game._kind_element_line(c4),
						"[%s/%s] Uncovered card 4 keeps full subtitle" % [lang_code, oh_mode])

		game.shutdown_for_exit()
		await _settle_frames(1)

func test_battle_stage_label_readability_and_truncation_safety() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.begin_battle(0)
		await _settle_frames(2)

		var stage_lbl: Label = game.root.find_child("BattleStageLabel", true, false) as Label
		assert_not_null(stage_lbl, "[%s] BattleStageLabel exists" % lang_code)
		if stage_lbl != null:
			assert_false("  " in stage_lbl.text,
				"[%s] BattleStageLabel uses single-space format: '%s'" % [lang_code, stage_lbl.text])
			assert_true(stage_lbl.text.begins_with("1-1 "),
				"[%s] BattleStageLabel begins with '1-1 ': '%s'" % [lang_code, stage_lbl.text])
			var fs: int = stage_lbl.get_theme_font_size("font_size")
			assert_true(fs >= 10, "[%s] Stage 1-1 BattleStageLabel font size (%d) >= 10pt" % [lang_code, fs])
			var col: Color = stage_lbl.get_theme_color("font_color")
			assert_true(col.is_equal_approx(Color("b6f7dc")),
				"[%s] BattleStageLabel uses luminous pale jade #b6f7dc" % lang_code)
			if game.font_cjk != null and stage_lbl.size.x > 0.0:
				var measured_w: float = game.font_cjk.get_string_size(stage_lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
				assert_true(measured_w <= stage_lbl.size.x + 1.0,
					"[%s] BattleStageLabel '%s' width (%.2f) <= label size (%.2f) + 1.0" % [lang_code, stage_lbl.text, measured_w, stage_lbl.size.x])

		game.shutdown_for_exit()
		await _settle_frames(1)

func test_title_screen_hero_logo_tagline_scrim_and_typography() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)
		game.show_title_screen()
		await _settle_frames(2)

		var logo: TextureRect = game.root.find_child("TitleScreenLogo", true, false) as TextureRect
		assert_not_null(logo, "[%s] TitleScreenLogo exists" % lang_code)
		if logo != null:
			assert_eq(logo.custom_minimum_size, Vector2(300, 78),
				"[%s] TitleScreenLogo enlarged to 300x78" % lang_code)
			assert_eq(logo.pivot_offset, Vector2(150, 39),
				"[%s] TitleScreenLogo pivot centered at (150, 39)" % lang_code)

		var scrim: PanelContainer = game.root.find_child("TitleSubtitleScrim", true, false) as PanelContainer
		assert_not_null(scrim, "[%s] TitleSubtitleScrim exists" % lang_code)
		if scrim != null:
			var sb := scrim.get_theme_stylebox("panel") as StyleBoxFlat
			assert_not_null(sb, "[%s] TitleSubtitleScrim has StyleBoxFlat" % lang_code)
			if sb != null:
				assert_true(sb.bg_color.a >= 0.65,
					"[%s] TitleSubtitleScrim dark fill alpha (%.2f) >= 0.65" % [lang_code, sb.bg_color.a])
			var sub_lbl: Label = scrim.get_child(0) as Label
			assert_not_null(sub_lbl, "[%s] TitleSubtitleScrim wraps subtitle Label" % lang_code)
			if sub_lbl != null:
				assert_true(sub_lbl.get_theme_font_size("font_size") >= 11,
					"[%s] Title subtitle font size (%d) >= 11pt" % [lang_code, sub_lbl.get_theme_font_size("font_size")])

		# Zero 9pt or smaller labels remain on Title Screen
		var tiny_labels := _find_label_with_font_size(game.root, 9)
		assert_eq(tiny_labels.size(), 0,
			"[%s] Title Screen has zero <=9pt labels: %s" % [lang_code, ", ".join(tiny_labels)])

		# Clean teardown kills logo tween with zero errors
		game.shutdown_for_exit()
		await _settle_frames(1)

func test_expanded_deck_bugfixes_and_unified_element_pills() -> void:
	# Verify DESTINY_BOONS earth_embrace no longer uses hollow-circle glyph
	assert_ne(str(SpiritContent.DESTINY_BOONS["earth_embrace"].get("icon", "")), "⬡",
		"DESTINY_BOONS earth_embrace replaces raw ⬡ glyph")

	# Pick real cards covering fire, water, gale, thunder, stone, poison
	var probe_content := SpiritContent.new()
	var by_el: Dictionary = {}
	for c_var in probe_content.cards:
		var c: Dictionary = c_var
		var el: String = str(c.get("element", "")).to_lower()
		if not by_el.has(el):
			by_el[el] = str(c.get("id", ""))

	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		# Verify unified element pill strings
		if lang_code == "en":
			assert_eq(game.t("ui.elem_pill_stone"), "Stone %d", "EN stone pill uses 'Stone %d'")
			assert_eq(game.t("ui.elem_pill_frost"), "Water %d", "EN water pill uses 'Water %d'")
			assert_eq(game.t("ui.elem_pill_poison"), "Poison %d", "EN poison pill uses 'Poison %d'")
			assert_eq(game.t("ui.elem_pill_thunder"), "Thunder %d", "EN thunder pill uses 'Thunder %d'")
			assert_eq(game.t("ui.elem_pill_gale"), "Gale %d", "EN gale pill uses 'Gale %d'")
		else:
			assert_eq(game.t("ui.elem_pill_stone"), "岩 %d", "ZH stone pill uses '岩 %d'")
			assert_eq(game.t("ui.elem_pill_frost"), "水 %d", "ZH water pill uses '水 %d'")
			assert_eq(game.t("ui.elem_pill_poison"), "毒 %d", "ZH poison pill uses '毒 %d'")
			assert_eq(game.t("ui.elem_pill_thunder"), "雷 %d", "ZH thunder pill uses '雷 %d'")
			assert_eq(game.t("ui.elem_pill_gale"), "风 %d", "ZH gale pill uses '风 %d'")

		# Build a multi-element deck with Stone as dominant (>= 4) plus Fire, Water, Gale, Thunder, Poison
		var mixed_deck: Array = []
		for _s in range(4):
			mixed_deck.append(str(by_el.get("stone", "ward")))
		for el_key: String in ["fire", "water", "gale", "thunder", "poison"]:
			if by_el.has(el_key):
				mixed_deck.append(str(by_el[el_key]))
		while mixed_deck.size() < 25:
			mixed_deck.append("strike")
		game.profile.deck = mixed_deck

		game.show_deck()
		await _settle_frames(2)
		var toggle_btn: Button = game.root.find_child("DeckToolsToggleBtn", true, false) as Button
		assert_not_null(toggle_btn, "[%s] DeckToolsToggleBtn exists" % lang_code)
		if toggle_btn != null:
			toggle_btn.pressed.emit()
			await _settle_frames(2)

		var dom_lbl: Label = game.root.find_child("DeckDominantElementLabel", true, false) as Label
		assert_not_null(dom_lbl, "[%s] DeckDominantElementLabel renders when dominant element exists" % lang_code)
		if dom_lbl != null:
			assert_false("element." in dom_lbl.text, "[%s] Dominant element text is localized: %s" % [lang_code, dom_lbl.text])
			assert_true(dom_lbl.text.contains(game.t("element.stone")) or dom_lbl.text.contains(game.t("element.spirit")),
				"[%s] Dominant element label shows localized element name: %s" % [lang_code, dom_lbl.text])

		var arch_icon: TextureRect = game.root.find_child("DeckArchetypeIcon", true, false) as TextureRect
		assert_not_null(arch_icon, "[%s] DeckArchetypeIcon exists" % lang_code)
		if arch_icon != null:
			assert_not_null(arch_icon.texture, "[%s] DeckArchetypeIcon renders painted texture" % lang_code)

		var arch_lbl: Label = game.root.find_child("DeckArchetypeLabel", true, false) as Label
		assert_not_null(arch_lbl, "[%s] DeckArchetypeLabel exists" % lang_code)
		if arch_lbl != null:
			assert_false("⬡" in arch_lbl.text or "○" in arch_lbl.text,
				"[%s] DeckArchetypeLabel has no ⬡/○ glyph: '%s'" % [lang_code, arch_lbl.text])

		var compass: Control = game.root.find_child("DeckSynergyCompass", true, false) as Control
		assert_not_null(compass, "[%s] DeckSynergyCompass exists" % lang_code)
		var pills_flow: HFlowContainer = game.root.find_child("DeckSynergyElementPills", true, false) as HFlowContainer
		assert_not_null(pills_flow, "[%s] DeckSynergyElementPills uses HFlowContainer" % lang_code)
		if pills_flow != null:
			var pill_texts: Array[String] = []
			for pill in pills_flow.get_children():
				for ch in pill.get_children():
					if ch is Label:
						pill_texts.append((ch as Label).text)
			var joined := " | ".join(pill_texts)
			assert_true(joined.contains(game.tf("ui.elem_pill_gale", 1)),
				"[%s] Compass renders separate Gale pill: %s" % [lang_code, joined])
			assert_true(joined.contains(game.tf("ui.elem_pill_thunder", 1)),
				"[%s] Compass renders separate Thunder pill: %s" % [lang_code, joined])
			assert_true(compass.size.x <= 370.0,
				"[%s] DeckSynergyCompass width (%.1f) fits 390px viewport" % [lang_code, compass.size.x])

		# Archetype Deck Inspector also renders cleanly with HFlowContainer
		game._camp_screen._show_player_deck_inspector_modal("Spirit Rival", "fox_spirit", "abyss", 42)
		await _settle_frames(2)
		var insp_modal: Node = game.overlay.get_node_or_null("PlayerDeckInspectorModal")
		assert_not_null(insp_modal, "[%s] PlayerDeckInspectorModal opened" % lang_code)
		if insp_modal != null:
			var found_flow := false
			var queue: Array[Node] = [insp_modal]
			while not queue.is_empty():
				var cur: Node = queue.pop_front()
				if cur is HFlowContainer:
					found_flow = true
					break
				for ch in cur.get_children():
					queue.append(ch)
			assert_true(found_flow, "[%s] ArchetypeDeckInspector uses HFlowContainer for element pills" % lang_code)

		game.shutdown_for_exit()
		await _settle_frames(1)

func test_camp_celestial_icon_and_challenges_dock_signifiers() -> void:
	for lang_code: String in ["zh-Hans", "en"]:
		var game := _create_mounted_game(lang_code)
		await _settle_frames(2)

		# 1. Camp CelestialTimeBadge contains painted CelestialTimeIcon
		game.show_camp()
		await _settle_frames(2)
		var cel_badge: Control = game.root.find_child("CelestialTimeBadge", true, false) as Control
		assert_not_null(cel_badge, "[%s] CelestialTimeBadge exists on Camp" % lang_code)
		var cel_icon: TextureRect = cel_badge.find_child("CelestialTimeIcon", true, false) as TextureRect if cel_badge != null else null
		assert_not_null(cel_icon, "[%s] CelestialTimeIcon exists inside CelestialTimeBadge" % lang_code)
		if cel_icon != null:
			assert_not_null(cel_icon.texture, "[%s] CelestialTimeIcon has valid texture" % lang_code)

		# 2. Challenges 4 section-jump buttons have "▾ " prefix, fit width, and highlight on press
		game.show_challenges()
		await _settle_frames(2)

		var bands: Array[String] = ["daily", "competitive", "endgame", "practice"]
		var dock_btns: Dictionary = {}
		for band_id in bands:
			var btn: Button = game.root.find_child("ChallengeDock_%s" % band_id, true, false) as Button
			assert_not_null(btn, "[%s] ChallengeDock_%s exists" % [lang_code, band_id])
			if btn != null:
				dock_btns[band_id] = btn
				assert_true(btn.text.begins_with("▾ "),
					"[%s] ChallengeDock_%s begins with '▾ ': '%s'" % [lang_code, band_id, btn.text])
				var fs: int = btn.get_theme_font_size("font_size")
				assert_eq(fs, 11, "[%s] ChallengeDock_%s font size is 11pt" % [lang_code, band_id])
				if game.font_cjk != null and btn.size.x > 0.0:
					var tw: float = game.font_cjk.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
					var avail_w: float = btn.size.x - 12.0
					assert_true(tw <= avail_w + 1.0,
						"[%s] ChallengeDock_%s '%s' width (%.2f) <= avail (%.2f) + 1.0" % [lang_code, band_id, btn.text, tw, avail_w])

		# Initial active band is "daily"
		var daily_sb := (dock_btns["daily"] as Button).get_theme_stylebox("normal") as StyleBoxFlat
		var comp_sb := (dock_btns["competitive"] as Button).get_theme_stylebox("normal") as StyleBoxFlat
		assert_not_null(daily_sb, "[%s] daily dock has StyleBoxFlat" % lang_code)
		assert_not_null(comp_sb, "[%s] competitive dock has StyleBoxFlat" % lang_code)
		if daily_sb != null and comp_sb != null:
			assert_eq(daily_sb.border_width_left, 2, "[%s] daily dock starts active with 2px border" % lang_code)
			assert_eq(comp_sb.border_width_left, 1, "[%s] competitive dock starts inactive with 1px border" % lang_code)

		# Pressing "competitive" switches active highlight
		(dock_btns["competitive"] as Button).pressed.emit()
		await _settle_frames(1)
		var daily_after := (dock_btns["daily"] as Button).get_theme_stylebox("normal") as StyleBoxFlat
		var comp_after := (dock_btns["competitive"] as Button).get_theme_stylebox("normal") as StyleBoxFlat
		if daily_after != null and comp_after != null:
			assert_eq(daily_after.border_width_left, 1, "[%s] daily dock deactivates after pressing competitive" % lang_code)
			assert_eq(comp_after.border_width_left, 2, "[%s] competitive dock activates with 2px border on press" % lang_code)

		game.shutdown_for_exit()
		await _settle_frames(1)
