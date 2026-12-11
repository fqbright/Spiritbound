extends RefCounted
class_name CampScreen

# Composition, not inheritance — see MapScreen's header comment (game_map_screen.gd) for
# why. `g` is the live SpiritGame instance; every reference to shared state or another
# screen's function goes through it.
var g: SpiritGame
var _season_pass_tx_in_flight: bool = false

const CARD_FUSION_GOLD_COST := 60
const CARD_FUSION_DUST_COST := 20

func _init(game: SpiritGame) -> void:
	g = game

func show_compendium() -> void:
	g.current_screen_name = "compendium"
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("7fd9c8"), "lantern-marsh-v1.jpg", 0.15)
	g._back_action = show_camp
	var page := g._create_page(6)
	page.add_child(g._header(g.t("ui.compendium_title"), g.t("ui.compendium_sub"), show_camp))
	var totals := g._compendium_totals()
	var pct: int = int(round(float(totals.x) / float(maxi(1, totals.y)) * 100.0))
	page.add_child(_build_compendium_milestones_bar(pct))
	page.add_child(g._tab_bar([
		["cards", g.t("ui.compendium_tab_cards")],
		["gear", g.t("ui.compendium_tab_gear")],
		["runes", g.t("ui.tab_runes")],
		["relics", g.t("ui.relic_title")],
		["bestiary", g.t("ui.compendium_tab_bestiary")],
		["achievements", g.t("ui.compendium_tab_achievements")],
		["chronicle", g.t("ui.compendium_tab_chronicle")],
		["codex", g.t("ui.compendium_tab_codex")],
	], g.compendium_tab, func(id): g.compendium_tab = id; show_compendium()))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	match g.compendium_tab:
		"cards": _build_compendium_cards(list)
		"gear": _build_compendium_equipment(list)
		"runes": _build_compendium_runes(list)
		"relics": _build_compendium_relics(list)
		"bestiary": _build_compendium_bestiary(list)
		"achievements": _build_compendium_achievements(list)
		"codex": _build_compendium_codex(list)
		_: _build_compendium_chronicle(list)

func _build_compendium_milestones_bar(pct: int) -> Control:
	var bar_panel := PanelContainer.new()
	bar_panel.name = "CompendiumMilestonesBar"
	bar_panel.custom_minimum_size = Vector2(0, 56)
	bar_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_panel.add_theme_stylebox_override("panel", g._panel(Color("10221c"), 12, Color("356554")))

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 6)
	bar_panel.add_child(pad)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 3)
	pad.add_child(stack)

	var title_row := HBoxContainer.new()
	title_row.add_child(g._label(g.t("ui.compendium_milestones_title"), 11, g.JADE))
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; title_row.add_child(sp)
	title_row.add_child(g._label("%d%%" % pct, 11, g.GOLD))
	stack.add_child(title_row)

	var btns_row := HBoxContainer.new()
	btns_row.add_theme_constant_override("separation", 6)
	stack.add_child(btns_row)

	var claimed: Array = g.profile.get("compendium_milestones_claimed", [])
	for target in [50, 80, 100]:
		var is_claimed: bool = claimed.has(target)
		var is_ready: bool = pct >= target and not is_claimed
		var is_locked: bool = not is_claimed and not is_ready
		var gold_reward: int = 200 if target == 50 else (500 if target == 80 else 1000)
		var xp_reward: int = 100
		var btn_bg: Color = g.BTN_PRIMARY_LACQUER if is_ready else (g.BTN_ACTIVE_JADE if is_claimed else Color("121d22"))
		var btn := g._button("", func(): _claim_compendium_milestone(target), btn_bg, Vector2(0, 46))
		btn.name = "MilestoneBtn_%d" % target
		btn.disabled = not is_ready
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.set_meta("locked", is_locked)
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = btn.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				var sbf := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
				sbf.content_margin_left = 4
				sbf.content_margin_right = 4
				if is_ready:
					sbf.border_color = g.GOLD
					sbf.set_border_width_all(2 if st_name != "disabled" else 1)
				elif is_claimed:
					sbf.border_color = g.JADE
					sbf.set_border_width_all(1)
				else:
					sbf.border_color = g.BTN_BORDER_SLATE
					sbf.set_border_width_all(1)
				btn.add_theme_stylebox_override(st_name, sbf)

		var holder := CenterContainer.new()
		holder.name = "MilestoneContentHolder"
		holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var content_col := VBoxContainer.new()
		content_col.alignment = BoxContainer.ALIGNMENT_CENTER
		content_col.add_theme_constant_override("separation", 0)
		content_col.custom_minimum_size = Vector2(96.0, 0.0)
		content_col.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var line1 := HBoxContainer.new()
		line1.alignment = BoxContainer.ALIGNMENT_CENTER
		line1.add_theme_constant_override("separation", 3)
		line1.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if is_locked:
			line1.add_child(g._lock_icon(11.0, g.MUTED))
			var l1_lbl := g._label("%d%%" % target, 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
			l1_lbl.name = "MilestoneLine1"
			l1_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			line1.add_child(l1_lbl)
		elif is_claimed:
			var l1_lbl := g._label("✓ %d%%" % target, 11, Color("fff5dc"), HORIZONTAL_ALIGNMENT_CENTER)
			l1_lbl.name = "MilestoneLine1"
			l1_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			line1.add_child(l1_lbl)
		else:
			var l1_lbl := g._label("%s %d%%" % [g.t("ui.quest_claim"), target], 11, Color("fff5dc"), HORIZONTAL_ALIGNMENT_CENTER)
			l1_lbl.name = "MilestoneLine1"
			l1_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			line1.add_child(l1_lbl)
		content_col.add_child(line1)

		var reward_str: String = g.tf("ui.compendium_milestone_reward_fmt", [gold_reward, xp_reward])
		var l2_col: Color = Color("fde68a") if is_ready else (Color("b7f4de") if is_claimed else g.MUTED)
		var l2_lbl := g._label(reward_str, 10, l2_col, HORIZONTAL_ALIGNMENT_CENTER)
		l2_lbl.name = "MilestoneRewardPreview"
		l2_lbl.clip_text = true
		l2_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l2_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content_col.add_child(l2_lbl)

		holder.add_child(content_col)
		btn.add_child(holder)
		btns_row.add_child(btn)

	return bar_panel

func _claim_compendium_milestone(target: int) -> void:
	if not (target in [50, 80, 100]): return
	var totals: Vector2i = g._compendium_totals()
	var pct: int = int(round(100.0 * float(totals.x) / maxf(1.0, float(totals.y))))
	if pct < target: return
	var claimed: Array = g.profile.get("compendium_milestones_claimed", []).duplicate()
	if claimed.has(target): return
	claimed.append(target)
	g.profile.compendium_milestones_claimed = claimed
	var gold_reward: int = 200 if target == 50 else (500 if target == 80 else 1000)
	g.profile.gold += gold_reward
	if target >= 50:
		g._grant_mastery_xp(100)
	SpiritSave.write(g.profile)
	g.play_sfx("chest_open")
	g.play_sfx_delayed("coin", 0.16, 0.04, -1.5)
	g._toast(g.tf("ui.compendium_milestone_toast", target), g.GOLD)
	show_compendium()

# Shared row shell for every Compendium tab: an icon/art badge on the left, a title (or the
# generic "undiscovered" label) and one detail line on the right. Discovered items get their
# real color as the border accent; undiscovered ones fall back to a flat, uninformative gray
# so nothing about a locked entry's rarity or theme leaks through before it's actually found.
func _compendium_row(badge: Control, title: String, detail: String, discovered: bool, accent: Color, locked_label := "") -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 74
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var border: Color = accent if discovered else Color("2a3d42")
	panel.add_theme_stylebox_override("panel", g._panel(Color("13282e") if discovered else Color("0e191d"), 12, border))

	var pad := MarginContainer.new()
	for side in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % side, 10)
	for side in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 6)
	panel.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	pad.add_child(row)

	var holder := CenterContainer.new()
	holder.custom_minimum_size = Vector2(50, 60)
	holder.add_child(badge)
	row.add_child(holder)

	var texts := VBoxContainer.new()
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.add_theme_constant_override("separation", 2)
	row.add_child(texts)
	texts.add_child(g._label(title if discovered else (locked_label if not locked_label.is_empty() else g.t("ui.compendium_locked")), 13, g.TEXT if discovered else g.MUTED))
	if discovered and not detail.is_empty():
		var detail_lbl := g._label(detail, 11, g.JADE, HORIZONTAL_ALIGNMENT_LEFT, true)
		detail_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(detail_lbl)

	return panel

func _compendium_locked_badge() -> Control:
	return g._icon_badge("?", Color("3c5057"), 46, 20)

func _build_compendium_cards(list: VBoxContainer) -> void:
	var totals := g._compendium_totals()
	list.add_child(g._label(g.tf("ui.compendium_progress", [totals.x, totals.y]), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	# Curse cards (decay_blight, void_curse) are enemy-inflicted battle hazards, never something
	# a player collects — showing them here would be a permanently "undiscovered" entry with no
	# way to ever complete it.
	for card in g.content.cards.filter(func(c): return c.get("rarity", "") != "Curse"):
		var discovered := g._card_discovered(card.id)
		var badge: Control = g._card_art_panel(card.id, Vector2(44, 60)) if discovered else _compendium_locked_badge()
		var detail := "%s · %s" % [g.t("kind.%s" % card.get("kind", "Skill")), g._card_description(card)]
		list.add_child(_compendium_row(badge, g.content.text(card.nameKey, g.lang), detail, discovered, g._card_color(card)))

func _build_compendium_equipment(list: VBoxContainer) -> void:
	for item in SpiritContent.EQUIPMENT:
		var discovered := g._equip_discovered(item.id)
		var badge: Control = g._equip_icon_badge(item, g.GOLD, 46) if discovered else _compendium_locked_badge()
		list.add_child(_compendium_row(badge, g._equip_name(item), g._equip_detail(item), discovered, g.GOLD))

func _build_compendium_runes(list: VBoxContainer) -> void:
	for rune in SpiritContent.RUNES:
		var discovered := g._rune_discovered(rune.id)
		var badge: Control = g._rune_icon_badge(rune, Color(rune.color), 46) if discovered else _compendium_locked_badge()
		list.add_child(_compendium_row(badge, g._rune_name(rune), g._rune_detail(rune), discovered, Color(rune.color)))

func _build_compendium_relics(list: VBoxContainer) -> void:
	for relic in SpiritContent.RELICS:
		var discovered := g._relic_discovered(relic.id)
		var badge: Control = g._relic_icon_badge(relic, Color(relic.color), 46) if discovered else _compendium_locked_badge()
		list.add_child(_compendium_row(badge, g._relic_name(relic), g._relic_detail(relic), discovered, Color(relic.color)))
	list.add_child(g._spacer(8))
	list.add_child(g._label(g.t("ui.relic_resonance_codex"), 13, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	for res in SpiritContent.RELIC_RESONANCES:
		var res_color := Color(res.color)
		var badge: Panel = g._relic_resonance_badge(res, res_color, 46)
		var req_names: Array[String] = []
		var all_discovered := true
		for req_id in res.relics:
			var r := g.content.relic(req_id)
			var r_name: String = g._relic_name(r) if not r.is_empty() else req_id
			var is_disc := g._relic_discovered(req_id)
			if not is_disc: all_discovered = false
			req_names.append(r_name if is_disc else "???")
		var req_str: String = " · ".join(req_names)
		var desc: String = g._relic_resonance_detail(res) + "\n" + (g.tf("ui.relic_resonance_req", req_str))
		list.add_child(_compendium_row(badge, g._relic_resonance_name(res), desc, all_discovered, res_color))

func _build_compendium_bestiary(list: VBoxContainer) -> void:
	var total_count: int = SpiritContent.ENEMIES.size()
	var disc_count := 0
	for enemy in SpiritContent.ENEMIES:
		if g._bestiary_discovered(str(enemy.name)): disc_count += 1
	list.add_child(g._label(g.tf("ui.compendium_progress", [disc_count, total_count]), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	var realm_names := {
		1: {"zh": "第一域 · 灵木与熔炉", "en": "Realm 1: Mistwood & Ancient Forge"},
		2: {"zh": "第二域 · 幽泽与沉沦古都", "en": "Realm 2: Nether Marsh & Sunken Dynasty"},
		3: {"zh": "第三域 · 云海与苍穹神域", "en": "Realm 3: Cloudsea Heights & Storm Domain"},
		4: {"zh": "第四域 · 虚空深渊与归墟裂痕", "en": "Realm 4: Void Rift & Oblivion Trench"},
		5: {"zh": "第五域 · 创世烘炉与万象终焉", "en": "Realm 5: Genesis Hearth & Primordial Origin"}
	}
	var current_realm := 0
	for enemy in SpiritContent.ENEMIES:
		var r: int = int(enemy.get("realm", 1))
		if r != current_realm:
			current_realm = r
			var r_info: Dictionary = realm_names.get(r, {})
			var r_title: String = str(r_info.get("en" if g.lang == "en" else "zh", "Realm %d" % r))
			var r_hdr := MarginContainer.new()
			r_hdr.add_theme_constant_override("margin_top", 10)
			r_hdr.add_theme_constant_override("margin_bottom", 2)
			var r_lbl := g._label(r_title, 11, g.GOLD)
			r_hdr.add_child(r_lbl)
			list.add_child(r_hdr)

		var discovered := g._bestiary_discovered(str(enemy.name))
		var tier: int = int(enemy.get("tier", 1))
		var tier_prefix := ""
		match tier:
			1: tier_prefix = "[凡灵] " if g.lang != "en" else "[Minion] "
			2: tier_prefix = "[精锐] " if g.lang != "en" else "[Elite] "
			3: tier_prefix = "[霸主] " if g.lang != "en" else "[Boss] "
			4: tier_prefix = "[天灾] " if g.lang != "en" else "[Cataclysm] "
		var name_str: String = tier_prefix + (str(enemy.name_en) if g.lang == "en" else str(enemy.name))
		var badge: Control
		if discovered:
			var tex := TextureRect.new()
			tex.texture = g._get_character_texture(g._art_key_for_enemy(enemy))
			tex.custom_minimum_size = Vector2(46, 46)
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			badge = tex
		else:
			badge = _compendium_locked_badge()
		list.add_child(_compendium_row(badge, name_str, g.content.enemy_lore(enemy, g.lang), discovered, Color(enemy.get("tint", "83e4c1"))))

# Unlocked in lockstep with the map's own chapter-lock rule (chapter * 5 <= profile.unlocked,
# same check game_map_screen.gd's _add_map_chapter uses) rather than a separate discovery
# flag, so a fresh save's Chronicle tab fills in exactly as fast as the player actually travels
# — no migration needed for existing saves either, since it reads progress already there.
func _career_stat_panel(border: Color, title: String, title_color: Color, rows: Array[String]) -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", g._panel(Color("10221c"), 12, border))
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 12)
	panel.add_child(pad)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	pad.add_child(stack)
	stack.add_child(g._label(title, 14, title_color))
	for row in rows: stack.add_child(g._label(row, 11, g.TEXT))
	return panel

# Career Codex (旅者典籍 / Phase 6): lifetime playstyle stats independent of any single run.
# Deliberately reads victories/damage/gold straight from lifetime_stats and the highest Abyss
# floor from profile.abyss_record rather than duplicating them into career_stats — see
# _record_battle_result()'s own comment in game.gd for why. Everything here only ever
# grows; there's no reset path, matching the "lifetime" framing.
func _build_compendium_career(list: VBoxContainer) -> void:
	var cs: Dictionary = g.profile.get("career_stats", {})
	var lifetime: Dictionary = g.profile.get("lifetime_stats", {})
	var victories: int = int(lifetime.get("win_battles", 0))
	var defeats: int = int(cs.get("defeats", 0))
	var total_runs: int = victories + defeats
	var win_rate: int = int(round(100.0 * float(victories) / float(maxi(1, total_runs)))) if total_runs > 0 else 0

	list.add_child(_career_stat_panel(g.JADE, g.t("ui.career_overview_title"), g.GOLD, [
		g.tf("ui.career_total_battles_fmt", total_runs),
		g.tf("ui.career_win_rate_fmt", win_rate),
		g.tf("ui.career_longest_streak_fmt", int(cs.get("longest_win_streak", 0))),
		g.tf("ui.career_abyss_floor_fmt", int(g.profile.get("abyss_record", 0))),
	]))

	var style_rows: Array[String] = [
		g.tf("ui.career_total_damage_fmt", int(lifetime.get("deal_damage", 0))),
		g.tf("ui.career_cards_played_fmt", int(cs.get("total_cards_played", 0))),
		g.tf("ui.career_shield_gained_fmt", int(cs.get("total_shield_gained", 0))),
	]
	var raw_fav_hero: Variant = cs.get("favorite_hero", "")
	if raw_fav_hero is Dictionary:
		var fav_hero: Dictionary = raw_fav_hero as Dictionary
		if not fav_hero.is_empty():
			var best_hero_id := ""
			var best_hero_wins := -1
			for hero_id in fav_hero:
				if int(fav_hero[hero_id]) > best_hero_wins:
					best_hero_wins = int(fav_hero[hero_id])
					best_hero_id = str(hero_id)
			style_rows.append(g.tf("ui.career_favorite_hero_fmt", [g.content.hero_name(g.content.hero_class(best_hero_id), g.lang), best_hero_wins]))
	elif raw_fav_hero is String and not str(raw_fav_hero).is_empty():
		style_rows.append(g.tf("ui.career_favorite_hero_fmt", [g.content.hero_name(g.content.hero_class(str(raw_fav_hero)), g.lang), victories]))
	var fav_cards: Dictionary = cs.get("favorite_cards", {})
	if not fav_cards.is_empty():
		var best_card_id := ""
		var best_card_count := -1
		for card_id in fav_cards:
			if int(fav_cards[card_id]) > best_card_count:
				best_card_count = int(fav_cards[card_id])
				best_card_id = str(card_id)
		var best_card: Dictionary = g.content.card(best_card_id)
		if not best_card.is_empty():
			style_rows.append(g.tf("ui.career_favorite_card_fmt", [g.content.text(best_card.nameKey, g.lang), best_card_count]))
	list.add_child(_career_stat_panel(Color("6a8fbd"), g.t("ui.career_style_title"), Color("8fb8ff"), style_rows))

	var hof_panel := PanelContainer.new()
	hof_panel.name = "CareerHallOfFame"
	hof_panel.add_theme_stylebox_override("panel", g._panel(Color("10221c"), 12, g.GOLD))
	var hof_pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]: hof_pad.add_theme_constant_override("margin_%s" % side, 12)
	hof_panel.add_child(hof_pad)
	var hof_stack := VBoxContainer.new()
	hof_stack.add_theme_constant_override("separation", 6)
	hof_pad.add_child(hof_stack)
	hof_stack.add_child(g._label(g.t("ui.career_hof_title"), 14, g.GOLD))
	var hof: Array = cs.get("hall_of_fame", [])
	if hof.is_empty():
		hof_stack.add_child(g._label(g.t("ui.career_hof_empty"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	else:
		for entry in hof:
			if not (entry is Dictionary): continue
			var hero_id: String = str(entry.get("hero_class", entry.get("hero", "")))
			var hero_display: String = g.content.hero_name(g.content.hero_class(hero_id), g.lang)
			var raw_relics: Variant = entry.get("relics", [])
			var relic_count: int = (raw_relics as Array).size() if raw_relics is Array else 0
			var mode_str: String = str(entry.get("mode", "campaign"))
			var turns_num: int = int(entry.get("turns", 0))
			var row_text: String = ""
			if mode_str == "campaign":
				var ch_num: int = int(entry.get("chapter", 0))
				if ch_num <= 0:
					ch_num = (maxi(0, int(entry.get("stage", 0))) / 5) + 1
				row_text = g.tf("ui.career_hof_entry_fmt", [ch_num, hero_display, turns_num, relic_count])
			else:
				var mode_label: String = _format_hof_mode_label(mode_str, int(entry.get("stage", 1)))
				row_text = g.tf("ui.career_hof_mode_entry_fmt", [mode_label, hero_display, turns_num, relic_count])
			hof_stack.add_child(g._label(row_text, 10, g.JADE, HORIZONTAL_ALIGNMENT_LEFT, true))
	list.add_child(hof_panel)

func _format_hof_mode_label(mode_str: String, stage_idx: int) -> String:
	match mode_str:
		"abyss":
			return g.tf("ui.abyss_stage_label_fmt", stage_idx)
		"boss_rush":
			return g.tf("ui.boss_rush_stage_label_fmt", stage_idx)
		"trial":
			return g.t("tutorial.daily_trial.title")
		"challenge":
			return g.t("ui.weekly_challenge_title")
		_:
			return g.content.stage_name(stage_idx, g.lang) if (stage_idx >= 0 and stage_idx < g.content.encounters.size()) else g.tf("ui.stage_num_fmt", stage_idx + 1)

func _build_compendium_chronicle(list: VBoxContainer) -> void:
	var chapter_count: int = SpiritContent.CHAPTER_NAMES_ZH.size()
	var unlocked_n: int = clampi(int(g.profile.unlocked) / 5 + 1, 0, chapter_count)
	list.add_child(g._label(g.tf("ui.compendium_progress", [unlocked_n, chapter_count]), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	for chapter in range(chapter_count):
		var discovered: bool = chapter * 5 <= int(g.profile.unlocked)
		var badge: Control
		if discovered:
			var tex := TextureRect.new()
			tex.texture = g._get_chapter_map_texture(chapter)
			tex.custom_minimum_size = Vector2(46, 60)
			tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			tex.clip_contents = true
			badge = tex
		else:
			badge = _compendium_locked_badge()
		var title: String = "%d · %s" % [chapter + 1, g.content.chapter_name(chapter, g.lang)]
		list.add_child(_compendium_row(badge, title, g.content.chapter_lore(chapter, g.lang), discovered, g.JADE, g.t("ui.chronicle_locked")))

func _ach_reward_jade(tier: String) -> int:
	match tier:
		"bronze": return 10
		"silver": return 25
		"gold": return 50
		"platinum": return 100
		_: return 10

func _claim_single_achievement(id: String, _reward_jade: int = 0) -> void:
	if not g.profile.get("achievements_unlocked") is Dictionary: g.profile.achievements_unlocked = {}
	if not g.profile.get("achievements_claimed") is Dictionary: g.profile.achievements_claimed = {}
	if not bool(g.profile.achievements_unlocked.get(id, false)): return
	if bool(g.profile.achievements_claimed.get(id, false)): return
	var ach: Dictionary = {}
	for entry in SpiritContent.ACHIEVEMENTS:
		if str(entry.id) == id:
			ach = entry
			break
	if ach.is_empty(): return
	var canonical_jade: int = _ach_reward_jade(str(ach.get("tier", "bronze")))
	g.profile.achievements_claimed[id] = true
	g.profile.spirit_jade = int(g.profile.get("spirit_jade", 0)) + canonical_jade
	SpiritSave.write(g.profile)
	g.play_sfx("coin")
	g._haptic("tap")
	g._toast(g.tf("ui.achievement_claimed_toast", canonical_jade), g.GOLD)
	g.compendium_tab = "achievements"
	show_compendium()

func _claim_all_achievements() -> void:
	if not g.profile.get("achievements_claimed") is Dictionary: g.profile.achievements_claimed = {}
	var total_jade := 0
	for ach in SpiritContent.ACHIEVEMENTS:
		var a_id: String = str(ach.id)
		if bool(g.profile.achievements_unlocked.get(a_id, false)) and not bool(g.profile.achievements_claimed.get(a_id, false)):
			g.profile.achievements_claimed[a_id] = true
			total_jade += _ach_reward_jade(str(ach.get("tier", "bronze")))
	if total_jade > 0:
		g.profile.spirit_jade = int(g.profile.get("spirit_jade", 0)) + total_jade
		SpiritSave.write(g.profile)
		g.play_sfx("coin")
		g._haptic("heavy")
		g._toast(g.tf("ui.achievement_claimed_toast", total_jade), g.GOLD)
	g.compendium_tab = "achievements"
	show_compendium()

func _build_compendium_achievements(list: VBoxContainer) -> void:
	if not g.profile.get("achievements_unlocked") is Dictionary: g.profile.achievements_unlocked = {}
	if not g.profile.get("achievements_claimed") is Dictionary: g.profile.achievements_claimed = {}
	var unlocked_n := 0
	var unclaimed_count := 0
	var total_unclaimed_jade := 0
	for ach in SpiritContent.ACHIEVEMENTS:
		var a_id: String = str(ach.id)
		if bool(g.profile.achievements_unlocked.get(a_id, false)):
			unlocked_n += 1
			if not bool(g.profile.achievements_claimed.get(a_id, false)):
				unclaimed_count += 1
				total_unclaimed_jade += _ach_reward_jade(str(ach.get("tier", "bronze")))

	var top_row := HBoxContainer.new()
	top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	top_row.add_theme_constant_override("separation", 12)
	top_row.add_child(g._label(g.tf("ui.compendium_progress", [unlocked_n, SpiritContent.ACHIEVEMENTS.size()]), 11, g.MUTED))
	if unclaimed_count > 0:
		var claim_all_btn := g._button("", func():
			_claim_all_achievements()
		, g.GOLD, Vector2(156, 44), "")
		claim_all_btn.name = "ClaimAllAchievementsBtn"
		for st in ["normal", "hover", "pressed", "disabled"]:
			var ca_st := g._button_style(g.GOLD, 10, g.GOLD if st == "normal" else Color.TRANSPARENT, st)
			ca_st.content_margin_left = 8
			ca_st.content_margin_right = 8
			claim_all_btn.add_theme_stylebox_override(st, ca_st)
		var ca_center := CenterContainer.new()
		ca_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ca_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ca_row := HBoxContainer.new()
		ca_row.alignment = BoxContainer.ALIGNMENT_CENTER
		ca_row.add_theme_constant_override("separation", 4)
		ca_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ca_ink := g._ink_for(g.GOLD)
		var ca_lbl := g._label(g.t("ui.claim_all_achievements"), 11, ca_ink)
		ca_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ca_row.add_child(ca_lbl)
		ca_row.add_child(g._currency_icon("jade", 14))
		var ca_amt := g._label("+%d" % total_unclaimed_jade, 11, ca_ink)
		ca_amt.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ca_row.add_child(ca_amt)
		ca_center.add_child(ca_row)
		claim_all_btn.add_child(ca_center)
		top_row.add_child(claim_all_btn)
	list.add_child(top_row)

	for ach in SpiritContent.ACHIEVEMENTS:
		var id: String = str(ach.id)
		var unlocked: bool = bool(g.profile.achievements_unlocked.get(id, false))
		var claimed: bool = bool(g.profile.achievements_claimed.get(id, false))
		var reward_jade: int = _ach_reward_jade(str(ach.get("tier", "bronze")))
		var progress: int = mini(int(ach.target), g._achievement_progress(ach))
		var accent: Color = g.GOLD if unlocked else Color("2a3d42")

		var panel := Panel.new()
		panel.custom_minimum_size.y = 104
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.add_theme_stylebox_override("panel", g._panel(Color("13282e") if unlocked else Color("0e191d"), 12, accent))
		list.add_child(panel)

		var pad := MarginContainer.new()
		pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % side, 12)
		panel.add_child(pad)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		pad.add_child(row)

		var badge_holder := CenterContainer.new()
		badge_holder.custom_minimum_size = Vector2(44, 44)
		var badge_tex := TextureRect.new()
		badge_tex.texture = load("res://assets/icons/badge_%s.png" % str(ach.get("tier", "bronze")))
		badge_tex.custom_minimum_size = Vector2(40, 40)
		badge_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		badge_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not unlocked: badge_tex.modulate = Color(0.5, 0.5, 0.5, 0.5)
		badge_holder.add_child(badge_tex)
		row.add_child(badge_holder)

		var texts := VBoxContainer.new()
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_theme_constant_override("separation", 4)
		row.add_child(texts)

		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 8)
		texts.add_child(title_row)
		title_row.add_child(g._label(g.content.ui(ach.nameKey, g.lang), 13, g.TEXT if unlocked else g.MUTED))
		var spacer := Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_row.add_child(spacer)
		if unlocked:
			if not claimed:
				var captured_id: String = id
				var captured_jade: int = reward_jade
				var claim_btn := g._button("", func():
					_claim_single_achievement(captured_id, captured_jade)
				, g.GOLD, Vector2(104, 44), "")
				claim_btn.name = "ClaimAchBtn_%s" % captured_id
				for st in ["normal", "hover", "pressed", "disabled"]:
					var cb_st := g._button_style(g.GOLD, 10, g.GOLD if st == "normal" else Color.TRANSPARENT, st)
					cb_st.content_margin_left = 6
					cb_st.content_margin_right = 6
					claim_btn.add_theme_stylebox_override(st, cb_st)
				var cb_center := CenterContainer.new()
				cb_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				cb_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var cb_row := HBoxContainer.new()
				cb_row.alignment = BoxContainer.ALIGNMENT_CENTER
				cb_row.add_theme_constant_override("separation", 3)
				cb_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
				var cb_ink := g._ink_for(g.GOLD)
				var cb_lbl := g._label(g.t("ui.claim_achievement"), 11, cb_ink)
				cb_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
				cb_row.add_child(cb_lbl)
				cb_row.add_child(g._currency_icon("jade", 14))
				var cb_amt := g._label("+%d" % captured_jade, 11, cb_ink)
				cb_amt.mouse_filter = Control.MOUSE_FILTER_IGNORE
				cb_row.add_child(cb_amt)
				cb_center.add_child(cb_row)
				claim_btn.add_child(cb_center)
				title_row.add_child(claim_btn)
			else:
				title_row.add_child(g._label("✓ %s" % g.t("ui.claimed"), 11, g.JADE))
		else:
			var locked_rew_row := HBoxContainer.new()
			locked_rew_row.add_theme_constant_override("separation", 3)
			locked_rew_row.alignment = BoxContainer.ALIGNMENT_CENTER
			locked_rew_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var locked_rew_lbl := g._label("+%d" % reward_jade, 11, g.MUTED)
			locked_rew_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			locked_rew_row.add_child(locked_rew_lbl)
			locked_rew_row.add_child(g._currency_icon("jade", 13))
			title_row.add_child(locked_rew_row)

		texts.add_child(g._label(g.content.ui(ach.descKey, g.lang), 11, g.JADE if unlocked else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
		if not unlocked:
			var bar := g._stat_bar(120.0, 16.0, progress, int(ach.target), g.GOLD, "%d / %d" % [progress, int(ach.target)], 10)
			bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			texts.add_child(bar)

func _fmt_codex_num(n: int) -> String:
	var s: String = str(n)
	var res: String = ""
	var count: int = 0
	for i in range(s.length() - 1, -1, -1):
		res = s[i] + res
		count += 1
		if count % 3 == 0 and i > 0:
			res = "," + res
	return res

func _build_compendium_codex(list: VBoxContainer) -> void:
	var cs: Dictionary = g.profile.get("career_stats", {})
	var total_battles: int = int(cs.get("total_battles", 0))
	var victories: int = int(cs.get("victories", 0))
	var defeats: int = int(cs.get("defeats", 0))
	var win_rate: int = int(round(float(victories * 100) / float(maxi(1, total_battles)))) if total_battles > 0 else 0
	var longest_streak: int = int(cs.get("longest_win_streak", 0))
	var current_streak: int = int(cs.get("current_win_streak", 0))
	var total_dmg: int = int(cs.get("total_damage_dealt", 0))
	var total_shd: int = int(cs.get("total_shield_gained", 0))
	var total_cards: int = int(cs.get("total_cards_played", 0))
	var elites: int = int(cs.get("elites_slain", 0))
	var bosses: int = int(cs.get("bosses_slain", 0))

	# Section 1: Overview
	list.add_child(g._label(g.t("ui.codex_overview"), 13, g.JADE))
	var ov_panel := PanelContainer.new()
	ov_panel.name = "CodexOverviewPanel"
	ov_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ov_panel.add_theme_stylebox_override("panel", g._panel(Color("10242b"), 12, Color("1f404d")))
	list.add_child(ov_panel)

	var ov_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: ov_pad.add_theme_constant_override("margin_%s" % s, 10)
	ov_panel.add_child(ov_pad)

	var ov_grid := GridContainer.new()
	ov_grid.columns = 3
	ov_grid.add_theme_constant_override("h_separation", 8)
	ov_grid.add_theme_constant_override("v_separation", 10)
	ov_pad.add_child(ov_grid)

	var metrics: Array = [
		[g.t("ui.codex_total_battles"), str(total_battles), g.TEXT],
		[g.t("ui.codex_victories"), str(victories), g.JADE],
		[g.t("ui.codex_defeats"), str(defeats), Color("e06c75") if defeats > 0 else g.MUTED],
		[g.t("ui.codex_win_rate"), "%d%%" % win_rate, g.GOLD],
		[g.t("ui.codex_best_streak"), str(longest_streak), g.GOLD],
		[g.t("ui.codex_current_streak"), str(current_streak), g.JADE if current_streak > 0 else g.MUTED],
	]
	for m in metrics:
		var m_box := VBoxContainer.new()
		m_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m_box.alignment = BoxContainer.ALIGNMENT_CENTER
		m_box.add_theme_constant_override("separation", 2)
		m_box.add_child(g._label(str(m[0]), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		m_box.add_child(g._label(str(m[1]), 16, m[2] as Color, HORIZONTAL_ALIGNMENT_CENTER))
		ov_grid.add_child(m_box)

	# Section 2: Combat Mastery
	list.add_child(g._label(g.t("ui.codex_mastery"), 13, g.JADE))
	var m_panel := PanelContainer.new()
	m_panel.name = "CodexMasteryPanel"
	m_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_panel.add_theme_stylebox_override("panel", g._panel(Color("10242b"), 12, Color("1f404d")))
	list.add_child(m_panel)

	var m_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: m_pad.add_theme_constant_override("margin_%s" % s, 10)
	m_panel.add_child(m_pad)

	var m_vbox := VBoxContainer.new()
	m_vbox.add_theme_constant_override("separation", 8)
	m_pad.add_child(m_vbox)

	var m_stats_row := HBoxContainer.new()
	m_stats_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_vbox.add_child(m_stats_row)

	var mastery_items: Array = [
		[g.t("ui.codex_total_damage"), _fmt_codex_num(total_dmg), Color("ff8755")],
		[g.t("ui.codex_total_shield"), _fmt_codex_num(total_shd), Color("61afef")],
		[g.t("ui.codex_cards_played"), _fmt_codex_num(total_cards), g.TEXT],
	]
	for mi in mastery_items:
		var mi_box := VBoxContainer.new()
		mi_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mi_box.alignment = BoxContainer.ALIGNMENT_CENTER
		mi_box.add_theme_constant_override("separation", 2)
		mi_box.add_child(g._label(str(mi[0]), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		mi_box.add_child(g._label(str(mi[1]), 14, mi[2] as Color, HORIZONTAL_ALIGNMENT_CENTER))
		m_stats_row.add_child(mi_box)

	var sep_line := ColorRect.new()
	sep_line.custom_minimum_size = Vector2(0, 1)
	sep_line.color = Color("1a3840")
	m_vbox.add_child(sep_line)

	var bosses_row := HBoxContainer.new()
	bosses_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m_vbox.add_child(bosses_row)

	var slay_items: Array = [
		[g.t("ui.codex_elites_slain"), str(elites), g.GOLD],
		[g.t("ui.codex_bosses_slain"), str(bosses), Color("e5c07b")],
	]
	for si in slay_items:
		var si_box := VBoxContainer.new()
		si_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		si_box.alignment = BoxContainer.ALIGNMENT_CENTER
		si_box.add_theme_constant_override("separation", 2)
		si_box.add_child(g._label(str(si[0]), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		si_box.add_child(g._label(str(si[1]), 14, si[2] as Color, HORIZONTAL_ALIGNMENT_CENTER))
		bosses_row.add_child(si_box)

	# Signature Hero & Signature Card row
	var sig_row := HBoxContainer.new()
	sig_row.add_theme_constant_override("separation", 10)
	m_vbox.add_child(sig_row)

	# Find signature hero
	var hero_id: String = str(cs.get("favorite_hero", g.profile.get("hero_class", "fox_spirit")))
	var hero_data: Dictionary = {}
	for hc in g.content.HERO_CLASSES:
		if hc.id == hero_id:
			hero_data = hc
			break
	var hero_name: String = g.content.hero_name(hero_data, g.lang) if not hero_data.is_empty() else hero_id

	var hero_box := PanelContainer.new()
	hero_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_box.add_theme_stylebox_override("panel", g._panel(Color("0e1d22"), 8, Color("1b3a42")))
	sig_row.add_child(hero_box)
	var hb_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: hb_pad.add_theme_constant_override("margin_%s" % s, 6)
	hero_box.add_child(hb_pad)
	var hb_row := HBoxContainer.new()
	hb_row.add_theme_constant_override("separation", 8)
	hb_pad.add_child(hb_row)

	var h_spr := TextureRect.new()
	if not hero_data.is_empty():
		h_spr.texture = g._get_character_texture(str(hero_data.sprite))
	h_spr.custom_minimum_size = Vector2(36, 36)
	h_spr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	h_spr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hb_row.add_child(h_spr)

	var h_txts := VBoxContainer.new()
	h_txts.alignment = BoxContainer.ALIGNMENT_CENTER
	h_txts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fav_hero_lbl := g._label(g.t("ui.codex_fav_hero"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	fav_hero_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h_txts.add_child(fav_hero_lbl)
	h_txts.add_child(g._label(hero_name, 11, g.GOLD))
	hb_row.add_child(h_txts)

	# Find signature card
	var fav_cards: Dictionary = cs.get("favorite_cards", {})
	var top_cid: String = ""
	var top_count: int = 0
	for cid in fav_cards:
		var cnt: int = int(fav_cards[cid])
		if cnt > top_count:
			top_count = cnt
			top_cid = str(cid)
	var top_card: Dictionary = g.content.card(top_cid) if not top_cid.is_empty() else {}
	var card_name_str: String = g.content.text(str(top_card.get("nameKey", "")), g.lang) if not top_card.is_empty() else (top_cid if not top_cid.is_empty() else g.t("ui.loadout_empty"))

	var card_box := PanelContainer.new()
	card_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_box.add_theme_stylebox_override("panel", g._panel(Color("0e1d22"), 8, Color("1b3a42")))
	sig_row.add_child(card_box)
	var cb_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: cb_pad.add_theme_constant_override("margin_%s" % s, 6)
	card_box.add_child(cb_pad)
	var cb_row := HBoxContainer.new()
	cb_row.add_theme_constant_override("separation", 8)
	cb_pad.add_child(cb_row)

	if not top_card.is_empty():
		var fav_art_panel := Panel.new()
		fav_art_panel.name = "CodexFavCardArt"
		fav_art_panel.custom_minimum_size = Vector2(36, 44)
		fav_art_panel.size = Vector2(36, 44)
		fav_art_panel.clip_contents = true
		fav_art_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fav_rarity: String = str(top_card.get("rarity", "Common"))
		var fav_border: Color = g.GOLD if fav_rarity == "Rare" else (Color("67e8f9") if fav_rarity == "Uncommon" else g._card_color(top_card))
		var fav_style := g._panel(Color("0b181e"), 6, fav_border)
		fav_style.set_border_width_all(2)
		fav_art_panel.add_theme_stylebox_override("panel", fav_style)
		var fav_tex := TextureRect.new()
		fav_tex.name = "CodexFavCardTexture"
		fav_tex.texture = g._get_card_texture(top_cid)
		fav_tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		fav_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		fav_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		fav_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fav_art_panel.add_child(fav_tex)
		cb_row.add_child(fav_art_panel)
	else:
		var c_badge: Control = g._icon_badge("—", Color("3c5057"), 36, 16)
		cb_row.add_child(c_badge)

	var c_txts := VBoxContainer.new()
	c_txts.alignment = BoxContainer.ALIGNMENT_CENTER
	c_txts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fav_card_lbl := g._label(g.t("ui.codex_fav_card"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	fav_card_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c_txts.add_child(fav_card_lbl)
	var c_label_str: String = ("%s (%d)" % [card_name_str, top_count]) if top_count > 0 else card_name_str
	c_txts.add_child(g._label(c_label_str, 11, g.JADE if not top_card.is_empty() else g.MUTED))
	cb_row.add_child(c_txts)

	# Section 3: Hall of Fame
	list.add_child(g._label(g.t("ui.codex_hall_of_fame"), 13, g.JADE))
	var hof: Array = cs.get("hall_of_fame", [])
	if hof.is_empty():
		var empty_panel := PanelContainer.new()
		empty_panel.name = "CodexHofEmpty"
		empty_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_panel.add_theme_stylebox_override("panel", g._panel(Color("0e191d"), 10, Color("162e35")))
		var ep_pad := MarginContainer.new()
		for s in ["left", "right", "top", "bottom"]: ep_pad.add_theme_constant_override("margin_%s" % s, 16)
		empty_panel.add_child(ep_pad)
		ep_pad.add_child(g._label(g.t("ui.codex_no_records"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))
		list.add_child(empty_panel)
	else:
		for rec in hof:
			var r_panel := PanelContainer.new()
			r_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r_panel.add_theme_stylebox_override("panel", g._panel(Color("10242b"), 10, g.GOLD))
			list.add_child(r_panel)

			var r_pad := MarginContainer.new()
			for s in ["left", "right", "top", "bottom"]: r_pad.add_theme_constant_override("margin_%s" % s, 10)
			r_panel.add_child(r_pad)

			var r_vbox := VBoxContainer.new()
			r_vbox.add_theme_constant_override("separation", 6)
			r_pad.add_child(r_vbox)

			var r_head := HBoxContainer.new()
			r_vbox.add_child(r_head)

			var stage_idx: int = int(rec.get("stage", 0))
			var mode_str: String = str(rec.get("mode", "campaign"))
			var st_name: String = _format_hof_mode_label(mode_str, stage_idx)
			var r_title_row := HBoxContainer.new()
			r_title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r_title_row.add_theme_constant_override("separation", 5)
			r_title_row.add_child(g._inline_icon("res://assets/icons/crown.png", 14.0))
			var r_title := g._label(st_name, 12, g.GOLD)
			r_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r_title_row.add_child(r_title)
			r_head.add_child(r_title_row)

			var rec_hero_id: String = str(rec.get("hero", rec.get("hero_class", "fox_spirit")))
			var rec_hero_data: Dictionary = {}
			for hc in g.content.HERO_CLASSES:
				if hc.id == rec_hero_id: rec_hero_data = hc; break
			var rec_hero_name: String = g.content.hero_name(rec_hero_data, g.lang) if not rec_hero_data.is_empty() else rec_hero_id
			r_head.add_child(g._label(rec_hero_name, 11, g.JADE))

			var r_detail := HBoxContainer.new()
			r_detail.add_theme_constant_override("separation", 12)
			r_vbox.add_child(r_detail)

			var turns_lbl := g._label(g.tf("ui.codex_hof_turns_fmt", int(rec.get("turns", 1))), 10, g.MUTED)
			r_detail.add_child(turns_lbl)

			var hp_lbl := g._label(g.tf("ui.codex_hof_hp_fmt", int(rec.get("hp_left", 60))), 10, Color("e06c75"))
			r_detail.add_child(hp_lbl)

			var deck_arr: Array = rec.get("deck", [])
			var deck_lbl := g._label(g.tf("ui.codex_hof_deck_fmt", deck_arr.size()), 10, g.TEXT)
			r_detail.add_child(deck_lbl)


func _equip(item: Dictionary) -> void:
	if g.profile.equipment_slots.get(item.slot,"") == item.id: g.profile.equipment_slots.erase(item.slot)
	else: g.profile.equipment_slots[item.slot] = item.id
	g.play_sfx("equip", 0.04, -2.0)
	SpiritSave.write(g.profile); g.show_loadout()

func _socket(card_id: String) -> void:
	if g.selected_rune.is_empty():
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.t("ui.loadout_select_first"))
		return
	var available: int = int(g.profile.rune_inventory.get(g.selected_rune,0)) - g.profile.card_runes.values().count(g.selected_rune)
	if available <= 0:
		g.play_sfx("error", 0.04, -4.0)
		return
	g.profile.card_runes[card_id] = g.selected_rune
	g.play_sfx("equip", 0.04, -2.0)
	SpiritSave.write(g.profile); g.selected_rune=""; g.show_loadout()

func _format_countdown(target_unix: int) -> String:
	var remaining: int = maxi(0, target_unix - g._now_unix())
	var hours := remaining / 3600
	if hours >= 24:
		var days := hours / 24
		return g.tf("ui.countdown_days_fmt", days)
	var minutes := (remaining % 3600) / 60
	return g.tf("ui.countdown_hours_mins_fmt", [hours, minutes])

func _quest_section(title: String, list_name: String, reset_at: int) -> Control:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 8)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	section.add_child(head)
	head.add_child(g._label(title, 14, g.JADE))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	head.add_child(g._label(g.tf("ui.quests_daily_reset", _format_countdown(reset_at)), 10, g.MUTED))

	var quests: Array = g.profile.get(list_name, [])
	for entry in quests:
		var quest := g.content.quest_by_id(str(entry.get("id", "")))
		if quest.is_empty(): continue
		var progress := int(entry.get("progress", 0))
		var target := int(entry.get("target", 1))
		var claimed := bool(entry.get("claimed", false))
		var done := progress >= target

		var row := Panel.new()
		row.custom_minimum_size.y = 60
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_stylebox_override("panel", g._panel(Color("12262b"), 12, g.JADE if done and not claimed else Color("28393e")))
		section.add_child(row)

		var pad := MarginContainer.new()
		pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % side, 10)
		row.add_child(pad)

		var hrow := HBoxContainer.new()
		hrow.add_theme_constant_override("separation", 10)
		pad.add_child(hrow)

		var texts := VBoxContainer.new()
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_theme_constant_override("separation", 3)
		hrow.add_child(texts)
		texts.add_child(g._label(g.content.quest_name(quest, g.lang), 12, g.TEXT))
		# g._stat_bar sizes itself fixed-width (like the health bars it was built for); give it
		# a sane floor and let size_flags stretch it across the row, or it renders at 0 width.
		var bar := g._stat_bar(120.0, 16.0, progress, target, g.JADE if done else g.GOLD, "%d / %d" % [progress, target], 10)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(bar)

		var action := VBoxContainer.new()
		action.alignment = BoxContainer.ALIGNMENT_CENTER
		hrow.add_child(action)
		if claimed:
			action.add_child(g._label(g.t("ui.quest_claimed"), 10, g.MUTED))
		else:
			var claim_btn := g._button(g.t("ui.quest_claim") if done else g.tf("ui.quest_reward_fmt", int(quest.reward)), func(): g._claim_quest(list_name, quest.id), g.BTN_PRIMARY_LACQUER if done else Color("1a2f36"), Vector2(72, 44))
			claim_btn.disabled = not done
			action.add_child(claim_btn)
	return section

func _account_panel() -> Control:
	var account: Dictionary = g.profile.get("account", {})
	var panel := PanelContainer.new()
	panel.name = "CampAccountPanel"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("12262b"), 12, g.GOLD))

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 10)
	panel.add_child(pad)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 3)
	pad.add_child(stack)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	stack.add_child(head)
	var holder := CenterContainer.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var avatar_badge := PanelContainer.new()
	avatar_badge.name = "CampAccountAvatarBadge"
	avatar_badge.custom_minimum_size = Vector2(40, 40)
	avatar_badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	avatar_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	avatar_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var avatar_style := g._panel(Color(g.GOLD.r, g.GOLD.g, g.GOLD.b, 0.18), 20, g.GOLD)
	avatar_style.border_width_left = 2; avatar_style.border_width_right = 2; avatar_style.border_width_top = 2; avatar_style.border_width_bottom = 2
	avatar_style.shadow_color = Color(0, 0, 0, 0.35)
	avatar_style.shadow_size = 2
	avatar_style.shadow_offset = Vector2(0, 1)
	avatar_badge.add_theme_stylebox_override("panel", avatar_style)
	var avatar_center := CenterContainer.new()
	avatar_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avatar_center.add_child(g._nav_icon("profile", 22))
	avatar_badge.add_child(avatar_center)
	holder.add_child(avatar_badge)
	head.add_child(holder)
	var names := VBoxContainer.new()
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_theme_constant_override("separation", 1)
	head.add_child(names)
	var raw_name: String = str(account.get("name", "")).strip_edges()
	var display_name: String = g.t("ui.account_guest_name") if raw_name.is_empty() else raw_name
	var name_lbl := g._label(display_name, 15, g.TEXT)
	name_lbl.name = "CampAccountNameLabel"
	names.add_child(name_lbl)
	var is_linked := SpiritSave.is_cloud_linked(g.profile)
	var provider := SpiritSave.account_provider(g.profile)
	var status_text := g.t("ui.auth_status_guest")
	if is_linked:
		var provider_label: String = "Apple" if provider == "apple" else ("Google" if provider == "google" else g.t("ui.auth_provider_email"))
		status_text = g.tf("ui.auth_status_linked", provider_label)
	var acc_status_lbl := g._label(status_text, 10, g.JADE if is_linked else Color("e09c48"), HORIZONTAL_ALIGNMENT_LEFT, true)
	acc_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.add_child(acc_status_lbl)
	var rename_btn := g._button(g.t("ui.account_rename"), func(): g.show_account_setup(true), Color("17363e"), Vector2(56, 44))
	rename_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(rename_btn)

	var created: int = int(account.get("created_at", 0))
	var created_text := Time.get_datetime_string_from_unix_time(created).split("T")[0] if created > 0 else "—"
	stack.add_child(g._label(g.tf("ui.account_created", created_text), 10, g.MUTED))
	stack.add_child(g._label("%s · %s" % [g.t("ui.account_id"), str(account.get("id", "—")).substr(0, 13)], 10, g.MUTED))

	if is_linked:
		var cloud := g._button(g.t("ui.auth_cloud_sync_now"), func():
			SpiritAuth.sync_cloud_save(g)
		, Color("1a3d34"), Vector2(0, 44))
		cloud.name = "CampCloudSyncBtn"
		stack.add_child(cloud)
		stack.add_child(g._label(g.t("ui.auth_cloud_synced"), 10, g.JADE, HORIZONTAL_ALIGNMENT_LEFT, true))
	else:
		var cloud := g._button(g.t("ui.settings_account"), func():
			g.show_settings()
		, Color("1a2f36"), Vector2(0, 44))
		cloud.name = "CampCloudLinkBtn"
		stack.add_child(cloud)
		# Was 8pt in Color("5e7278") — measured at 2.04:1 against this panel's fill, i.e. the one
		# line explaining what linking an account even does was the least readable text on the
		# screen, and it also spilled 9px below the panel because 8pt wrapping to two lines needs
		# more height than the row gave it. MUTED at 9pt clears AA and fits.
		stack.add_child(g._label(g.t("ui.settings_account_desc"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	return panel

func show_quests() -> void:
	g.current_screen_name = "quests"
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("dab56e"), "lantern-marsh-v1.jpg", 0.14)
	g._back_action = g.show_map
	var page := g._create_page(8)
	page.add_child(g._header(g.t("ui.quests_title"), g.t("ui.quests_sub"), g.show_map))
	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	g._ensure_login_reward_current()
	list.add_child(_seven_day_journey_section())
	list.add_child(_novice_journey_section())
	list.add_child(_season_pass_banner())
	list.add_child(_login_reward_section())
	g._ensure_quests_current()
	list.add_child(_quest_section(g.t("ui.quests_daily"), "daily_quests", int(g.profile.get("daily_reset_at", 0))))
	list.add_child(_quest_section(g.t("ui.quests_weekly"), "weekly_quests", int(g.profile.get("weekly_reset_at", 0))))
	list.add_child(g._label(g.t("ui.quests_hint"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))

func _seven_day_journey_section() -> Control:
	var journey: Dictionary = g.profile.get("seven_day_journey", {})
	var claimed: Array = journey.get("claimed", [])
	var tasks: Array = g.content.seven_day_journey()
	if claimed.size() >= tasks.size():
		return Control.new()

	var box := VBoxContainer.new()
	box.name = "SevenDayJourneySection"
	box.add_theme_constant_override("separation", 6)

	var hdr := HBoxContainer.new()
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 1)
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_child(g._label(g.t("ui.seven_day_journey_title"), 14, Color("ffd700")))
	titles.add_child(g._label(g.t("ui.seven_day_journey_sub"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	hdr.add_child(titles)
	box.add_child(hdr)

	# Progress bar
	var bar := g._stat_bar(120.0, 16.0, claimed.size(), tasks.size(), Color("ffd700"), "%d / %d" % [claimed.size(), tasks.size()], 10)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(bar)

	var scroll := TouchScrollContainer.new()
	scroll.custom_minimum_size.y = 118
	scroll.allow_horizontal = true
	scroll.allow_vertical = false
	box.add_child(scroll)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	scroll.add_child(row)

	for task in tasks:
		var day_num: int = int(task.day)
		var is_claimed: bool = claimed.has(day_num)
		var is_completed: bool = _is_seven_day_quest_completed(task)
		var is_ready: bool = is_completed and not is_claimed

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(165, 110)
		card.add_theme_stylebox_override("panel", g._panel(Color("10222a") if not is_ready else Color("1c3328"), 10, Color("ffd700") if is_ready else (g.JADE if is_claimed else Color("2a3c42"))))
		row.add_child(card)

		var pad := MarginContainer.new()
		for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 6)
		card.add_child(pad)

		var inner := VBoxContainer.new()
		inner.add_theme_constant_override("separation", 2)
		pad.add_child(inner)

		var t_row := HBoxContainer.new()
		t_row.add_child(g._label(g.tf("ui.seven_day_journey_day_fmt", day_num), 10, g.GOLD))
		var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; t_row.add_child(sp)
		var status_text: String = g.t("ui.seven_day_journey_claimed") if is_claimed else (g.t("ui.seven_day_journey_claim") if is_ready else g.t("ui.seven_day_journey_locked"))
		t_row.add_child(g._label(status_text, 10, g.JADE if (is_claimed or is_ready) else g.MUTED))
		inner.add_child(t_row)

		var task_title: String = task.get("title_en" if g.lang == "en" else "title_zh", "")
		inner.add_child(g._label(task_title, 10, g.TEXT))

		var rew_row := HBoxContainer.new()
		rew_row.add_theme_constant_override("separation", 4)
		var card_id: String = str(task.get("reward_card", ""))
		if not card_id.is_empty():
			var c_dict := g.content.card(card_id)
			var c_name := g.content.text(c_dict.get("nameKey", ""), g.lang)
			rew_row.add_child(g._label("★ " + c_name, 10, Color("ffd700")))
		rew_row.add_child(g._currency_amount("gold", int(task.gold), 13, g.GOLD, 10))
		rew_row.add_child(g._currency_amount("jade", int(task.jade), 13, Color("78e9c0"), 10))
		inner.add_child(rew_row)

		if is_ready:
			var claim_btn := g._button(g.t("ui.seven_day_journey_claim"), func():
				_claim_seven_day_reward(day_num, task)
				show_quests()
			, Color("205944"), Vector2(0, 44))
			claim_btn.name = "SevenDayClaimBtn_%d" % day_num
			inner.add_child(claim_btn)

	return box

func _is_seven_day_quest_completed(task: Dictionary) -> bool:
	var target_type: String = str(task.get("target_type", ""))
	var target_count: int = int(task.get("target_count", 1))
	var cs: Dictionary = g.profile.get("career_stats", {})
	match target_type:
		"cards_played", "cards_single_battle":
			return int(cs.get("total_cards_played", 0)) >= target_count
		"shield_gained":
			return int(cs.get("total_shield_gained", 0)) >= target_count
		"damage_dealt":
			return int(cs.get("total_damage_dealt", 0)) >= target_count
		"victories":
			return int(cs.get("victories", 0)) >= target_count
		"elites_or_bosses":
			var slain: int = int(cs.get("elites_slain", 0)) + int(cs.get("bosses_slain", 0))
			return slain >= target_count or int(g.profile.get("unlocked", 0)) >= 4
		_:
			return int(cs.get("victories", 0)) >= 1

func _claim_seven_day_reward(day_num: int, task: Dictionary) -> void:
	if not g.profile.has("seven_day_journey") or not g.profile.seven_day_journey is Dictionary:
		g.profile.seven_day_journey = {"unlocked_day": 1, "claimed": [], "progress": {}}
	var c_arr: Array = g.profile.seven_day_journey.get("claimed", []).duplicate()
	if c_arr.has(day_num): return
	c_arr.append(day_num)
	g.profile.seven_day_journey.claimed = c_arr

	var card_id: String = str(task.get("reward_card", ""))
	if not card_id.is_empty():
		var reward_card: Dictionary = g.content.card(card_id)
		if not reward_card.is_empty():
			g._rewards_screen._grant_event_card(reward_card)
	g.profile.gold += int(task.get("gold", 100))
	g.profile.spirit_jade = int(g.profile.get("spirit_jade", 0)) + int(task.get("jade", 20))
	if g.profile.get("deck_presets") is Dictionary:
		g.profile.deck_presets[str(g.profile.get("active_deck_preset", 1))] = g.profile.deck.duplicate()
	g._deck_entry_snapshot = g.profile.deck.duplicate()
	SpiritSave.write(g.profile)
	g._haptic("heavy")
	g._toast(g.tf("ui.seven_day_journey_reward_toast", day_num), g.GOLD)

func _novice_journey_section() -> Control:
	var claimed: Array = g.profile.get("novice_journey", {}).get("claimed", [])
	if claimed.size() >= SpiritContent.NOVICE_JOURNEY_TASKS.size():
		return Control.new()

	var box := VBoxContainer.new()
	box.name = "NoviceJourneySection"
	box.add_theme_constant_override("separation", 6)

	var hdr := VBoxContainer.new()
	hdr.add_theme_constant_override("separation", 1)
	hdr.add_child(g._label(g.t("ui.novice_journey_title"), 14, Color("ffd700")))
	hdr.add_child(g._label(g.t("ui.novice_journey_sub"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	box.add_child(hdr)

	# Progress bar
	var bar := g._stat_bar(120.0, 16.0, claimed.size(), SpiritContent.NOVICE_JOURNEY_TASKS.size(), Color("ffd700"), "%d / %d" % [claimed.size(), SpiritContent.NOVICE_JOURNEY_TASKS.size()], 10)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(bar)

	var scroll := TouchScrollContainer.new()
	scroll.custom_minimum_size.y = 112
	scroll.allow_horizontal = true
	scroll.allow_vertical = false
	box.add_child(scroll)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	scroll.add_child(row)

	for task in SpiritContent.NOVICE_JOURNEY_TASKS:
		var day_num: int = int(task.day)
		var is_claimed: bool = claimed.has(day_num)
		var target_stage: int = int(task.target_stage)
		var is_completed: bool = int(g.profile.unlocked) >= target_stage or int(g.profile.position) >= target_stage
		var is_ready: bool = is_completed and not is_claimed

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(152, 104)
		card.add_theme_stylebox_override("panel", g._panel(Color("10222a") if not is_ready else Color("193836"), 10, Color("ffd700") if is_ready else (g.JADE if is_claimed else Color("2a3c42"))))
		row.add_child(card)

		var pad := MarginContainer.new()
		for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 6)
		card.add_child(pad)

		var inner := VBoxContainer.new()
		inner.add_theme_constant_override("separation", 2)
		pad.add_child(inner)

		var t_row := HBoxContainer.new()
		t_row.add_child(g._label(g.tf("ui.novice_day_fmt", day_num), 10, g.GOLD))
		var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; t_row.add_child(sp)
		var status_text: String = g.t("ui.novice_claimed") if is_claimed else (g.t("ui.novice_completed") if is_ready else g.t("ui.novice_locked"))
		t_row.add_child(g._label(status_text, 10, g.JADE if (is_claimed or is_ready) else g.MUTED))
		inner.add_child(t_row)

		var task_title: String = task.get("title_en" if g.lang == "en" else "title_zh", "")
		inner.add_child(g._label(task_title, 10, g.TEXT))

		var rew_row := HBoxContainer.new()
		rew_row.add_theme_constant_override("separation", 4)
		rew_row.add_child(g._currency_amount("gold", int(task.gold), 13, g.GOLD, 10))
		rew_row.add_child(g._currency_amount("jade", int(task.jade), 13, Color("78e9c0"), 10))
		rew_row.add_child(g._currency_amount("dust", int(task.dust), 13, Color("c79bff"), 10))
		inner.add_child(rew_row)

		if is_ready:
			var claim_btn := g._button(g.t("ui.novice_claim"), func():
				if not g.profile.has("novice_journey"): g.profile.novice_journey = {"claimed":[]}
				var c_arr: Array = g.profile.novice_journey.get("claimed", []).duplicate()
				c_arr.append(day_num)
				g.profile.novice_journey.claimed = c_arr
				g.profile.gold += int(task.gold)
				g.profile.spirit_jade = int(g.profile.get("spirit_jade", 0)) + int(task.jade)
				g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + int(task.dust)
				SpiritSave.write(g.profile)
				g._haptic("heavy")
				g._toast(g.tf("ui.novice_reward_toast", day_num), g.GOLD)
				show_quests()
			, Color("204a3f"), Vector2(0, 44))
			claim_btn.name = "NoviceClaimBtn_%d" % day_num
			claim_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			inner.add_child(claim_btn)

	return box

func _login_reward_section() -> Control:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 8)
	section.add_child(g._label(g.t("ui.login_reward_title"), 14, g.JADE))

	var record: Dictionary = g.profile.get("login_reward", {"days": [], "claimed": []})
	var days_logged: int = record.get("days", []).size()
	var claimed: Array = record.get("claimed", [])

	var bar := g._stat_bar(120.0, 16.0, days_logged, 7, g.JADE, g.tf("ui.login_reward_progress_fmt", days_logged), 10)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_child(bar)

	var tiers_row := HBoxContainer.new()
	tiers_row.add_theme_constant_override("separation", 8)
	section.add_child(tiers_row)
	for i in SpiritContent.LOGIN_REWARD_TIERS.size():
		var tier: Dictionary = SpiritContent.LOGIN_REWARD_TIERS[i]
		var tier_days: int = int(tier.days)
		var is_claimed: bool = claimed.has(tier_days)
		var is_ready: bool = days_logged >= tier_days and not is_claimed

		var tile := Panel.new()
		tile.custom_minimum_size = Vector2(0, 96)
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tile.add_theme_stylebox_override("panel", g._panel(Color("12262b"), 12, g.JADE if is_ready else Color("28393e")))
		tiers_row.add_child(tile)

		var stack := VBoxContainer.new()
		stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.alignment = BoxContainer.ALIGNMENT_CENTER
		stack.add_theme_constant_override("separation", 4)
		tile.add_child(stack)
		stack.add_child(g._label(g.tf("ui.login_reward_tier_fmt", tier_days), 10, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
		stack.add_child(g._label(g.tf("ui.quest_reward_fmt", int(tier.reward)), 10, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

		if is_claimed:
			stack.add_child(g._label(g.t("ui.quest_claimed"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		else:
			var claim_btn := g._button(g.t("ui.quest_claim"), func(): g._claim_login_reward(i), g.BTN_PRIMARY_LACQUER if is_ready else Color("1a2f36"), Vector2(0, 44))
			claim_btn.disabled = not is_ready
			claim_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			stack.add_child(claim_btn)
	return section

func show_camp() -> void:
	if g.camp_tab == "challenges":
		show_challenges()
		return
	g.current_screen_name = "camp"
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("83e4c1"), "lantern-marsh-v1.jpg", 0.16)
	g._back_action = g.show_map
	var page := g._create_page(6)
	page.add_child(g._header(g.t("ui.camp_title"), g.t("ui.camp_sub"), g.show_map))

	var top_bar := HBoxContainer.new()
	top_bar.name = "CampCelestialBar"
	top_bar.add_theme_constant_override("separation", 8)
	top_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var cel := _get_celestial_info()
	var cel_badge := PanelContainer.new()
	cel_badge.name = "CelestialTimeBadge"
	var cel_style := g._panel(cel.bg, 8, cel.color)
	cel_style.content_margin_left = 10; cel_style.content_margin_right = 10
	cel_style.content_margin_top = 4; cel_style.content_margin_bottom = 4
	cel_badge.add_theme_stylebox_override("panel", cel_style)
	var cel_row := HBoxContainer.new()
	cel_row.name = "CelestialTimeRow"
	cel_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cel_row.add_theme_constant_override("separation", 5)
	var cel_icon := g._inline_icon(str(cel.icon_path), 14.0)
	cel_icon.name = "CelestialTimeIcon"
	cel_row.add_child(cel_icon)
	var cel_lbl := g._label(cel.name, 11, cel.color, HORIZONTAL_ALIGNMENT_CENTER)
	cel_row.add_child(cel_lbl)
	cel_badge.add_child(cel_row)
	top_bar.add_child(cel_badge)

	var chron_btn := g._button(g.t("ui.chronicles_btn"), _show_run_history_modal, Color("1f2937"), Vector2(0, 44))
	chron_btn.name = "ChroniclesBtn"
	chron_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(chron_btn)

	page.add_child(top_bar)
	var active_tab := g.camp_tab if g.camp_tab in ["character", "collection"] else "character"
	page.add_child(g._tab_bar([
		["character", g.t("ui.camp_tab_character")],
		["collection", g.t("ui.camp_tab_collection")],
	], active_tab, func(id): g.camp_tab = id; show_camp()))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	match g.camp_tab:
		"collection": _build_camp_collection(list)
		_: _build_camp_character(list)

func show_challenges() -> void:
	g.current_screen_name = "challenges"
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("ff9a4c"), "spirit-world-map-v1.jpg", 0.16)
	g._back_action = g.show_map
	var page := g._create_page(6)
	page.add_child(g._header(g.t("ui.challenges_title"), g.t("ui.challenges_sub"), g.show_map))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	# The tab dock on the left used to be the only way to get here, and the screen itself was 13
	# fully-stacked banner cards — roughly four screens of scrolling with no indication of where
	# one mode's concerns ended and the next began. A grouped dock makes the screen's shape
	# visible before you commit to a scroll (and, unlike the challenge rail removed earlier, it
	# doesn't overlap the list it scrolls).
	var dock_row := GridContainer.new()
	dock_row.name = "ChallengeBandDock"
	dock_row.columns = 2
	dock_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dock_row.add_theme_constant_override("h_separation", 6)
	dock_row.add_theme_constant_override("v_separation", 6)
	var active_band_state := {"id": "daily"}
	var dock_btns: Dictionary = {}
	var dock_accents: Dictionary = {}
	var _style_dock := func(selected_id: String) -> void:
		active_band_state["id"] = selected_id
		for bid in dock_btns:
			var b: Button = dock_btns[bid]
			if not is_instance_valid(b): continue
			var is_sel: bool = (str(bid) == selected_id)
			var bg_col: Color = g.BTN_ACTIVE_JADE if is_sel else Color("17363e")
			var border_col: Color = Color(str(dock_accents.get(bid, "284c56"))) if is_sel else Color("284c56")
			for st_name in ["normal", "hover", "pressed"]:
				var sb := g._button_style(bg_col, 8, border_col, st_name)
				if is_sel:
					sb.set_border_width_all(2)
				sb.content_margin_left = 6
				sb.content_margin_right = 6
				b.add_theme_stylebox_override(st_name, sb)
			b.add_theme_color_override("font_color", Color("fff5dc") if is_sel else g._ink_for(bg_col))
			b.set_meta("active_band", is_sel)
	for entry in CHALLENGE_BANDS:
		var band_id: String = str(entry[0])
		dock_accents[band_id] = str(entry[2])
		var band_btn := g._button("◈ " + g.t(str(entry[1])), func():
			_style_dock.call(band_id)
			var target: Node = list.get_node_or_null("ChallengeBand_%s" % band_id)
			if target != null: scroll.ensure_control_visible(target)
		, Color("17363e"), Vector2(0, 44))
		band_btn.name = "ChallengeDock_%s" % band_id
		band_btn.add_theme_font_size_override("font_size", 11)
		band_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dock_btns[band_id] = band_btn
		dock_row.add_child(band_btn)
	_style_dock.call(str(active_band_state["id"]))
	page.add_child(dock_row)
	page.add_child(scroll)

	_build_camp_challenges(list)

# "Who you are": account identity plus the hero archetype you're actually playing. Split out
# of what used to be one long show_camp() scroll (account, compendium, hero mastery, daily
# trial, abyss, difficulty, relics — 7 sections stacked vertically) once Milestone 4 pushed it
# past the point of being scannable in one screen.
func _prestige_titles_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "PrestigeTitlesSection"
	var pstyle := g._panel(Color("112026"), 12, Color("9e8249"))
	pstyle.content_margin_left = 12
	pstyle.content_margin_right = 12
	pstyle.content_margin_top = 10
	pstyle.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", pstyle)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var cur_title_key: String = str(g.profile.get("prestige_title", "ui.title_initiate"))
	var cur_title_str: String = g.t(cur_title_key)

	var head := HBoxContainer.new()
	head.add_child(g._label(g.t("ui.title_label"), 13, g.GOLD))
	var cur_tag := PanelContainer.new()
	var tag_style := g._panel(Color("1b2b2e"), 6, g.GOLD)
	tag_style.content_margin_left = 6; tag_style.content_margin_right = 6
	tag_style.content_margin_top = 2; tag_style.content_margin_bottom = 2
	cur_tag.add_theme_stylebox_override("panel", tag_style)
	var cur_tag_row := HBoxContainer.new()
	cur_tag_row.add_theme_constant_override("separation", 4)
	cur_tag_row.add_child(g._inline_icon("res://assets/icons/crown.png", 13.0))
	cur_tag_row.add_child(g._label(cur_title_str, 10, g.GOLD))
	cur_tag.add_child(cur_tag_row)
	head.add_child(cur_tag)
	vbox.add_child(head)

	var title_grid := GridContainer.new()
	title_grid.columns = 2
	title_grid.add_theme_constant_override("h_separation", 6)
	title_grid.add_theme_constant_override("v_separation", 6)
	title_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var titles := [
		{"key": "ui.title_initiate", "req": 0, "color": Color("67e8f9")},
		{"key": "ui.title_flame", "req": 10, "color": Color("f97316")},
		{"key": "ui.title_frost", "req": 20, "color": Color("38bdf8")},
		{"key": "ui.title_thunder", "req": 40, "color": Color("facc15")},
		{"key": "ui.title_abyss", "req": 50, "color": Color("c084fc")},
		{"key": "ui.title_master", "req": 60, "color": Color("a855f7")}
	]

	var unl: int = int(g.profile.get("unlocked", 0))
	for t_info in titles:
		var is_unlocked: bool = unl >= int(t_info.req)
		var is_active: bool = cur_title_key == t_info.key
		var t_name: String = g.t(t_info.key)
		var on_press := func():
			if not is_unlocked:
				g.play_sfx("error", 0.04, -4.0)
				g._toast(g.t("ui.locked"), g.EMBER)
				return
			g.profile["prestige_title"] = t_info.key
			SpiritSave.write(g.profile)
			g._toast(t_name, g.GOLD)
			show_camp()
		var btn_txt: String = ("✓ " + t_name) if is_active else (t_name if is_unlocked else "")
		var btn: Button = g._button(
			btn_txt,
			on_press,
			g.BTN_ACTIVE_JADE if is_active else (Color("152830") if is_unlocked else Color("121d22")),
			Vector2(0, 44),
			"" if not is_unlocked else "button"
		)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = btn.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				var sbf := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
				sbf.content_margin_left = 6
				sbf.content_margin_right = 6
				if is_active:
					sbf.border_color = g.GOLD
					sbf.set_border_width_all(2)
				else:
					sbf.border_color = g.BTN_BORDER_SLATE
					sbf.set_border_width_all(1)
				btn.add_theme_stylebox_override(st_name, sbf)
		if not is_unlocked:
			g._apply_locked_button_content(btn, t_name, 10, g.MUTED, 11.0, 134.0)
		else:
			btn.set_meta("locked", false)
			var t_fs: int = 10
			if g.font_cjk:
				while t_fs > 8 and g.font_cjk.get_string_size(btn_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, t_fs).x > 152.0:
					t_fs -= 1
			btn.add_theme_font_size_override("font_size", t_fs)
		if is_active:
			btn.add_theme_color_override("font_color", Color("fff5dc"))
			btn.add_theme_color_override("font_hover_color", Color("fff5dc"))
			btn.add_theme_color_override("font_pressed_color", g.GOLD)
		title_grid.add_child(btn)
	vbox.add_child(title_grid)
	return panel

func _sanctuary_garden_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "SanctuaryGardenSection"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pstyle := g._panel(Color("0f201d"), 12, Color("10b981"))
	pstyle.content_margin_left = 12
	pstyle.content_margin_right = 12
	pstyle.content_margin_top = 10
	pstyle.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", pstyle)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var head := HBoxContainer.new()
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var head_title := g._label(g.t("ui.sanctuary_garden_title"), 13, Color("a7f3d0"))
	head_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_title)
	var dust_val: int = int(g.profile.get("spirit_dust", 0))
	var dust_row := HBoxContainer.new()
	dust_row.add_theme_constant_override("separation", 4)
	dust_row.add_child(g._inline_icon("res://assets/icons/hud_dust.png", 14.0))
	dust_row.add_child(g._label("%s: %d" % [g.t("ui.card_dust"), dust_val], 10, g.GOLD))
	head.add_child(dust_row)
	vbox.add_child(head)

	var fam_stg: int = clampi(int(g.profile.get("familiar_stage", 0)), 0, 3)
	var fam_aff: int = int(g.profile.get("familiar_affinity", 0))
	var stg_name := g.t("ui.familiar_stage_%d" % fam_stg)
	var perk_desc := g.t("ui.familiar_stage_perk_%d" % fam_stg)

	var stg_info := HBoxContainer.new()
	stg_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stg_info.add_theme_constant_override("separation", 6)
	var fox_avatar := g._label(g.t("ui.familiar_fox_label"), 13, Color("fba542"))
	fox_avatar.name = "FoxAvatar"
	stg_info.add_child(fox_avatar)
	stg_info.add_child(g._label("【%s】" % stg_name, 11, Color("ffd700")))
	if fam_stg < 3:
		var aff_lbl := g._label(g.tf("ui.familiar_affinity_fmt", fam_aff), 11, Color("a7f3d0"), HORIZONTAL_ALIGNMENT_LEFT, true)
		aff_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stg_info.add_child(aff_lbl)
	else:
		var max_lbl := g._label(g.t("ui.familiar_max_stage"), 11, Color("ffd700"), HORIZONTAL_ALIGNMENT_LEFT, true)
		max_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stg_info.add_child(max_lbl)
	vbox.add_child(stg_info)

	var perk_lbl := g._label(perk_desc, 11, Color("93c5fd"), HORIZONTAL_ALIGNMENT_LEFT, true)
	perk_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	perk_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(perk_lbl)

	var today: int = g._current_day()
	var petted_today: bool = int(g.profile.get("sanctuary_last_pet_day", -1)) >= today
	var harvested_today: bool = int(g.profile.get("sanctuary_last_harvest_day", -1)) >= today

	var pet_btn := g._button(g.t("ui.sanctuary_pet_done") if petted_today else g.t("ui.sanctuary_pet_btn"), Callable(), Color("2d261e"), Vector2(0, 44))
	pet_btn.name = "PetFamiliarBtn"
	pet_btn.disabled = petted_today
	pet_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pet_btn.add_theme_font_size_override("font_size", 10)
	for st_name in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = pet_btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			(sb as StyleBoxFlat).content_margin_left = 5
			(sb as StyleBoxFlat).content_margin_right = 5

	var on_pet := func():
		if int(g.profile.get("sanctuary_last_pet_day", -1)) >= g._current_day():
			return
		pet_btn.disabled = true
		g._haptic("tap")
		if g.is_inside_tree() and g.get_tree() != null and is_instance_valid(fox_avatar):
			var orig_pos := fox_avatar.position
			var tw := fox_avatar.create_tween().set_parallel(true)
			tw.tween_property(fox_avatar, "scale", Vector2(1.28, 1.28), 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(fox_avatar, "position:y", orig_pos.y - 14.0, 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.chain().tween_property(fox_avatar, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(fox_avatar, "position:y", orig_pos.y, 0.18).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

			# Floating hearts & spirit sparkle
			if fox_avatar.get_parent():
				var heart := g._label("♥ ✦", 16, Color("ff70a6"), HORIZONTAL_ALIGNMENT_CENTER)
				heart.position = fox_avatar.position + Vector2(randf_range(-10.0, 10.0), -24.0)
				heart.z_index = 100
				fox_avatar.get_parent().add_child(heart)
				var h_tw := heart.create_tween().set_parallel(true)
				h_tw.tween_property(heart, "position:y", heart.position.y - 28.0, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
				h_tw.tween_property(heart, "scale", Vector2(1.3, 1.3), 0.2)
				h_tw.chain().tween_property(heart, "modulate:a", 0.0, 0.25)
				h_tw.chain().tween_callback(heart.queue_free)

		g.profile["sanctuary_last_pet_day"] = g._current_day()
		g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + 5
		var aff: int = int(g.profile.get("familiar_affinity", 0)) + 10
		var stg: int = int(g.profile.get("familiar_stage", 0))
		if aff >= 100 and stg < 3:
			stg += 1
			aff = 0
			g._toast(g.tf("ui.familiar_breakthrough_toast", g.t("ui.familiar_stage_%d" % stg)), Color("ffd700"))
		g.profile.familiar_stage = stg
		g.profile.familiar_affinity = aff
		SpiritSave.write(g.profile)
		g._toast(g.t("ui.sanctuary_pet_toast"), Color("fba542"))
		if g.is_inside_tree() and g.get_tree() != null:
			var gen: int = g.screen_generation
			g.get_tree().create_timer(0.35, true, false, true).timeout.connect(func():
				if g.screen_generation == gen:
					show_camp()
			)
		else:
			show_camp()

	g._bind_touch_guard(pet_btn, on_pet)

	var on_feed := func():
		var dust: int = int(g.profile.get("spirit_dust", 0))
		if dust < 15:
			g._toast(g.t("ui.familiar_feed_need_dust"), Color("ff8a8a"))
			return
		g.profile.spirit_dust = dust - 15
		var aff: int = int(g.profile.get("familiar_affinity", 0)) + 25
		var stg: int = int(g.profile.get("familiar_stage", 0))
		if aff >= 100 and stg < 3:
			stg += 1
			aff = 0
			g._toast(g.tf("ui.familiar_breakthrough_toast", g.t("ui.familiar_stage_%d" % stg)), Color("ffd700"))
		g.profile.familiar_stage = stg
		g.profile.familiar_affinity = aff
		SpiritSave.write(g.profile)
		g._toast(g.t("ui.familiar_feed_btn"), Color("ffd700"))
		show_camp()

	var feed_btn := g._button(g.t("ui.familiar_feed_btn"), on_feed, Color("3b2914"), Vector2(0, 44))
	feed_btn.name = "FeedFamiliarBtn"
	feed_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	feed_btn.add_theme_font_size_override("font_size", 10)
	for st_name in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = feed_btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			(sb as StyleBoxFlat).content_margin_left = 5
			(sb as StyleBoxFlat).content_margin_right = 5

	var on_harvest := func():
		if int(g.profile.get("sanctuary_last_harvest_day", -1)) >= g._current_day():
			return
		g.profile["sanctuary_last_harvest_day"] = g._current_day()
		g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + 20
		SpiritSave.write(g.profile)
		g._toast(g.tf("ui.sanctuary_harvest_toast", 20), g.JADE)
		show_camp()

	var harvest_btn := g._button(g.t("ui.sanctuary_harvest_done") if harvested_today else g.tf("ui.sanctuary_harvest_btn", 20), on_harvest, Color("14382c"), Vector2(0, 44))
	harvest_btn.name = "HarvestGardenBtn"
	harvest_btn.disabled = harvested_today
	harvest_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	harvest_btn.add_theme_font_size_override("font_size", 10)
	for st_name in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = harvest_btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			(sb as StyleBoxFlat).content_margin_left = 5
			(sb as StyleBoxFlat).content_margin_right = 5

	var fam_row := HBoxContainer.new()
	fam_row.add_theme_constant_override("separation", 6)
	fam_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fam_row.add_child(pet_btn)
	fam_row.add_child(feed_btn)
	fam_row.add_child(harvest_btn)
	vbox.add_child(fam_row)
	return panel

func _herb_garden_and_cauldron_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "HerbGardenAndCauldronSection"
	var pstyle := g._panel(Color("10241b"), 12, Color("10b981"))
	pstyle.content_margin_left = 12
	pstyle.content_margin_right = 12
	pstyle.content_margin_top = 10
	pstyle.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", pstyle)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(g._inline_icon("res://assets/icons/ancientSeed.png", 16.0))
	head.add_child(g._label(g.t("ui.herb_garden_title"), 13, Color("6ee7b7")))
	vbox.add_child(head)
	vbox.add_child(g._label(g.t("ui.herb_garden_sub"), 11, Color("94a3b8"), HORIZONTAL_ALIGNMENT_LEFT, true))

	var herbs: Dictionary = g.profile.get("herb_garden", {})
	var herb_row := HBoxContainer.new()
	herb_row.add_theme_constant_override("separation", 8)

	var p_lingzhi: int = int(herbs.get("purple_lingzhi", 0))
	var s_grass: int = int(herbs.get("sun_grass", 0))
	var f_flower: int = int(herbs.get("frost_flower", 0))

	herb_row.add_child(g._label("%s: %d" % [g.t("ui.herb_purple_lingzhi"), p_lingzhi], 10, Color("c084fc")))
	herb_row.add_child(g._label("%s: %d" % [g.t("ui.herb_sun_grass"), s_grass], 10, Color("facc15")))
	herb_row.add_child(g._label("%s: %d" % [g.t("ui.herb_frost_flower"), f_flower], 10, Color("67e8f9")))
	vbox.add_child(herb_row)

	var fmt_cd := func(secs: int) -> String:
		var s: int = maxi(0, secs)
		var mins: int = s / 60
		var rem_s: int = s % 60
		return "%02d:%02d" % [mins, rem_s]

	var harvest_cd: int = SpiritSave.herb_harvest_remaining_seconds(g.profile)
	var on_harvest := func():
		var rem_now: int = SpiritSave.herb_harvest_remaining_seconds(g.profile)
		if rem_now > 0:
			g._toast(g.tf("ui.herb_harvest_cooldown_toast_fmt", fmt_cd.call(rem_now)), g.MUTED)
			return
		var harvested: Dictionary = SpiritSave.harvest_herbs(g.profile)
		if harvested.is_empty():
			var rem_after: int = maxi(1, SpiritSave.herb_harvest_remaining_seconds(g.profile))
			g._toast(g.tf("ui.herb_harvest_cooldown_toast_fmt", fmt_cd.call(rem_after)), g.MUTED)
			show_camp()
			return
		var h_str: String = "%s+%d · %s+%d · %s+%d" % [
			g.t("ui.herb_purple_lingzhi"), int(harvested.get("purple_lingzhi", 0)),
			g.t("ui.herb_sun_grass"), int(harvested.get("sun_grass", 0)),
			g.t("ui.herb_frost_flower"), int(harvested.get("frost_flower", 0)),
		]
		g._toast("✦ " + g.t("ui.harvest_btn") + " " + h_str, g.JADE)
		show_camp()

	var harvest_btn_color: Color = Color("1a2624") if harvest_cd > 0 else Color("14382c")
	var harvest_btn := g._button("", on_harvest, harvest_btn_color, Vector2(0, 44))
	harvest_btn.name = "HarvestHerbsBtn"
	harvest_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var hv_center := CenterContainer.new()
	hv_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hv_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hv_row := HBoxContainer.new()
	hv_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hv_row.add_theme_constant_override("separation", 6)
	hv_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hv_row.add_child(g._vector_icon("leaf", 15.0, g.MUTED if harvest_cd > 0 else g.JADE, "HarvestLeafIcon"))
	var hv_text: String = g.tf("ui.herb_harvest_cooldown_btn_fmt", fmt_cd.call(harvest_cd)) if harvest_cd > 0 else g.t("ui.harvest_btn")
	var hv_lbl := g._label(hv_text, 12, g.MUTED if harvest_cd > 0 else g.TEXT)
	hv_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hv_row.add_child(hv_lbl)
	hv_center.add_child(hv_row)
	harvest_btn.add_child(hv_center)
	vbox.add_child(harvest_btn)

	var recipes_box := VBoxContainer.new()
	recipes_box.add_theme_constant_override("separation", 6)
	var pills_inv: Dictionary = g.profile.get("alchemy_pills", {})

	for r_id in SpiritContent.ALCHEMY_RECIPES:
		var recipe: Dictionary = SpiritContent.ALCHEMY_RECIPES[r_id]
		var r_name: String = str(recipe.get("name_en" if g.lang == "en" else "name_zh", ""))
		var r_desc: String = str(recipe.get("desc_en" if g.lang == "en" else "desc_zh", ""))
		var stock: int = int(pills_inv.get(r_id, 0))

		var r_row := HBoxContainer.new()
		r_row.add_theme_constant_override("separation", 6)

		var info_box := VBoxContainer.new()
		info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var pill_title_row := HBoxContainer.new()
		pill_title_row.add_theme_constant_override("separation", 5)
		pill_title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pill_icon := TextureRect.new()
		pill_icon.texture = load("res://assets/icons/pouch.png")
		pill_icon.custom_minimum_size = Vector2(16, 16)
		pill_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pill_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pill_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill_title_row.add_child(pill_icon)
		var pill_title_lbl := g._label("%s (%s)" % [r_name, g.tf("ui.alchemy_stock_fmt", stock)], 11, Color("fef08a"), HORIZONTAL_ALIGNMENT_LEFT, true)
		pill_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pill_title_row.add_child(pill_title_lbl)
		info_box.add_child(pill_title_row)
		info_box.add_child(g._label(r_desc, 10, Color("94a3b8"), HORIZONTAL_ALIGNMENT_LEFT, true))
		var recipe_cost: Dictionary = recipe.get("cost", {})
		var cost_parts: PackedStringArray = PackedStringArray()
		var can_afford_herbs := true
		for herb_k in recipe_cost:
			var need: int = int(recipe_cost[herb_k])
			var have: int = int(herbs.get(herb_k, 0))
			if have < need:
				can_afford_herbs = false
			cost_parts.append("%s ×%d" % [g.t("ui.herb_%s" % str(herb_k)), need])
		var cost_text: String = g.tf("ui.alchemy_cost_fmt", g.t("ui.list_separator").join(cost_parts))
		var cost_col: Color = Color("6ee7b7") if can_afford_herbs else Color("fca5a5")
		var cost_lbl := g._label(cost_text, 10, cost_col, HORIZONTAL_ALIGNMENT_LEFT, true)
		cost_lbl.name = "PillCostLabel_%s" % r_id
		info_box.add_child(cost_lbl)
		r_row.add_child(info_box)

		var craft_bg: Color = Color("2d261e") if can_afford_herbs else Color("1a1b1f")
		var craft_btn := g._button(g.t("ui.craft_pill_btn"), func():
			if SpiritSave.craft_pill(g.profile, r_id):
				g._toast(g.tf("ui.pill_crafted_fmt", r_name), g.GOLD)
				show_camp()
			else:
				g._toast(g.t("ui.pill_insufficient_herbs"), Color("f87171"))
		, craft_bg, Vector2(88, 44))
		craft_btn.name = "CraftPillBtn_" + r_id
		craft_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if not can_afford_herbs:
			craft_btn.add_theme_color_override("font_color", Color("a8b5bd"))
		r_row.add_child(craft_btn)

		recipes_box.add_child(r_row)

	vbox.add_child(recipes_box)
	return panel

func _astral_roots_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "AstralRootsSection"
	panel.custom_minimum_size = Vector2(0, 80)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("0f1922"), 12, Color("38bdf8")))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(g._inline_icon("res://assets/icons/star.png", 15.0))
	head.add_child(g._label(g.t("ui.astral_roots_title"), 13, Color("bae6fd")))
	var sparks: int = int(g.profile.get("astral_sparks", 0))
	head.add_child(g._label(g.tf("ui.astral_sparks_label", sparks), 10, g.GOLD))
	vbox.add_child(head)
	var cost_sub := g._label(g.t("ui.astral_roots_cost_sub"), 11, Color("94a3b8"), HORIZONTAL_ALIGNMENT_LEFT, true)
	cost_sub.name = "AstralRootsCostSub"
	vbox.add_child(cost_sub)

	var roots_grid := GridContainer.new()
	roots_grid.columns = 5
	roots_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roots_grid.add_theme_constant_override("h_separation", 3)
	vbox.add_child(roots_grid)

	var root_keys := ["metal", "wood", "water", "fire", "earth"]
	var root_cols := [Color("fbbf24"), Color("4ade80"), Color("38bdf8"), Color("f87171"), Color("eab308")]
	for i in 5:
		var r_k: String = root_keys[i]
		var r_lvl: int = int(g.profile.get("astral_roots", {}).get(r_k, 0))
		var r_col: Color = root_cols[i]
		var root_card := PanelContainer.new()
		root_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rc_style := g._panel(Color("09131a"), 8, r_col if r_lvl > 0 else Color("1e313b"))
		rc_style.content_margin_left = 4
		rc_style.content_margin_right = 4
		rc_style.content_margin_top = 6
		rc_style.content_margin_bottom = 6
		root_card.add_theme_stylebox_override("panel", rc_style)
		var rc_box := VBoxContainer.new()
		rc_box.alignment = BoxContainer.ALIGNMENT_CENTER
		rc_box.add_theme_constant_override("separation", 2)
		root_card.add_child(rc_box)
		var root_lbl := g._label(g.t("ui.astral_root_%s" % r_k), 10, r_col, HORIZONTAL_ALIGNMENT_CENTER, true)
		root_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rc_box.add_child(root_lbl)
		rc_box.add_child(g._label("Lv.%d" % r_lvl, 10, Color("f3e8cf"), HORIZONTAL_ALIGNMENT_CENTER))
		var on_attune := func():
			var cur_sparks: int = int(g.profile.get("astral_sparks", 0))
			var cur_lvl: int = int(g.profile.get("astral_roots", {}).get(r_k, 0))
			if cur_sparks <= 0:
				var d_cost := 40
				if int(g.profile.get("spirit_dust", 0)) < d_cost:
					g._toast(g.t("ui.astral_need_cost_toast"), Color("ff8a8a"))
					return
				_show_astral_dust_confirm_modal(r_k, cur_lvl, r_col)
				return
			g.profile.astral_sparks = cur_sparks - 1
			if not g.profile.get("astral_roots") is Dictionary:
				g.profile.astral_roots = {"metal":0,"wood":0,"water":0,"fire":0,"earth":0}
			g.profile.astral_roots[r_k] = int(g.profile.astral_roots.get(r_k, 0)) + 1
			SpiritSave.write(g.profile)
			g._toast("✦ " + g.t("ui.astral_root_%s" % r_k) + " Lv.%d ✦" % g.profile.astral_roots[r_k], r_col)
			show_camp()
		var att_btn := g._button("+", on_attune, Color("142730"), Vector2(0, 44))
		att_btn.name = "AttuneBtn_%s" % r_k
		att_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rc_box.add_child(att_btn)
		roots_grid.add_child(root_card)

	return panel

func _show_astral_dust_confirm_modal(r_k: String, r_lvl: int, r_col: Color) -> void:
	if g.overlay == null or g.overlay.get_node_or_null("AstralDustConfirmModal") != null:
		return
	var close := func():
		var stale: Node = g.overlay.get_node_or_null("AstralDustConfirmModal")
		if stale != null:
			if stale.get_parent() != null: stale.get_parent().remove_child(stale)
			stale.queue_free()

	var modal := g._modal_dialog("AstralDustConfirmModal", close)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var vp_w: int = int(g.get_viewport_rect().size.x)
	var panel := PanelContainer.new()
	panel.name = "AstralDustConfirmModalPanel"
	panel.custom_minimum_size = Vector2(mini(330, vp_w - 24), 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0b171c"), 14, r_col))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	pad.add_child(col)

	var title_lbl := g._label(g.t("ui.astral_dust_confirm_title"), 15, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER, true)
	title_lbl.name = "AstralDustConfirmTitle"
	col.add_child(title_lbl)

	var root_label: String = g.t("ui.astral_root_%s" % r_k)
	var body_lbl := g._label(g.tf("ui.astral_dust_confirm_body_fmt", [root_label, r_lvl, r_lvl + 1]), 11, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER, true)
	body_lbl.name = "AstralDustConfirmBody"
	col.add_child(body_lbl)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(buttons)

	var cancel_btn := g._button(g.t("ui.confirm_cancel"), close, Color("1b2a30"), Vector2(110, 44))
	cancel_btn.name = "AstralDustCancelBtn"
	buttons.add_child(cancel_btn)

	var confirm_btn := g._button(g.t("ui.astral_dust_confirm_btn"), func():
		var d_cost := 40
		if int(g.profile.get("spirit_dust", 0)) < d_cost:
			close.call()
			g._toast(g.t("ui.astral_need_cost_toast"), Color("ff8a8a"))
			return
		g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) - d_cost
		if not g.profile.get("astral_roots") is Dictionary:
			g.profile.astral_roots = {"metal":0,"wood":0,"water":0,"fire":0,"earth":0}
		g.profile.astral_roots[r_k] = int(g.profile.astral_roots.get(r_k, 0)) + 1
		SpiritSave.write(g.profile)
		close.call()
		g._toast("✦ " + g.t("ui.astral_root_%s" % r_k) + " Lv.%d ✦" % g.profile.astral_roots[r_k], r_col)
		show_camp()
	, Color("2d1e46"), Vector2(132, 44))
	confirm_btn.name = "AstralDustConfirmBtn"
	buttons.add_child(confirm_btn)

func _hero_spotlight_section() -> Control:
	var current_class_id: String = str(g.profile.get("hero_class", "fox_spirit"))
	var hero: Dictionary = g.content.hero_class(current_class_id)
	if hero.is_empty():
		return Control.new()

	var panel := PanelContainer.new()
	panel.name = "HeroSpotlightPanel"
	panel.custom_minimum_size = Vector2(0, 174)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var r_tier: int = clampi(int(g.profile.get("unlocked", 0)) / 50, 0, 5)
	if int(g.profile.get("samsara_count", 0)) > 0:
		r_tier = mini(5, r_tier + int(g.profile.get("samsara_count", 0)))
	var realm_colors := [Color("5eead4"), Color("38bdf8"), Color("c084fc"), Color("facc15"), Color("f97316"), Color("f43f5e")]
	var r_col: Color = realm_colors[clampi(r_tier, 0, realm_colors.size() - 1)]

	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color("0d171d")
	p_style.corner_radius_top_left = 14
	p_style.corner_radius_top_right = 14
	p_style.corner_radius_bottom_left = 14
	p_style.corner_radius_bottom_right = 14
	p_style.border_width_left = 2; p_style.border_width_right = 2
	p_style.border_width_top = 2; p_style.border_width_bottom = 2
	p_style.border_color = r_col.lerp(g.GOLD, 0.4)
	p_style.shadow_color = Color(0, 0, 0, 0.45)
	p_style.shadow_size = 5
	p_style.shadow_offset = Vector2(0, 2)
	panel.add_theme_stylebox_override("panel", p_style)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 10)
	panel.add_child(pad)

	var main_row := HBoxContainer.new()
	main_row.add_theme_constant_override("separation", 12)
	pad.add_child(main_row)

	# Left: Character Stage with breathing animation
	var stage_box := CenterContainer.new()
	stage_box.custom_minimum_size = Vector2(96, 136)
	stage_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_row.add_child(stage_box)

	var stage_holder := Panel.new()
	stage_holder.name = "HeroSpotlightStageHolder"
	stage_holder.custom_minimum_size = Vector2(92, 130)
	stage_holder.clip_contents = true
	stage_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_holder.add_theme_stylebox_override("panel", g._panel(Color("09161b"), 10, r_col.lerp(g.GOLD, 0.35)))
	stage_box.add_child(stage_holder)

	var spotlight_realm_idx: int = clampi(int(g.profile.get("cultivation_realm", 0)), 0, 4)
	var spotlight_realm_colors: Array[Color] = [
		Color("6ee7b7"), Color("5eead4"), Color("38bdf8"), Color("dab56e"), Color("fbbf24")
	]
	var spotlight_halo_col: Color = spotlight_realm_colors[spotlight_realm_idx]

	var scene_bg := TextureRect.new()
	scene_bg.name = "HeroSpotlightSceneBg"
	scene_bg.texture = g._texture("backgrounds/%s" % g.BATTLE_BACKGROUNDS[spotlight_realm_idx % g.BATTLE_BACKGROUNDS.size()])
	scene_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scene_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	scene_bg.modulate = Color(0.94, 0.98, 0.96, 0.66)
	scene_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_holder.add_child(scene_bg)

	var scene_vig := TextureRect.new()
	scene_vig.name = "HeroSpotlightVignette"
	scene_vig.texture = g._get_radial_glow_texture(
		"hero_spotlight_vignette_m33",
		Color(0.03, 0.07, 0.09, 0.0),
		Color(0.03, 0.07, 0.09, 0.16),
		Color(0.03, 0.07, 0.09, 0.45),
		96
	)
	scene_vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scene_vig.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scene_vig.stretch_mode = TextureRect.STRETCH_SCALE
	scene_vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_holder.add_child(scene_vig)

	var backdrop_halo := TextureRect.new()
	backdrop_halo.name = "HeroSpotlightBackdropHalo"
	backdrop_halo.texture = g._get_radial_glow_texture(
		"hero_spotlight_halo_%d" % spotlight_realm_idx,
		Color(spotlight_halo_col.r, spotlight_halo_col.g, spotlight_halo_col.b, 0.34),
		Color(spotlight_halo_col.r, spotlight_halo_col.g, spotlight_halo_col.b, 0.12),
		Color(spotlight_halo_col.r, spotlight_halo_col.g, spotlight_halo_col.b, 0.0),
		64
	)
	backdrop_halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	backdrop_halo.stretch_mode = TextureRect.STRETCH_SCALE
	backdrop_halo.position = Vector2(2, 14)
	backdrop_halo.size = Vector2(88, 88)
	backdrop_halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_holder.add_child(backdrop_halo)

	var pedestal_ring := TextureRect.new()
	pedestal_ring.name = "HeroSpotlightPedestalRing"
	pedestal_ring.texture = g._get_radial_glow_texture(
		"camp_hero_dais_" + current_class_id,
		Color(spotlight_halo_col.r, spotlight_halo_col.g, spotlight_halo_col.b, 0.34),
		Color(g.GOLD.r, g.GOLD.g, g.GOLD.b, 0.16),
		Color(0.04, 0.10, 0.12, 0.0),
		64
	)
	pedestal_ring.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pedestal_ring.stretch_mode = TextureRect.STRETCH_SCALE
	pedestal_ring.position = Vector2(6, 98)
	pedestal_ring.size = Vector2(80, 22)
	pedestal_ring.custom_minimum_size = Vector2(80, 22)
	pedestal_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_holder.add_child(pedestal_ring)

	var contact_shadow := TextureRect.new()
	contact_shadow.name = "HeroSpotlightContactShadow"
	contact_shadow.texture = g._get_radial_glow_texture(
		"unit_contact_shadow",
		Color(0.01, 0.03, 0.05, 0.72),
		Color(0.01, 0.03, 0.05, 0.34),
		Color(0.01, 0.03, 0.05, 0.0),
		64
	)
	contact_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	contact_shadow.stretch_mode = TextureRect.STRETCH_SCALE
	contact_shadow.position = Vector2(14, 102)
	contact_shadow.size = Vector2(64, 16)
	contact_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_holder.add_child(contact_shadow)

	var portrait_holder := Control.new()
	portrait_holder.name = "HeroPortraitHolder"
	portrait_holder.custom_minimum_size = Vector2(86, 100)
	portrait_holder.size = Vector2(86, 100)
	portrait_holder.position = Vector2(3, 8)
	portrait_holder.pivot_offset = Vector2(43, 50)
	portrait_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_holder.add_child(portrait_holder)

	var hero_sprite_key: String = str(hero.get("sprite", "fox"))
	var spr := TextureRect.new()
	spr.name = "HeroSpotlightPortrait"
	spr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	spr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	spr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	spr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spr.texture = g._get_character_texture(hero_sprite_key)
	spr.modulate = g._active_hero_skin_tint(current_class_id)
	portrait_holder.add_child(spr)

	var tw := portrait_holder.create_tween().set_loops()
	tw.tween_property(portrait_holder, "position:y", 5.0, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(portrait_holder, "scale", Vector2(1.02, 0.98), 1.3).set_trans(Tween.TRANS_SINE)
	tw.tween_property(portrait_holder, "position:y", 11.0, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.parallel().tween_property(portrait_holder, "scale", Vector2(0.98, 1.02), 1.3).set_trans(Tween.TRANS_SINE)

	# Right Column: Hero Details, Realm, and Fast Switcher
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.alignment = BoxContainer.ALIGNMENT_CENTER
	details.add_theme_constant_override("separation", 3)
	main_row.add_child(details)

	var hero_name_str: String = g.content.hero_name(hero, g.lang)
	var title_lbl := g._label(hero_name_str, 16, g.GOLD)
	title_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	title_lbl.add_theme_constant_override("outline_size", 2)
	details.add_child(title_lbl)

	var realm_idx: int = clampi(int(g.profile.get("cultivation_realm", 0)), 0, 4)
	var realm_name: String = g.t("ui.cultivation_realm_%d" % realm_idx)
	var realm_row := HBoxContainer.new()
	realm_row.name = "HeroSpotlightRealmRow"
	realm_row.add_theme_constant_override("separation", 4)
	var realm_icon := g._inline_icon("res://assets/icons/star.png", 13.0)
	realm_icon.name = "HeroSpotlightRealmIcon"
	realm_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	realm_row.add_child(realm_icon)
	var realm_lbl := g._label(realm_name, 11, r_col)
	realm_lbl.name = "HeroSpotlightRealmLabel"
	realm_row.add_child(realm_lbl)
	details.add_child(realm_row)

	var hero_xp: int = int(g.profile.get("hero_masteries", {}).get(current_class_id, {}).get("xp", 0))
	var hero_level: int = g.content.mastery_level_for_xp(hero_xp)
	var max_level_xp: int = g.content.mastery_xp_for_level(hero_level + 1)
	var mastery_text := g.tf("ui.mastery_level_fmt", hero_level)
	if hero_level >= 5: mastery_text += " (MAX)"
	else: mastery_text += " (%d/%d)" % [hero_xp, max_level_xp]
	details.add_child(g._label("✦ " + mastery_text, 11, Color("9fd8c9")))

	var switch_row := HBoxContainer.new()
	switch_row.add_theme_constant_override("separation", 6)
	details.add_child(switch_row)
	for other_h in g.content.HERO_CLASSES:
		var is_cur: bool = (other_h.id == current_class_id)
		var h_btn := Button.new()
		h_btn.name = "HeroQuickSwitchBtn_%s" % str(other_h.id)
		h_btn.custom_minimum_size = Vector2(44, 44)
		h_btn.clip_contents = true
		var btn_style := g._panel(Color("14242b") if not is_cur else Color("2b2410"), 8, g.GOLD if is_cur else g.BTN_BORDER_SLATE)
		if is_cur:
			btn_style.border_width_left = 2; btn_style.border_width_right = 2
			btn_style.border_width_top = 2; btn_style.border_width_bottom = 2
		h_btn.add_theme_stylebox_override("normal", btn_style)
		h_btn.add_theme_stylebox_override("hover", btn_style)
		h_btn.add_theme_stylebox_override("pressed", btn_style)
		h_btn.text = ""
		var rim_halo := TextureRect.new()
		rim_halo.name = "HeroQuickRimHalo"
		rim_halo.texture = g._get_radial_glow_texture(
			"hero_quick_rim_%s" % ("gold" if is_cur else "jade"),
			Color(0.86, 0.72, 0.42, 0.48) if is_cur else Color(0.37, 0.85, 0.72, 0.34),
			Color(0.55, 0.44, 0.22, 0.16) if is_cur else Color(0.18, 0.50, 0.46, 0.12),
			Color(0.06, 0.14, 0.17, 0.0),
			48
		)
		rim_halo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		rim_halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rim_halo.stretch_mode = TextureRect.STRETCH_SCALE
		rim_halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h_btn.add_child(rim_halo)
		var hero_port_path := "res://assets/characters/hero_%s.png" % str(other_h.id)
		var port_tr := TextureRect.new()
		port_tr.name = "HeroQuickPortrait"
		var raw_port_tex: Texture2D = load(hero_port_path) if ResourceLoader.exists(hero_port_path) else g._get_character_texture(str(other_h.get("sprite", "fox")))
		if raw_port_tex != null and raw_port_tex.get_width() > 0 and raw_port_tex.get_height() > 0:
			var bust_atlas := AtlasTexture.new()
			bust_atlas.atlas = raw_port_tex
			var tex_w: float = float(raw_port_tex.get_width())
			var tex_h: float = float(raw_port_tex.get_height())
			var crop_h: float = tex_h * 0.55
			var crop_w: float = minf(tex_w, crop_h)
			var crop_x: float = (tex_w - crop_w) * 0.5
			bust_atlas.region = Rect2(crop_x, 0.0, crop_w, crop_h)
			port_tr.texture = bust_atlas
		else:
			port_tr.texture = raw_port_tex
		port_tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		port_tr.offset_left = 3; port_tr.offset_top = 3
		port_tr.offset_right = -3; port_tr.offset_bottom = -3
		port_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		port_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		port_tr.modulate = Color.WHITE if is_cur else Color(0.82, 0.86, 0.88, 0.84)
		port_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h_btn.add_child(port_tr)
		if is_cur:
			var active_badge := Panel.new()
			active_badge.name = "HeroQuickActiveBadge"
			active_badge.custom_minimum_size = Vector2(14, 14)
			active_badge.size = Vector2(14, 14)
			active_badge.position = Vector2(28, 2)
			active_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var ab_sb := g._panel(Color("1a1406", 0.94), 7, g.GOLD)
			ab_sb.set_border_width_all(1)
			active_badge.add_theme_stylebox_override("panel", ab_sb)
			var ab_lbl := g._label("✓", 10, Color("fff5dc"), HORIZONTAL_ALIGNMENT_CENTER)
			ab_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			ab_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			ab_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			active_badge.add_child(ab_lbl)
			h_btn.add_child(active_badge)
		h_btn.tooltip_text = g.content.hero_name(other_h, g.lang)
		var target_hero: Dictionary = other_h
		g._bind_touch_guard(h_btn, func(): _request_hero_switch(target_hero))
		switch_row.add_child(h_btn)

	return panel

func _request_hero_switch(hero: Dictionary) -> void:
	var target_id: String = str(hero.get("id", ""))
	if target_id.is_empty() or g.profile.hero_class == target_id:
		return
	if g.overlay.get_node_or_null("HeroSwitchConfirmModal") != null:
		return

	var close := func():
		var stale: Node = g.overlay.get_node_or_null("HeroSwitchConfirmModal")
		if stale != null:
			if stale.get_parent() != null: stale.get_parent().remove_child(stale)
			stale.queue_free()

	var modal := g._modal_dialog("HeroSwitchConfirmModal", close)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var vp_w: int = int(g.get_viewport_rect().size.x)
	var panel := PanelContainer.new()
	panel.name = "HeroSwitchConfirmModalPanel"
	panel.custom_minimum_size = Vector2(mini(330, vp_w - 24), 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0b171c"), 14, g.GOLD))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	pad.add_child(col)

	var title_lbl := g._label(g.t("ui.hero_switch_confirm_title"), 16, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER, true)
	title_lbl.name = "HeroSwitchConfirmTitle"
	col.add_child(title_lbl)

	var hero_name_str: String = g.content.hero_name(hero, g.lang)
	var body_lbl := g._label(g.tf("ui.hero_switch_confirm_body", hero_name_str), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
	body_lbl.name = "HeroSwitchConfirmBody"
	col.add_child(body_lbl)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(buttons)

	var cancel_btn := g._button(g.t("ui.confirm_cancel"), close, Color("1b2a30"), Vector2(110, 44))
	cancel_btn.name = "HeroSwitchConfirmCancelBtn"
	buttons.add_child(cancel_btn)

	var target_deck: Array = hero.get("deck", [])
	var target_relic: String = str(hero.get("relic", ""))
	var ok_btn := g._button(g.t("ui.confirm_ok"), func():
		close.call()
		g.profile.hero_class = target_id
		g.profile.deck = target_deck.duplicate()
		for cid in target_deck:
			g.profile.collection[cid] = maxi(int(g.profile.collection.get(cid, 0)), target_deck.count(cid))
			g._mark_discovered("cards", str(cid))
		if not (g.profile.get("deck_presets") is Dictionary):
			g.profile.deck_presets = {}
		g.profile.deck_presets[str(int(g.profile.get("active_deck_preset", 1)))] = g.profile.deck.duplicate()
		g._deck_entry_snapshot = g.profile.deck.duplicate()
		if not target_relic.is_empty():
			if not g.profile.relics.has(target_relic):
				g.profile.relics.append(target_relic)
			g._mark_discovered("relics", target_relic)
		SpiritSave.write(g.profile)
		g._haptic("heavy")
		g._toast(g.tf("ui.hero_selected_toast", hero_name_str), g.GOLD)
		show_camp()
	, g.GOLD.darkened(0.55), Vector2(110, 44))
	ok_btn.name = "HeroSwitchConfirmOkBtn"
	buttons.add_child(ok_btn)

func _build_camp_character(list: VBoxContainer) -> void:
	list.add_child(_hero_spotlight_section())
	list.add_child(_account_panel())
	list.add_child(_prestige_titles_section())
	list.add_child(_sanctuary_garden_section())
	list.add_child(_herb_garden_and_cauldron_section())
	list.add_child(_spiritual_roots_section())
	list.add_child(_astral_roots_section())
	list.add_child(_meridian_cultivation_section())
	list.add_child(_hero_archetypes_section())
	list.add_child(_cultivation_realm_section())
	list.add_child(_training_dummy_section())
	list.add_child(_hero_skins_section())
	list.add_child(_hexagram_divination_section())

# "Modes you enter". Four bands, and every mode lives in exactly one of them — the list used to be
# 13 ungrouped cards where, for example, the leaderboard entry point sat next to a boss gauntlet
# with nothing saying they belonged to different kinds of play. Band accents are the same colours
# their member sections already use, so the grouping reads without adding a second colour language.
const CHALLENGE_BANDS: Array = [
	["daily", "ui.challenges_group_daily", "ffb765"],
	["competitive", "ui.challenges_group_competitive", "dab56e"],
	["endgame", "ui.challenges_group_endgame", "c9a6ff"],
	["practice", "ui.challenges_group_practice", "5ec9d6"],
]

func _build_camp_challenges(list: VBoxContainer) -> void:
	# Daily: the two tracks on a reset timer.
	list.add_child(_challenge_band_header("daily"))
	list.add_child(_daily_trial_section())
	list.add_child(_weekly_challenge_section())
	# Competitive: the two things that compare you against other players. Stacked as one row —
	# separately they were two nearly-empty panels that each burned a full 96pt of vertical space
	# on a screen that already ran to four heights.
	list.add_child(_challenge_band_header("competitive"))
	list.add_child(_challenge_companion_row([_leaderboard_entry_section(), _friends_section()]))
	# Endgame: everything gated behind a deep campaign clear.
	list.add_child(_challenge_band_header("endgame"))
	list.add_child(_world_event_section())
	list.add_child(_phantom_arena_section())
	list.add_child(_draft_arena_section())
	list.add_child(_boss_rush_section())
	list.add_child(_curse_run_section())
	list.add_child(_abyss_section())
	list.add_child(_samsara_section())
	list.add_child(_endless_pagoda_section())
	# Practice & tuning: nothing here is a permanent run — the difficulty ladder changes what the
	# campaign above does, and the sandbox is a throwaway bout.
	list.add_child(_challenge_band_header("practice"))
	list.add_child(_difficulty_tier_section())
	list.add_child(_sandbox_section())
	list.add_child(_lethal_puzzles_section())

func _challenge_band_header(band_id: String) -> Control:
	var accent := g.GOLD
	var label_key := ""
	for entry in CHALLENGE_BANDS:
		if str(entry[0]) == band_id:
			label_key = str(entry[1])
			accent = Color(str(entry[2]))
	var box := VBoxContainer.new()
	box.name = "ChallengeBand_%s" % band_id
	box.add_theme_constant_override("separation", 5)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	var rule_l := ColorRect.new()
	rule_l.custom_minimum_size = Vector2(0, 1)
	rule_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule_l.color = Color(accent.r, accent.g, accent.b, 0.35)
	rule_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rule_l)
	var title := g._label(g.t(label_key), 12, accent)
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(title)
	var rule_r := ColorRect.new()
	rule_r.custom_minimum_size = Vector2(0, 1)
	rule_r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rule_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule_r.color = Color(accent.r, accent.g, accent.b, 0.35)
	rule_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(rule_r)
	box.add_child(row)
	return box

func _challenge_companion_row(panels: Array) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for p in panels:
		var panel := p as Control
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(panel)
	return row

# "What you've earned": the Compendium entry point plus the actual relics owned right now —
# the Compendium already covers cards/gear/runes/bestiary/achievements, so relics-in-hand
# stays here as the one collection view that's about current loadout, not lifetime discovery.
func _build_camp_collection(list: VBoxContainer) -> void:
	list.add_child(_compendium_section())
	list.add_child(_card_fusion_section())
	list.add_child(_bestiary_section())
	list.add_child(_relics_section())

func _difficulty_tier_section() -> Control:
	var unlocked := int(g.profile.unlocked) >= 25
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 8)
	var tier_label := g.t("ui.camp_tier_a6_name") if int(g.profile.difficulty) == 6 else g.tf("ui.camp_tier", g.profile.difficulty)
	section.add_child(g._label(tier_label, 17, g.JADE if unlocked else g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	if not unlocked:
		section.add_child(g._locked_label_row(g.t("ui.lock_clears_ch5"), 10, Color("ff9868"), Color("ff9868"), HORIZONTAL_ALIGNMENT_CENTER, true))
		return section
	# C2: each Samsara cycle raises the max selectable tier by one past the original A0-A5
	# ceiling (see content.difficulty_modifier() for why tier now actually matters — it used
	# to be purely cosmetic). HFlowContainer instead of HBoxContainer so an arbitrary number
	# of tiers (a player who cycles through samsara many times) wraps onto more rows instead of
	# squeezing ever-thinner on a fixed 390px-wide screen. Uncapped rather than a flat "A6 once
	# and never again" ceiling, so a later samsara cycle keeps raising the stakes instead of
	# repeating the same A6 tier forever.
	var max_tier: int = 5 + int(g.profile.get("samsara_count", 0))
	# Only reveal tiers the player has actually earned instead of opening all of A0-A5 (and any
	# samsara-extended tiers) the instant this section's own overall gate unlocks — A5 alone is
	# +60% enemy HP and +5 flat damage (see content.difficulty_modifier()), a real risk to hand a
	# player only 25 stages in with no guardrail at all. maxi() against profile.difficulty
	# grandfathers in whatever a player already selected under the old all-at-once behavior (or
	# any samsara-extended tier past 5, which is its own much stronger gate) — this can only ever
	# reveal tiers going forward, never retroactively hide one a player already has active.
	var eligible_max_tier: int = int(g.profile.difficulty)
	for t in range(1, max_tier + 1):
		if int(g.profile.unlocked) >= g.content.difficulty_tier_unlock_stage(t):
			eligible_max_tier = maxi(eligible_max_tier, t)
	eligible_max_tier = mini(eligible_max_tier, max_tier)
	var row := HFlowContainer.new()
	row.name = "DifficultyTierRow"
	row.add_theme_constant_override("h_separation", 6)
	row.add_theme_constant_override("v_separation", 6)
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	for value in eligible_max_tier + 1:
		var button := g._button("A%d"%value, func(): g.profile.difficulty=value; g._check_feature_unlocks(); SpiritSave.write(g.profile); show_camp(), Color("245247") if value==g.profile.difficulty else Color("17363e"), Vector2(46,44))
		button.name = "DifficultyTierBtn_A%d" % value
		# A tier the player hasn't actually selected yet gets a small marker so a newly-earned
		# option doesn't just silently blend in among the others — the one-time toast from
		# _check_feature_unlocks() covers the moment it unlocks, this covers every visit after
		# until they actually try it.
		if value > int(g.profile.difficulty):
			g._add_notification_dot(button, Vector2(46, 40))
		row.add_child(button)
	section.add_child(row)
	# Capped at 5: a tier past 5 is samsara-gated (full 250-stage clear, not a stage threshold at
	# all — see ui.camp_tier_samsara_unlocked/ui.samsara_locked_desc below), and
	# difficulty_tier_unlock_stage() clamps any tier past the table's end to its last real entry
	# (200), so without this cap a player already at eligible_max_tier=5 with one samsara cycle
	# done (max_tier=6) would see a stale "clear stage 200" hint for a tier that stage progress
	# alone can never actually unlock.
	if eligible_max_tier < mini(5, max_tier):
		section.add_child(g._label(g.tf("ui.camp_tier_next_unlock", g.content.difficulty_tier_unlock_stage(eligible_max_tier + 1)), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))
	if max_tier > 5:
		section.add_child(g._label(g.tf("ui.camp_tier_samsara_unlocked", max_tier), 11, Color("ff6b9d"), HORIZONTAL_ALIGNMENT_CENTER, true))
	section.add_child(g._label(g.t("ui.camp_desc"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))
	return section

# C2: Samsara (轮回) — eligibility is deliberately just these two already-tracked signals (full
# 250-stage clear + challenge tier currently at the max tier this many samsara cycles have
# unlocked) rather than also gating on hero mastery level: mastery is per-hero, so gating on it
# would arbitrarily punish a player who tried multiple archetypes. profile.difficulty is a
# freely-switchable "what am I fighting at right now" setting rather than a per-tier clear
# ladder, so this reads as "cleared the whole campaign, and currently set to the hardest tier
# samsara has unlocked so far" rather than a literal historical proof of having beaten every
# stage specifically at that tier — the closest verifiable signal this save shape already has.
# The required tier itself escalates with samsara_count (content.difficulty_modifier() is what
# makes that requirement mean something now, rather than a free re-tap of the same button) —
# this replaces an earlier OR-based check (unlocked >= 249 OR difficulty >= 5) that became
# trivially true forever after the first cycle, letting every later one repeat off the same
# button with no re-escalation.
func _samsara_section() -> Control:
	var samsara_cnt: int = int(g.profile.get("samsara_count", 0))
	var required_tier: int = 5 + samsara_cnt
	var can_samsara: bool = int(g.profile.unlocked) >= 250 and int(g.profile.difficulty) >= required_tier
	var panel := PanelContainer.new()
	panel.name = "SamsaraSection"
	panel.add_theme_stylebox_override("panel", g._panel(Color("0f1922"), 10, g.JADE if can_samsara else Color("22363e")))

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	var title_row := HBoxContainer.new()
	title_row.add_child(g._label(g.t("ui.samsara_title"), 14, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	var realm_str: String = g.content.samsara_title(samsara_cnt, g.lang)
	var realm_lbl := g._label(g.tf("ui.samsara_realm_fmt", realm_str), 11, g.JADE, HORIZONTAL_ALIGNMENT_RIGHT)
	realm_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_row.add_child(realm_lbl)
	vbox.add_child(title_row)

	if samsara_cnt > 0:
		var bonus_box := VBoxContainer.new()
		bonus_box.name = "SamsaraBonusBox"
		bonus_box.add_theme_constant_override("separation", 2)
		bonus_box.add_child(g._label(g.tf("ui.samsara_count_fmt", samsara_cnt), 10, Color("80d4ff"), HORIZONTAL_ALIGNMENT_LEFT))
		var active_bonuses: Dictionary = g.content.samsara_bonuses(samsara_cnt)
		if active_bonuses.max_hp > 0:
			bonus_box.add_child(g._label(g.tf("ui.samsara_blessing_hp", active_bonuses.max_hp), 10, Color("76e59b")))
		if active_bonuses.starting_shield > 0:
			bonus_box.add_child(g._label(g.tf("ui.samsara_blessing_shield", active_bonuses.starting_shield), 10, Color("68c5ff")))
		if active_bonuses.turn1_draw > 0:
			bonus_box.add_child(g._label(g.tf("ui.samsara_blessing_draw", active_bonuses.turn1_draw), 10, Color("ffd860")))
		vbox.add_child(bonus_box)
	else:
		var sam_none_lbl := g._label(g.t("ui.samsara_none"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
		sam_none_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_child(sam_none_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	if can_samsara:
		var enter_btn := g._button(g.t("ui.samsara_enter_btn"), func(): g.show_samsara_modal(), Color("225046"), Vector2(140, 44))
		enter_btn.name = "SamsaraEnterBtn"
		btn_row.add_child(enter_btn)
	else:
		vbox.add_child(g._label(g.tf("ui.samsara_locked_desc", required_tier), 11, Color("ff9868"), HORIZONTAL_ALIGNMENT_LEFT, true))

	var lb_btn := g._button(g.t("ui.leaderboard_open"), func(): show_leaderboard("samsara"), Color("1a3c48"), Vector2(100, 44))
	lb_btn.name = "SamsaraLeaderboardBtn"
	btn_row.add_child(lb_btn)
	vbox.add_child(btn_row)

	return panel

func _relics_section() -> Control:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 8)
	section.add_child(g._label(g.tf("ui.camp_relics", g.profile.relics.size()), 14, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	if g.profile.relics.is_empty():
		section.add_child(g._label(g.t("ui.relic_none"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		return section
	for id in g.profile.relics:
		var relic := g.content.relic(id)
		if relic.is_empty(): continue
		var color := Color(relic.color)
		var row_panel := Panel.new()
		row_panel.custom_minimum_size.y = 56
		row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_panel.add_theme_stylebox_override("panel", g._panel(Color("12262b"), 12, color))
		section.add_child(row_panel)
		var pad := MarginContainer.new()
		pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % side, 10)
		row_panel.add_child(pad)
		var relic_row := HBoxContainer.new()
		relic_row.add_theme_constant_override("separation", 10)
		pad.add_child(relic_row)
		var holder := CenterContainer.new()
		holder.add_child(g._relic_icon_badge(relic, color, 38))
		relic_row.add_child(holder)
		var texts := VBoxContainer.new()
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_theme_constant_override("separation", 1)
		relic_row.add_child(texts)
		texts.add_child(g._label(g._relic_name(relic), 12, g.TEXT))
		texts.add_child(g._label(g._relic_detail(relic), 11, color, HORIZONTAL_ALIGNMENT_LEFT, true))
	var active_resonances: Array[Dictionary] = g.content.active_relic_resonances(g.profile.relics)
	if not active_resonances.is_empty():
		section.add_child(g._spacer(4))
		section.add_child(g._label(g.t("ui.relic_resonance_active"), 13, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
		for res in active_resonances:
			var res_color := Color(res.color)
			var res_panel := Panel.new()
			res_panel.name = "ResonanceRow_%s" % str(res.get("id", ""))
			res_panel.custom_minimum_size.y = 56
			res_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var res_style := g._panel(Color("162024"), 12, res_color)
			res_style.border_width_left = 2; res_style.border_width_right = 2; res_style.border_width_top = 2; res_style.border_width_bottom = 2
			res_panel.add_theme_stylebox_override("panel", res_style)
			section.add_child(res_panel)

			var res_pad := MarginContainer.new()
			res_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			for side in ["left", "right"]: res_pad.add_theme_constant_override("margin_%s" % side, 10)
			res_panel.add_child(res_pad)

			var res_row := HBoxContainer.new()
			res_row.add_theme_constant_override("separation", 10)
			res_pad.add_child(res_row)

			var res_holder := CenterContainer.new()
			res_holder.add_child(g._relic_resonance_badge(res, res_color, 38))
			res_row.add_child(res_holder)

			var res_texts := VBoxContainer.new()
			res_texts.alignment = BoxContainer.ALIGNMENT_CENTER
			res_texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			res_texts.add_theme_constant_override("separation", 1)
			res_row.add_child(res_texts)

			res_texts.add_child(g._label(g._relic_resonance_name(res) + "  ✦", 12, g.GOLD))
			res_texts.add_child(g._label(g._relic_resonance_detail(res), 11, res_color, HORIZONTAL_ALIGNMENT_LEFT, true))
	return section

func _compendium_section() -> Control:
	var unlocked := int(g.profile.unlocked) >= 5
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, 64)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var border_col := Color("8ff5cf") if unlocked else Color("2a3d42")
	panel.add_theme_stylebox_override("panel", g._panel(Color("142418") if unlocked else Color("101a1c"), 14, border_col))

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 10)
	panel.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	pad.add_child(row)

	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override("separation", 2)
	row.add_child(texts)
	texts.add_child(g._label(g.t("ui.compendium_title"), 15, Color("8ff5cf") if unlocked else g.MUTED))
	if unlocked:
		var totals := g._compendium_totals()
		texts.add_child(g._label(g.tf("ui.compendium_progress", [totals.x, totals.y]), 11, g.MUTED))
	else:
		texts.add_child(g._locked_label_row(g.t("ui.lock_clears_ch1"), 10, Color("ff9868")))

	var open_btn := g._button(g.t("ui.compendium_open_btn") if unlocked else "", show_compendium, Color("1e4a35") if unlocked else Color("162428"), Vector2(0, 44))
	open_btn.name = "CompendiumOpenBtn"
	open_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	open_btn.disabled = not unlocked
	if not unlocked:
		g._apply_locked_button_content(open_btn, g.t("ui.locked"), 11, g.MUTED, 11.0)
	else:
		open_btn.set_meta("locked", false)
	row.add_child(open_btn)

	return panel

func _split_horizontal_gradient(bg_color: Color) -> GradientTexture2D:
	var grad := Gradient.new()
	grad.colors = PackedColorArray([bg_color, bg_color, Color(bg_color.r, bg_color.g, bg_color.b, 0.0)])
	grad.offsets = PackedFloat32Array([0.0, 0.56, 0.84])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(1.0, 0.0)
	tex.width = 256
	tex.height = 16
	return tex

func _procedural_band_texture(bg_color: Color, accent: Color) -> Texture2D:
	var grad := Gradient.new()
	var deep: Color = bg_color.darkened(0.35)
	var lift: Color = Color(
		lerpf(bg_color.r, accent.r, 0.35),
		lerpf(bg_color.g, accent.g, 0.35),
		lerpf(bg_color.b, accent.b, 0.35))
	grad.colors = PackedColorArray([deep, lift, deep])
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	# Diagonal rather than vertical so no two of these read as the same flat wash, and so the
	# scrim overlay in _split_card_frame() has something to fall off against.
	tex.fill_from = Vector2(0.0, 0.0)
	tex.fill_to = Vector2(1.0, 1.0)
	tex.width = 128
	tex.height = 72
	return tex

func _split_card_frame(banner_path: String, unlocked: bool, bg_color: Color, border_color: Color, min_height: float = 126.0) -> Dictionary:
	var panel := PanelContainer.new()
	panel.clip_contents = true
	panel.custom_minimum_size = Vector2(0, min_height)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(bg_color, 14, border_color))

	# 1. Art Background (Full rect, STRETCH_KEEP_ASPECT_COVERED)
	var banner := TextureRect.new()
	banner.name = "BannerBg"
	if not banner_path.is_empty() and ResourceLoader.exists(banner_path):
		banner.texture = load(banner_path)
	else:
		# Two of the eight challenge cards — World Event and Curse Run — reference banner files that
		# are not in the repo (verified: every other res:// asset literal resolves; these two, and
		# only these two, do not). They used to fall through to a bare flat panel, so those two
		# modes rendered as empty rectangles next to seven painted ones. Borrowing another mode's
		# painting is what made the leaderboard card look duplicated, so the fallback here is
		# generated from the section's OWN border colour instead: every artless card gets a
		# distinct diagonal wash with no second file, and the moment real art is added the
		# ResourceLoader.exists() branch above takes over with no code change.
		banner.texture = _procedural_band_texture(bg_color, border_color)
	banner.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	banner.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.modulate = Color(1.0, 1.0, 1.0, 0.95) if unlocked else Color(0.45, 0.45, 0.5, 0.35)
	panel.add_child(banner)

	# 2. Left-to-Right Horizontal Fade Scrim (Dark solid on left 46%, soft fade 46%-74%, transparent 74%-100%)
	var scrim := TextureRect.new()
	scrim.name = "SplitScrim"
	scrim.texture = _split_horizontal_gradient(bg_color)
	scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	scrim.stretch_mode = TextureRect.STRETCH_SCALE
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(scrim)

	# 3. Content Pad: Left info column + Right spacer
	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pad.add_theme_constant_override("margin_left", 14)
	pad.add_theme_constant_override("margin_right", 12)
	pad.add_theme_constant_override("margin_top", 10)
	pad.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(pad)

	var hsplit := HBoxContainer.new()
	hsplit.add_theme_constant_override("separation", 8)
	pad.add_child(hsplit)

	var left_stack := VBoxContainer.new()
	left_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_stack.size_flags_stretch_ratio = 1.35
	left_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	left_stack.add_theme_constant_override("separation", 4)
	hsplit.add_child(left_stack)

	var right_spacer := Control.new()
	right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_spacer.size_flags_stretch_ratio = 0.95
	right_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hsplit.add_child(right_spacer)

	return {"panel": panel, "left": left_stack, "bg": banner}

func _phantom_arena_section() -> Control:
	g._ensure_phantom_arena_current()
	var arena: Dictionary = g.profile.get("phantom_arena", {})
	var wins: int = int(arena.get("wins_today", 0))
	var claimed: bool = bool(arena.get("claimed_today", false))
	var bg_col := Color("142226")
	var border_col := g.JADE
	var frame := _split_card_frame("res://assets/banners/banner_phantom_arena.png", true, bg_col, border_col, 120.0)
	var panel: PanelContainer = frame.panel
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.t("ui.phantom_arena_title"), 15, g.JADE, HORIZONTAL_ALIGNMENT_LEFT))
	left.add_child(g._label(g.t("ui.phantom_arena_sub"), 11, Color("bde8df"), HORIZONTAL_ALIGNMENT_LEFT, true))

	var stats := HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_BEGIN
	stats.add_theme_constant_override("separation", 10)
	stats.add_child(g._label(g.tf("ui.phantom_arena_daily_won", wins), 10, g.GOLD))
	left.add_child(stats)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	var enter_btn := g._button(g.t("ui.phantom_arena_challenge"), begin_phantom_arena, Color("1e4a42"), Vector2(130, 44))
	enter_btn.name = "PhantomArenaEnterBtn"
	enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	btn_row.add_child(enter_btn)

	if wins >= 1:
		var claim_btn := g._button(g.t("ui.phantom_arena_claimed") if claimed else g.t("ui.phantom_arena_claim_box"), func():
			if not claimed:
				arena.claimed_today = true
				g.profile.phantom_arena = arena
				var reward_gold := 100 + int(g.profile.unlocked) * 5
				g.profile.gold += reward_gold
				SpiritSave.write(g.profile)
				g._toast(g.tf("ui.phantom_arena_chest_toast", reward_gold), g.GOLD)
				show_challenges()
		, g.GOLD, Vector2(130, 44))
		claim_btn.name = "PhantomArenaClaimBtn"
		claim_btn.disabled = claimed
		btn_row.add_child(claim_btn)

	left.add_child(btn_row)

	var imprint_btn := g._button(g.t("ui.arena_upload_guard"), func():
		var guard_name: String = str(g.profile.get("account", {}).get("name", "")).strip_edges()
		if guard_name.is_empty():
			guard_name = str(g.profile.get("player_name", "")).strip_edges()
		if guard_name.is_empty():
			guard_name = g.t("ui.default_player_name")
		var guard: Dictionary = {
			"name": guard_name,
			"hero": str(g.profile.get("hero_class", "fox_spirit")),
			"deck": g.profile.get("deck", []).duplicate(true),
			"equipment": g.profile.get("equipment_slots", {}).duplicate(true),
			"power": int(g.profile.get("unlocked", 1)) * 10 + g.profile.get("deck", []).size() * 5,
			"updated_at": int(Time.get_unix_time_from_system()),
		}
		g.profile.phantom_guard = guard
		SpiritSave.write(g.profile)
		SupabaseClient.queue_sync_action(g.profile, "imprint_guard", guard)
		if SupabaseClient.is_authenticated():
			SupabaseClient.flush_sync_queue(g.profile, g)
		g._toast(g.t("ui.arena_guard_updated"), g.JADE)
	, Color("2d1a45"), Vector2(160, 44))
	imprint_btn.name = "PhantomGuardImprintBtn"
	imprint_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(imprint_btn)

	return panel

# Phase 9 — World Events: unlike every other side mode's `enter → win/lose → gold` shape, which
# is active is a pure function of a rotating 4-week period (content.world_event_for_period()),
# not a choice or a daily/weekly reset roll. Repeatable at any time, like Phantom Arena/Sandbox,
# with a permanent per-event cosmetic badge (profile.world_event_record.badges) auto-granted on
# the first win of each period, mirroring Curse Run's own badge shape (Phase 8) rather than
# Phantom Arena's separate manual chest-claim button — one fewer button, and this file already
# has that exact "auto-grant on win" pattern proven out.
func _world_event_section() -> Control:
	g._ensure_world_event_current()
	var period: int = int(g.profile.world_event_record.get("period", 0))
	var ev: Dictionary = g.content.world_event_for_period(period)
	var badges: Array = g.profile.world_event_record.get("badges", [])
	var ev_color: Color = Color(str(ev.get("color", "ffffff")))
	var bg_col := Color("1a1420")
	var frame := _split_card_frame("res://assets/banners/banner_world_event.png", true, bg_col, ev_color, 132.0)
	var panel: PanelContainer = frame.panel
	panel.name = "WorldEventSection"
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.content.ui(str(ev.get("nameKey", "")), g.lang), 15, ev_color, HORIZONTAL_ALIGNMENT_LEFT))
	left.add_child(g._label(g.t("ui.world_event_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	left.add_child(g._label(g.content.ui(str(ev.get("descKey", "")), g.lang), 11, Color("d8c8ff"), HORIZONTAL_ALIGNMENT_LEFT, true))
	left.add_child(g._label(g.tf("ui.world_event_badges_fmt", badges.size()), 10, Color("ff6b9d")))

	var enter_btn := g._button(g.t("ui.world_event_enter"), begin_world_event_battle, ev_color.darkened(0.5), Vector2(140, 44))
	enter_btn.name = "WorldEventEnterBtn"
	enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(enter_btn)

	return panel

func begin_world_event_battle() -> void:
	g._ensure_world_event_current()
	var period: int = int(g.profile.world_event_record.get("period", 0))
	g._battle_screen.prepare_battle_session("world_event")
	var enc: Dictionary = g.content.world_event_encounter(period, int(g.profile.unlocked))
	g.current_stage = 0
	g.active_modifier = g.content.world_event_modifier(period)
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	var seed_val := g._battle_seed()
	g.combat.create(seed_val, enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	if g._mark_discovered("bestiary", str(enc.name)):
		g._grant_bestiary_discovery_bonus(enc)
	g.pre_battle_health = 60
	g.show_battle()
	g._maybe_end_turn()

func _daily_trial_section() -> Control:
	g._ensure_daily_trial_current()
	var unlocked := int(g.profile.unlocked) >= 5
	var bg_col := Color("1e1710") if unlocked else Color("141210")
	var border_col := Color("ffb765") if unlocked else Color("2a3d42")
	var dt_banner := "res://assets/banners/banner_daily_trial.png"
	var frame := _split_card_frame(dt_banner, unlocked, bg_col, border_col, 130.0)
	var panel: PanelContainer = frame.panel
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.t("ui.daily_trial_title"), 15, Color("ffb765") if unlocked else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if not unlocked:
		left.add_child(g._locked_label_row(g.t("ui.lock_clears_ch1"), 10, Color("ff9868"), Color("ff9868"), HORIZONTAL_ALIGNMENT_LEFT, true))
		var enter_btn := g._button("", begin_daily_trial, Color("2d2218"), Vector2(160, 44))
		enter_btn.name = "DailyTrialEnterBtn"
		enter_btn.disabled = true
		enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		g._apply_locked_button_content(enter_btn, g.t("ui.locked"), 11, g.MUTED, 11.0)
		left.add_child(enter_btn)
		return panel

	var tags: Array = g.content.daily_trial_tags(int(g.profile.daily_trial_record.day))
	var tag_names: Array = []
	for tag in tags: tag_names.append(g.content.ui(tag.nameKey, g.lang))
	var sep: String = ", " if g.lang == "en" else "、"
	left.add_child(g._label("%s: %s" % [g.t("ui.daily_trial_modifiers_title"), sep.join(tag_names)], 11, Color("ffd8a8"), HORIZONTAL_ALIGNMENT_LEFT, true))

	var stage_num: int = int(g.profile.daily_trial_record.stage)
	var stats := HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_BEGIN
	stats.add_theme_constant_override("separation", 8)
	stats.add_child(g._label(g.tf("ui.daily_trial_progress_fmt", stage_num), 10, g.GOLD))
	stats.add_child(g._label(g.tf("ui.daily_trial_best_fmt", int(g.profile.daily_trial_record.get("best_stage", 0))), 10, g.JADE))
	stats.add_child(g._label(g.tf("ui.daily_trial_streak_fmt", int(g.profile.daily_trial_record.get("streak", 0))), 10, Color("ff9868")))
	left.add_child(stats)
	left.add_child(_daily_trial_trend_chart())

	if stage_num >= SpiritContent.DAILY_TRIAL_STAGES:
		left.add_child(g._label(g.t("ui.daily_trial_done"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
		var lb_btn := g._button(g.t("ui.leaderboard_open"), func(): show_leaderboard("daily_trial"), Color("3d4b2e"), Vector2(160, 44))
		lb_btn.name = "DailyTrialLeaderboardBtn"
		lb_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		left.add_child(lb_btn)
	else:
		var btn_row := HBoxContainer.new()
		btn_row.add_theme_constant_override("separation", 8)
		var enter_btn := g._button(g.t("ui.daily_trial_enter"), begin_daily_trial, Color("6b4420"), Vector2(130, 44))
		enter_btn.name = "DailyTrialEnterBtn"
		btn_row.add_child(enter_btn)
		var lb_btn := g._button(g.t("ui.leaderboard_open"), func(): show_leaderboard("daily_trial"), Color("3d4b2e"), Vector2(100, 44))
		lb_btn.name = "DailyTrialLeaderboardBtn"
		btn_row.add_child(lb_btn)
		left.add_child(btn_row)

	return panel

# E1: a small bar-per-day trend chart over daily_trial_record.history (bounded to
# SpiritContent.DAILY_TRIAL_HISTORY_LIMIT entries — see _ensure_daily_trial_current()).
# Purely local data, no backend involved. Reuses the ProgressBar-as-a-styled-rect trick
# _stat_bar() already uses, just oriented vertically (FILL_BOTTOM_TO_TOP) instead of
# horizontally, since nothing in this codebase draws a real chart primitive yet.
func _daily_trial_trend_chart() -> Control:
	var box := VBoxContainer.new()
	box.name = "DailyTrialTrendChart"
	box.add_theme_constant_override("separation", 4)
	var title_lbl := g._label(g.t("ui.daily_trial_trend_title"), 10, Color("d8e6ea"), HORIZONTAL_ALIGNMENT_LEFT)
	title_lbl.name = "DailyTrialTrendTitle"
	title_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.75))
	title_lbl.add_theme_constant_override("shadow_offset_x", 1)
	title_lbl.add_theme_constant_override("shadow_offset_y", 1)
	box.add_child(title_lbl)

	var history: Array = g.profile.daily_trial_record.get("history", [])
	if history.is_empty():
		var empty_lbl := g._label(g.t("ui.daily_trial_trend_empty"), 10, Color("d8e6ea"), HORIZONTAL_ALIGNMENT_LEFT, true)
		empty_lbl.name = "DailyTrialTrendEmpty"
		empty_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.75))
		empty_lbl.add_theme_constant_override("shadow_offset_x", 1)
		empty_lbl.add_theme_constant_override("shadow_offset_y", 1)
		box.add_child(empty_lbl)
		return box

	var recent: Array = history.slice(maxi(0, history.size() - 14))
	var row := HBoxContainer.new()
	row.name = "DailyTrialTrendRow"
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_theme_constant_override("separation", 3)
	var chart_height := 28.0
	for entry in recent:
		var day_stage: int = int(entry.get("stage", 0))
		var full_clear: bool = day_stage >= SpiritContent.DAILY_TRIAL_STAGES
		var bar := ProgressBar.new()
		bar.name = "TrendBar_%d" % int(entry.get("day", 0))
		bar.custom_minimum_size = Vector2(10, chart_height)
		bar.max_value = float(SpiritContent.DAILY_TRIAL_STAGES)
		bar.value = clampf(float(day_stage), 0.0, float(SpiritContent.DAILY_TRIAL_STAGES))
		bar.fill_mode = ProgressBar.FILL_BOTTOM_TO_TOP
		bar.show_percentage = false
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_theme_stylebox_override("background", g._panel(Color(0.02, 0.06, 0.08, 0.85), 2, Color(0, 0, 0, 0.35)))
		bar.add_theme_stylebox_override("fill", g._panel(g.GOLD if full_clear else Color("ffb765"), 2))
		row.add_child(bar)
	box.add_child(row)
	return box

func _weekly_challenge_section() -> Control:
	g._ensure_weekly_challenge_current()
	var unlocked := int(g.profile.unlocked) >= 5
	var bg_col := Color("141c10") if unlocked else Color("141210")
	var border_col := Color("c8e065") if unlocked else Color("2a3d42")
	var wc_banner := "res://assets/banners/banner_weekly_challenge.png"
	var frame := _split_card_frame(wc_banner, unlocked, bg_col, border_col, 130.0)
	var panel: PanelContainer = frame.panel
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.t("ui.weekly_challenge_title"), 15, Color("c8e065") if unlocked else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if not unlocked:
		left.add_child(g._locked_label_row(g.t("ui.lock_clears_ch1"), 10, Color("ff9868"), Color("ff9868"), HORIZONTAL_ALIGNMENT_LEFT, true))
		var enter_btn := g._button("", begin_weekly_challenge, Color("2d2218"), Vector2(160, 44))
		enter_btn.name = "WeeklyChallengeEnterBtn"
		enter_btn.disabled = true
		enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		g._apply_locked_button_content(enter_btn, g.t("ui.locked"), 11, g.MUTED, 11.0)
		left.add_child(enter_btn)
		return panel

	var week: int = int(g.profile.weekly_challenge_record.week)
	var tag: Dictionary = g.content.weekly_challenge_tag(week)
	left.add_child(g._label("%s: %s" % [g.t("ui.weekly_challenge_modifier_title"), g.content.ui(tag.nameKey, g.lang)], 11, Color("e0f0a8"), HORIZONTAL_ALIGNMENT_LEFT, true))

	var stage_num: int = int(g.profile.weekly_challenge_record.stage)
	var stats := HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_BEGIN
	stats.add_theme_constant_override("separation", 8)
	stats.add_child(g._label(g.tf("ui.weekly_challenge_progress_fmt", stage_num), 10, g.GOLD))
	stats.add_child(g._label(g.tf("ui.weekly_challenge_best_fmt", int(g.profile.weekly_challenge_record.get("best_stage", 0))), 10, g.JADE))
	left.add_child(stats)

	if stage_num >= SpiritContent.WEEKLY_CHALLENGE_STAGES:
		left.add_child(g._label(g.t("ui.weekly_challenge_done"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	else:
		var enter_btn := g._button(g.t("ui.weekly_challenge_enter"), begin_weekly_challenge, Color("4a5c18"), Vector2(160, 44))
		enter_btn.name = "WeeklyChallengeEnterBtn"
		enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		left.add_child(enter_btn)

	return panel

func _hero_archetypes_section() -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.add_child(g._label(g.t("ui.hero_classes_title"), 15, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	var current_class_id: String = str(g.profile.get("hero_class", "fox_spirit"))
	for h in g.content.HERO_CLASSES:
		var is_selected: bool = h.id == current_class_id
		var art_pending: bool = bool(h.get("art_pending", false))
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(0, 124 if art_pending else 112)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var border_col: Color = g.GOLD if is_selected else Color("1a3d44")
		var p_style := StyleBoxFlat.new()
		p_style.bg_color = Color("15333a") if is_selected else Color("10242b")
		p_style.corner_radius_top_left = 12; p_style.corner_radius_top_right = 12
		p_style.corner_radius_bottom_left = 12; p_style.corner_radius_bottom_right = 12
		p_style.border_width_left = 2 if is_selected else 1
		p_style.border_width_right = 2 if is_selected else 1
		p_style.border_width_top = 2 if is_selected else 1
		p_style.border_width_bottom = 2 if is_selected else 1
		p_style.border_color = border_col
		if is_selected:
			p_style.shadow_color = Color(0.85, 0.70, 0.20, 0.25)
			p_style.shadow_size = 4
			p_style.shadow_offset = Vector2(0, 1)
		panel.add_theme_stylebox_override("panel", p_style)

		var pad := MarginContainer.new()
		pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 8)
		panel.add_child(pad)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		pad.add_child(row)

		var portrait := PanelContainer.new()
		portrait.custom_minimum_size = Vector2(50, 50)
		var port_style := g._panel(Color("091316"), 10, g.GOLD if is_selected else Color("2a4e58"))
		port_style.content_margin_left = 3; port_style.content_margin_right = 3
		port_style.content_margin_top = 3; port_style.content_margin_bottom = 3
		portrait.add_theme_stylebox_override("panel", port_style)
		var spr := TextureRect.new()
		spr.texture = g._get_character_texture(str(h.sprite))
		spr.custom_minimum_size = Vector2(44, 44)
		spr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		spr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# A borrowed portrait (see art_pending below) is deliberately desaturated/dimmed so it
		# never reads as "this new hero secretly looks like Stone Sentinel" — it reads as
		# "placeholder," which is what it is.
		if art_pending: spr.modulate = Color(0.6, 0.6, 0.6, 0.55)
		portrait.add_child(spr)
		row.add_child(portrait)

		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.add_theme_constant_override("separation", 2)
		row.add_child(texts)

		var name_str: String = g.content.hero_name(h, g.lang)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 4)
		name_row.add_child(g._label(name_str + ("  ✓" if is_selected else ""), 13, g.JADE if is_selected else g.TEXT))
		if h.id == "fox_spirit":
			var rec_badge := PanelContainer.new()
			rec_badge.name = "BeginnerRecBadge"
			rec_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var rec_style := g._panel(Color("2d2208"), 6, Color("ffd700"))
			rec_style.content_margin_left = 5
			rec_style.content_margin_right = 5
			rec_style.content_margin_top = 1
			rec_style.content_margin_bottom = 1
			rec_badge.add_theme_stylebox_override("panel", rec_style)
			rec_badge.add_child(g._label(g.t("ui.hero_rec_badge"), 10, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER))
			name_row.add_child(rec_badge)
		texts.add_child(name_row)
		if h.id == "fox_spirit":
			texts.add_child(g._label(g.t("ui.hero_rec_desc"), 10, Color("ffd8a8"), HORIZONTAL_ALIGNMENT_LEFT, true))
		texts.add_child(g._label(g.content.hero_desc(h, g.lang), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
		# This hero's mechanics and deck are fully implemented; only a unique painted portrait
		# is missing (the character atlas is a fixed 3x3 grid and all 9 cells are already
		# spoken for by the other 3 heroes and their shared enemy pool — see
		# Docs/GROWTH_ROADMAP.md's D3 note for what a real fix needs). Surfacing that honestly
		# in the UI beats silently reusing another hero's face and hoping nobody notices.
		if art_pending:
			texts.add_child(g._label(g.t("ui.hero_art_pending"), 10, Color("ff9868")))

		var hero_xp: int = int(g.profile.get("hero_masteries", {}).get(h.id, {}).get("xp", 0))
		var hero_level: int = g.content.mastery_level_for_xp(hero_xp)
		var mastery_line: String = g.tf("ui.mastery_level_fmt", hero_level)
		mastery_line += "  " + (g.t("ui.mastery_maxed") if hero_level >= 5 else g.tf("ui.mastery_progress_fmt", [hero_xp, g.content.mastery_xp_for_level(hero_level + 1)]))
		texts.add_child(g._label(mastery_line, 10, g.GOLD))
		var perk: Dictionary = g.content.mastery_perk(h.id, hero_level)
		if not perk.is_empty():
			texts.add_child(g._label("%s · %s" % [g.content.ui(perk.nameKey, g.lang), g.content.ui(perk.descKey, g.lang)], 10, Color("9fd8c9"), HORIZONTAL_ALIGNMENT_LEFT, true))

		var target_hero_arch: Dictionary = h
		var sel_btn := g._button("✓" if is_selected else g.t("ui.hero_class_select"), func():
			_request_hero_switch(target_hero_arch)
		, g.GOLD if is_selected else Color("1a3d44"), Vector2(76, 44))
		sel_btn.name = "HeroSelectBtn_%s" % str(h.id)
		sel_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sel_btn)

		box.add_child(panel)

	return box

func _abyss_section() -> Control:
	var unlocked := int(g.profile.unlocked) >= 10
	var bg_col := Color("1b1024") if unlocked else Color("141018")
	var border_col := Color("c79bff") if unlocked else Color("2a3d42")
	var frame := _split_card_frame("res://assets/banners/banner_abyss.png", unlocked, bg_col, border_col, 116.0)
	var panel: PanelContainer = frame.panel
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.t("ui.abyss_title"), 15, Color("e0b8ff") if unlocked else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if not unlocked:
		left.add_child(g._locked_label_row(g.t("ui.lock_clears_ch2"), 10, Color("ff9868"), Color("ff9868"), HORIZONTAL_ALIGNMENT_LEFT, true))
		var enter_btn := g._button("", begin_abyss_battle, Color("2d1b33"), Vector2(160, 44))
		enter_btn.name = "AbyssEnterBtn"
		enter_btn.disabled = true
		enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		g._apply_locked_button_content(enter_btn, g.t("ui.locked"), 11, g.MUTED, 11.0)
		left.add_child(enter_btn)
		return panel

	left.add_child(g._label(g.t("ui.abyss_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var floor_num: int = int(g.profile.get("abyss_floor", 1))
	var record_num: int = int(g.profile.get("abyss_record", 0))

	var stats := HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_BEGIN
	stats.add_theme_constant_override("separation", 12)
	stats.add_child(g._label(g.tf("ui.abyss_floor_fmt", floor_num), 10, g.GOLD))
	stats.add_child(g._label(g.tf("ui.abyss_record_fmt", record_num), 10, g.JADE))
	left.add_child(stats)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	var enter_btn := g._button(g.t("ui.abyss_enter"), begin_abyss_battle, Color("4a285d"), Vector2(130, 44))
	enter_btn.name = "AbyssEnterBtn"
	btn_row.add_child(enter_btn)
	var lb_btn := g._button(g.t("ui.leaderboard_open"), func(): show_leaderboard("abyss"), Color("38294a"), Vector2(100, 44))
	lb_btn.name = "AbyssLeaderboardBtn"
	btn_row.add_child(lb_btn)
	left.add_child(btn_row)

	return panel

# Refights real, already-cleared boss encounters back-to-back with no restore between fights
# beyond a small partial heal (same shape as Abyss), escalating each time the player cycles
# back through the same boss again — a genuine "how far can my current build carry me" test
# using the actual bosses fought in campaign, not a synthetic stat block like Abyss/Daily
# Trial/Weekly Challenge use.
func _boss_rush_section() -> Control:
	var unlocked := int(g.profile.unlocked) >= 5
	var bg_col := Color("241407") if unlocked else Color("181210")
	var border_col := Color("ff9a4c") if unlocked else Color("2a3d42")
	var frame := _split_card_frame("res://assets/banners/banner_boss_rush.png", unlocked, bg_col, border_col, 116.0)
	var panel: PanelContainer = frame.panel
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.t("ui.boss_rush_title"), 15, g.EMBER if unlocked else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if not unlocked:
		left.add_child(g._locked_label_row(g.t("ui.lock_clears_ch1"), 10, Color("ff9868"), Color("ff9868"), HORIZONTAL_ALIGNMENT_LEFT, true))
		var enter_btn := g._button("", begin_boss_rush_battle, Color("2d1f14"), Vector2(160, 44))
		enter_btn.name = "BossRushEnterBtn"
		enter_btn.disabled = true
		enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		g._apply_locked_button_content(enter_btn, g.t("ui.locked"), 11, g.MUTED, 11.0)
		left.add_child(enter_btn)
		return panel

	left.add_child(g._label(g.t("ui.boss_rush_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var floor_num: int = int(g.profile.get("boss_rush_floor", 1))
	var record_num: int = int(g.profile.get("boss_rush_record", 0))

	var stats := HBoxContainer.new()
	stats.alignment = BoxContainer.ALIGNMENT_BEGIN
	stats.add_theme_constant_override("separation", 12)
	stats.add_child(g._label(g.tf("ui.boss_rush_floor_fmt", floor_num), 10, g.GOLD))
	stats.add_child(g._label(g.tf("ui.boss_rush_record_fmt", record_num), 10, g.JADE))
	stats.add_child(g._label(g.tf("ui.pagoda_record_fmt", int(g.profile.get("pagoda_highest_floor", 1))), 10, Color("38bdf8")))
	left.add_child(stats)

	var enter_btn := g._button(g.t("ui.boss_rush_enter"), begin_boss_rush_battle, Color("6b3410"), Vector2(160, 44))
	enter_btn.name = "BossRushEnterBtn"
	enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(enter_btn)

	return panel

func begin_boss_rush_battle() -> void:
	var boss_indices: Array = g.content.boss_rush_boss_indices(int(g.profile.unlocked))
	if boss_indices.is_empty():
		g._toast(g.t("ui.boss_rush_no_boss"))
		return
	var floor_num: int = int(g.profile.get("boss_rush_floor", 1))
	var idx: int = int(boss_indices[(floor_num - 1) % boss_indices.size()])
	# Every full cycle back through the same set of bosses ramps health/damage further, so the
	# mode stays a real test instead of a static loop once a player has beaten every boss once.
	var loop: int = (floor_num - 1) / boss_indices.size()
	g._battle_screen.prepare_battle_session("boss_rush")
	g.current_stage = idx
	var seed := g._battle_seed()
	g.active_modifier = {
		"id": "boss_rush", "name": "连战淬炼", "name_en": "Gauntlet Tempering",
		"detail": "敌人生命 +%d%%，攻击 +%d" % [int(loop * 25), loop], "detail_en": "Enemy HP +%d%%, ATK +%d" % [int(loop * 25), loop],
		"health_scale": 1.0 + float(loop) * 0.25, "damage_bonus": loop, "reward_scale": 1.5,
	}
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	g.combat.create(seed, g.content.encounters[idx], g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	if g._mark_discovered("bestiary", str(g.content.encounters[idx].name)):
		g._grant_bestiary_discovery_bonus(g.content.encounters[idx])
	g.pre_battle_health = 60
	g.show_battle()
	g._maybe_end_turn()

# Phase 8: Curse Run — an opt-in, self-selected handicap (SpiritContent.MUTATORS) fought as an
# escalating floor gauntlet, reusing content.abyss_encounter()'s own scaling rather than a new
# formula. Progress (floor/record) is tracked per mutator id, not shared, since switching from
# an easy mutator to e.g. Glass Cannon at a high floor would otherwise dump a fragile 30-max-HP
# build straight into a floor scaled for a full-HP one. A loss costs only the attempt, same
# "attempt vs. run" split every other side mode here already uses (see _leave_battle()).
func _curse_run_section() -> Control:
	var unlocked: bool = int(g.profile.difficulty) >= 2
	var bg_col := Color("1a1020") if unlocked else Color("181210")
	var border_col := Color("c9a6ff") if unlocked else Color("2a3d42")
	var frame := _split_card_frame("res://assets/banners/banner_curse_run.png", unlocked, bg_col, border_col, 196.0)
	var panel: PanelContainer = frame.panel
	panel.name = "CurseRunSection"
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.t("ui.curse_run_title"), 15, Color("c9a6ff") if unlocked else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	if not unlocked:
		left.add_child(g._locked_label_row(g.t("ui.curse_run_locked"), 10, Color("ff9868"), Color("ff9868"), HORIZONTAL_ALIGNMENT_LEFT, true))
		var enter_btn := g._button("", begin_curse_run_battle, Color("221a2a"), Vector2(160, 44))
		enter_btn.name = "CurseRunEnterBtn"
		enter_btn.disabled = true
		enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		g._apply_locked_button_content(enter_btn, g.t("ui.locked"), 11, g.MUTED, 11.0)
		left.add_child(enter_btn)
		return panel

	left.add_child(g._label(g.t("ui.curse_run_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var curse_run: Dictionary = g.profile.get("curse_run", {})
	var selected_id: String = str(curse_run.get("selected", ""))
	var cleared: Array = curse_run.get("cleared", [])

	var picker := HFlowContainer.new()
	picker.name = "CurseRunPicker"
	picker.add_theme_constant_override("h_separation", 6)
	picker.add_theme_constant_override("v_separation", 6)
	for m in SpiritContent.MUTATORS:
		var mid: String = str(m.id)
		var is_sel: bool = mid == selected_id
		var badge_text: String = ("✓ " if cleared.has(mid) else "") + g.content.ui(str(m.nameKey), g.lang)
		var mbtn := g._button(badge_text, func(): _select_curse_mutator(mid), Color(str(m.color)).darkened(0.15 if is_sel else 0.7), Vector2(44, 44))
		mbtn.name = "CurseMutatorBtn_%s" % mid
		if is_sel: mbtn.add_theme_color_override("font_color", Color.BLACK)
		picker.add_child(mbtn)
	left.add_child(picker)

	if selected_id.is_empty():
		left.add_child(g._label(g.t("ui.curse_run_choose"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	else:
		var sel: Dictionary = g.content.mutator(selected_id)
		left.add_child(g._label(g.content.ui(str(sel.get("descKey", "")), g.lang), 10, Color("d8c8ff"), HORIZONTAL_ALIGNMENT_LEFT, true))
		var floor_num: int = int(curse_run.get("floors", {}).get(selected_id, 1))
		var record_num: int = int(curse_run.get("records", {}).get(selected_id, 0))
		var stats := HBoxContainer.new()
		stats.add_theme_constant_override("separation", 12)
		stats.add_child(g._label(g.tf("ui.curse_run_floor_fmt", floor_num), 10, g.GOLD))
		stats.add_child(g._label(g.tf("ui.curse_run_record_fmt", record_num), 10, g.JADE))
		left.add_child(stats)

	left.add_child(g._label(g.tf("ui.curse_run_cleared_fmt", cleared.size()), 10, Color("ff6b9d")))

	var enter_btn := g._button(g.t("ui.curse_run_enter"), begin_curse_run_battle, Color("4a285d"), Vector2(160, 44))
	enter_btn.name = "CurseRunEnterBtn"
	enter_btn.disabled = selected_id.is_empty()
	enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(enter_btn)

	return panel

func _select_curse_mutator(id: String) -> void:
	var curse_run: Dictionary = g.profile.get("curse_run", {})
	curse_run.selected = id
	g.profile.curse_run = curse_run
	SpiritSave.write(g.profile)
	show_challenges()

func begin_curse_run_battle() -> void:
	var curse_run: Dictionary = g.profile.get("curse_run", {})
	var selected: String = str(curse_run.get("selected", ""))
	var m: Dictionary = g.content.mutator(selected)
	if m.is_empty():
		g._toast(g.t("ui.curse_run_choose"))
		return
	g._battle_screen.prepare_battle_session("curse_run")
	var floor_num: int = int(curse_run.get("floors", {}).get(selected, 1))
	g.current_stage = 0
	var enc: Dictionary = g.content.abyss_encounter(floor_num)
	var seed := g._battle_seed()
	# active_modifier doubles as the modifier dict combat.create() reads (player_max_hp,
	# player_dmg_mult, energy_cap, mirror_hp, extra_enemy, damage_mult, no_heal, draw_penalty —
	# whichever the selected mutator carries) and the battle screen's modifier badge, which
	# reads name/name_en/detail/detail_en unconditionally (see content.daily_trial_modifier()'s
	# own trap note on this exact requirement).
	g.active_modifier = m.duplicate(true)
	g.active_modifier["name"] = g.content.ui(str(m.get("nameKey", "")), "zh-Hans")
	g.active_modifier["name_en"] = g.content.ui(str(m.get("nameKey", "")), "en")
	g.active_modifier["detail"] = g.content.ui(str(m.get("descKey", "")), "zh-Hans")
	g.active_modifier["detail_en"] = g.content.ui(str(m.get("descKey", "")), "en")
	# Haunted Deck/Ironclad Will are deliberately handled here rather than as combat.gd modifier
	# keys — one is a deck-composition change, the other an equipment-list change, neither of
	# which combat.gd needs its own generic hook for when the call site can just build the right
	# input in the first place.
	var deck: Array = g.profile.deck.duplicate()
	if m.get("haunted_deck", false): deck.append("decay_blight")
	var relics_for_run: Array = [] if m.get("no_relics", false) else g.profile.relics
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	g.combat.create(seed, enc, deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, relics_for_run, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	if g._mark_discovered("bestiary", str(enc.name)):
		g._grant_bestiary_discovery_bonus(enc)
	g.pre_battle_health = 60
	g.show_battle()
	g._maybe_end_turn()

# A zero-stakes practice bout against any stage the player has genuinely already reached
# (chapter*5 <= unlocked, the same frontier the map itself gates on) — always full health so a
# rough campaign run never carries into the test, no rewards so a repeated loss/win here can't
# be farmed, and profile.health is left completely untouched on the way out (_leave_battle and
# _advance_to_reward both special-case in_sandbox before either would write to it).
func _sandbox_section() -> Control:
	var bg_col := Color("0b181c")
	var border_col := Color("5ec9d6")
	var frame := _split_card_frame("res://assets/banners/banner_sandbox.png", true, bg_col, border_col, 130.0)
	var panel: PanelContainer = frame.panel
	panel.name = "SandboxSection"
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.t("ui.sandbox_title"), 15, Color("7fe3ee"), HORIZONTAL_ALIGNMENT_LEFT))
	left.add_child(g._label(g.t("ui.sandbox_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var max_stage: int = mini(int(g.profile.unlocked), g.content.encounters.size() - 1)
	g.sandbox_stage = clampi(g.sandbox_stage, 0, max_stage)

	var picker := HBoxContainer.new()
	picker.alignment = BoxContainer.ALIGNMENT_BEGIN
	picker.add_theme_constant_override("separation", 8)
	var prev_btn := g._button("◀", func(): g.sandbox_stage = maxi(0, g.sandbox_stage - 1); show_camp(), Color("17363e"), Vector2(44, 44))
	prev_btn.name = "SandboxPrevBtn"
	prev_btn.disabled = g.sandbox_stage <= 0
	picker.add_child(prev_btn)
	var stage_lbl := g._label(g.content.stage_name(g.sandbox_stage, g.lang), 11, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	stage_lbl.name = "SandboxStageLabel"
	stage_lbl.custom_minimum_size = Vector2(110, 0)
	picker.add_child(stage_lbl)
	var next_btn := g._button("▶", func(): g.sandbox_stage = mini(max_stage, g.sandbox_stage + 1); show_camp(), Color("17363e"), Vector2(44, 44))
	next_btn.name = "SandboxNextBtn"
	next_btn.disabled = g.sandbox_stage >= max_stage
	picker.add_child(next_btn)
	left.add_child(picker)

	var enter_btn := g._button(g.t("ui.sandbox_enter"), func(): begin_sandbox_battle(g.sandbox_stage), Color("0f4a52"), Vector2(160, 44))
	enter_btn.name = "SandboxEnterBtn"
	enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(enter_btn)

	return panel

func begin_sandbox_battle(stage: int) -> void:
	g._battle_screen.prepare_battle_session("sandbox")
	g.current_stage = clampi(stage, 0, mini(int(g.profile.unlocked), g.content.encounters.size() - 1))
	var seed := g._battle_seed()
	g.active_modifier = {}
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	# Always a fresh 60 HP (SpiritCombat.create's own baseline before relic/mastery bonuses),
	# never the player's real current health — a practice bout should never be handicapped by
	# whatever state the live campaign run happens to be in.
	g.combat.create(seed, g.content.encounters[g.current_stage], g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(false), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	g.show_battle()
	g._maybe_end_turn()

func begin_abyss_battle() -> void:
	g._maybe_show_tutorial("abyss")
	g._battle_screen.prepare_battle_session("abyss")
	var floor_num: int = int(g.profile.get("abyss_floor", 1))
	var enc: Dictionary = g.content.abyss_encounter(floor_num)
	g.current_stage = 0
	var seed := g._battle_seed()
	g.active_modifier = g._modifier(seed, floor_num)
	g.active_modifier["boons"] = g.profile.get("abyss_boons", []).duplicate()
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	g.combat.create(seed, enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	if g._mark_discovered("bestiary", str(enc.name)):
		g._grant_bestiary_discovery_bonus(enc)
	g.pre_battle_health = 60
	g.show_battle()
	g._maybe_end_turn()

func begin_phantom_arena() -> void:
	g._ensure_phantom_arena_current()
	var arena: Dictionary = g.profile.get("phantom_arena", {})
	g._battle_screen.prepare_battle_session("phantom_arena")
	var enc: Dictionary = g.content.phantom_arena_encounter(int(g.profile.unlocked), int(arena.get("wins_today", 0)))
	g.current_stage = 0
	g.active_modifier = {}
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	var seed_val := g._battle_seed()
	g.combat.create(seed_val, enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	if g._mark_discovered("bestiary", str(enc.name)):
		g._grant_bestiary_discovery_bonus(enc)
	g.pre_battle_health = 60
	g.show_battle()
	g._maybe_end_turn()

# E4 "async ghost battle": g.ghost_arena_target is set by a leaderboard row's duel button
# (_start_ghost_duel below) right before this is called — see content.ghost_arena_encounter()'s
# own comment for the full design rationale. Otherwise identical to begin_phantom_arena() above:
# the player's own real deck/relics/equipment/mastery, only the opponent Encounter differs.
func begin_ghost_arena_battle() -> void:
	g._battle_screen.prepare_battle_session("ghost_arena")
	var ghost: Dictionary = g.ghost_arena_target
	var enc: Dictionary = g.content.ghost_arena_encounter(str(ghost.get("name", g.t("ui.default_player_name"))), str(ghost.get("character_id", "fox")), str(ghost.get("category", "abyss")), int(ghost.get("score", 1)))
	# Carried onto ghost_arena_target (rather than recomputed from category+score again) so
	# _grant_stage_rewards()'s win branch can scale gold off the exact same resolved difficulty
	# this encounter actually used, without reaching back into content.gd's normalization helper.
	g.ghost_arena_target.level = int(enc.level)
	g.current_stage = 0
	g.active_modifier = {}
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	var seed_val := g._battle_seed()
	g.combat.create(seed_val, enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	# Deliberately skips _mark_discovered("bestiary", ...)/_grant_bestiary_discovery_bonus():
	# enc.name here is an arbitrary, unbounded real player name (not one of a finite, completable
	# set of real monsters or Phantom Arena's 4 fixed NPCs), so treating each newly-seen name as a
	# "new bestiary discovery" would hand out its one-time 20-gold/6-mastery-XP bonus over and
	# over — once per unique leaderboard name ever duelled, with no cap. Found before this shipped
	# by checking what that call actually does, the same way AGENTS.md's own economy traps got
	# caught: read the function before assuming its name matches its safety.
	g.pre_battle_health = 60
	g.show_battle()
	g._maybe_end_turn()

# Bound via .bind() from show_leaderboard()'s per-row duel button rather than captured directly
# in a per-iteration button lambda — same reasoning as _set_leaderboard_scope's own comment.
func _start_ghost_duel(ghost_name: String, char_id: String, category: String, score: int) -> void:
	g.ghost_arena_target = {"name": ghost_name, "character_id": char_id, "category": category, "score": score}
	_close_leaderboard_modal()
	begin_ghost_arena_battle()

func _show_player_deck_inspector_modal(player_name: String, char_id: String, cat: String, score_num: int) -> void:
	var existing: Node = g.overlay.get_node_or_null("PlayerDeckInspectorModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

	var modal := g._modal_dialog("PlayerDeckInspectorModal", func():
		var ex: Node = g.overlay.get_node_or_null("PlayerDeckInspectorModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 440)
	var panel_style := g._panel(Color("0c1a1f"), 16, g.GOLD)
	panel_style.content_margin_left = 14
	panel_style.content_margin_right = 14
	panel_style.content_margin_top = 14
	panel_style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	# Header
	var hdr := HBoxContainer.new()
	var title_lbl := g._label(g.t("ui.deck_inspector_title"), 15, g.GOLD)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_lbl)
	var close_btn := g._button("✕", func():
		var ex: Node = g.overlay.get_node_or_null("PlayerDeckInspectorModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	, Color("1c333a"), Vector2(44, 44))
	hdr.add_child(close_btn)
	vbox.add_child(hdr)

	# Player Info Row
	var p_row := HBoxContainer.new()
	p_row.add_theme_constant_override("separation", 8)
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(32, 32)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var inspector_tex_key: String = g._hero_portrait_key(char_id)
	icon.texture = g._get_character_texture(inspector_tex_key if not inspector_tex_key.is_empty() else char_id)
	p_row.add_child(icon)

	var info_box := VBoxContainer.new()
	info_box.add_child(g._label(player_name, 12, Color.WHITE))
	var cat_label: String = g.t("ui.leaderboard_tab_abyss") if cat == "abyss" else (g.t("ui.leaderboard_tab_daily") if cat == "daily_trial" else (g.t("ui.leaderboard_tab_samsara") if cat == "samsara" else cat.capitalize()))
	info_box.add_child(g._label("%s · %s" % [cat_label, g.tf("ui.leaderboard_score_pts", score_num)], 10, g.JADE))
	p_row.add_child(info_box)
	vbox.add_child(p_row)

	# Synthesize archetype cards for the inspector
	var archetype_cards: Array = []
	var cap_card_id := "samadhiFire"
	var branch_type := "surge"
	match char_id:
		"stone_sentinel", "sentinel", "ironclad", "ironclad_sentinel":
			cap_card_id = "shieldSlam"
			branch_type = "surge"
			archetype_cards = ["shieldSlam", "bastionForm", "ironHide", "stoneBreaker", "stoneRebound", "steadyPulse", "ward", "ward", "strike", "strike", "strike", "strike"]
		"shadow_stalker", "stalker", "crane":
			cap_card_id = "shadowClone"
			branch_type = "flow"
			archetype_cards = ["thousandBlades", "shadowClone", "moonfang", "twinMoon", "cinderHex", "piercingBolt", "strike", "strike", "strike", "ward", "ward", "ward"]
		"miasma_witch":
			cap_card_id = "catalyst"
			branch_type = "flow"
			archetype_cards = ["catalyst", "bloodPact", "toxinDart", "witherTouch", "miasmaBrew", "miasma_shield", "strike", "strike", "ward", "ward", "strike", "ward"]
		"fox_spirit", _:
			cap_card_id = "samadhiFire"
			branch_type = "flow"
			archetype_cards = ["samadhiFire", "spiritSurge", "foxfire", "wildSpark", "emberClaw", "foxBlessing", "strike", "strike", "strike", "ward", "ward", "ward"]

	vbox.add_child(g._label(g.tf("ui.deck_inspector_deck_size", archetype_cards.size()), 11, g.GOLD))

	var elem_box := HFlowContainer.new()
	elem_box.alignment = FlowContainer.ALIGNMENT_CENTER
	elem_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	elem_box.add_theme_constant_override("h_separation", 6)
	elem_box.add_theme_constant_override("v_separation", 4)
	var fire_c := 0; var water_c := 0; var gale_c := 0; var storm_c := 0; var earth_c := 0; var toxin_c := 0
	var total_c := 0; var num_c := 0
	for cid in archetype_cards:
		var c_info := g.content.card(str(cid))
		if c_info.is_empty(): continue
		total_c += int(c_info.get("cost", 1))
		num_c += 1
		var el: String = str(c_info.get("element", "")).to_lower()
		if el in ["fire", "flame"]: fire_c += 1
		elif el in ["water", "frost", "ice"]: water_c += 1
		elif el in ["gale", "wind"]: gale_c += 1
		elif el in ["storm", "lightning", "thunder"]: storm_c += 1
		elif el in ["earth", "stone"]: earth_c += 1
		elif el in ["toxic", "poison", "miasma"]: toxin_c += 1
	if fire_c > 0: elem_box.add_child(g._label(g.tf("ui.elem_pill_fire", fire_c), 10, Color("ff8a8a")))
	if water_c > 0: elem_box.add_child(g._label(g.tf("ui.elem_pill_frost", water_c), 10, Color("67e8f9")))
	if gale_c > 0: elem_box.add_child(g._label(g.tf("ui.elem_pill_gale", gale_c), 10, Color("99f6e4")))
	if storm_c > 0: elem_box.add_child(g._label(g.tf("ui.elem_pill_thunder", storm_c), 10, Color("facc15")))
	if earth_c > 0: elem_box.add_child(g._label(g.tf("ui.elem_pill_stone", earth_c), 10, Color("d97706")))
	if toxin_c > 0: elem_box.add_child(g._label(g.tf("ui.elem_pill_poison", toxin_c), 10, Color("a3e635")))
	var avg_cost: float = float(total_c) / float(maxi(1, num_c))
	elem_box.add_child(g._label("%s: %.1f" % [g.t("ui.avg_cost"), avg_cost], 10, g.GOLD))
	vbox.add_child(elem_box)

	# Card list
	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var card_list := VBoxContainer.new()
	card_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_list.add_theme_constant_override("separation", 5)
	scroll.add_child(card_list)

	for cid in archetype_cards:
		var c_data := g.content.card(str(cid))
		if c_data.is_empty(): continue
		var c_panel := PanelContainer.new()
		var is_cap: bool = (str(cid) == cap_card_id)
		c_panel.add_theme_stylebox_override("panel", g._panel(Color("16242c") if not is_cap else Color("242b10"), 8, Color("ffd700") if is_cap else Color("24444b")))
		var c_pad := MarginContainer.new()
		for s in ["left", "right", "top", "bottom"]: c_pad.add_theme_constant_override("margin_%s" % s, 5)
		c_panel.add_child(c_pad)

		var c_row := HBoxContainer.new()
		c_row.add_theme_constant_override("separation", 6)
		c_pad.add_child(c_row)

		var c_badge := g._cost_badge(int(c_data.get("cost", 1)), g._card_color(c_data), 18)
		c_row.add_child(c_badge)

		var c_name := g._label(g.content.text(c_data.get("nameKey", ""), g.lang), 11, Color("fff2b2") if is_cap else Color.WHITE)
		c_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c_row.add_child(c_name)

		if is_cap:
			var branch_tag := "[%s]" % (g.t("branch.flow_name") if branch_type == "flow" else g.t("branch.surge_name"))
			c_row.add_child(g._label(branch_tag, 10, Color("ffd700")))

		c_row.add_child(g._label(g.t("rarity.%s" % str(c_data.get("rarity", "Common"))), 10, g.GOLD if is_cap else g.MUTED))
		card_list.add_child(c_panel)

	# Footer runes & inscriptions
	vbox.add_child(g._label(g.t("ui.deck_inspector_runes") + ": " + g.t("ui.deck_inspector_runes_sample"), 10, Color("78e9c0"), HORIZONTAL_ALIGNMENT_CENTER))

func begin_daily_trial() -> void:
	g._maybe_show_tutorial("daily_trial")
	g._ensure_daily_trial_current()
	if int(g.profile.daily_trial_record.stage) >= SpiritContent.DAILY_TRIAL_STAGES: return
	g._battle_screen.prepare_battle_session("daily_trial")
	var day: int = int(g.profile.daily_trial_record.day)
	var stage_num: int = int(g.profile.daily_trial_record.stage) + 1
	var enc: Dictionary = g.content.daily_trial_encounter(stage_num)
	g.current_stage = 0
	# Seeded by the day index (not wall-clock time like campaign/abyss battles), so every
	# device attempting today's trial fights the exact same encounter — the "deterministic
	# seed" the daily challenge is named for.
	g.active_modifier = g.content.daily_trial_modifier(day)
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	g.combat.create(day * 1000 + stage_num, enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	if g._mark_discovered("bestiary", str(enc.name)):
		g._grant_bestiary_discovery_bonus(enc)
	g.pre_battle_health = 60
	g.show_battle()
	g._maybe_end_turn()

func begin_daily_challenge() -> void:
	begin_daily_trial()

func begin_weekly_challenge() -> void:
	g._ensure_weekly_challenge_current()
	if int(g.profile.weekly_challenge_record.stage) >= SpiritContent.WEEKLY_CHALLENGE_STAGES: return
	g._battle_screen.prepare_battle_session("weekly_challenge")
	var week: int = int(g.profile.weekly_challenge_record.week)
	var stage_num: int = int(g.profile.weekly_challenge_record.stage) + 1
	var enc: Dictionary = g.content.weekly_challenge_encounter(stage_num)
	g.current_stage = 0
	# Seeded by the week index, same deterministic-per-period approach as the Daily Trial —
	# every device attempting this week's challenge fights the exact same encounter.
	g.active_modifier = g.content.weekly_challenge_modifier(week)
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	g.combat.create(week * 1000 + stage_num, enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	if g._mark_discovered("bestiary", str(enc.name)):
		g._grant_bestiary_discovery_bonus(enc)
	g.pre_battle_health = 60
	g.show_battle()
	g._maybe_end_turn()

func show_abyss_boon_draft() -> void:
	g._clear()
	g._add_screen_atmosphere(Color("a78bfa"), "lantern-marsh-v1.jpg", 0.16)
	var page := g._create_page(12)
	page.add_child(g._header(g.t("ui.boon_draft_title"), g.t("ui.boon_draft_sub"), g.show_reward_details))

	var current_boons: Array = g.profile.get("abyss_boons", [])
	var pool: Array = []
	for boon in g.content.ABYSS_BOONS:
		if not current_boons.has(boon.id):
			pool.append(boon)
	if pool.is_empty(): pool = g.content.ABYSS_BOONS.duplicate()
	pool.shuffle()
	var offered: Array = pool.slice(0, mini(3, pool.size()))

	var card_list := VBoxContainer.new()
	card_list.name = "BoonDraftList"
	card_list.add_theme_constant_override("separation", 14)
	card_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_list.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_child(card_list)

	for boon in offered:
		var panel := PanelContainer.new()
		panel.custom_minimum_size = Vector2(350, 96)
		var p_style := g._panel(Color("101d24"), 12, Color(boon.color))
		p_style.content_margin_left = 16; p_style.content_margin_right = 16
		p_style.content_margin_top = 12; p_style.content_margin_bottom = 12
		panel.add_theme_stylebox_override("panel", p_style)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		panel.add_child(row)

		var icon_lbl := g._label(boon.icon, 28, Color(boon.color), HORIZONTAL_ALIGNMENT_CENTER)
		icon_lbl.custom_minimum_size = Vector2(40, 40)
		row.add_child(icon_lbl)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)

		var name_str: String = g.content.ui(boon.nameKey, g.lang)
		info.add_child(g._label(name_str, 15, g.TEXT))
		info.add_child(g._label(g.content.ui(boon.descKey, g.lang), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

		var choose_btn := g._button(g.t("ui.claim"), func(): _select_abyss_boon(boon), Color("244a56"), Vector2(76, 44))
		choose_btn.name = "ChooseBoon_" + boon.id
		row.add_child(choose_btn)

		card_list.add_child(panel)

func _select_abyss_boon(boon: Dictionary) -> void:
	if not g.profile.has("abyss_boons") or not g.profile.abyss_boons is Array: g.profile.abyss_boons = []
	g.profile.abyss_boons.append(boon.id)
	SpiritSave.write(g.profile)
	g._toast(g.tf("ui.boon_acquired_toast", g.content.ui(boon.nameKey, g.lang)))
	g.show_reward_details()

# =========================================================================
# 灵界通行证 · 季节远征 (Spirit Pass)
# =========================================================================

func _has_claimable_season_pass_reward() -> bool:
	var sp: Dictionary = g.profile.get("season_pass", {})
	var xp: int = int(sp.get("xp", 0))
	var current_lvl: int = SpiritContent.season_pass_level_for_xp(xp)
	var claimed_free: Array = sp.get("claimed_free", [])
	var claimed_premium: Array = sp.get("claimed_premium", [])
	var is_premium: bool = PurchaseService.has_premium(g.profile)
	for l in range(1, current_lvl + 1):
		if not claimed_free.has(l): return true
		if is_premium and not claimed_premium.has(l): return true
	return false

func _season_pass_banner() -> Control:
	var sp: Dictionary = g.profile.get("season_pass", {})
	var xp: int = int(sp.get("xp", 0))
	var lvl: int = SpiritContent.season_pass_level_for_xp(xp)
	var xp_in_level: int = SpiritContent.season_pass_xp_in_level(xp)
	var xp_req: int = SpiritContent.SEASON_PASS_XP_PER_LEVEL

	var frame := _split_card_frame("res://assets/banners/banner_season_pass.png", true, Color("0e1c22"), g.GOLD, 106.0)
	var panel: PanelContainer = frame.panel
	panel.name = "SeasonPassBanner"
	var left: VBoxContainer = frame.left

	var title_lbl := g._label(g.t("ui.season_pass_banner_title"), 13, g.GOLD)
	left.add_child(title_lbl)

	var progress_row := HBoxContainer.new()
	progress_row.add_theme_constant_override("separation", 8)
	var lvl_lbl := g._label(g.tf("ui.season_pass_level_fmt", lvl), 11, g.TEXT)
	progress_row.add_child(lvl_lbl)
	var xp_lbl := g._label("%d / %d XP" % [xp_in_level, xp_req], 11, g.JADE)
	progress_row.add_child(xp_lbl)
	left.add_child(progress_row)

	var bar := g._stat_bar(130.0, 10.0, xp_in_level, xp_req, g.GOLD, "", 10)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(bar)

	var btn_view := g._button(g.t("ui.season_pass_view"), show_season_pass, g.BTN_PRIMARY_LACQUER, Vector2(110, 44))
	btn_view.name = "SeasonPassViewBtn"
	btn_view.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if _has_claimable_season_pass_reward():
		g._add_notification_dot(btn_view, Vector2(110, 44))
	left.add_child(btn_view)

	return panel

const SEASON_PASS_DUP_EQUIP_GOLD := 150
const SEASON_PASS_DUP_EQUIP_DUST := 30

func _get_season_pass_rewards(tier: int) -> Dictionary:
	var free_gold: int = 40 + tier * 15
	var free_reward: Dictionary = {"type": "gold", "amount": free_gold, "desc": "%d %s" % [free_gold, g.t("ui.gold")]}
	if tier == 5: free_reward = {"type": "rune", "id": "swift", "desc": g.t("ui.season_pass_rune_swift")}
	elif tier == 10: free_reward = {"type": "rune", "id": "burning", "desc": g.t("ui.season_pass_rune_burning")}
	elif tier == 15: free_reward = {"type": "rune", "id": "chain", "desc": g.t("ui.season_pass_rune_chain")}
	elif tier == 20: free_reward = {"type": "rune", "id": "siphon", "desc": g.t("ui.season_pass_rune_vampiric")}

	var prem_gold: int = 80 + tier * 30
	var prem_reward: Dictionary = {"type": "gold", "amount": prem_gold, "desc": "%d %s" % [prem_gold, g.t("ui.gold")]}
	if tier == 3: prem_reward = {"type": "equip", "id": "emberBlade", "desc": g._equip_name(g.content.equipment("emberBlade"))}
	elif tier == 7: prem_reward = {"type": "equip", "id": "jadePlate", "desc": g._equip_name(g.content.equipment("jadePlate"))}
	elif tier == 10: prem_reward = {"type": "equip", "id": "stormBow", "desc": g._equip_name(g.content.equipment("stormBow"))}
	elif tier == 14: prem_reward = {"type": "equip", "id": "thornArmor", "desc": g._equip_name(g.content.equipment("thornArmor"))}
	elif tier == 18: prem_reward = {"type": "equip", "id": "focusCharm", "desc": g._equip_name(g.content.equipment("focusCharm"))}
	elif tier == 20: prem_reward = {"type": "equip", "id": "phoenixMail", "desc": g._equip_name(g.content.equipment("phoenixMail"))}

	return {"free": free_reward, "premium": prem_reward}

func _apply_pass_reward(reward: Dictionary) -> Dictionary:
	var rtype: String = str(reward.get("type", "gold"))
	if rtype == "gold":
		var amt: int = int(reward.get("amount", 0))
		g.profile.gold = int(g.profile.get("gold", 0)) + amt
		return {"type": "gold", "amount": amt, "duplicate": false}
	elif rtype == "rune":
		var rid: String = str(reward.get("id", ""))
		if not (g.profile.get("rune_inventory") is Dictionary):
			g.profile.rune_inventory = {}
		if not rid.is_empty():
			g.profile.rune_inventory[rid] = int(g.profile.rune_inventory.get(rid, 0)) + 1
			g._mark_discovered("runes", rid)
		return {"type": "rune", "id": rid, "duplicate": false}
	elif rtype == "equip":
		var eid: String = str(reward.get("id", ""))
		if not (g.profile.get("equipment_owned") is Array):
			g.profile.equipment_owned = []
		if not eid.is_empty() and not g.profile.equipment_owned.has(eid):
			g.profile.equipment_owned.append(eid)
			g._mark_discovered("equipment", eid)
			return {"type": "equip", "id": eid, "duplicate": false}
		g.profile.gold = int(g.profile.get("gold", 0)) + SEASON_PASS_DUP_EQUIP_GOLD
		g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + SEASON_PASS_DUP_EQUIP_DUST
		var equip_name: String = str(reward.get("desc", eid))
		return {
			"type": "equip",
			"id": eid,
			"duplicate": true,
			"gold": SEASON_PASS_DUP_EQUIP_GOLD,
			"dust": SEASON_PASS_DUP_EQUIP_DUST,
			"toast": g.tf("ui.season_pass_dup_equip_toast_fmt", [equip_name, SEASON_PASS_DUP_EQUIP_GOLD, SEASON_PASS_DUP_EQUIP_DUST])
		}
	return {"type": rtype, "duplicate": false}

func _claim_season_pass_tier_quiet(tier: int, is_premium: bool) -> Dictionary:
	if tier < 1 or tier > SpiritContent.SEASON_PASS_MAX_LEVEL:
		return {"claimed": false}
	var sp: Dictionary = g.profile.get("season_pass", {})
	var current_lvl: int = SpiritContent.season_pass_level_for_xp(int(sp.get("xp", 0)))
	if tier > current_lvl:
		return {"claimed": false}
	if is_premium and not PurchaseService.has_premium(g.profile):
		return {"claimed": false}
	var r := _get_season_pass_rewards(tier)
	if not is_premium:
		var claimed_free: Array = sp.get("claimed_free", []).duplicate()
		if claimed_free.has(tier):
			return {"claimed": false}
		claimed_free.append(tier)
		sp.claimed_free = claimed_free
		var applied: Dictionary = _apply_pass_reward(r.free)
		return {"claimed": true, "applied": applied}
	else:
		var claimed_premium: Array = sp.get("claimed_premium", []).duplicate()
		if claimed_premium.has(tier):
			return {"claimed": false}
		claimed_premium.append(tier)
		sp.claimed_premium = claimed_premium
		var applied: Dictionary = _apply_pass_reward(r.premium)
		return {"claimed": true, "applied": applied}

func _claim_season_pass_tier(tier: int, is_premium: bool) -> void:
	var res: Dictionary = _claim_season_pass_tier_quiet(tier, is_premium)
	if not bool(res.get("claimed", false)):
		return
	var applied: Dictionary = res.get("applied", {})
	SpiritSave.write(g.profile)
	var rtype: String = str(applied.get("type", "gold"))
	if rtype in ["equip", "rune", "card", "relic"]:
		g.play_sfx("chest_open")
		g.play_sfx_delayed("coin", 0.16, 0.04, -1.5)
	else:
		g.play_sfx("coin", 0.04, -1.5)
	var dup_toast: String = str(applied.get("toast", ""))
	if bool(applied.get("duplicate", false)) and not dup_toast.is_empty():
		g._toast(dup_toast, g.GOLD)
	else:
		g._toast(g.t("ui.quest_claimed"), g.GOLD)
	show_season_pass()

func _claim_all_season_pass() -> void:
	var sp: Dictionary = g.profile.get("season_pass", {})
	var current_lvl: int = SpiritContent.season_pass_level_for_xp(int(sp.get("xp", 0)))
	var has_prem: bool = PurchaseService.has_premium(g.profile)
	var claimed_count: int = 0
	for l in range(1, current_lvl + 1):
		var f_res: Dictionary = _claim_season_pass_tier_quiet(l, false)
		if bool(f_res.get("claimed", false)):
			claimed_count += 1
		if has_prem:
			var p_res: Dictionary = _claim_season_pass_tier_quiet(l, true)
			if bool(p_res.get("claimed", false)):
				claimed_count += 1
	if claimed_count == 0:
		return
	SpiritSave.write(g.profile)
	g.play_sfx("chest_open")
	g.play_sfx_delayed("coin", 0.16, 0.04, -1.5)
	g._toast(g.t("ui.season_pass_all_claimed_toast"), g.GOLD)
	show_season_pass()

func _buy_season_pass() -> void:
	if _season_pass_tx_in_flight:
		return
	_season_pass_tx_in_flight = true
	var gen: int = g.screen_generation
	# Purchase gate (Docs/LAUNCH_READINESS.md Section 2). The unlock decision is not made here:
	# PurchaseService sends the receipt to the verify-purchase Edge Function and only a verified
	# answer flips is_premium. No provider wired / no network / server says no all mean "locked".
	g._toast(g.t("ui.season_pass_purchase_pending"), g.MUTED)
	var res: Dictionary = await PurchaseService.purchase(g.profile, g)
	_season_pass_tx_in_flight = false
	if bool(res.get("verified", false)) and PurchaseService.has_premium(g.profile):
		g._toast(g.t("ui.season_pass_purchase_success"), g.GOLD)
	elif str(res.get("error", "")) == "no_provider":
		g._toast(g.t("ui.season_pass_purchase_unavailable"), g.EMBER)
	elif str(res.get("error", "")) == "not_authenticated":
		g._toast(g.t("ui.season_pass_purchase_auth_required"), g.EMBER)
	else:
		g._toast(g.t("ui.season_pass_purchase_failed"), g.EMBER)
	if g.screen_generation == gen and g.is_inside_tree():
		show_season_pass()

func _restore_season_pass() -> void:
	if _season_pass_tx_in_flight:
		return
	_season_pass_tx_in_flight = true
	var gen: int = g.screen_generation
	# Re-derives the entitlement from account state (stored receipt re-verified, or the server's
	# own record on a fresh install) instead of trusting local state. Also revokes on an
	# authoritative "you don't own this" answer, so a refund doesn't leave the track open.
	g._toast(g.t("ui.season_pass_purchase_pending"), g.MUTED)
	var res: Dictionary = await PurchaseService.restore(g.profile, g)
	_season_pass_tx_in_flight = false
	if PurchaseService.has_premium(g.profile):
		g._toast(g.t("ui.season_pass_restore_done"), g.GOLD)
	elif str(res.get("error", "")) == "no_provider":
		g._toast(g.t("ui.season_pass_purchase_unavailable"), g.EMBER)
	else:
		g._toast(g.t("ui.season_pass_restore_none"), g.MUTED)
	if g.screen_generation == gen and g.is_inside_tree():
		show_season_pass()

func show_season_pass() -> void:
	g.current_screen_name = "season_pass"
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("dab56e"), "lantern-marsh-v1.jpg", 0.15)
	g._back_action = show_quests
	var page := g._create_page(8)
	page.add_child(g._header(g.t("ui.season_pass_title"), g.t("ui.season_pass_sub"), show_quests))

	var sp: Dictionary = g.profile.get("season_pass", {})
	var xp: int = int(sp.get("xp", 0))
	var current_lvl: int = SpiritContent.season_pass_level_for_xp(xp)
	var claimed_free: Array = sp.get("claimed_free", [])
	var claimed_premium: Array = sp.get("claimed_premium", [])
	var is_premium: bool = PurchaseService.has_premium(g.profile)

	# Top summary card: Level + XP + Claim All button
	var top_card := PanelContainer.new()
	var top_style := g._panel(Color("10242b"), 12, g.GOLD)
	top_style.content_margin_left = 12
	top_style.content_margin_right = 12
	top_style.content_margin_top = 8
	top_style.content_margin_bottom = 8
	top_card.add_theme_stylebox_override("panel", top_style)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 10)
	top_card.add_child(top_row)

	var top_info := VBoxContainer.new()
	top_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_info.add_theme_constant_override("separation", 2)
	top_row.add_child(top_info)

	top_info.add_child(g._label(g.tf("ui.season_pass_level_fmt", current_lvl), 14, g.GOLD))
	var xp_in_level: int = SpiritContent.season_pass_xp_in_level(xp)
	top_info.add_child(g._label(g.tf("ui.season_pass_xp_fmt", [xp_in_level, SpiritContent.SEASON_PASS_XP_PER_LEVEL]), 11, g.JADE))

	var has_sp_claimable: bool = _has_claimable_season_pass_reward()
	var claim_all_btn := g._button(g.t("ui.season_pass_claim_all"), _claim_all_season_pass, g.BTN_PRIMARY_LACQUER if has_sp_claimable else Color("1c2b30"), Vector2(108, 44), "")
	claim_all_btn.name = "SeasonPassClaimAllBtn"
	claim_all_btn.disabled = not has_sp_claimable
	if not has_sp_claimable:
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = claim_all_btn.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				var sbf := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
				sbf.bg_color = Color("1c2b30")
				sbf.border_color = g.BTN_BORDER_SLATE
				sbf.set_border_width_all(1)
				claim_all_btn.add_theme_stylebox_override(st_name, sbf)
	claim_all_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(claim_all_btn)
	page.add_child(top_card)

	# Purchase gate (Docs/LAUNCH_READINESS.md Section 2 + App Store Guideline 2.1).
	# Only render the premium upsell card and premium reward columns when either a real platform
	# billing provider is wired or the player already owns verified premium entitlement, so App Store
	# Review never encounters developer placeholder copy or permanently locked unpurchasable tiers.
	# PurchaseService remains strictly fail-closed.
	var has_provider: bool = PurchaseService.provider_available()
	var show_premium_track: bool = has_provider or is_premium
	if not is_premium and has_provider:
		var shop_card := PanelContainer.new()
		var sstyle := g._panel(Color("0d1e24"), 12, g.GOLD)
		sstyle.content_margin_left = 12; sstyle.content_margin_right = 12
		sstyle.content_margin_top = 10; sstyle.content_margin_bottom = 10
		shop_card.add_theme_stylebox_override("panel", sstyle)

		var shop_col := VBoxContainer.new()
		shop_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		shop_col.add_theme_constant_override("separation", 8)
		shop_card.add_child(shop_col)

		var info2 := VBoxContainer.new()
		info2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info2.add_theme_constant_override("separation", 4)
		info2.add_child(g._label(g.t("ui.season_pass_premium"), 13, g.GOLD))
		var hint_lbl := g._label(g.t("ui.season_pass_premium_hint"), 11, g.TEXT, HORIZONTAL_ALIGNMENT_LEFT, true)
		hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info2.add_child(hint_lbl)
		shop_col.add_child(info2)

		var action_row := HBoxContainer.new()
		action_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_row.add_theme_constant_override("separation", 8)

		var buy_btn := g._button(g.t("ui.season_pass_buy"), _buy_season_pass, Color("9e6b28"), Vector2(0, 44))
		buy_btn.name = "SeasonPassBuyBtn"
		buy_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_row.add_child(buy_btn)

		var restore_btn := g._button(g.t("ui.season_pass_restore"), _restore_season_pass, g.PANEL, Vector2(0, 44))
		restore_btn.name = "SeasonPassRestoreBtn"
		restore_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_row.add_child(restore_btn)

		shop_col.add_child(action_row)
		page.add_child(shop_card)

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	for tier in range(1, SpiritContent.SEASON_PASS_MAX_LEVEL + 1):
		list.add_child(_season_pass_tier_row(tier, current_lvl, claimed_free, claimed_premium, is_premium, show_premium_track))

func _season_pass_reward_icon(reward: Dictionary, icon_name: String) -> Control:
	var rtype: String = str(reward.get("type", "gold"))
	if rtype == "rune":
		var rid: String = str(reward.get("id", ""))
		var rune: Dictionary = g.content.rune(rid)
		var rcol: Color = Color(str(rune.get("color", "83e4c1")))
		var rbadge: Panel = g._rune_icon_badge(rune, rcol, 32)
		rbadge.name = icon_name
		rbadge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		return rbadge

	var frame := Panel.new()
	frame.name = icon_name
	frame.custom_minimum_size = Vector2(32, 32)
	frame.size = Vector2(32, 32)
	frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var border_col: Color = g.GOLD
	var bg_col: Color = Color("16262c")
	var tex_path := "res://assets/icons/hud_gold.png"
	if rtype == "equip":
		var eid: String = str(reward.get("id", ""))
		var ep := "res://assets/icons/equip_%s.png" % eid
		if not eid.is_empty() and ResourceLoader.exists(ep):
			tex_path = ep
		elif ResourceLoader.exists("res://assets/icons/icon_treasure.png"):
			tex_path = "res://assets/icons/icon_treasure.png"
		else:
			tex_path = "res://assets/icons/nav_equip.png"
		border_col = Color("f59e0b")
		bg_col = Color("241b10")
	elif rtype == "jade":
		tex_path = "res://assets/icons/hud_jade.png"
		border_col = g.JADE
		bg_col = Color("0f2622")
	elif rtype == "dust":
		tex_path = "res://assets/icons/hud_dust.png"
		border_col = Color("c79bff")
		bg_col = Color("1d152a")
	var sb := g._panel(bg_col, 8, border_col)
	sb.set_border_width_all(1)
	frame.add_theme_stylebox_override("panel", sb)
	var tr := TextureRect.new()
	tr.name = "%sTex" % icon_name
	if ResourceLoader.exists(tex_path):
		tr.texture = load(tex_path)
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.offset_left = 4; tr.offset_top = 4
	tr.offset_right = -4; tr.offset_bottom = -4
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(tr)
	return frame

func _season_pass_tier_row(tier: int, current_lvl: int, claimed_free: Array, claimed_premium: Array, is_premium: bool, show_premium_track: bool = true) -> Control:
	var unlocked: bool = tier <= current_lvl
	var r := _get_season_pass_rewards(tier)

	var card := PanelContainer.new()
	card.name = "SeasonPassTier_%d" % tier
	var cstyle := g._panel(Color("0d1e24"), 10, g.GOLD if unlocked else Color("1e3137"))
	cstyle.content_margin_left = 10; cstyle.content_margin_right = 10
	cstyle.content_margin_top = 8; cstyle.content_margin_bottom = 8
	card.add_theme_stylebox_override("panel", cstyle)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	# Tier Badge with vertical progression pip & connecting stem
	var badge_box := VBoxContainer.new()
	badge_box.custom_minimum_size = Vector2(46, 0)
	badge_box.alignment = BoxContainer.ALIGNMENT_CENTER
	badge_box.add_theme_constant_override("separation", 2)

	var track_node := Panel.new()
	track_node.name = "SeasonPassTrackNode_%d" % tier
	track_node.custom_minimum_size = Vector2(14, 14)
	track_node.size = Vector2(14, 14)
	track_node.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	track_node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if unlocked:
		var tn_sb := g._panel(g.GOLD, 7, Color("fff5dc"))
		tn_sb.set_border_width_all(1)
		track_node.add_theme_stylebox_override("panel", tn_sb)
	else:
		var tn_sb := g._panel(Color("0a171c"), 7, g.BTN_BORDER_SLATE)
		tn_sb.set_border_width_all(2)
		track_node.add_theme_stylebox_override("panel", tn_sb)
	badge_box.add_child(track_node)

	var stem := ColorRect.new()
	stem.custom_minimum_size = Vector2(2, 6)
	stem.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stem.color = Color(g.GOLD.r, g.GOLD.g, g.GOLD.b, 0.55) if unlocked else Color(g.BTN_BORDER_SLATE.r, g.BTN_BORDER_SLATE.g, g.BTN_BORDER_SLATE.b, 0.75)
	stem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge_box.add_child(stem)

	var tlbl := g._label("Lv.%d" % tier, 13, g.GOLD if unlocked else g.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	badge_box.add_child(tlbl)
	row.add_child(badge_box)

	var free_claimed: bool = claimed_free.has(tier)
	if not show_premium_track:
		# Single-track adaptive horizontal layout (~288px available inside 344px row)
		var free_row := HBoxContainer.new()
		free_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		free_row.alignment = BoxContainer.ALIGNMENT_CENTER
		free_row.add_theme_constant_override("separation", 8)
		free_row.add_child(_season_pass_reward_icon(r.free, "SeasonPassRewardIcon_free_%d" % tier))

		var free_text_col := VBoxContainer.new()
		free_text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		free_text_col.alignment = BoxContainer.ALIGNMENT_CENTER
		free_text_col.add_theme_constant_override("separation", 2)
		free_text_col.add_child(g._label(g.t("ui.season_pass_free"), 11, g.MUTED))
		var free_desc_lbl := g._label(str(r.free.desc), 11, g.TEXT, HORIZONTAL_ALIGNMENT_LEFT, true)
		free_desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		free_text_col.add_child(free_desc_lbl)
		free_row.add_child(free_text_col)

		if free_claimed:
			var claimed_lbl := g._label("✓ " + g.t("ui.season_pass_claimed"), 11, g.JADE, HORIZONTAL_ALIGNMENT_RIGHT)
			claimed_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			free_row.add_child(claimed_lbl)
		elif unlocked:
			var btn_f := g._button(g.t("ui.season_pass_claim"), func(): _claim_season_pass_tier(tier, false), g.BTN_ACTIVE_JADE, Vector2(76, 44), "")
			btn_f.name = "ClaimFreeTierBtn_%d" % tier
			btn_f.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			for st_name in ["normal", "hover", "pressed"]:
				var b_st := g._button_style(g.BTN_ACTIVE_JADE, 10, g.GOLD, st_name)
				b_st.set_border_width_all(1)
				b_st.content_margin_left = 6
				b_st.content_margin_right = 6
				btn_f.add_theme_stylebox_override(st_name, b_st)
			free_row.add_child(btn_f)
		else:
			var locked_f := g._locked_label_row(g.t("ui.season_pass_locked"), 11, g.MUTED)
			locked_f.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			free_row.add_child(locked_f)
		row.add_child(free_row)
	else:
		# Dual-track adaptive 2-row stack per column (~139px per column)
		var free_box := VBoxContainer.new()
		free_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		free_box.add_theme_constant_override("separation", 4)
		var free_head := HBoxContainer.new()
		free_head.add_theme_constant_override("separation", 6)
		free_head.add_child(_season_pass_reward_icon(r.free, "SeasonPassRewardIcon_free_%d" % tier))
		var free_meta := VBoxContainer.new()
		free_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		free_meta.add_theme_constant_override("separation", 1)
		var free_tr_lbl := g._label(g.t("ui.season_pass_free"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
		free_tr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		free_meta.add_child(free_tr_lbl)
		var free_desc_dual := g._label(str(r.free.desc), 11, g.TEXT, HORIZONTAL_ALIGNMENT_LEFT, true)
		free_desc_dual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		free_meta.add_child(free_desc_dual)
		free_head.add_child(free_meta)
		free_box.add_child(free_head)
		if free_claimed:
			free_box.add_child(g._label("✓ " + g.t("ui.season_pass_claimed"), 11, g.JADE))
		elif unlocked:
			var btn_f_dual := g._button(g.t("ui.season_pass_claim"), func(): _claim_season_pass_tier(tier, false), g.BTN_ACTIVE_JADE, Vector2(0, 44), "")
			btn_f_dual.name = "ClaimFreeTierBtn_%d" % tier
			for st_name in ["normal", "hover", "pressed"]:
				var b_st := g._button_style(g.BTN_ACTIVE_JADE, 10, g.GOLD, st_name)
				b_st.set_border_width_all(1)
				btn_f_dual.add_theme_stylebox_override(st_name, b_st)
			free_box.add_child(btn_f_dual)
		else:
			free_box.add_child(g._locked_label_row(g.t("ui.season_pass_locked"), 11, g.MUTED))
		row.add_child(free_box)

		var prem_box := VBoxContainer.new()
		prem_box.name = "SeasonPassPremCol_%d" % tier
		prem_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		prem_box.add_theme_constant_override("separation", 4)
		var prem_head := HBoxContainer.new()
		prem_head.add_theme_constant_override("separation", 6)
		prem_head.add_child(_season_pass_reward_icon(r.premium, "SeasonPassRewardIcon_prem_%d" % tier))
		var prem_meta := VBoxContainer.new()
		prem_meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		prem_meta.add_theme_constant_override("separation", 1)
		var prem_tr_lbl := g._label(g.t("ui.season_pass_premium"), 11, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
		prem_tr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		prem_meta.add_child(prem_tr_lbl)
		var prem_desc_dual := g._label(str(r.premium.desc), 11, Color("ffd794"), HORIZONTAL_ALIGNMENT_LEFT, true)
		prem_desc_dual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		prem_meta.add_child(prem_desc_dual)
		prem_head.add_child(prem_meta)
		prem_box.add_child(prem_head)
		var prem_claimed: bool = claimed_premium.has(tier)
		if prem_claimed:
			prem_box.add_child(g._label("✓ " + g.t("ui.season_pass_claimed"), 11, g.JADE))
		elif unlocked and is_premium:
			var btn_p := g._button(g.t("ui.season_pass_claim"), func(): _claim_season_pass_tier(tier, true), Color("9e6b28"), Vector2(0, 44), "")
			btn_p.name = "ClaimPremTierBtn_%d" % tier
			prem_box.add_child(btn_p)
		else:
			prem_box.add_child(g._locked_label_row(g.t("ui.season_pass_locked"), 11, g.MUTED))
		row.add_child(prem_box)

	return card

# =========================================================================
# 三选一竞技场轮抽构筑模式 (Spirit Draft Mode)
# =========================================================================

func _draft_arena_section() -> Control:
	var draft_data: Dictionary = g.profile.get("draft_arena", {})
	var is_active: bool = bool(draft_data.get("active", false))
	var wins: int = int(draft_data.get("wins", 0))
	var losses: int = int(draft_data.get("losses", 0))

	var section := VBoxContainer.new()
	section.name = "DraftArenaSection"
	section.add_theme_constant_override("separation", 6)

	var frame := _split_card_frame("res://assets/banners/banner_draft_arena.png", true, Color("101b22"), g.GOLD, 116.0)
	var panel: PanelContainer = frame.panel
	var left: VBoxContainer = frame.left

	left.add_child(g._label(g.t("ui.draft_arena_title"), 14, g.GOLD))
	left.add_child(g._label(g.t("ui.draft_arena_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	if is_active:
		left.add_child(g._label(g.tf("ui.draft_win_fmt", [wins, losses]), 11, g.JADE))

	var action_btn_text: String = g.tf("ui.draft_continue_btn", wins) if is_active else g.t("ui.draft_start_btn")
	var btn := g._button(action_btn_text, show_spirit_draft, g.BTN_PRIMARY_LACQUER, Vector2(130, 44))
	btn.name = "DraftArenaEnterBtn"
	btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	left.add_child(btn)

	section.add_child(panel)
	return section

func show_spirit_draft() -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("7fd9c8"), "spirit-world-map-v1.jpg", 0.15)
	g._back_action = show_challenges

	var draft: Dictionary = g.profile.get("draft_arena", {})
	if draft.is_empty():
		draft = {"active": false, "wins": 0, "losses": 0, "round": 1, "deck": [], "current_pool": []}
		g.profile.draft_arena = draft

	var round_num: int = int(draft.get("round", 1))
	var is_active: bool = bool(draft.get("active", false))

	if is_active and round_num > 7:
		_show_draft_battle_ready()
		return

	_show_draft_pick_phase()

func _show_draft_pick_phase() -> void:
	var draft: Dictionary = g.profile.draft_arena
	var round_num: int = int(draft.get("round", 1))
	if round_num == 1 and draft.get("deck", []).is_empty():
		draft.deck = ["strike", "strike", "strike", "strike", "ward", "ward", "ward", "ward"]

	var current_pool: Array = draft.get("current_pool", [])
	if current_pool.size() < 3:
		var non_starter_cards: Array = []
		for card in g.content.cards:
			if str(card.rarity) != "Starter" and str(card.get("kind", "")) != "Curse":
				non_starter_cards.append(card.id)
		non_starter_cards.shuffle()
		current_pool = [non_starter_cards[0], non_starter_cards[1], non_starter_cards[2]]
		draft.current_pool = current_pool
		SpiritSave.write(g.profile)

	var page := g._create_page(8)
	page.add_child(g._header(g.t("ui.draft_arena_title"), g.tf("ui.draft_round_fmt", round_num), show_challenges))
	page.add_child(g._label(g.t("ui.draft_pick_card"), 13, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var content_col := VBoxContainer.new()
	content_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_col.add_theme_constant_override("separation", 10)
	scroll.add_child(content_col)

	# 3 Card Choices
	for cid in current_pool:
		var card_id := str(cid)
		var card: Dictionary = g.content.card(card_id)
		if card.is_empty(): continue

		var tile := PanelContainer.new()
		tile.name = "DraftOption_" + card_id
		var tstyle := g._panel(Color("10242a"), 12, g._card_color(card))
		tstyle.content_margin_left = 12; tstyle.content_margin_right = 12
		tstyle.content_margin_top = 10; tstyle.content_margin_bottom = 10
		tile.add_theme_stylebox_override("panel", tstyle)

		var trow := HBoxContainer.new()
		trow.add_theme_constant_override("separation", 12)
		tile.add_child(trow)

		# Small art preview
		var art := TextureRect.new()
		art.texture = g._get_card_texture(card_id)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.custom_minimum_size = Vector2(54, 72)
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		trow.add_child(art)

		var tinfo := VBoxContainer.new()
		tinfo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tinfo.add_theme_constant_override("separation", 3)
		trow.add_child(tinfo)

		var cname := g.content.text(card.nameKey, g.lang)
		tinfo.add_child(g._label(g.tf("ui.draft_card_cost_fmt", [cname, int(card.cost)]), 13, g.TEXT))
		tinfo.add_child(g._label(g._card_description(card), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

		var pick_btn := g._button(g.t("ui.claim"), func(): _pick_draft_card(card_id), g.BTN_PRIMARY_LACQUER, Vector2(74, 44))
		pick_btn.name = "DraftPickBtn_" + card_id
		pick_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		trow.add_child(pick_btn)

		content_col.add_child(tile)

	# Current Deck summary at bottom
	var current_deck: Array = draft.get("deck", [])
	content_col.add_child(g._label(g.tf("ui.draft_deck_progress_fmt", [current_deck.size(), _localized_deck_summary(current_deck)]), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

func _localized_deck_summary(card_ids: Array) -> String:
	var names: PackedStringArray = PackedStringArray()
	for cid in card_ids:
		var s_cid: String = str(cid)
		names.append(g._card_name(g.content.card(s_cid), s_cid))
	return g.t("ui.list_separator").join(names)

func _pick_draft_card(card_id: String) -> void:
	var draft: Dictionary = g.profile.draft_arena
	var deck: Array = draft.get("deck", [])
	deck.append(card_id)
	draft.deck = deck
	draft.current_pool = []
	var next_round: int = int(draft.get("round", 1)) + 1
	draft.round = next_round
	if next_round > 7:
		draft.active = true
		SpiritSave.write(g.profile)
		g._toast(g.t("ui.draft_deck_ready"), g.GOLD)
		_show_draft_battle_ready()
	else:
		SpiritSave.write(g.profile)
		show_spirit_draft()

func _show_draft_battle_ready() -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("7fd9c8"), "spirit-world-map-v1.jpg", 0.15)
	g._back_action = show_challenges

	var draft: Dictionary = g.profile.draft_arena
	var wins: int = int(draft.get("wins", 0))
	var losses: int = int(draft.get("losses", 0))

	var page := g._create_page(10)
	page.add_child(g._header(g.t("ui.draft_arena_title"), g.t("ui.draft_arena_sub"), show_challenges))

	var card := PanelContainer.new()
	var cstyle := g._panel(Color("10242a"), 14, g.GOLD)
	cstyle.content_margin_left = 16; cstyle.content_margin_right = 16
	cstyle.content_margin_top = 14; cstyle.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", cstyle)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	card.add_child(col)

	col.add_child(g._label(g.tf("ui.draft_win_fmt", [wins, losses]), 15, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	col.add_child(g._label(g.t("ui.draft_deck_label"), 12, g.TEXT))

	var deck: Array = draft.get("deck", [])
	col.add_child(g._label(_localized_deck_summary(deck), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var start_battle_btn := g._button(g.tf("ui.draft_next_opponent_fmt", wins + 1), _start_draft_battle, g.BTN_PRIMARY_LACQUER, Vector2(0, 44))
	start_battle_btn.name = "DraftStartBattleBtn"
	col.add_child(start_battle_btn)

	var abandon_btn := g._button(g.t("ui.draft_abandon_btn"), _abandon_draft, Color("3a1c22"), Vector2(0, 44))
	abandon_btn.name = "DraftAbandonBtn"
	col.add_child(abandon_btn)

	page.add_child(card)

func _start_draft_battle() -> void:
	var draft: Dictionary = g.profile.draft_arena
	var wins: int = int(draft.get("wins", 0))
	g.in_draft_battle = true
	var stage_idx: int = mini(g.content.encounters.size() - 1, wins * 2)
	g.begin_battle(stage_idx)

func _abandon_draft() -> void:
	g._reset_draft_run()
	show_challenges()

func _leaderboard_entry_section() -> Control:
	# Was a full-width _split_card_frame() on banner_phantom_arena.png, i.e. the mode with no art of
	# its own borrowed the Phantom Arena's — the two panels sat next to each other showing the same
	# painting. It's a two-line entry point, so it's now a compact half-width panel with the nav
	# icon doing the identifying, and the borrowed banner is gone.
	var panel := PanelContainer.new()
	panel.name = "LeaderboardSection"
	panel.custom_minimum_size = Vector2(0, 150)
	panel.add_theme_stylebox_override("panel", g._panel(Color("101d25"), 12, g.GOLD))

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 9)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	pad.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(g._nav_icon("nav_quest", 26))
	var title := g._label(g.t("ui.leaderboard_title"), 13, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	col.add_child(head)

	var sub := g._label(g.t("ui.leaderboard_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	sub.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(sub)

	var open_btn := g._button(g.t("ui.leaderboard_open"), func(): show_leaderboard("abyss"), Color("225046"), Vector2(0, 44))
	open_btn.name = "LeaderboardOpenBtn"
	open_btn.clip_text = true
	col.add_child(open_btn)

	return panel

func _friends_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "FriendsSection"
	panel.custom_minimum_size = Vector2(0, 150)
	panel.add_theme_stylebox_override("panel", g._panel(Color("101d25"), 12, g.JADE))

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 9)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	pad.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(g._nav_icon("profile", 26))
	var title := g._label(g.t("ui.friends_title"), 13, g.JADE, HORIZONTAL_ALIGNMENT_LEFT, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title)
	col.add_child(head)

	var sub := g._label(g.t("ui.friends_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	sub.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(sub)

	var friend_list: Array = g.profile.get("friends", [])
	var friends_cnt_lbl := g._label(g.tf("ui.friends_count", [friend_list.size(), SpiritContent.FRIEND_LIST_MAX]), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	friends_cnt_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(friends_cnt_lbl)

	var open_btn := g._button(g.t("ui.friends_manage_btn"), func(): show_friends_modal(), Color("225046"), Vector2(0, 44))
	open_btn.name = "FriendsManageBtn"
	open_btn.clip_text = true
	col.add_child(open_btn)

	return panel

# Only letters/digits/underscore/hyphen: covers a real Supabase auth UUID and the
# "apple_"/"google_"-prefixed sandbox ids alike, while rejecting anything that could smuggle
# extra characters into the user_id=in.(...) filter this code is pasted into (see
# SupabaseClient.fetch_leaderboard_for_users) — belt-and-suspenders alongside that function's
# own uri_encode() on every id.
func _is_valid_friend_code(code: String) -> bool:
	if code.length() < 6 or code.length() > 64: return false
	for i in code.length():
		var c := code.unicode_at(i)
		var is_upper := c >= 65 and c <= 90
		var is_lower := c >= 97 and c <= 122
		var is_digit := c >= 48 and c <= 57
		var is_symbol := c == 95 or c == 45 # '_' or '-'
		if not (is_upper or is_lower or is_digit or is_symbol): return false
	return true

func _remove_friend(fid: String, list: VBoxContainer) -> void:
	var current: Array = g.profile.get("friends", [])
	for j in current.size():
		if str(current[j].get("user_id", "")) == fid:
			current.remove_at(j)
			break
	g.profile.friends = current
	SpiritSave.write(g.profile)
	g._toast(g.t("ui.friends_removed_toast"), g.MUTED)
	_rebuild_friends_list(list)

func _add_friend(code_input: LineEdit, nickname_input: LineEdit, list: VBoxContainer) -> void:
	var raw_code := code_input.text.strip_edges()
	var nickname := nickname_input.text.strip_edges()
	if raw_code.is_empty():
		g._toast(g.t("ui.friends_add_err_empty"), g.EMBER)
		return
	if not _is_valid_friend_code(raw_code):
		g._toast(g.t("ui.friends_add_err_invalid"), g.EMBER)
		return
	var my_id: String = str(g.profile.get("account", {}).get("user_id", ""))
	if not my_id.is_empty() and raw_code == my_id:
		g._toast(g.t("ui.friends_add_err_self"), g.EMBER)
		return
	var current: Array = g.profile.get("friends", [])
	for f in current:
		if str(f.get("user_id", "")) == raw_code:
			g._toast(g.t("ui.friends_add_err_duplicate"), g.EMBER)
			return
	if current.size() >= SpiritContent.FRIEND_LIST_MAX:
		g._toast(g.t("ui.friends_add_err_full"), g.EMBER)
		return
	current.append({"user_id": raw_code, "name": nickname})
	g.profile.friends = current
	SpiritSave.write(g.profile)
	code_input.text = ""
	nickname_input.text = ""
	g._toast(g.t("ui.friends_added_toast"), g.GOLD)
	_rebuild_friends_list(list)

func _rebuild_friends_list(list: VBoxContainer) -> void:
	for ch in list.get_children():
		list.remove_child(ch)
		ch.queue_free()
	var friends: Array = g.profile.get("friends", [])
	if friends.is_empty():
		list.add_child(g._label(g.t("ui.friends_empty_list"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		return
	for i in friends.size():
		var f: Dictionary = friends[i]
		var fid: String = str(f.get("user_id", ""))
		var fname: String = str(f.get("name", ""))
		if fname.is_empty(): fname = fid.substr(0, mini(10, fid.length()))

		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", g._panel(Color("14242e") if i % 2 == 0 else Color("0f1c24"), 6, Color("1a3543")))
		var row_h := HBoxContainer.new()
		row_h.add_theme_constant_override("separation", 6)
		var n_lbl := g._label(fname, 11, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		n_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		n_lbl.clip_text = true
		row_h.add_child(n_lbl)
		var remove_btn := g._button("✕", _remove_friend.bind(fid, list), Color("3a1c1c"), Vector2(44, 44))
		remove_btn.name = "FriendsRemoveBtn_" + fid
		row_h.add_child(remove_btn)
		row.add_child(row_h)
		list.add_child(row)

func _close_friends_modal() -> void:
	if g.overlay == null: return
	var existing: Node = g.overlay.get_node_or_null("FriendsModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

func show_friends_modal() -> void:
	_close_friends_modal()

	var modal := g._modal_dialog("FriendsModal", func(): _close_friends_modal())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "FriendsModalPanel"
	var vp_w: int = int(g.get_viewport_rect().size.x)
	panel.custom_minimum_size = Vector2(mini(340, vp_w - 24), 520)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0a1419"), 14, g.JADE))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	pad.add_child(vbox)

	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 6)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(g._vector_icon("friends", 18.0, g.JADE, "FriendsHeaderIcon"))
	title_row.add_child(g._label(g.t("ui.friends_modal_title"), 15, g.JADE, HORIZONTAL_ALIGNMENT_LEFT))
	title_box.add_child(title_row)
	header_row.add_child(title_box)
	var close_btn := g._button("✕", func(): _close_friends_modal(), Color("223640"), Vector2(44, 44))
	close_btn.name = "FriendsCloseBtn"
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(close_btn)
	vbox.add_child(header_row)

	# My Code panel
	var code_panel := PanelContainer.new()
	code_panel.add_theme_stylebox_override("panel", g._panel(Color("0f222b"), 8, g.GOLD))
	var code_pad := MarginContainer.new()
	for s in ["left", "right"]: code_pad.add_theme_constant_override("margin_%s" % s, 8)
	for s in ["top", "bottom"]: code_pad.add_theme_constant_override("margin_%s" % s, 6)
	code_panel.add_child(code_pad)
	vbox.add_child(code_panel)

	if SpiritSave.is_cloud_linked(g.profile):
		var code_row := HBoxContainer.new()
		code_row.add_theme_constant_override("separation", 6)
		code_pad.add_child(code_row)
		var my_code: String = str(g.profile.get("account", {}).get("user_id", ""))
		var code_box := VBoxContainer.new()
		code_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		code_box.add_theme_constant_override("separation", 2)
		code_box.add_child(g._label(g.t("ui.friends_my_code_label"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
		var code_lbl := g._label(my_code, 11, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		code_lbl.clip_text = true
		code_box.add_child(code_lbl)
		code_row.add_child(code_box)
		var copy_btn := g._button(g.t("ui.friends_copy_btn"), func():
			g._clipboard_set(my_code)
			g._toast(g.t("ui.friends_code_copied"), g.GOLD)
		, Color("17363e"), Vector2(72, 44))
		copy_btn.name = "FriendsCopyCodeBtn"
		code_row.add_child(copy_btn)
	else:
		var link_col := VBoxContainer.new()
		link_col.add_theme_constant_override("separation", 6)
		code_pad.add_child(link_col)
		link_col.add_child(g._label(g.t("ui.friends_need_link"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
		var link_btn := g._button(g.t("ui.settings_account"), func():
			_close_friends_modal()
			g.show_settings()
		, Color("1a2f36"), Vector2(0, 44))
		link_btn.name = "FriendsLinkAccountBtn"
		link_col.add_child(link_btn)

	# Add Friend row
	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 6)

	var code_input := LineEdit.new()
	code_input.name = "FriendsCodeInput"
	if g.font_cjk: code_input.add_theme_font_override("font", g.font_cjk)
	code_input.max_length = 64
	code_input.placeholder_text = g.t("ui.friends_code_placeholder")
	code_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_input.custom_minimum_size = Vector2(0, 44)
	add_row.add_child(code_input)

	var nickname_input := LineEdit.new()
	nickname_input.name = "FriendsNicknameInput"
	if g.font_cjk: nickname_input.add_theme_font_override("font", g.font_cjk)
	nickname_input.max_length = 16
	nickname_input.placeholder_text = g.t("ui.friends_nickname_placeholder")
	nickname_input.custom_minimum_size = Vector2(90, 44)
	add_row.add_child(nickname_input)
	vbox.add_child(add_row)

	# Friends list
	var scroll := TouchScrollContainer.new()
	scroll.name = "FriendsScroll"
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 220
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.name = "FriendsList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)

	var add_btn := g._button(g.t("ui.friends_add_btn"), _add_friend.bind(code_input, nickname_input, list), g.EMBER, Vector2(0, 44))
	add_btn.name = "FriendsAddBtn"
	code_input.text_submitted.connect(func(_t: String) -> void: nickname_input.grab_focus())
	nickname_input.text_submitted.connect(func(_t: String) -> void: add_btn.pressed.emit())
	vbox.add_child(add_btn)

	_rebuild_friends_list(list)

func _close_leaderboard_modal() -> void:
	if g.overlay == null: return
	var existing: Node = g.overlay.get_node_or_null("LeaderboardModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

# Bound via .bind() from show_leaderboard()'s scope-toggle buttons rather than captured
# directly in a per-iteration button lambda — matches the same .bind(cat_id) convention the
# category tabs just below it already use, since .bind() evaluates scope_id immediately as a
# normal argument instead of relying on lambda-closure-over-loop-variable semantics.
func _set_leaderboard_scope(scope_id: String, current_scope: Array, update_view: Callable, current_category: Array) -> void:
	current_scope[0] = scope_id
	update_view.call(current_category[0])

func show_leaderboard(default_category: String = "abyss") -> void:
	_close_leaderboard_modal()

	var modal := g._modal_dialog("LeaderboardModal", func(): _close_leaderboard_modal())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "LeaderboardModalPanel"
	var vp_w: int = int(g.get_viewport_rect().size.x)
	panel.custom_minimum_size = Vector2(mini(350, vp_w - 24), 560)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0a1419"), 14, g.GOLD))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	pad.add_child(vbox)

	# Header row
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 6)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	var lb_title_row := HBoxContainer.new()
	lb_title_row.add_theme_constant_override("separation", 6)
	lb_title_row.add_child(g._inline_icon("res://assets/icons/crown.png", 16.0))
	lb_title_row.add_child(g._label(g.t("ui.leaderboard_title"), 15, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	title_box.add_child(lb_title_row)
	title_box.add_child(g._label(g.t("ui.leaderboard_sub"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	header_row.add_child(title_box)

	var close_btn := g._button("✕", func(): _close_leaderboard_modal(), Color("223640"), Vector2(44, 44))
	close_btn.name = "LeaderboardCloseBtn"
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(close_btn)
	vbox.add_child(header_row)

	# Scope Toggle: Global vs Friends (E3 Part 2) — friends scope filters the same table to
	# just the player's own id plus profile.friends via SupabaseClient.fetch_leaderboard_for_users.
	var scope_row := HBoxContainer.new()
	scope_row.name = "LeaderboardScopeRow"
	scope_row.add_theme_constant_override("separation", 6)
	vbox.add_child(scope_row)
	var scope_buttons: Dictionary = {}
	var current_scope: Array = ["global"]

	# Category Tabs
	var tab_row := HBoxContainer.new()
	tab_row.name = "LeaderboardTabRow"
	tab_row.add_theme_constant_override("separation", 6)
	vbox.add_child(tab_row)

	var categories := ["abyss", "daily_trial", "samsara"]
	var tab_buttons: Dictionary = {}
	var current_category: Array = [default_category]

	# Table Column Subheader & Refresh
	var col_header := HBoxContainer.new()
	col_header.add_theme_constant_override("separation", 6)
	var rank_title := g._label(g.t("ui.leaderboard_rank"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	rank_title.custom_minimum_size.x = 36
	col_header.add_child(rank_title)
	var player_title := g._label(g.t("ui.leaderboard_player"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	player_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col_header.add_child(player_title)
	var score_title := g._label(g.t("ui.leaderboard_score"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	score_title.custom_minimum_size.x = 64
	col_header.add_child(score_title)
	var refresh_btn := g._button(g.t("ui.leaderboard_refresh"), Callable(), Color("17363e"), Vector2(72, 44))
	refresh_btn.name = "LeaderboardRefreshBtn"
	col_header.add_child(refresh_btn)
	vbox.add_child(col_header)

	# Scroll Container for Rankings
	var scroll := TouchScrollContainer.new()
	scroll.name = "LeaderboardScroll"
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 250
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.name = "LeaderboardList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 4)
	scroll.add_child(list)

	# My Standing Panel
	var my_panel := PanelContainer.new()
	my_panel.name = "MyStandingPanel"
	my_panel.add_theme_stylebox_override("panel", g._panel(Color("0f222b"), 8, g.JADE))
	var my_pad := MarginContainer.new()
	for s in ["left", "right"]: my_pad.add_theme_constant_override("margin_%s" % s, 8)
	for s in ["top", "bottom"]: my_pad.add_theme_constant_override("margin_%s" % s, 6)
	my_panel.add_child(my_pad)
	vbox.add_child(my_panel)

	# Update function
	var update_view = func(cat: String) -> void:
		current_category[0] = cat
		for c in categories:
			var b: Button = tab_buttons.get(c)
			if b != null:
				b.add_theme_stylebox_override("normal", g._panel(Color("225046") if c == cat else Color("122228"), 6, g.GOLD if c == cat else Color("2a434d")))
		for sc in ["global", "friends"]:
			var sb: Button = scope_buttons.get(sc)
			if sb != null:
				sb.add_theme_stylebox_override("normal", g._panel(Color("225046") if sc == current_scope[0] else Color("122228"), 6, g.GOLD if sc == current_scope[0] else Color("2a434d")))
		for ch in list.get_children():
			list.remove_child(ch)
			ch.queue_free()
		var loading_lbl := g._label(g.t("ui.leaderboard_loading"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		list.add_child(loading_lbl)

		for ch in my_pad.get_children():
			my_pad.remove_child(ch)
			ch.queue_free()

		var res: Dictionary
		if current_scope[0] == "friends":
			var my_id: String = str(g.profile.get("account", {}).get("user_id", ""))
			var friend_ids: Array = []
			if not my_id.is_empty(): friend_ids.append(my_id)
			for f in g.profile.get("friends", []):
				var fid: String = str(f.get("user_id", ""))
				if not fid.is_empty() and not friend_ids.has(fid): friend_ids.append(fid)
			res = await SupabaseClient.fetch_leaderboard_for_users(cat, friend_ids, g)
		else:
			res = await SupabaseClient.fetch_leaderboard(cat, 50, g)
		if not is_instance_valid(list) or not list.is_inside_tree(): return

		for ch in list.get_children():
			list.remove_child(ch)
			ch.queue_free()

		# `offline` is set by SupabaseClient.fetch_leaderboard() when it fell back to the seeded
		# sample board (network error, or an empty table). That flag was returned and then
		# discarded here, so a player with no connection saw ten realistic names and scores
		# rendered as the real global standings, with nothing anywhere to say otherwise. The
		# sample board itself is deliberate and tested (see _get_fallback_leaderboard) — it only
		# has to be labelled as a sample rather than passed off as real players. Friends scope
		# never falls back (see fetch_leaderboard_for_users), so this fires only when the board
		# genuinely could not be read.
		if bool(res.get("offline", false)):
			var notice_row := HBoxContainer.new()
			notice_row.name = "LeaderboardSampleNotice"
			notice_row.alignment = BoxContainer.ALIGNMENT_CENTER
			notice_row.add_theme_constant_override("separation", 5)
			notice_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			notice_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			notice_row.add_child(g._vector_icon("warning", 12.0, g.EMBER, "SampleNoticeWarnIcon"))
			var notice_lbl := g._label(g.t("ui.leaderboard_sample_notice"), 10, g.EMBER, HORIZONTAL_ALIGNMENT_LEFT, true)
			notice_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			notice_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			notice_row.add_child(notice_lbl)
			list.add_child(notice_row)

		var entries: Array = res.get("entries", [])
		if entries.is_empty():
			var empty_key := "ui.leaderboard_friends_empty" if current_scope[0] == "friends" else "ui.leaderboard_empty"
			list.add_child(g._label(g.t(empty_key), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		else:
			for i in entries.size():
				var entry: Dictionary = entries[i]
				var rank: int = int(entry.get("rank", i + 1))
				var name_str: String = str(entry.get("player_name", g.t("ui.default_player_name")))
				var char_id: String = str(entry.get("character_id", "fox"))
				var score_num: int = int(entry.get("score", 0))

				var row := PanelContainer.new()
				var bg_col: Color = Color("14242e") if i % 2 == 0 else Color("0f1c24")
				var bdr_col: Color = Color("ffd700") if rank == 1 else (Color("d8e2ec") if rank == 2 else (Color("cd7f32") if rank == 3 else Color("1a3543")))
				row.add_theme_stylebox_override("panel", g._panel(bg_col, 6, bdr_col))
				row.custom_minimum_size.y = 50

				var row_h := HBoxContainer.new()
				row_h.add_theme_constant_override("separation", 6)

				var rank_col := Color("ffd700") if rank == 1 else (Color("d8e2ec") if rank == 2 else (Color("cd7f32") if rank == 3 else Color("859ba6")))
				var rank_badge := HBoxContainer.new()
				rank_badge.name = "RankBadge_%d" % i
				rank_badge.custom_minimum_size.x = 36
				rank_badge.alignment = BoxContainer.ALIGNMENT_CENTER
				rank_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				rank_badge.add_theme_constant_override("separation", 3)
				rank_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
				if rank <= 3:
					rank_badge.add_child(g._vector_icon("crown", 13.0, rank_col, "RankCrown_%d" % rank))
					var r_num := g._label(str(rank), 11, rank_col, HORIZONTAL_ALIGNMENT_CENTER)
					r_num.mouse_filter = Control.MOUSE_FILTER_IGNORE
					rank_badge.add_child(r_num)
				else:
					var r_lbl := g._label("#%d" % rank, 11, rank_col, HORIZONTAL_ALIGNMENT_CENTER)
					r_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
					rank_badge.add_child(r_lbl)
				row_h.add_child(rank_badge)

				var icon := TextureRect.new()
				icon.custom_minimum_size = Vector2(24, 24)
				icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				var lb_tex_key: String = g._hero_portrait_key(char_id)
				icon.texture = g._get_character_texture(lb_tex_key if not lb_tex_key.is_empty() else char_id)
				icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
				row_h.add_child(icon)

				var mid_col := VBoxContainer.new()
				mid_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				mid_col.alignment = BoxContainer.ALIGNMENT_CENTER
				mid_col.add_theme_constant_override("separation", 1)
				var n_lbl := g._label(name_str, 12, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
				n_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				n_lbl.clip_text = true
				mid_col.add_child(n_lbl)

				var score_str := ""
				if cat == "abyss":
					score_str = g.tf("ui.leaderboard_score_floor", score_num)
				elif cat == "daily_trial":
					score_str = g.tf("ui.leaderboard_score_pts", score_num)
				elif cat == "samsara":
					if score_num >= 10:
						score_str = g.tf("ui.leaderboard_score_asc", [int(score_num / 10), int(score_num % 10)])
					else:
						score_str = g.tf("ui.leaderboard_score_pts", score_num)
				var s_lbl := g._label(score_str, 10, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT)
				s_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				s_lbl.clip_text = true
				mid_col.add_child(s_lbl)
				row_h.add_child(mid_col)

				# E4: duel this entry as a synthesized encounter (see content.ghost_arena_encounter()).
				var duel_btn := g._button("", _start_ghost_duel.bind(name_str, char_id, cat, score_num), Color("3a1c1c"), Vector2(44, 44))
				duel_btn.name = "GhostDuelBtn_%d" % i
				duel_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				var duel_center := CenterContainer.new()
				duel_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				duel_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
				duel_center.add_child(g._vector_icon("crossed_swords", 18.0, Color("fca5a5"), "DuelIcon"))
				duel_btn.add_child(duel_center)
				row_h.add_child(duel_btn)

				# P3: Inspect Top Deck and branch upgrades
				var inspect_btn := g._button("", _show_player_deck_inspector_modal.bind(name_str, char_id, cat, score_num), Color("17363e"), Vector2(44, 44))
				inspect_btn.name = "DeckInspectBtn_%d" % i
				inspect_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				var lb_inspect_center := CenterContainer.new()
				lb_inspect_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
				lb_inspect_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
				lb_inspect_center.add_child(g._vector_icon("search", 18.0, Color("c4e6ec"), "InspectIcon"))
				inspect_btn.add_child(lb_inspect_center)
				row_h.add_child(inspect_btn)

				row.add_child(row_h)
				list.add_child(row)

		# Build My Standing
		var my_h := HBoxContainer.new()
		my_h.add_theme_constant_override("separation", 6)

		var my_p_name: String = str(g.profile.get("name", ""))
		if my_p_name.is_empty(): my_p_name = str(g.profile.get("account", {}).get("name", ""))
		if my_p_name.is_empty(): my_p_name = str(g.profile.get("account", {}).get("username", ""))
		if my_p_name.is_empty(): my_p_name = g.t("ui.default_player_name")

		var my_hero_class: String = str(g.profile.get("hero_class", "fox_spirit"))
		var my_char_id: String = g._leaderboard_char_id(my_hero_class)

		var my_score: int = 0
		if cat == "abyss":
			my_score = int(g.profile.get("abyss_record", 0))
		elif cat == "daily_trial":
			var best_s: int = int(g.profile.daily_trial_record.get("best_stage", 0))
			var streak: int = int(g.profile.daily_trial_record.get("streak", 0))
			my_score = best_s * 1000 + streak * 100
		elif cat == "samsara":
			my_score = int(g.profile.get("samsara_count", 0)) * 10 + int(g.profile.get("difficulty", 0))

		var my_rank_str := g.t("ui.leaderboard_unranked")
		for i in entries.size():
			var entry: Dictionary = entries[i]
			if str(entry.get("player_name", "")) == my_p_name:
				my_rank_str = "#%d" % int(entry.get("rank", i + 1))
				break

		var my_rank_lbl := g._label(g.t("ui.leaderboard_my_rank") + ": " + my_rank_str, 10, g.JADE, HORIZONTAL_ALIGNMENT_LEFT)
		my_rank_lbl.custom_minimum_size.x = 90
		my_h.add_child(my_rank_lbl)

		var my_icon := TextureRect.new()
		my_icon.custom_minimum_size = Vector2(20, 20)
		my_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		my_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		my_icon.texture = g._get_character_texture(my_char_id)
		my_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		my_h.add_child(my_icon)

		var my_name_lbl := g._label(my_p_name, 10, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		my_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		my_name_lbl.clip_text = true
		my_h.add_child(my_name_lbl)

		var my_score_str := ""
		if cat == "abyss":
			my_score_str = g.tf("ui.leaderboard_score_floor", my_score)
		elif cat == "daily_trial":
			my_score_str = g.tf("ui.leaderboard_score_pts", my_score)
		elif cat == "samsara":
			if my_score >= 10:
				my_score_str = g.tf("ui.leaderboard_score_asc", [int(my_score / 10), int(my_score % 10)])
			else:
				my_score_str = g.tf("ui.leaderboard_score_pts", my_score)
		var my_s_lbl := g._label(my_score_str, 10, g.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
		my_s_lbl.custom_minimum_size.x = 80
		my_h.add_child(my_s_lbl)

		my_pad.add_child(my_h)

	var tab_names := {
		"abyss": g.t("ui.leaderboard_tab_abyss"),
		"daily_trial": g.t("ui.leaderboard_tab_daily"),
		"samsara": g.t("ui.leaderboard_tab_samsara")
	}
	for cat_id in categories:
		var btn := g._button(tab_names[cat_id], Callable(), Color("122228"), Vector2(0, 44))
		btn.name = "LeaderboardTab_" + cat_id
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g._bind_touch_guard(btn, update_view.bind(cat_id), 14.0, "tab_switch")
		tab_buttons[cat_id] = btn
		tab_row.add_child(btn)

	g._bind_touch_guard(refresh_btn, func(): update_view.call(current_category[0]), 14.0, "button")

	var scope_names := {
		"global": g.t("ui.leaderboard_scope_global"),
		"friends": g.t("ui.leaderboard_scope_friends"),
	}
	for scope_id in ["global", "friends"]:
		var sbtn := g._button(scope_names[scope_id], Callable(), Color("122228"), Vector2(0, 44))
		sbtn.name = "LeaderboardScope_" + scope_id
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g._bind_touch_guard(sbtn, _set_leaderboard_scope.bind(scope_id, current_scope, update_view, current_category), 14.0, "tab_switch")
		scope_buttons[scope_id] = sbtn
		scope_row.add_child(sbtn)

	update_view.call(default_category)

func _meridian_cultivation_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "MeridianSection"
	panel.custom_minimum_size = Vector2(0, 96)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0d1d1f"), 12, g.JADE))

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 8)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	title_box.add_child(g._label(g.t("ui.meridian_title"), 14, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	title_box.add_child(g._label(g.t("ui.meridian_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	top_row.add_child(title_box)

	var unlocked: bool = int(g.profile.unlocked) >= 15
	if not unlocked:
		var locked_btn := g._button("", func():
			g._toast(g.t("ui.lock_meridians_req"), g.MUTED)
		, Color("1c282a"), Vector2(100, 44))
		locked_btn.name = "MeridianOpenBtn"
		locked_btn.disabled = true
		locked_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		g._apply_locked_button_content(locked_btn, g.t("ui.locked"), 11, g.MUTED, 11.0)
		top_row.add_child(locked_btn)
		vbox.add_child(top_row)
		vbox.add_child(g._locked_label_row(g.t("ui.lock_meridians_req"), 10, Color("ff9868"), Color("ff9868"), HORIZONTAL_ALIGNMENT_LEFT, true))
		return panel

	var open_btn := g._button(g.t("ui.meridian_summary_btn"), func(): show_meridian_modal(), Color("225046"), Vector2(100, 44))
	open_btn.name = "MeridianOpenBtn"
	open_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_row.add_child(open_btn)
	vbox.add_child(top_row)

	# Stat highlights / summary
	var cur_allocated: Dictionary = g.profile.get("meridians", {})
	var m_bonuses: Dictionary = g.content.meridian_bonuses(cur_allocated)
	var summary_row := HBoxContainer.new()
	summary_row.add_theme_constant_override("separation", 10)

	var stat_parts: Array = []
	if int(m_bonuses.max_hp) > 0: stat_parts.append(g.tf("ui.meridian_stat_hp_fmt", int(m_bonuses.max_hp)))
	if int(m_bonuses.shield_start) > 0: stat_parts.append(g.tf("ui.meridian_stat_shield_fmt", int(m_bonuses.shield_start)))
	if int(m_bonuses.first_attack_bonus) > 0: stat_parts.append(g.tf("ui.meridian_stat_atk_fmt", int(m_bonuses.first_attack_bonus)))
	if int(m_bonuses.strength_start) > 0: stat_parts.append(g.tf("ui.meridian_stat_str_fmt", int(m_bonuses.strength_start)))
	if int(m_bonuses.draw_turn1) > 0: stat_parts.append(g.tf("ui.meridian_stat_draw_fmt", int(m_bonuses.draw_turn1)))
	if int(m_bonuses.energy_turn1) > 0: stat_parts.append(g.tf("ui.meridian_stat_energy_fmt", int(m_bonuses.energy_turn1)))

	var summary_text := ""
	if stat_parts.is_empty():
		summary_text = g.t("ui.meridian_summary_none")
	else:
		var sep_sym: String = " · "
		var parts_str: Array[String] = []
		for p in stat_parts: parts_str.append(str(p))
		summary_text = "✦ " + sep_sym.join(parts_str)

	var sum_lbl := g._label(summary_text, 11, g.JADE if not stat_parts.is_empty() else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	sum_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_row.add_child(sum_lbl)

	var dust_count: int = int(g.profile.get("spirit_dust", 0))
	var dust_lbl := g._label(g.tf("ui.meridian_dust_cost", dust_count), 10, Color("d4aeff"), HORIZONTAL_ALIGNMENT_RIGHT)
	summary_row.add_child(dust_lbl)

	vbox.add_child(summary_row)
	return panel

func _build_meridian_constellation(branch: String, allocated: Dictionary) -> Control:
	var canvas := Control.new()
	canvas.name = "MeridianConstellationCanvas"
	canvas.custom_minimum_size = Vector2(300, 44)
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var branch_col: Color = g.JADE if branch == "ren" else (g.EMBER if branch == "du" else g.GOLD)
	canvas.draw.connect(func():
		var w: float = canvas.size.x
		var mid_y: float = 22.0
		var pts: Array[Vector2] = [
			Vector2(w * 0.2, mid_y),
			Vector2(w * 0.5, mid_y),
			Vector2(w * 0.8, mid_y)
		]
		var branch_nodes := ["%s_1" % branch, "%s_2" % branch, "%s_3" % branch]
		for i in range(pts.size() - 1):
			var r1: int = int(allocated.get(branch_nodes[i], 0))
			var r2: int = int(allocated.get(branch_nodes[i+1], 0))
			var line_col: Color = branch_col if (r1 > 0 and r2 > 0) else Color(branch_col.r, branch_col.g, branch_col.b, 0.25)
			canvas.draw_line(pts[i], pts[i+1], line_col, 2.5 if (r1 > 0 and r2 > 0) else 1.0, true)
		for i in pts.size():
			var r: int = int(allocated.get(branch_nodes[i], 0))
			if r > 0:
				canvas.draw_circle(pts[i], 9.0, Color(branch_col.r, branch_col.g, branch_col.b, 0.3))
				canvas.draw_circle(pts[i], 6.0, branch_col)
				canvas.draw_circle(pts[i], 2.5, Color.WHITE)
			else:
				canvas.draw_circle(pts[i], 5.0, Color(0.2, 0.3, 0.35, 0.6))
				canvas.draw_arc(pts[i], 5.0, 0, TAU, 16, Color(branch_col.r, branch_col.g, branch_col.b, 0.4), 1.5)
	)
	return canvas

func _close_meridian_modal() -> void:
	if g.overlay == null: return
	var existing: Node = g.overlay.get_node_or_null("MeridianModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

func show_meridian_modal() -> void:
	_close_meridian_modal()

	var modal := g._modal_dialog("MeridianModal", func(): _close_meridian_modal())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "MeridianModalPanel"
	var vp_w: int = int(g.get_viewport_rect().size.x)
	panel.custom_minimum_size = Vector2(mini(360, vp_w - 20), 540)
	panel.add_theme_stylebox_override("panel", g._panel(Color("091316"), 14, g.JADE))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	pad.add_child(vbox)

	# Header row
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 6)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	title_box.add_child(g._label(g.t("ui.meridian_title"), 16, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	title_box.add_child(g._label(g.t("ui.meridian_sub"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	header_row.add_child(title_box)

	var close_btn := g._button("✕", func(): _close_meridian_modal(), Color("223640"), Vector2(44, 44))
	close_btn.name = "MeridianCloseBtn"
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(close_btn)
	vbox.add_child(header_row)

	# Dust & Respec status bar
	var status_row := HBoxContainer.new()
	status_row.add_theme_constant_override("separation", 8)

	var dust_icon := TextureRect.new()
	dust_icon.custom_minimum_size = Vector2(20, 20)
	dust_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	dust_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	dust_icon.texture = load("res://assets/icons/hud_dust.png")
	dust_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_row.add_child(dust_icon)

	var cur_dust_lbl := g._label(g.tf("ui.meridian_dust_cost", int(g.profile.get("spirit_dust", 0))), 11, Color("d4aeff"), HORIZONTAL_ALIGNMENT_LEFT)
	cur_dust_lbl.name = "MeridianDustLabel"
	cur_dust_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_row.add_child(cur_dust_lbl)

	var reset_btn := g._button(g.t("ui.meridian_reset"), Callable(), Color("3a1c22"), Vector2(84, 44))
	reset_btn.name = "MeridianResetBtn"
	status_row.add_child(reset_btn)
	vbox.add_child(status_row)

	# Branch Tabs: 任脉 / 督脉 / 冲脉
	var tab_row := HBoxContainer.new()
	tab_row.name = "MeridianTabRow"
	tab_row.add_theme_constant_override("separation", 6)
	vbox.add_child(tab_row)

	var branches := ["ren", "du", "chong"]
	var tab_names := {
		"ren": g.t("ui.meridian_ren"),
		"du": g.t("ui.meridian_du"),
		"chong": g.t("ui.meridian_chong")
	}
	var tab_buttons: Dictionary = {}

	var constellation_box := VBoxContainer.new()
	constellation_box.name = "MeridianConstellationBox"
	vbox.add_child(constellation_box)

	# Scrollable Node Container
	var scroll := TouchScrollContainer.new()
	scroll.name = "MeridianScroll"
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = 260
	vbox.add_child(scroll)

	var nodes_list := VBoxContainer.new()
	nodes_list.name = "MeridianNodesList"
	nodes_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nodes_list.add_theme_constant_override("separation", 8)
	scroll.add_child(nodes_list)

	var meridian_state: Dictionary = {
		"current_branch": "ren",
		"cur_dust_lbl": cur_dust_lbl,
		"branches": branches,
		"tab_buttons": tab_buttons,
		"constellation_box": constellation_box,
		"nodes_list": nodes_list,
	}

	g._bind_touch_guard(reset_btn, func():
		g.reset_meridians()
		_refresh_meridian_modal(str(meridian_state["current_branch"]), meridian_state)
	, 14.0, "button")

	for b in branches:
		var branch_key: String = b
		var tab_b := g._button(tab_names[branch_key], Callable(), Color("0f191b"), Vector2(0, 44))
		tab_b.name = "MeridianTab_" + branch_key
		tab_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab_b.add_theme_font_size_override("font_size", 10)
		tab_b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = tab_b.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				(sb as StyleBoxFlat).content_margin_left = 4
				(sb as StyleBoxFlat).content_margin_right = 4
		g._bind_touch_guard(tab_b, func(): _refresh_meridian_modal(branch_key, meridian_state), 14.0, "tab_switch")
		tab_buttons[branch_key] = tab_b
		tab_row.add_child(tab_b)

	_refresh_meridian_modal("ren", meridian_state)

func _refresh_meridian_modal(branch: String, state: Dictionary) -> void:
	state["current_branch"] = branch
	var cur_dust_lbl: Label = state["cur_dust_lbl"]
	var branches: Array = state["branches"]
	var tab_buttons: Dictionary = state["tab_buttons"]
	var constellation_box: VBoxContainer = state["constellation_box"]
	var nodes_list: VBoxContainer = state["nodes_list"]

	cur_dust_lbl.text = g.tf("ui.meridian_dust_cost", int(g.profile.get("spirit_dust", 0)))
	for b in branches:
		var btn_obj: Button = tab_buttons.get(b)
		if btn_obj != null:
			var active: bool = (b == branch)
			var b_col: Color = g.JADE if b == "ren" else (g.EMBER if b == "du" else g.GOLD)
			var tab_sb: StyleBoxFlat = g._panel(Color("162a2d") if active else Color("0f191b"), 6, b_col if active else Color("233c42"))
			tab_sb.content_margin_left = 4
			tab_sb.content_margin_right = 4
			btn_obj.add_theme_stylebox_override("normal", tab_sb)

	for ch in constellation_box.get_children():
		constellation_box.remove_child(ch)
		ch.queue_free()

	var allocated: Dictionary = g.profile.get("meridians", {})
	constellation_box.add_child(_build_meridian_constellation(branch, allocated))

	for ch in nodes_list.get_children():
		nodes_list.remove_child(ch)
		ch.queue_free()

	var branch_nodes: Array[String] = []
	if branch == "ren": branch_nodes = ["ren_1", "ren_2", "ren_3"]
	elif branch == "du": branch_nodes = ["du_1", "du_2", "du_3"]
	elif branch == "chong": branch_nodes = ["chong_1", "chong_2", "chong_3"]

	for node_id in branch_nodes:
		var node_data: Dictionary = g.content.meridian_node(node_id)
		if node_data.is_empty(): continue
		var max_rank: int = int(node_data.get("max_rank", 5))
		var cur_rank: int = int(allocated.get(node_id, 0))
		var is_max: bool = (cur_rank >= max_rank)
		var cost: int = g.content.meridian_cost(node_id, cur_rank)
		var cur_dust: int = int(g.profile.get("spirit_dust", 0))

		var card := PanelContainer.new()
		card.name = "MeridianCard_" + node_id
		var branch_col: Color = g.JADE if branch == "ren" else (g.EMBER if branch == "du" else g.GOLD)
		card.add_theme_stylebox_override("panel", g._panel(Color("0f1d22"), 8, branch_col if cur_rank > 0 else Color("1a353c")))

		var card_pad := MarginContainer.new()
		for s in ["left", "right"]: card_pad.add_theme_constant_override("margin_%s" % s, 10)
		for s in ["top", "bottom"]: card_pad.add_theme_constant_override("margin_%s" % s, 8)
		card.add_child(card_pad)

		var card_v := VBoxContainer.new()
		card_v.add_theme_constant_override("separation", 6)
		card_pad.add_child(card_v)

		# Title row
		var c_top := HBoxContainer.new()
		c_top.add_theme_constant_override("separation", 6)
		var name_lbl := g._label(g.content.meridian_name(node_id, g.lang), 12, g.GOLD if cur_rank > 0 else Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT)
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c_top.add_child(name_lbl)

		var rank_lbl := g._label(g.tf("ui.meridian_rank_fmt", [cur_rank, max_rank]), 10, branch_col if cur_rank > 0 else g.MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
		c_top.add_child(rank_lbl)
		card_v.add_child(c_top)

		# Desc & Action row
		var c_bot := HBoxContainer.new()
		c_bot.add_theme_constant_override("separation", 8)

		var desc_text := g.content.meridian_desc(node_id, cur_rank if cur_rank > 0 else 1, g.lang)
		var desc_lbl := g._label(desc_text, 10, g.TEXT if cur_rank > 0 else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c_bot.add_child(desc_lbl)

		var btn_text := g.t("ui.meridian_maxed") if is_max else (g.t("ui.meridian_upgrade") + (" (%d)" % cost))
		var up_btn := g._button(btn_text, Callable(), Color("225046") if not is_max else Color("1c2b2e"), Vector2(96, 44))
		up_btn.name = "MeridianUpgradeBtn_" + node_id
		up_btn.disabled = is_max or (cur_dust < cost)
		var target_id: String = node_id
		g._bind_touch_guard(up_btn, func():
			var ok: bool = g.upgrade_meridian_node(target_id)
			if ok:
				_refresh_meridian_modal(str(state["current_branch"]), state)
		, 14.0, "button")
		c_bot.add_child(up_btn)
		card_v.add_child(c_bot)

		nodes_list.add_child(card)

func begin_tribulation_battle() -> void:
	var cur_realm: int = int(g.profile.get("cultivation_realm", 0))
	var enc: Dictionary = {
		"chapter": 888, "level": cur_realm + 1,
		"health": 60 + cur_realm * 25,
		"damage": 8 + cur_realm * 3,
		"reward": 50,
		"name": "紫霄心魔天劫",
		"name_en": "Heavenly Tribulation",
		"art_key": "m_s004",
		"art": "m_s004.png",
		"mechanics": {"shield_per_turn": 6},
		"adds": 0,
		"background": 4
	}
	g._battle_screen.prepare_battle_session("sandbox")
	g.current_stage = 0
	g.active_modifier = {"is_tribulation": true}
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	g.combat.create(g._battle_seed(), enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	g.show_battle()
	g._maybe_end_turn()

func begin_lethal_puzzle_battle(puzzle_id: String) -> void:
	var p: Dictionary = g.content.lethal_puzzle(puzzle_id)
	if p.is_empty(): return
	var enc: Dictionary = g.content.lethal_puzzle_encounter(p)
	g._battle_screen.prepare_battle_session("sandbox")
	g.current_stage = 0
	g.active_modifier = {
		"is_puzzle": true,
		"puzzle_id": puzzle_id,
		"name": str(p.get("title_zh", puzzle_id)),
		"name_en": str(p.get("title_en", puzzle_id)),
		"detail": str(p.get("desc_zh", "")),
		"detail_en": str(p.get("desc_en", ""))
	}
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(g._battle_seed(), enc, p.deck, int(p.get("player_hp", 30)), {}, [], {}, g.active_modifier, [], {})
	g.combat.state.energy = int(p.get("energy", 3))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	g.show_battle()
	g._maybe_end_turn()

func _cultivation_realm_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "CultivationRealmSection"
	panel.custom_minimum_size = Vector2(0, 95)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("131826"), 12, Color("38bdf8")))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	var realm_idx: int = clampi(int(g.profile.get("cultivation_realm", 0)), 0, 4)
	var realm_name: String = g.t("ui.cultivation_realm_%d" % realm_idx)
	vbox.add_child(g._label(g.tf("ui.cultivation_realm_header_fmt", realm_name), 15, Color("38bdf8"), HORIZONTAL_ALIGNMENT_LEFT))
	vbox.add_child(g._label(g.t("ui.tribulation_desc"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var trib_btn := g._button(g.t("ui.tribulation_title"), begin_tribulation_battle, Color("0284c7"), Vector2(140, 44))
	trib_btn.name = "TribulationBattleBtn"
	row.add_child(trib_btn)

	var preview_btn := g._button(g.t("ui.realm_ceremony_btn"), func(): _show_realm_breakthrough_ceremony(realm_idx, true), Color("1e293b"), Vector2(100, 44))
	preview_btn.name = "RealmCeremonyPreviewBtn"
	row.add_child(preview_btn)

	vbox.add_child(row)
	return panel

func _show_realm_breakthrough_ceremony(realm_idx: int, preview_only: bool = false, play_fanfare: bool = true) -> void:
	if g.overlay == null: return
	var modal := g._modal_dialog("BreakthroughCeremonyModal", func():
		var ex: Node = g.overlay.get_node_or_null("BreakthroughCeremonyModal")
		if ex: ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(330, 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0b151e"), 16, g.GOLD))
	panel.scale = Vector2(0.85, 0.85)
	panel.pivot_offset = Vector2(160, 180)
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	pad.add_child(vbox)

	var realm_name: String = g.t("ui.cultivation_realm_%d" % clampi(realm_idx, 0, 4))

	var head_lbl := g._label(g.t("ui.breakthrough_header"), 13, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	vbox.add_child(head_lbl)

	var title_lbl := g._label(g.tf("ui.breakthrough_realm_fmt", realm_name), 22, Color("38bdf8"), HORIZONTAL_ALIGNMENT_CENTER)
	vbox.add_child(title_lbl)

	var desc_box := PanelContainer.new()
	desc_box.add_theme_stylebox_override("panel", g._panel(Color("13232d"), 8, Color("1e3a4b")))
	var d_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: d_pad.add_theme_constant_override("margin_%s" % s, 10)
	desc_box.add_child(d_pad)
	var d_vbox := VBoxContainer.new()
	d_vbox.add_theme_constant_override("separation", 6)
	d_pad.add_child(d_vbox)

	var perks: Array = [
		g.tf("ui.breakthrough_perk_hp", realm_idx * 10),
		g.tf("ui.breakthrough_perk_shield", realm_idx * 5),
		g.t("ui.breakthrough_perk_qi"),
		g.t("ui.breakthrough_perk_cards")
	]

	for p_text in perks:
		d_vbox.add_child(g._label(p_text, 11, Color("cbd5e1"), HORIZONTAL_ALIGNMENT_LEFT, true))
	vbox.add_child(desc_box)

	var owned_boons: Array = g.profile.get("destiny_boons", [])
	if preview_only:
		if not owned_boons.is_empty():
			vbox.add_child(g._label(g.t("ui.breakthrough_attuned_boons_title"), 12, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
			var attuned_box := VBoxContainer.new()
			attuned_box.name = "AttunedDestinyBoonsBox"
			attuned_box.add_theme_constant_override("separation", 4)
			for b_id_raw in owned_boons:
				var b_id: String = str(b_id_raw)
				var b_data: Dictionary = g.content.destiny_boon(b_id)
				if b_data.is_empty(): continue
				var b_name: String = g.content.destiny_boon_name(b_data, g.lang)
				var b_desc: String = g.content.destiny_boon_desc(b_data, g.lang)
				var b_icon: String = str(b_data.get("icon", "✦"))
				attuned_box.add_child(g._label("%s %s · %s" % [b_icon, b_name, b_desc], 10, Color("cbd5e1"), HORIZONTAL_ALIGNMENT_LEFT, true))
			vbox.add_child(attuned_box)
		var hint_lbl := g._label(g.t("ui.breakthrough_preview_boon_hint"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
		hint_lbl.name = "BreakthroughPreviewHint"
		vbox.add_child(hint_lbl)
	else:
		# 3-Choice Destiny Boon Selection (突破本命仙命三选一)
		var candidate_keys: Array = []
		for bk in SpiritContent.DESTINY_BOONS:
			if not owned_boons.has(bk):
				candidate_keys.append(bk)
		candidate_keys.shuffle()
		var boon_choices: Array = candidate_keys.slice(0, 3)

		if not boon_choices.is_empty():
			vbox.add_child(g._label(g.t("ui.breakthrough_boon_prompt"), 12, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
			var boons_box := VBoxContainer.new()
			boons_box.name = "DestinyBoonsChoiceBox"
			boons_box.add_theme_constant_override("separation", 6)
			vbox.add_child(boons_box)

			var boon_picked := [false]
			for b_id in boon_choices:
				var b_data: Dictionary = g.content.destiny_boon(b_id)
				var b_name: String = g.content.destiny_boon_name(b_data, g.lang)
				var b_desc: String = g.content.destiny_boon_desc(b_data, g.lang)
				var b_icon: String = str(b_data.get("icon", "✦"))

				var b_card := PanelContainer.new()
				b_card.add_theme_stylebox_override("panel", g._panel(Color("15222d"), 8, Color("2e5466")))
				var b_pad := MarginContainer.new()
				for s in ["left", "right", "top", "bottom"]: b_pad.add_theme_constant_override("margin_%s" % s, 6)
				b_card.add_child(b_pad)

				var b_row := HBoxContainer.new()
				b_row.add_theme_constant_override("separation", 8)
				b_pad.add_child(b_row)

				var b_info := VBoxContainer.new()
				b_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				b_info.add_child(g._label("%s %s" % [b_icon, b_name], 11, g.GOLD))
				b_info.add_child(g._label(b_desc, 10, Color("cbd5e1"), HORIZONTAL_ALIGNMENT_LEFT, true))
				b_row.add_child(b_info)

				var pick_btn := g._button(g.t("ui.breakthrough_boon_attune"), func():
					if boon_picked[0]:
						return
					boon_picked[0] = true
					if not (g.profile.get("destiny_boons") is Array):
						g.profile["destiny_boons"] = []
					if not g.profile.destiny_boons.has(b_id):
						g.profile.destiny_boons.append(b_id)
						SpiritSave.write(g.profile)
					g._toast(g.tf("ui.destiny_boon_chosen", b_name), g.GOLD)
					g._haptic("heavy")
					modal.queue_free()
				, Color("059669"), Vector2(64, 44))
				pick_btn.name = "PickBoonBtn_%s" % b_id
				b_row.add_child(pick_btn)

				boons_box.add_child(b_card)

	var confirm_btn := g._button(g.t("ui.breakthrough_confirm"), func():
		modal.queue_free()
	, g.GOLD, Vector2(0, 44))
	confirm_btn.name = "BreakthroughConfirmBtn"
	vbox.add_child(confirm_btn)

	if play_fanfare:
		g.play_sfx("battle_victory", 0.0, 0.0)
	g._haptic("heavy")

	var tw := panel.create_tween()
	panel.tree_exited.connect(tw.kill)
	tw.tween_property(panel, "scale", Vector2(1.04, 1.04), 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "scale", Vector2(1.0, 1.0), 0.12)

func _lethal_puzzles_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "LethalPuzzlesSection"
	panel.custom_minimum_size = Vector2(0, 105)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("1e1724"), 12, Color("e879f9")))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	vbox.add_child(g._label(g.t("ui.lethal_puzzles_title"), 15, Color("e879f9"), HORIZONTAL_ALIGNMENT_LEFT))
	vbox.add_child(g._label(g.t("ui.lethal_puzzles_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var row := VBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var cleared_arr: Array = g.profile.get("lethal_puzzles_cleared", [])
	for p in g.content.LETHAL_PUZZLES:
		var pid: String = str(p.get("id", ""))
		var is_done: bool = cleared_arr.has(pid)
		var p_title: String = str(p.get("title_zh", pid)) if g.lang == "zh-Hans" else str(p.get("title_en", pid))
		var p_desc: String = str(p.get("desc_zh", "")) if g.lang == "zh-Hans" else str(p.get("desc_en", ""))
		var btn_text: String = ("✓ " + p_title) if is_done else p_title
		var item_box := VBoxContainer.new()
		item_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item_box.add_theme_constant_override("separation", 3)
		var p_btn := g._button(btn_text, func(): begin_lethal_puzzle_battle(pid), g.JADE if is_done else Color("2c1c38"), Vector2(0, 44))
		p_btn.name = "PuzzleBtn_%s" % pid
		p_btn.add_theme_font_size_override("font_size", 11)
		p_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item_box.add_child(p_btn)
		if not p_desc.is_empty():
			var p_desc_lbl := g._label(p_desc, 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
			p_desc_lbl.name = "PuzzleDesc_%s" % pid
			p_desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			item_box.add_child(p_desc_lbl)
		row.add_child(item_box)
	vbox.add_child(row)
	return panel

func begin_pagoda_battle(floor: int = 1) -> void:
	var enc: Dictionary = g.content.pagoda_encounter(floor)
	g._battle_screen.prepare_battle_session("sandbox")
	g.current_stage = 0
	g.active_modifier = {"is_pagoda": true, "pagoda_floor": floor}
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	g.combat.create(g._battle_seed(), enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	g.show_battle()
	g._maybe_end_turn()

func _spiritual_roots_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "SpiritualRootsSection"
	panel.custom_minimum_size = Vector2(0, 110)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("162433"), 12, Color("38bdf8")))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	var pts: int = int(g.profile.get("spiritual_root_points", 0))
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	var title_lbl := g._label(g.t("ui.spiritual_roots_title"), 13, Color("38bdf8"), HORIZONTAL_ALIGNMENT_LEFT, true)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(title_lbl)
	var pts_text: String = g.tf("ui.spiritual_root_pts_fmt", pts)
	var pts_lbl := g._label(pts_text, 11, g.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	pts_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(pts_lbl)
	var info_btn := g._button("i", _show_spiritual_roots_info_modal, Color("17363e"), Vector2(44, 44))
	info_btn.name = "SpiritualRootsInfoBtn"
	info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title_row.add_child(info_btn)
	vbox.add_child(title_row)
	vbox.add_child(g._label(g.t("ui.spiritual_roots_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 2)
	var roots: Dictionary = g.profile.get("spiritual_roots", {"metal": 1, "wood": 1, "water": 1, "fire": 1, "earth": 1})
	var elem_colors := {
		"metal": Color("2e384d"),
		"wood": Color("14432a"),
		"water": Color("143b5c"),
		"fire": Color("5c2614"),
		"earth": Color("4d3814")
	}
	var elem_borders := {
		"metal": Color("cbd5e1"),
		"wood": Color("4ade80"),
		"water": Color("60a5fa"),
		"fire": Color("f97316"),
		"earth": Color("facc15")
	}
	for elem in ["metal", "wood", "water", "fire", "earth"]:
		var val: int = int(roots.get(elem, 1))
		var elem_perk: Dictionary = g.content.SPIRITUAL_ROOT_PERKS.get(elem, {})
		var elem_name: String = str(elem_perk.get("name_zh" if g.lang != "en" else "name_en", elem))
		var short_name: String = elem.capitalize() if g.lang == "en" else elem_name.left(2)
		var btn_bg: Color = elem_colors.get(elem, Color("1e293b")) if pts > 0 else Color("0f172a")
		var b := g._button("%s:%d" % [short_name, val], func():
			if int(g.profile.get("spiritual_root_points", 0)) <= 0:
				_show_spiritual_roots_info_modal()
				return
			if SpiritSave.invest_spiritual_root(g.profile, elem):
				var succ_msg: String = g.tf("ui.spiritual_root_upgraded_toast", [elem_name, val + 1])
				g._toast(succ_msg, g.GOLD)
				g.show_camp()
		, btn_bg, Vector2(0, 44))
		b.name = "RootBtn_%s" % elem
		b.tooltip_text = "%s\n%s" % [elem_name, str(elem_perk.get("desc_zh" if g.lang != "en" else "desc_en", ""))]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 10)
		var border_col: Color = elem_borders.get(elem, g.GOLD) if pts > 0 else Color("2a3d42")
		for st_name in ["normal", "hover", "pressed"]:
			var b_style := g._button_style(btn_bg, 6, border_col, st_name)
			b_style.content_margin_left = 3
			b_style.content_margin_right = 3
			b_style.content_margin_top = 4
			b_style.content_margin_bottom = 4
			b.add_theme_stylebox_override(st_name, b_style)
		row.add_child(b)
	vbox.add_child(row)
	return panel

func _show_spiritual_roots_info_modal() -> void:
	if g.overlay == null or g.overlay.get_node_or_null("SpiritualRootsInfoModal") != null:
		return
	var close := func():
		var stale: Node = g.overlay.get_node_or_null("SpiritualRootsInfoModal")
		if stale != null:
			if stale.get_parent() != null: stale.get_parent().remove_child(stale)
			stale.queue_free()

	var modal := g._modal_dialog("SpiritualRootsInfoModal", close)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var vp_w: int = int(g.get_viewport_rect().size.x)
	var panel := PanelContainer.new()
	panel.name = "SpiritualRootsInfoModalPanel"
	panel.custom_minimum_size = Vector2(mini(340, vp_w - 24), 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0b171c"), 14, Color("38bdf8")))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	pad.add_child(col)

	var title_lbl := g._label(g.t("ui.spiritual_roots_info_title"), 15, Color("38bdf8"), HORIZONTAL_ALIGNMENT_CENTER, true)
	title_lbl.name = "SpiritualRootsInfoTitle"
	col.add_child(title_lbl)

	var roots: Dictionary = g.profile.get("spiritual_roots", {"metal": 1, "wood": 1, "water": 1, "fire": 1, "earth": 1})
	var elem_cols := {
		"metal": Color("e2e8f0"),
		"wood": Color("86efac"),
		"water": Color("7dd3fc"),
		"fire": Color("fdba74"),
		"earth": Color("fde047")
	}
	for elem in ["metal", "wood", "water", "fire", "earth"]:
		var val: int = int(roots.get(elem, 1))
		var elem_perk: Dictionary = g.content.SPIRITUAL_ROOT_PERKS.get(elem, {})
		var elem_name: String = str(elem_perk.get("name_zh" if g.lang != "en" else "name_en", elem))
		var elem_desc: String = str(elem_perk.get("desc_zh" if g.lang != "en" else "desc_en", ""))
		var row_lbl := g._label(g.tf("ui.spiritual_roots_info_row_fmt", [elem_name, val, elem_desc]), 11, elem_cols.get(elem, g.TEXT), HORIZONTAL_ALIGNMENT_LEFT, true)
		row_lbl.name = "SpiritualRootPerkRow_%s" % elem
		col.add_child(row_lbl)

	var earn_lbl := g._label(g.t("ui.spiritual_roots_info_earn"), 10, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	earn_lbl.name = "SpiritualRootsEarnTip"
	col.add_child(earn_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(btn_row)
	var close_btn := g._button(g.t("ui.close"), close, Color("17363e"), Vector2(120, 44))
	close_btn.name = "SpiritualRootsInfoCloseBtn"
	btn_row.add_child(close_btn)

func _endless_pagoda_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "EndlessPagodaSection"
	panel.custom_minimum_size = Vector2(0, 95)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("261a15"), 12, g.EMBER))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	var cur_fl: int = int(g.profile.get("pagoda_highest_floor", 1))
	var pag_title_row := HBoxContainer.new()
	var pag_title_lbl := g._label(g.t("ui.pagoda_title"), 13, g.EMBER, HORIZONTAL_ALIGNMENT_LEFT)
	pag_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pag_title_row.add_child(pag_title_lbl)
	var floor_text: String = g.tf("ui.pagoda_short_record_fmt", cur_fl)
	var pag_rec_lbl := g._label(floor_text, 11, g.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	pag_title_row.add_child(pag_rec_lbl)
	vbox.add_child(pag_title_row)
	vbox.add_child(g._label(g.t("ui.pagoda_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)

	var enter_str: String = g.tf("ui.pagoda_enter_btn", cur_fl)
	var enter_btn := g._button(enter_str, func(): begin_pagoda_battle(cur_fl), g.BTN_PRIMARY_LACQUER, Vector2(0, 44))
	enter_btn.name = "PagodaEnterBtn"
	enter_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(enter_btn)

	var pact_btn := g._button(g.t("ui.pact_title"), _show_soul_pacts_modal, Color("581c87"), Vector2(0, 44))
	pact_btn.name = "PagodaPactBtn"
	pact_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(pact_btn)

	vbox.add_child(btn_row)
	return panel

func _show_soul_pacts_modal() -> void:
	var existing: Node = g.overlay.get_node_or_null("SoulPactsModal")
	if existing != null:
		existing.queue_free()

	var modal := g._modal_dialog("SoulPactsModal", func():
		var ex: Node = g.overlay.get_node_or_null("SoulPactsModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 460)
	panel.add_theme_stylebox_override("panel", g._panel(Color("180b26"), 16, Color("a855f7")))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	pad.add_child(vbox)
	panel.add_child(pad)

	var hdr := HBoxContainer.new()
	var title_lbl := g._label(g.t("ui.pact_title"), 16, Color("e9d5ff"))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_lbl)
	var close_btn := g._button("✕", func():
		var ex: Node = g.overlay.get_node_or_null("SoulPactsModal")
		if ex != null: ex.queue_free()
	, Color("3b185f"), Vector2(44, 44))
	hdr.add_child(close_btn)
	vbox.add_child(hdr)

	vbox.add_child(g._label(g.t("ui.pact_sub"), 11, Color("c084fc"), HORIZONTAL_ALIGNMENT_LEFT, true))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.allow_horizontal = false
	scroll.custom_minimum_size = Vector2(0, 350)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list_box := VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 8)
	scroll.add_child(list_box)

	var bound_pacts: Array = g.profile.get("pagoda_soul_pacts", [])

	for pact_id in SpiritContent.PAGODA_SOUL_PACTS:
		var pact: Dictionary = SpiritContent.PAGODA_SOUL_PACTS[pact_id]
		var is_bound: bool = bound_pacts.has(pact_id)
		var p_name: String = str(pact.get("name_en" if g.lang == "en" else "name_zh", ""))
		var p_desc: String = str(pact.get("desc_en" if g.lang == "en" else "desc_zh", ""))

		var card_p := PanelContainer.new()
		var cp_style := g._panel(Color("26123d" if is_bound else "150a21"), 10, Color("c084fc" if is_bound else "4c1d95"))
		cp_style.content_margin_left = 10; cp_style.content_margin_right = 10
		cp_style.content_margin_top = 8; cp_style.content_margin_bottom = 8
		card_p.add_theme_stylebox_override("panel", cp_style)

		var c_vbox := VBoxContainer.new()
		c_vbox.add_theme_constant_override("separation", 4)
		card_p.add_child(c_vbox)

		var r_top := HBoxContainer.new()
		var n_lbl := g._label(p_name, 12, Color("fbbf24") if is_bound else Color("e2e8f0"))
		n_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r_top.add_child(n_lbl)

		if is_bound:
			var act_tag := g._label("★ " + g.t("ui.pagoda_pact_active"), 10, Color("34d399"))
			r_top.add_child(act_tag)
		c_vbox.add_child(r_top)

		c_vbox.add_child(g._label(p_desc, 10, Color("d8b4fe"), HORIZONTAL_ALIGNMENT_LEFT, true))

		var act_btn := g._button(g.t("ui.pagoda_unbind_btn") if is_bound else g.t("ui.pagoda_bind_btn"), func():
			if is_bound:
				SpiritSave.unbind_soul_pact(g.profile, pact_id)
				g._toast("✦ " + g.t("ui.pagoda_unbind_btn") + ": " + p_name, Color("fca5a5"))
			else:
				SpiritSave.bind_soul_pact(g.profile, pact_id)
				g._toast("✦ " + g.t("ui.pagoda_bind_btn") + ": " + p_name, Color("34d399"))
			_show_soul_pacts_modal()
		, Color("7e22ce" if not is_bound else "4c1d95"), Vector2(0, 44))
		act_btn.name = "PactToggleBtn_" + pact_id
		c_vbox.add_child(act_btn)

		list_box.add_child(card_p)

func begin_training_dummy_battle() -> void:
	g._battle_screen.prepare_battle_session("sandbox")
	g.current_stage = 0
	var seed := g._battle_seed()
	g.active_modifier = {"is_training_dummy": true}
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	var dummy_enc := {
		"name": "机关木人桩",
		"name_en": "Training Dummy",
		"art_key": "m_s001",
		"health": 99999,
		"damage": 0,
		"chapter": 1,
		"level": 1,
		"adds": 0,
		"mechanics": {},
	}
	g.combat.create(seed, dummy_enc, g.profile.deck, 60, g.profile.upgrades, equipped, g.profile.card_runes, g.active_modifier, g.profile.relics, g._current_hero_mastery_bonuses(false), g.profile.equipment_tiers, g.profile.equipment_inscriptions, g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(g._combat_event)
	g.show_battle()
	g._maybe_end_turn()

func _training_dummy_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "TrainingDummySection"
	panel.custom_minimum_size = Vector2(0, 90)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("161a0e"), 12, Color("eab308")))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	vbox.add_child(g._label(g.t("ui.training_dummy_title"), 15, Color("fde047"), HORIZONTAL_ALIGNMENT_LEFT))
	vbox.add_child(g._label(g.t("ui.training_dummy_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var enter_btn := g._button(g.t("ui.training_dummy_enter"), begin_training_dummy_battle, Color("713f12"), Vector2(160, 44))
	enter_btn.name = "TrainingDummyEnterBtn"
	enter_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	vbox.add_child(enter_btn)
	return panel

func _hero_skins_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "HeroSkinsSection"
	panel.custom_minimum_size = Vector2(0, 90)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("0f191f"), 12, Color("a855f7")))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	vbox.add_child(g._label(g.t("ui.skin_selector_title"), 14, Color("c084fc"), HORIZONTAL_ALIGNMENT_LEFT))
	vbox.add_child(g._label(g.t("ui.skin_selector_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var hero_class: String = str(g.profile.get("hero_class", "fox_spirit"))
	var raw_skins: Array = g.content.HERO_SKINS.get(hero_class, [])
	var skins: Array = raw_skins if not raw_skins.is_empty() else [{"id": "default", "name_zh": "原生法相", "name_en": "Default"}]
	var cur_skin: String = str(g.profile.get("hero_skins", {}).get(hero_class, "default"))

	var skin_grid := GridContainer.new()
	skin_grid.columns = 2
	skin_grid.add_theme_constant_override("h_separation", 6)
	skin_grid.add_theme_constant_override("v_separation", 6)
	skin_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for sk in skins:
		var skin_id: String = "default"
		var s_name: String = ""
		if sk is Dictionary:
			var sk_dict: Dictionary = sk
			skin_id = str(sk_dict.get("id", "default"))
			s_name = str(sk_dict.get("name_en" if g.lang == "en" else "name_zh", skin_id))
		else:
			skin_id = str(sk)
			s_name = ("原生法相" if g.lang != "en" else "Default") if skin_id == "default" else skin_id
		var is_equipped: bool = (skin_id == cur_skin)
		var btn_text: String = g.tf("ui.skin_equipped_fmt", s_name) if is_equipped else s_name
		var skin_btn := g._button(btn_text, func():
			if not (g.profile.get("hero_skins") is Dictionary): g.profile["hero_skins"] = {}
			g.profile.hero_skins[hero_class] = skin_id
			SpiritSave.write(g.profile)
			g.play_sfx("equip")
			g._toast(g.t("ui.skin_equipped_toast"), g.GOLD)
			show_camp()
		, Color("581c87") if is_equipped else Color("1e1b4b"), Vector2(0, 44))
		skin_btn.name = "SkinBtn_%s" % skin_id
		skin_btn.clip_text = true
		skin_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		skin_btn.add_theme_font_size_override("font_size", 10)
		skin_grid.add_child(skin_btn)
	vbox.add_child(skin_grid)
	return panel

func _hexagram_divination_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "HexagramDivinationSection"
	panel.custom_minimum_size = Vector2(0, 90)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("16120b"), 12, Color("eab308")))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	pad.add_child(vbox)

	var active_hex: String = str(g.profile.get("active_hexagram", ""))
	var hex_title: String = g.t("ui.hexagram_title")
	var h_info: Dictionary = g.content.hexagram(active_hex) if not active_hex.is_empty() else {}
	if not h_info.is_empty():
		var h_name: String = str(h_info.get("name_en" if g.lang == "en" else "name_zh", active_hex))
		var h_desc: String = str(h_info.get("desc_en" if g.lang == "en" else "desc_zh", ""))
		var hex_lbl := g._label("%s: %s %s" % [hex_title, h_info.get("symbol", "☯"), h_name], 14, Color("facc15"), HORIZONTAL_ALIGNMENT_LEFT, true)
		hex_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_child(hex_lbl)
		vbox.add_child(g._label(h_desc, 10, Color("fef08a"), HORIZONTAL_ALIGNMENT_LEFT, true))
	else:
		var hex_lbl := g._label(hex_title, 14, Color("facc15"), HORIZONTAL_ALIGNMENT_LEFT, true)
		hex_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.add_child(hex_lbl)
		vbox.add_child(g._label(g.t("ui.hexagram_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var cast_btn := g._button(g.t("ui.cast_hexagram"), func():
		var all_hex: Array = g.content.HEXAGRAMS
		var p_info: Dictionary = all_hex[randi() % all_hex.size()]
		var picked: String = str(p_info.get("id", "hex_qian"))
		g.profile["active_hexagram"] = picked
		SpiritSave.write(g.profile)
		g.play_sfx("card_upgrade")
		var p_name: String = str(p_info.get("name_en" if g.lang == "en" else "name_zh", picked))
		var p_desc: String = str(p_info.get("desc_en" if g.lang == "en" else "desc_zh", ""))
		g._toast("☯ %s: %s" % [p_name, p_desc], g.GOLD)
		show_camp()
	, Color("854d0e"), Vector2(160, 44))
	cast_btn.name = "CastHexagramBtn"
	cast_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	vbox.add_child(cast_btn)
	return panel

func _card_fusion_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "CardFusionSection"
	panel.custom_minimum_size = Vector2(0, 70)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("101f1c"), 12, Color("06b6d4")))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	pad.add_child(row)

	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override("separation", 2)
	row.add_child(texts)

	texts.add_child(g._label(g.t("ui.card_fusion_title"), 14, Color("67e8f9")))
	var fused_cnt: int = g.profile.get("fused_cards", {}).size() if (g.profile.get("fused_cards") is Dictionary) else 0
	texts.add_child(g._label(g.t("ui.card_fusion_sub") + (" (%d)" % fused_cnt), 10, g.MUTED))

	var open_btn := g._button(g.t("ui.card_fusion_open"), show_card_fusion_modal, Color("0e7490"), Vector2(90, 44))
	open_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(open_btn)
	return panel

func _bestiary_section() -> Control:
	var panel := PanelContainer.new()
	panel.name = "BestiarySection"
	panel.custom_minimum_size = Vector2(0, 70)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", g._panel(Color("1b1510"), 12, Color("f97316")))

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	panel.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	pad.add_child(row)

	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	texts.add_theme_constant_override("separation", 2)
	row.add_child(texts)

	texts.add_child(g._label(g.t("ui.bestiary_title"), 14, Color("fb923c")))
	var total_kills: int = 0
	if g.profile.get("bestiary_kills") is Dictionary:
		for k in g.profile.bestiary_kills: total_kills += int(g.profile.bestiary_kills[k])
	texts.add_child(g._label(g.t("ui.bestiary_sub") + (" (%d)" % total_kills), 10, g.MUTED))

	var open_btn := g._button(g.t("ui.bestiary_open"), show_bestiary_modal, Color("9a3412"), Vector2(90, 44))
	open_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(open_btn)
	return panel

func _card_base_stat(card_data: Dictionary, op: String) -> int:
	var effects: Array = card_data.get("effects", [])
	if not effects.is_empty():
		var total: int = 0
		for eff in effects:
			if eff is Dictionary and str(eff.get("operation", "")) == op:
				total += int(eff.get("amount", 0))
		return total
	return int(card_data.get(op, 0))

func _card_name_for_lang(card_data: Dictionary, fallback_id: String, target_lang: String) -> String:
	if card_data.has("nameKey") and not str(card_data.nameKey).is_empty():
		return g.content.text(str(card_data.nameKey), target_lang)
	return str(card_data.get("name_en" if target_lang == "en" else "name", fallback_id))

func _collect_card_effects(card_data: Dictionary) -> Array:
	var out: Array = []
	var effects: Array = card_data.get("effects", [])
	if not effects.is_empty():
		for eff in effects:
			if eff is Dictionary:
				out.append(eff.duplicate(true))
		return out
	var dmg: int = int(card_data.get("damage", 0))
	if dmg > 0:
		out.append({"operation": "damage", "target": "opponent", "amount": dmg})
	var shld: int = int(card_data.get("shield", 0))
	if shld > 0:
		out.append({"operation": "shield", "target": "actor", "amount": shld})
	return out

func show_card_fusion_modal() -> void:
	var existing: Node = g.overlay.get_node_or_null("CardFusionModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

	var modal := g._modal_dialog("CardFusionModal", func():
		var ex: Node = g.overlay.get_node_or_null("CardFusionModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 440)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0c1a1f"), 16, Color("06b6d4")))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	pad.add_child(vbox)
	panel.add_child(pad)

	# Header
	var hdr := HBoxContainer.new()
	var title_lbl := g._label(g.t("ui.card_fusion_title"), 16, Color("67e8f9"))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_lbl)
	var close_btn := g._button("✕", func():
		var ex: Node = g.overlay.get_node_or_null("CardFusionModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	, Color("17363e"), Vector2(44, 44))
	close_btn.name = "CardFusionCloseBtn"
	hdr.add_child(close_btn)
	vbox.add_child(hdr)

	vbox.add_child(g._label(g.t("ui.card_fusion_sub"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	var cost_lbl := g._label(g.tf("ui.card_fusion_cost_fmt", [CARD_FUSION_GOLD_COST, CARD_FUSION_DUST_COST]), 10, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	cost_lbl.name = "CardFusionCostLabel"
	vbox.add_child(cost_lbl)

	var deck: Array = g.profile.get("deck", []).duplicate()
	var eligible_indices: Array[int] = []
	for i in range(deck.size()):
		var check_cid: String = str(deck[i])
		if check_cid.begins_with("fused_"):
			continue
		if g.content.card(check_cid).is_empty():
			continue
		eligible_indices.append(i)
	if eligible_indices.size() < 2:
		vbox.add_child(g._label(g.t("ui.card_fusion_no_eligible"), 12, Color("ef4444"), HORIZONTAL_ALIGNMENT_CENTER, true))
		return

	var pick_state: Dictionary = {"c1": -1, "c2": -1, "synth_btn": null}
	var preview_lbl := g._label(g.t("ui.card_fusion_preview"), 11, Color("fef08a"), HORIZONTAL_ALIGNMENT_CENTER)
	preview_lbl.name = "CardFusionPreviewLabel"

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.custom_minimum_size = Vector2(310, 240)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var card_list := VBoxContainer.new()
	card_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_list.add_theme_constant_override("separation", 6)
	scroll.add_child(card_list)

	for idx in eligible_indices:
		var cid: String = str(deck[idx])
		var c_data: Dictionary = g.content.card(cid)
		if c_data.is_empty(): continue
		var c_name: String = g._card_name(c_data, cid)
		var c_cost: int = int(c_data.get("cost", 1))
		var card_btn := g._button(g.tf("ui.card_fusion_opt_fmt", [c_name, c_cost]), Callable(), Color("132d36"), Vector2(0, 44))
		card_btn.name = "CardFusionOptBtn_%d" % idx
		card_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		g._bind_touch_guard(card_btn, func():
			if pick_state.c1 == idx:
				pick_state.c1 = -1
			elif pick_state.c2 == idx:
				pick_state.c2 = -1
			elif pick_state.c1 == -1:
				pick_state.c1 = idx
			elif pick_state.c2 == -1:
				pick_state.c2 = idx
			else:
				pick_state.c1 = idx

			# Update preview
			if pick_state.c1 >= 0 and pick_state.c2 >= 0 and pick_state.c1 != pick_state.c2:
				var c1_id: String = str(deck[pick_state.c1])
				var c2_id: String = str(deck[pick_state.c2])
				var c1_data: Dictionary = g.content.card(c1_id)
				var c2_data: Dictionary = g.content.card(c2_id)
				var sep := " / " if g.lang == "en" else "·"
				var fused_name: String = "%s%s%s" % [g._card_name(c1_data, c1_id), sep, g._card_name(c2_data, c2_id)]
				preview_lbl.text = g.tf("ui.card_fusion_preview_fmt", [
					fused_name,
					mini(int(c1_data.get("cost", 1)), int(c2_data.get("cost", 1))),
					_card_base_stat(c1_data, "damage") + _card_base_stat(c2_data, "damage"),
					_card_base_stat(c1_data, "shield") + _card_base_stat(c2_data, "shield")
				])
				var sb_on: Button = pick_state.get("synth_btn") as Button
				if sb_on != null: sb_on.disabled = false
			else:
				preview_lbl.text = g.t("ui.card_fusion_preview")
				var sb_off: Button = pick_state.get("synth_btn") as Button
				if sb_off != null: sb_off.disabled = true
		)
		card_list.add_child(card_btn)

	vbox.add_child(preview_lbl)

	var fuse_action_btn := g._button(g.t("ui.card_fusion_synthesize"), func():
		if pick_state.c1 >= 0 and pick_state.c2 >= 0 and pick_state.c1 != pick_state.c2:
			if int(g.profile.get("gold", 0)) < CARD_FUSION_GOLD_COST or int(g.profile.get("spirit_dust", 0)) < CARD_FUSION_DUST_COST:
				g._toast(g.tf("ui.card_fusion_need_cost", [CARD_FUSION_GOLD_COST, CARD_FUSION_DUST_COST]), g.EMBER)
				return

			var idx1: int = pick_state.c1
			var idx2: int = pick_state.c2
			var c1_id: String = str(deck[idx1])
			var c2_id: String = str(deck[idx2])
			var c1_data: Dictionary = g.content.card(c1_id)
			var c2_data: Dictionary = g.content.card(c2_id)

			var fused_id: String = "fused_%s_%s" % [c1_id, c2_id]
			var combined_effects: Array = _collect_card_effects(c1_data)
			combined_effects.append_array(_collect_card_effects(c2_data))
			var fused_name_zh: String = "%s·%s" % [_card_name_for_lang(c1_data, c1_id, "zh-Hans"), _card_name_for_lang(c2_data, c2_id, "zh-Hans")]
			var fused_name_en: String = "%s / %s" % [_card_name_for_lang(c1_data, c1_id, "en"), _card_name_for_lang(c2_data, c2_id, "en")]
			var fused_card := {
				"id": fused_id,
				"nameKey": "card." + fused_id,
				"name": fused_name_zh,
				"name_en": fused_name_en,
				"cost": mini(int(c1_data.get("cost", 1)), int(c2_data.get("cost", 1))),
				"kind": c1_data.get("kind", "Attack"),
				"element": str(c1_data.get("element", "fire")),
				"damage": _card_base_stat(c1_data, "damage") + _card_base_stat(c2_data, "damage"),
				"shield": _card_base_stat(c1_data, "shield") + _card_base_stat(c2_data, "shield"),
				"draw": maxi(_card_base_stat(c1_data, "draw"), _card_base_stat(c2_data, "draw")),
				"effects": combined_effects,
				"exhaust": bool(c1_data.get("exhaust", false)) or bool(c2_data.get("exhaust", false)),
				"rarity": "Rare",
			}
			var prev_lang: String = g.lang
			g.lang = "zh-Hans"
			fused_card["desc"] = g._card_description(fused_card)
			g.lang = "en"
			fused_card["desc_en"] = g._card_description(fused_card)
			g.lang = prev_lang

			# 1. Deduct Gold & Spirit Dust
			g.profile.gold = maxi(0, int(g.profile.get("gold", 0)) - CARD_FUSION_GOLD_COST)
			g.profile.spirit_dust = maxi(0, int(g.profile.get("spirit_dust", 0)) - CARD_FUSION_DUST_COST)

			# 2. Register fused card
			if not (g.profile.get("fused_cards") is Dictionary): g.profile["fused_cards"] = {}
			g.profile.fused_cards[fused_id] = fused_card
			g.content.register_custom_card(fused_card)

			# 3. Update collection ownership
			g.profile.collection[c1_id] = maxi(0, int(g.profile.collection.get(c1_id, 0)) - 1)
			g.profile.collection[c2_id] = maxi(0, int(g.profile.collection.get(c2_id, 0)) - 1)
			g.profile.collection[fused_id] = int(g.profile.collection.get(fused_id, 0)) + 1

			# 4. Replace idx1 with fused card and vacate idx2 BEFORE scanning collection for backfill
			g.profile.deck[idx1] = fused_id
			g.profile.deck[idx2] = ""
			var best_backfill_id: String = ""
			var best_backfill_score: float = -INF
			for raw_cid in g.profile.collection.keys():
				var cand_id: String = str(raw_cid)
				if int(g.profile.collection.get(cand_id, 0)) <= g.profile.deck.count(cand_id):
					continue
				var cand_card: Dictionary = g.content.card(cand_id)
				if cand_card.is_empty() or str(cand_card.get("rarity", "")) == "Curse":
					continue
				var sc: float = g._card_build_score(cand_card)
				if sc > best_backfill_score:
					best_backfill_score = sc
					best_backfill_id = cand_id
			if not best_backfill_id.is_empty():
				g.profile.deck[idx2] = best_backfill_id
			else:
				g.profile.collection["strike"] = int(g.profile.collection.get("strike", 0)) + 1
				g.profile.deck[idx2] = "strike"

			# 5. Reconcile all presets & entry snapshot, then save
			g._reconcile_all_deck_presets()
			SpiritSave.write(g.profile)

			g.play_sfx("card_upgrade")
			var display_name: String = str(fused_card.name_en if g.lang == "en" else fused_card.name)
			g._toast("✦ %s ✦ %s" % [display_name, g.t("ui.card_fusion_success")], g.GOLD)
			var ex: Node = g.overlay.get_node_or_null("CardFusionModal")
			if ex != null:
				if ex.get_parent(): ex.get_parent().remove_child(ex)
				ex.queue_free()
			show_camp()
	, Color("0891b2"), Vector2(160, 44))
	fuse_action_btn.name = "CardFusionSynthesizeBtn"
	fuse_action_btn.disabled = true
	pick_state["synth_btn"] = fuse_action_btn
	vbox.add_child(fuse_action_btn)

func show_bestiary_modal() -> void:
	var existing: Node = g.overlay.get_node_or_null("BestiaryModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

	var modal := g._modal_dialog("BestiaryModal", func():
		var ex: Node = g.overlay.get_node_or_null("BestiaryModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 460)
	panel.add_theme_stylebox_override("panel", g._panel(Color("16120e"), 16, Color("f97316")))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	pad.add_child(vbox)
	panel.add_child(pad)

	# Header
	var hdr := HBoxContainer.new()
	var title_lbl := g._label(g.t("ui.bestiary_title"), 16, Color("fb923c"))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_lbl)
	var close_btn := g._button("✕", func():
		var ex: Node = g.overlay.get_node_or_null("BestiaryModal")
		if ex != null: ex.queue_free()
	, Color("2d1c16"), Vector2(44, 44))
	hdr.add_child(close_btn)
	vbox.add_child(hdr)

	vbox.add_child(g._label(g.t("ui.bestiary_sub"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	var kills_dict: Dictionary = g.profile.get("bestiary_kills", {})
	var enemies: Array = g.content.MONSTER_ROSTER

	# Show first 50 monsters
	for i in range(mini(enemies.size(), 50)):
		var en: Dictionary = enemies[i]
		var en_id: String = str(en.get("id", ""))
		var en_name: String = str(en.get("name_en" if g.lang == "en" else "name", en_id))
		var kills: int = int(kills_dict.get(en_id, 0))

		var item_panel := PanelContainer.new()
		item_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item_panel.add_theme_stylebox_override("panel", g._panel(Color("221813"), 8, Color("452416")))
		var m_pad := MarginContainer.new()
		for s in ["left", "right", "top", "bottom"]: m_pad.add_theme_constant_override("margin_%s" % s, 8)
		item_panel.add_child(m_pad)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		m_pad.add_child(row)

		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)

		info.add_child(g._label(en_name, 12, Color("fed7aa")))
		var tier_str: String = g.tf("ui.bestiary_tier_fmt", int(en.get("tier", 1)))
		var mastery_str: String = g.tf("ui.bestiary_slain_fmt", kills)
		var bonus_str: String = g.t("ui.bestiary_bonus_dmg") if kills >= 5 else ""
		info.add_child(g._label("%s | %s%s" % [tier_str, mastery_str, bonus_str], 10, Color("fb923c") if kills >= 5 else g.MUTED))

		list.add_child(item_panel)

func _get_celestial_info() -> Dictionary:
	# Pin to Noon when test_day_override is active so visual snapshots and CI pixel-diff never flake across UTC hours
	var hour: int = 12 if g.test_day_override >= 0 else int(Time.get_datetime_dict_from_system().get("hour", 12))
	if hour >= 5 and hour < 11:
		return {"name": g.t("ui.celestial_dawn"), "color": Color("f59e0b"), "bg": Color("241708"), "icon_path": "res://assets/icons/star.png"}
	elif hour >= 11 and hour < 17:
		return {"name": g.t("ui.celestial_noon"), "color": Color("facc15"), "bg": Color("1f2618"), "icon_path": "res://assets/icons/star.png"}
	elif hour >= 17 and hour < 21:
		return {"name": g.t("ui.celestial_dusk"), "color": Color("f43f5e"), "bg": Color("2e0d17"), "icon_path": "res://assets/icons/campfire.png"}
	else:
		return {"name": g.t("ui.celestial_midnight"), "color": Color("d8b4fe"), "bg": Color("17112c"), "icon_path": "res://assets/icons/star.png"}

func _show_run_history_modal() -> void:
	var existing: Node = g.overlay.get_node_or_null("ChroniclesModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

	var modal := g._modal_dialog("ChroniclesModal", func():
		var ex: Node = g.overlay.get_node_or_null("ChroniclesModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 460)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0f172a"), 16, Color("6366f1")))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	pad.add_child(vbox)
	panel.add_child(pad)

	var hdr := HBoxContainer.new()
	var title_lbl := g._label(g.t("ui.chronicles_title"), 16, Color("818cf8"))
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_lbl)
	var close_btn := g._button("✕", func():
		var ex: Node = g.overlay.get_node_or_null("ChroniclesModal")
		if ex != null: ex.queue_free()
	, Color("1e1b4b"), Vector2(44, 44))
	hdr.add_child(close_btn)
	vbox.add_child(hdr)

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var hist: Array = g.profile.get("run_history", [])
	if hist.is_empty():
		list.add_child(g._label(g.t("ui.chronicles_empty"), 12, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	else:
		for i in range(hist.size() - 1, -1, -1):
			var entry: Dictionary = hist[i]
			var stage_num: int = int(entry.get("stage", 1))
			var res_key: String = str(entry.get("result", "victory"))
			var is_vic: bool = (res_key == "victory")
			var result_str: String = g.t("ui.chronicles_vic") if is_vic else g.t("ui.chronicles_def")
			var turn_cnt: int = int(entry.get("turns", 1))
			var hero_id: String = str(entry.get("hero_class", "fox_spirit"))
			var hero_name: String = g.t("hero.%s.name" % hero_id)
			var deck_sz: int = int(entry.get("deck_size", 0))

			var card_p := PanelContainer.new()
			var accent_col := Color("10b981") if is_vic else Color("ef4444")
			var card_style := g._panel(Color("1e293b", 0.95), 8, accent_col)
			card_style.content_margin_left = 10; card_style.content_margin_right = 10
			card_style.content_margin_top = 6; card_style.content_margin_bottom = 6
			card_p.add_theme_stylebox_override("panel", card_style)

			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 8)
			card_p.add_child(row)

			var icon_tr := g._inline_icon("res://assets/icons/crown.png" if is_vic else "res://assets/icons/swords.png", 18.0)
			if not is_vic:
				icon_tr.modulate = Color("ef4444")
			row.add_child(icon_tr)

			var details := VBoxContainer.new()
			details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			details.add_theme_constant_override("separation", 2)
			row.add_child(details)

			var line1 := g._label("%s · %s" % [result_str, hero_name], 12, Color("f8fafc"))
			details.add_child(line1)

			var cards_str := "%d 张牌" % deck_sz if g.lang != "en" else "%d Cards" % deck_sz
			var line2_txt := g.tf("ui.chronicles_run_fmt", [turn_cnt, cards_str, str(stage_num)])
			var line2 := g._label(line2_txt, 10, g.MUTED)
			details.add_child(line2)

			var copy_btn := g._button("", func():
				var share_text := g.tf("ui.chronicles_share_fmt", [hero_name, result_str, stage_num, turn_cnt, cards_str])
				DisplayServer.clipboard_set(share_text)
				g._toast(g.t("ui.chronicles_copied"), g.GOLD)
			, Color("1e293b"), Vector2(44, 44))
			copy_btn.name = "ChroniclesCopyBtn"
			copy_btn.tooltip_text = g.t("ui.chronicles_share")
			var copy_center := CenterContainer.new()
			copy_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			copy_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
			copy_center.add_child(g._vector_icon("copy", 16.0, Color("cbd5e1"), "CopyIcon"))
			copy_btn.add_child(copy_center)
			row.add_child(copy_btn)

			list.add_child(card_p)




