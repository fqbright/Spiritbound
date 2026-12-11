extends RefCounted
class_name RewardsScreen

# Composition, not inheritance — see MapScreen's header comment (game_map_screen.gd) for
# why. `g` is the live SpiritGame instance; every reference to shared state or another
# screen's function goes through it.
var g: SpiritGame
var _chest_opened_gen: int = -1
var _reward_details_gen: int = -1
var _reward_details_claimed: bool = false
var _finishing_reward_gen: int = -1

func _init(game: SpiritGame) -> void:
	g = game

func show_reward() -> void:
	g.current_screen_name = "reward"
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("dab56e"), "lantern-marsh-v1.jpg", 0.17)
	# Idempotent fallback settlement (primary settlement runs in _record_battle_result on win)
	g._settle_battle_card_mastery(true)
	var page := g._create_page(10)
	page.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_child(g._display_label(g.t("ui.battle_won"), 26, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	_spawn_victory_coin_fountain(page)
	_spawn_victory_spirit_radiance(page)
	g._haptic("heavy")

	# Battle Telemetry Summary Row
	if g.battle_telemetry and (int(g.battle_telemetry.get("dmg_dealt", 0)) > 0 or int(g.battle_telemetry.get("turns", 1)) > 0):
		var tel_box := PanelContainer.new()
		tel_box.name = "BattleTelemetryBox"
		tel_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var t_style := g._panel(Color("0f2026", 0.94), 10, Color("1f404d"))
		t_style.content_margin_left = 14; t_style.content_margin_right = 14
		t_style.content_margin_top = 6; t_style.content_margin_bottom = 6
		tel_box.add_theme_stylebox_override("panel", t_style)

		var tel_vbox := VBoxContainer.new()
		tel_vbox.add_theme_constant_override("separation", 3)
		tel_box.add_child(tel_vbox)

		var tel_row := HBoxContainer.new()
		tel_row.alignment = BoxContainer.ALIGNMENT_CENTER
		tel_row.add_theme_constant_override("separation", 14)
		tel_row.add_child(g._label(g.tf("ui.telemetry_turns", int(g.battle_telemetry.get("turns", 1))), 11, g.MUTED))
		tel_row.add_child(g._label(g.tf("ui.telemetry_damage", int(g.battle_telemetry.get("dmg_dealt", 0))), 11, Color("fca5a5")))
		tel_row.add_child(g._label(g.tf("ui.telemetry_shield", int(g.battle_telemetry.get("dmg_blocked", 0))), 11, Color("93c5fd")))
		tel_vbox.add_child(tel_row)

		# Best MVP Card
		var impacts: Dictionary = g.battle_telemetry.get("card_impact", {})
		var best_card_id := ""
		var best_score := 0
		for cid in impacts:
			if int(impacts[cid]) > best_score:
				best_score = int(impacts[cid])
				best_card_id = cid
		if not best_card_id.is_empty():
			var c_data := g.content.card(best_card_id)
			var c_name: String = g._card_name(c_data, best_card_id)
			var mvp_lbl := g._label("★ %s: %s (+%d)" % [g.t("ui.mvp_card"), c_name, best_score], 11, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
			tel_vbox.add_child(mvp_lbl)

		var scroll_btn := g._button(g.t("ui.victory_scroll_btn"), _show_victory_scroll_modal, Color("592e1e"), Vector2(140, 44))
		scroll_btn.name = "VictoryScrollBtn"
		tel_vbox.add_child(scroll_btn)

		page.add_child(tel_box)

	var cur_streak: int = int(g.profile.get("win_streak", 0))
	if cur_streak >= 2:
		var streak_box := PanelContainer.new()
		streak_box.name = "RewardWinStreakBadge"
		streak_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var s_style := g._panel(Color(0.22, 0.08, 0.03, 0.94), 10, Color("ff9933"))
		s_style.content_margin_left = 14; s_style.content_margin_right = 14
		s_style.content_margin_top = 4; s_style.content_margin_bottom = 4
		streak_box.add_theme_stylebox_override("panel", s_style)
		var s_row := HBoxContainer.new()
		s_row.alignment = BoxContainer.ALIGNMENT_CENTER
		s_row.add_theme_constant_override("separation", 5)
		s_row.add_child(g._inline_icon("res://assets/icons/rune_burning.png", 14.0))
		var s_lbl := g._label(g.tf("ui.win_streak_badge", cur_streak) + " (" + g.t("ui.win_streak_bonus") + " +%d%%)" % mini(cur_streak * 5, 25), 11, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER)
		s_row.add_child(s_lbl)
		streak_box.add_child(s_row)
		page.add_child(streak_box)

	var chest := TextureRect.new()
	var atlas := AtlasTexture.new()
	atlas.atlas = g._texture("chest-atlas-v1.png")
	atlas.region = Rect2(0, 0, atlas.atlas.get_width() / 2.0, atlas.atlas.get_height())
	chest.texture = atlas
	chest.custom_minimum_size = Vector2(200, 180)
	chest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	chest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	chest.pivot_offset = Vector2(100, 90)
	page.add_child(chest)

	var open := g._button(g.t("ui.open_chest"), Callable(), g.BTN_PRIMARY_LACQUER, Vector2(220, 52))
	open.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	g._bind_touch_guard(open, func(): _open_chest(chest, atlas, open))
	page.add_child(open)
	if g.auto_battle_active:
		_auto_handle_chest(chest, atlas, open)

func _auto_handle_chest(chest: TextureRect, atlas: AtlasTexture, button: Button) -> void:
	var gen: int = g.screen_generation
	if not g.is_inside_tree() or g.get_tree() == null: return
	await g.get_tree().create_timer(g._battle_delay(0.3)).timeout
	if g.screen_generation != gen or not g.auto_battle_active or button == null or not is_instance_valid(button) or button.disabled or _chest_opened_gen == gen:
		return
	_open_chest(chest, atlas, button)

func _open_chest(chest: TextureRect, atlas: AtlasTexture, button: Button) -> void:
	var gen: int = g.screen_generation
	if _chest_opened_gen == gen:
		return
	_chest_opened_gen = gen
	if button != null and is_instance_valid(button):
		button.disabled = true
	g._haptic("heavy")
	var shake := chest.create_tween()
	shake.tween_property(chest, "rotation", -0.05, g._battle_delay(0.08))
	shake.tween_property(chest, "rotation", 0.05, g._battle_delay(0.08))
	shake.tween_property(chest, "rotation", -0.03, g._battle_delay(0.07))
	shake.tween_property(chest, "rotation", 0.0, g._battle_delay(0.07))
	await shake.finished
	if g.screen_generation != gen or chest == null or not is_instance_valid(chest):
		return

	atlas.region.position.x = atlas.atlas.get_width() / 2.0
	chest.texture = atlas
	g._shake_screen(6.0)
	g.play_sfx("chest_open")
	g.play_sfx_delayed("coin", 0.16, 0.04, -1.5)
	var pop := chest.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_property(chest, "scale", Vector2(1.12, 1.12), g._battle_delay(0.16))
	pop.tween_property(chest, "scale", Vector2.ONE, g._battle_delay(0.12))
	await pop.finished
	if g.screen_generation != gen:
		return
	if g.is_inside_tree() and g.get_tree() != null:
		await g.get_tree().create_timer(g._battle_delay(0.25)).timeout
	if g.screen_generation != gen:
		return

	_grant_stage_rewards()
	g._advance_quest("open_chest", 1)
	if g.pending_boon_draft:
		g.pending_boon_draft = false
		g.show_abyss_boon_draft()
		return
	# The chest and its button have done their job; rebuild the page so only the
	# rewards and the card choice remain on screen.
	show_reward_details()

# A stage below the unlock frontier has been cleared before. Stages cannot be skipped, so
# this is a reliable "have I already beaten it" test without tracking a separate set.
func _is_replay(index: int) -> bool:
	return index < int(g.profile.unlocked)

func _is_stage_event_claimed(index: int) -> bool:
	if _is_replay(index): return true
	return g.profile.get("claimed_stage_events", []).has(index)

func _mark_stage_event_claimed(index: int) -> void:
	if not g.profile.has("claimed_stage_events") or not g.profile.claimed_stage_events is Array:
		g.profile.claimed_stage_events = []
	if not g.profile.claimed_stage_events.has(index):
		g.profile.claimed_stage_events.append(index)
		SpiritSave.write(g.profile)

# Compendium discovery is a permanent log, not a live inventory: a card/relic/rune/equipment
# never un-discovers even in a hypothetical future where it could be lost, and a Bestiary
# entry has no other tracking array to fall back on. The _x_discovered() helpers below still
# OR in the existing inventory arrays as a fallback so saves from before this milestone show
# their already-owned items as discovered without needing a migration pass.
func _compendium_dict(category: String) -> Dictionary:
	if not g.profile.get("compendium_discovered") is Dictionary: g.profile.compendium_discovered = {}
	if not g.profile.compendium_discovered.get(category) is Dictionary: g.profile.compendium_discovered[category] = {}
	return g.profile.compendium_discovered[category]

func _mark_discovered(category: String, key: String) -> bool:
	var dict := _compendium_dict(category)
	if bool(dict.get(key, false)): return false
	dict[key] = true
	SpiritSave.write(g.profile)
	return true

# C4: a small one-time reward the instant a bestiary entry is newly discovered, so filling out
# the Compendium has immediate in-battle feedback instead of only a percentage on a Camp
# screen. Fires from every _mark_discovered("bestiary", ...) call site (campaign, Abyss, Daily
# Trial, and Weekly Challenge battles) — all of which call it right as a battle begins, so this
# reads to the player as "first time facing this foe," not literally "first kill."
func _grant_bestiary_discovery_bonus(encounter: Dictionary) -> void:
	var bonus_gold := 20
	g.profile.gold += bonus_gold
	SpiritSave.write(g.profile)
	_grant_mastery_xp(6)
	var display_name: String = str(encounter.get("name_en", encounter.get("name", ""))) if g.lang == "en" else str(encounter.get("name", ""))
	g._toast(g.tf("ui.bestiary_discovery_toast", [display_name, bonus_gold]), Color("9fd8c9"))

func _card_discovered(id: String) -> bool:
	return bool(_compendium_dict("cards").get(id, false)) or int(g.profile.collection.get(id, 0)) > 0

func _equip_discovered(id: String) -> bool:
	return bool(_compendium_dict("equipment").get(id, false)) or g.profile.equipment_owned.has(id)

func _rune_discovered(id: String) -> bool:
	return bool(_compendium_dict("runes").get(id, false)) or int(g.profile.rune_inventory.get(id, 0)) > 0 or g.profile.card_runes.values().has(id)

func _relic_discovered(id: String) -> bool:
	return bool(_compendium_dict("relics").get(id, false)) or g.profile.relics.has(id)

func _bestiary_discovered(enemy_name: String) -> bool:
	return bool(_compendium_dict("bestiary").get(enemy_name, false))

func _compendium_totals() -> Vector2i:
	var discovered := 0
	var total := 0
	for c in g.content.cards:
		if c.get("rarity", "") == "Curse": continue
		total += 1
		if _card_discovered(c.id): discovered += 1
	for e in SpiritContent.EQUIPMENT:
		total += 1
		if _equip_discovered(e.id): discovered += 1
	for r in SpiritContent.RUNES:
		total += 1
		if _rune_discovered(r.id): discovered += 1
	for r in SpiritContent.RELICS:
		total += 1
		if _relic_discovered(r.id): discovered += 1
	for e in SpiritContent.ENEMIES:
		total += 1
		if _bestiary_discovered(str(e.name)): discovered += 1
	return Vector2i(discovered, total)

# Every battle win feeds mastery XP to whichever hero is currently equipped — a boss kill is
# worth double a regular fight. Abyss and Daily Trial wins call this with their own flat
# amounts since neither has a "kind" to scale off of.
func _grant_mastery_xp(amount: int) -> void:
	if amount <= 0: return
	var hero_id: String = str(g.profile.hero_class)
	if not g.profile.get("hero_masteries") is Dictionary: g.profile.hero_masteries = {}
	var entry: Dictionary = g.profile.hero_masteries.get(hero_id, {"xp": 0})
	var before_level: int = g.content.mastery_level_for_xp(int(entry.get("xp", 0)))
	entry.xp = int(entry.get("xp", 0)) + amount
	g.profile.hero_masteries[hero_id] = entry
	var after_level: int = g.content.mastery_level_for_xp(int(entry.xp))
	if after_level > before_level:
		g._toast(g.tf("ui.mastery_levelup_toast", [g.content.hero_name(g.content.hero_class(hero_id), g.lang), after_level]), g.GOLD)

func _current_hero_mastery_bonuses(consume_elixirs: bool = true) -> Dictionary:
	var hero_id: String = str(g.profile.hero_class)
	var xp: int = int(g.profile.get("hero_masteries", {}).get(hero_id, {}).get("xp", 0))
	var bonuses: Dictionary = g.content.mastery_bonuses(hero_id, g.content.mastery_level_for_xp(xp)).duplicate()
	if consume_elixirs:
		var consumables: Dictionary = g.profile.get("combat_consumables", {})
		var c_str: int = int(consumables.get("strength", 0))
		var c_foc: int = int(consumables.get("focus", 0))
		var c_eng: int = int(consumables.get("energy", 0))
		var c_shd: int = int(consumables.get("shield", 0))
		var c_mhp: int = int(consumables.get("max_hp", 0))
		if c_str > 0:
			bonuses.strength_start = int(bonuses.get("strength_start", 0)) + c_str
		if c_foc > 0:
			bonuses.focus_start = int(bonuses.get("focus_start", 0)) + c_foc
		if c_eng > 0:
			bonuses.energy_turn1 = int(bonuses.get("energy_turn1", 0)) + c_eng
			bonuses.draw_turn1 = int(bonuses.get("draw_turn1", 0)) + 2 * c_eng
		if c_shd > 0:
			bonuses.shield_start = int(bonuses.get("shield_start", 0)) + c_shd
		if c_mhp > 0:
			bonuses.max_hp = int(bonuses.get("max_hp", 0)) + c_mhp
		if c_str > 0 or c_foc > 0 or c_eng > 0 or c_shd > 0 or c_mhp > 0:
			g.profile.combat_consumables = {"strength": 0, "focus": 0, "energy": 0, "shield": 0, "max_hp": 0}
			SpiritSave.write(g.profile)
	var samsara_cnt: int = int(g.profile.get("samsara_count", 0))
	if samsara_cnt > 0:
		var s_bonuses: Dictionary = g.content.samsara_bonuses(samsara_cnt)
		bonuses.max_hp = int(bonuses.get("max_hp", 0)) + int(s_bonuses.get("max_hp", 0))
		bonuses.shield_start = int(bonuses.get("shield_start", 0)) + int(s_bonuses.get("starting_shield", 0))
		bonuses.draw_turn1 = int(bonuses.get("draw_turn1", 0)) + int(s_bonuses.get("turn1_draw", 0))
	var m_bonuses: Dictionary = g.content.meridian_bonuses(g.profile.get("meridians", {}))
	bonuses.max_hp = int(bonuses.get("max_hp", 0)) + int(m_bonuses.get("max_hp", 0))
	bonuses.shield_start = int(bonuses.get("shield_start", 0)) + int(m_bonuses.get("shield_start", 0))
	bonuses.heal_per_turn = int(bonuses.get("heal_per_turn", 0)) + int(m_bonuses.get("heal_per_turn", 0))
	bonuses.first_attack_bonus = int(bonuses.get("first_attack_bonus", 0)) + int(m_bonuses.get("first_attack_bonus", 0))
	bonuses.burn_start = int(bonuses.get("burn_start", 0)) + int(m_bonuses.get("burn_start", 0))
	bonuses.strength_start = int(bonuses.get("strength_start", 0)) + int(m_bonuses.get("strength_start", 0))
	bonuses.draw_turn1 = int(bonuses.get("draw_turn1", 0)) + int(m_bonuses.get("draw_turn1", 0))
	bonuses.energy_turn1 = int(bonuses.get("energy_turn1", 0)) + int(m_bonuses.get("energy_turn1", 0))
	var gourd_hp: int = maxi(0, int(g.profile.get("vitality_gourd_hp", 0)))
	if gourd_hp > 0:
		bonuses.max_hp = int(bonuses.get("max_hp", 0)) + gourd_hp
	var realm_lvl: int = maxi(0, int(g.profile.get("cultivation_realm", 0)))
	if realm_lvl > 0:
		bonuses.max_hp = int(bonuses.get("max_hp", 0)) + realm_lvl * 10
		bonuses.shield_start = int(bonuses.get("shield_start", 0)) + realm_lvl * 5
	bonuses["hero_class"] = hero_id
	bonuses["familiar_stage"] = int(g.profile.get("familiar_stage", 0))
	bonuses["astral_roots"] = g.profile.get("astral_roots", {}).duplicate()
	bonuses["card_mastery"] = g.profile.get("card_mastery", {}).duplicate()
	bonuses["pagoda_soul_pacts"] = g.profile.get("pagoda_soul_pacts", []).duplicate()
	bonuses["destiny_boons"] = g.profile.get("destiny_boons", []).duplicate()
	var raw_roots: Variant = g.profile.get("spiritual_roots", {"metal": 1, "wood": 1, "water": 1, "fire": 1, "earth": 1})
	bonuses["spiritual_roots"] = (raw_roots as Dictionary).duplicate() if raw_roots is Dictionary else {"metal": 1, "wood": 1, "water": 1, "fire": 1, "earth": 1}
	var raw_insc: Variant = g.profile.get("card_inscriptions", {})
	bonuses["card_inscriptions"] = (raw_insc as Dictionary).duplicate() if raw_insc is Dictionary else {}
	var raw_affixes: Variant = g.profile.get("card_affixes", {})
	bonuses["card_affixes"] = (raw_affixes as Dictionary).duplicate() if raw_affixes is Dictionary else {}
	bonuses["active_hexagram"] = str(g.profile.get("active_hexagram", ""))
	var raw_awakened: Variant = g.profile.get("awakened_cards", [])
	bonuses["awakened_cards"] = (raw_awakened as Array).duplicate() if raw_awakened is Array else []
	var raw_bk: Variant = g.profile.get("bestiary_kills", {})
	bonuses["bestiary_kills"] = (raw_bk as Dictionary).duplicate() if raw_bk is Dictionary else {}
	return bonuses

# Battle screen header/background source of truth: campaign battles index straight into
# g.content.encounters, while Abyss and the Daily Trial are their own procedural tracks that
# don't live in that array (g.current_stage is left at 0 for both, same placeholder abyss
# already used before this existed).
func _current_encounter() -> Dictionary:
	if g.in_phantom_arena:
		if g.combat != null and g.combat.state != null and g.combat.state.get("encounter") is Dictionary and not (g.combat.state.encounter as Dictionary).is_empty():
			return g.combat.state.encounter
		var arena: Dictionary = g.profile.get("phantom_arena", {})
		return g.content.phantom_arena_encounter(int(g.profile.unlocked), int(arena.get("wins_today", 0)))
	if g.in_ghost_arena:
		if g.combat != null and g.combat.state != null and g.combat.state.get("encounter") is Dictionary and not (g.combat.state.encounter as Dictionary).is_empty():
			return g.combat.state.encounter
		var ghost: Dictionary = g.ghost_arena_target
		return g.content.ghost_arena_encounter(str(ghost.get("name", g.t("ui.default_player_name"))), str(ghost.get("character_id", "fox")), str(ghost.get("category", "abyss")), int(ghost.get("score", 1)))
	if g.in_sandbox and (bool(g.active_modifier.get("is_pagoda", false)) or bool(g.active_modifier.get("is_tribulation", false)) or bool(g.active_modifier.get("is_puzzle", false)) or bool(g.active_modifier.get("is_training_dummy", false))):
		if g.combat != null and g.combat.state != null and g.combat.state.get("encounter") is Dictionary and not (g.combat.state.encounter as Dictionary).is_empty():
			return g.combat.state.encounter
	if g.in_abyss: return g.content.abyss_encounter(int(g.profile.get("abyss_floor", 1)))
	if g.in_curse_run:
		var cr: Dictionary = g.profile.get("curse_run", {})
		return g.content.abyss_encounter(int(cr.get("floors", {}).get(str(cr.get("selected", "")), 1)))
	if g.in_world_event: return g.content.world_event_encounter(int(g.profile.world_event_record.get("period", 0)), int(g.profile.unlocked))
	if g.in_daily_trial: return g.content.daily_trial_encounter(int(g.profile.daily_trial_record.get("stage", 0)) + 1)
	if g.in_weekly_challenge: return g.content.weekly_challenge_encounter(int(g.profile.weekly_challenge_record.get("stage", 0)) + 1)
	return g.content.encounters[g.current_stage]

func _current_stage_label() -> String:
	if g.in_sandbox:
		if bool(g.active_modifier.get("is_pagoda", false)):
			return g.tf("ui.pagoda_stage_label_fmt", int(g.active_modifier.get("pagoda_floor", 1)))
		if bool(g.active_modifier.get("is_tribulation", false)):
			return g.t("ui.tribulation_title")
		if bool(g.active_modifier.get("is_puzzle", false)):
			var p: Dictionary = g.content.lethal_puzzle(str(g.active_modifier.get("puzzle_id", "")))
			var p_title: String = str(p.get("title_zh" if g.lang != "en" else "title_en", str(g.active_modifier.get("puzzle_id", ""))))
			return g.tf("ui.puzzle_stage_label_fmt", p_title)
		if bool(g.active_modifier.get("is_training_dummy", false)):
			return g.t("ui.training_dummy_title")
		return g.tf("ui.sandbox_stage_label_fmt", g.content.stage_name(g.current_stage, g.lang))
	if g.in_phantom_arena:
		return g.t("ui.phantom_arena_title")
	if g.in_ghost_arena:
		var g_name: String = str(g.ghost_arena_target.get("name", g.t("ui.default_player_name")))
		return g.tf("ui.ghost_arena_stage_label_fmt", g_name)
	if g.in_draft_battle:
		var draft: Dictionary = g.profile.get("draft_arena", {})
		var bout: int = int(draft.get("wins", 0)) + 1
		return g.tf("ui.draft_stage_label_fmt", [bout, SpiritContent.DRAFT_WIN_CAP])
	if g.in_boss_rush: return g.tf("ui.boss_rush_stage_label_fmt", int(g.profile.get("boss_rush_floor", 1)))
	if g.in_curse_run:
		var cr: Dictionary = g.profile.get("curse_run", {})
		return g.tf("ui.curse_run_stage_label_fmt", int(cr.get("floors", {}).get(str(cr.get("selected", "")), 1)))
	if g.in_world_event:
		var ev: Dictionary = g.content.world_event_for_period(int(g.profile.world_event_record.get("period", 0)))
		return g.tf("ui.world_event_stage_label_fmt", g.content.ui(str(ev.get("nameKey", "")), g.lang))
	if g.in_abyss: return g.tf("ui.abyss_stage_label_fmt", int(g.profile.get("abyss_floor", 1)))
	if g.in_daily_trial: return g.tf("ui.daily_trial_stage_label_fmt", [int(g.profile.daily_trial_record.get("stage", 0)) + 1, SpiritContent.DAILY_TRIAL_STAGES])
	if g.in_weekly_challenge: return g.tf("ui.weekly_challenge_stage_label_fmt", [int(g.profile.weekly_challenge_record.get("stage", 0)) + 1, SpiritContent.WEEKLY_CHALLENGE_STAGES])
	return g.content.stage_name(g.current_stage, g.lang)

func _is_campaign_reward() -> bool:
	if not (g.pending_rewards is Dictionary):
		return true
	if str(g.pending_rewards.get("mode", "campaign")) != "campaign":
		return false
	if bool(g.pending_rewards.get("daily_trial", false)): return false
	if bool(g.pending_rewards.get("weekly_challenge", false)): return false
	if bool(g.pending_rewards.get("boss_rush", false)): return false
	if bool(g.pending_rewards.get("phantom_arena", false)): return false
	return true

func _grant_stage_rewards() -> void:
	if not g._battle_screen._is_zero_stakes_battle() and (g.battle_session == 0 or g.battle_result_recorded_session != g.battle_session):
		if g.battle_session > 0:
			g.battle_result_recorded_session = g.battle_session
		g._record_battle_result(true)
	if g.in_phantom_arena:
		g.in_phantom_arena = false
		g._ensure_phantom_arena_current()
		var arena: Dictionary = g.profile.get("phantom_arena", {})
		var wins: int = int(arena.get("wins_today", 0)) + 1
		arena.wins_today = wins
		g.profile.phantom_arena = arena
		var gold_gain: int = g._apply_hex_dui_spoils(50 + int(g.profile.unlocked) * 4)
		g.profile.gold += gold_gain
		g._add_season_xp(50)
		g.profile.health = 60
		g._toast(g.tf("ui.phantom_arena_chest_toast", gold_gain), g.GOLD)
		g.pending_rewards = {"mode": "phantom_arena", "gold": gold_gain, "equipment": "", "rune": "", "relic": "", "phantom_arena": true}
		SpiritSave.write(g.profile)
		return
	if g.in_ghost_arena:
		g.in_ghost_arena = false
		var ghost_level: int = int(g.ghost_arena_target.get("level", 1))
		var ghost_gold_gain: int = g._apply_hex_dui_spoils(40 + ghost_level * 3)
		g.profile.gold += ghost_gold_gain
		g._add_season_xp(30)
		g.profile.health = 60
		g._toast(g.tf("ui.ghost_arena_win_toast", ghost_gold_gain), g.GOLD)
		g.pending_rewards = {"mode": "ghost_arena", "gold": ghost_gold_gain, "equipment": "", "rune": "", "relic": ""}
		SpiritSave.write(g.profile)
		return
	if g.in_draft_battle:
		g.in_draft_battle = false
		var draft: Dictionary = g.profile.get("draft_arena", {})
		var wins: int = int(draft.get("wins", 0)) + 1
		draft.wins = wins
		var gold_gain: int = g._apply_hex_dui_spoils(60 + wins * 30)
		g.profile.gold += gold_gain
		g._add_season_xp(75)
		g.profile.health = 60
		if wins >= SpiritContent.DRAFT_WIN_CAP:
			g._toast(g.t("ui.draft_grand_champion"), g.GOLD)
			g.profile.gold += 500
			g._add_season_xp(200)
			g._reset_draft_run()
		else:
			g._toast(g.tf("ui.draft_victory_toast", [wins, gold_gain]), g.GOLD)
		g.pending_rewards = {"mode": "draft_battle", "gold": gold_gain, "equipment": "", "rune": "", "relic": ""}
		SpiritSave.write(g.profile)
		return
	if g.in_boss_rush:
		g.in_boss_rush = false
		var br_floor: int = int(g.profile.get("boss_rush_floor", 1))
		var br_gold: int = g._apply_hex_dui_spoils(int(round(float(g.content.encounters[g.current_stage].reward) * 1.5)))
		g.profile.gold += br_gold
		g.profile.boss_rush_floor = br_floor + 1
		g.profile.boss_rush_record = maxi(int(g.profile.get("boss_rush_record", 0)), br_floor)
		g.profile.health = 60
		g.pending_rewards = {"mode": "boss_rush", "gold": br_gold, "equipment": "", "rune": "", "relic": "", "boss_rush": true, "boss_rush_floor": br_floor}
		SpiritSave.write(g.profile)
		g._advance_quest("win_battles", 1)
		g._advance_quest("earn_gold", br_gold)
		g._advance_quest("clear_elite_or_boss", 1)
		_grant_mastery_xp(24)
		g._add_season_xp(60)
		return
	if g.in_curse_run:
		g.in_curse_run = false
		var curse_run: Dictionary = g.profile.get("curse_run", {})
		var selected: String = str(curse_run.get("selected", ""))
		var m: Dictionary = g.content.mutator(selected)
		var floors: Dictionary = curse_run.get("floors", {})
		var records: Dictionary = curse_run.get("records", {})
		var cleared: Array = curse_run.get("cleared", [])
		var floor_num: int = int(floors.get(selected, 1))
		# Barren Harvest is the one mutator that touches reward-granting rather than combat.gd.
		var reward_mult: float = float(m.get("reward_mult", 1.0))
		var gold_gain: int = g._apply_hex_dui_spoils(int(round((25 + floor_num * 5) * reward_mult)))
		g.profile.gold += gold_gain
		floors[selected] = floor_num + 1
		records[selected] = maxi(int(records.get(selected, 0)), floor_num)
		curse_run.floors = floors
		curse_run.records = records
		# Badge floor reached: a permanent, one-time cosmetic unlock per mutator (shown as a
		# checkmark on its picker badge) — not score-ranked or repeatable, just "did you ever
		# clear this one," same spirit as Career Codex's Hall of Fame being about the moment,
		# not a leaderboard.
		if floor_num >= SpiritContent.CURSE_RUN_BADGE_FLOOR and not cleared.has(selected):
			cleared.append(selected)
			curse_run.cleared = cleared
			g._toast(g.tf("ui.curse_run_badge_toast_fmt", g.content.ui(str(m.get("nameKey", "")), g.lang)), Color(str(m.get("color", "ffffff"))))
		g.profile.curse_run = curse_run
		g.profile.health = 60
		g.pending_rewards = {"mode": "curse_run", "gold": gold_gain, "equipment": "", "rune": "", "relic": ""}
		SpiritSave.write(g.profile)
		g._advance_quest("win_battles", 1)
		g._advance_quest("earn_gold", gold_gain)
		_grant_mastery_xp(20)
		g._add_season_xp(50)
		return
	if g.in_world_event:
		g.in_world_event = false
		g._ensure_world_event_current()
		var period: int = int(g.profile.world_event_record.get("period", 0))
		var ev: Dictionary = g.content.world_event_for_period(period)
		var we_gold: int = g._apply_hex_dui_spoils(40 + int(g.profile.unlocked) * 5)
		g.profile.gold += we_gold
		# First win of this 4-week period grants a permanent cosmetic badge for that event —
		# same "did you ever do this" spirit as Curse Run's badge (Phase 8), not score-ranked.
		if not bool(g.profile.world_event_record.get("claimed", false)):
			g.profile.world_event_record.claimed = true
			var badges: Array = g.profile.world_event_record.get("badges", [])
			if not badges.has(str(ev.id)):
				badges.append(str(ev.id))
				g.profile.world_event_record.badges = badges
				g._toast(g.tf("ui.world_event_badge_toast_fmt", g.content.ui(str(ev.get("nameKey", "")), g.lang)), Color(str(ev.get("color", "ffffff"))))
		g.profile.health = 60
		g.pending_rewards = {"mode": "world_event", "gold": we_gold, "equipment": "", "rune": "", "relic": ""}
		SpiritSave.write(g.profile)
		g._advance_quest("win_battles", 1)
		g._advance_quest("earn_gold", we_gold)
		_grant_mastery_xp(18)
		g._add_season_xp(40)
		return
	if g.in_abyss:
		g.in_abyss = false
		var floor_num: int = int(g.profile.get("abyss_floor", 1))
		var bonus_mult: float = 1.5 if g.profile.get("abyss_boons", []).has("boon_golden_fortune") else 1.0
		var gold_gain: int = g._apply_hex_dui_spoils(int(round((25 + floor_num * 5) * bonus_mult)))
		g.profile.gold += gold_gain
		g.profile.abyss_floor = floor_num + 1
		g.profile.abyss_record = maxi(int(g.profile.get("abyss_record", 0)), floor_num)
		g._submit_abyss_record(g.profile.abyss_record)
		g.profile.health = 60
		g.pending_rewards = {"mode": "abyss", "gold": gold_gain, "equipment": "", "rune": "", "relic": ""}
		SpiritSave.write(g.profile)
		g._advance_quest("win_battles", 1)
		g._advance_quest("earn_gold", gold_gain)
		_grant_mastery_xp(20)
		g._add_season_xp(50)
		if floor_num % 5 == 0:
			g.profile.astral_sparks = int(g.profile.get("astral_sparks", 0)) + 1
			SpiritSave.write(g.profile)
			g._toast(g.tf("ui.astral_spark_earned_toast", 1), Color("c084fc"))
			g.pending_boon_draft = true
			# Phase 10: Abyss milestones are recap-worthy too, per the plan's own literal spec
			# ("after Great Boss defeats and Abyss milestones") — same recap_encounter shape
			# the Great Boss branch above writes, so show_run_recap() doesn't need to know
			# which trigger it came from.
			g.pending_rewards.abyss_milestone = true
			var abyss_enc: Dictionary = g.content.abyss_encounter(floor_num)
			g.pending_rewards.recap_encounter = {
				"boss_name": str(abyss_enc.name), "boss_name_en": str(abyss_enc.get("name_en", abyss_enc.name)),
				"location": g.content.ui("ui.abyss_stage_label_fmt", "zh-Hans") % floor_num, "location_en": g.content.ui("ui.abyss_stage_label_fmt", "en") % floor_num,
			}
		return
	if g.in_daily_trial:
		g.in_daily_trial = false
		var stage_num: int = int(g.profile.daily_trial_record.stage) + 1
		var gold_gain: int = g._apply_hex_dui_spoils(int(g.content.daily_trial_encounter(stage_num).reward))
		g.profile.gold += gold_gain
		g.profile.daily_trial_record.stage = stage_num
		g.profile.daily_trial_record.best_stage = maxi(int(g.profile.daily_trial_record.get("best_stage", 0)), stage_num)
		g._submit_daily_trial_record(stage_num)
		g.profile.health = 60
		var completed: bool = stage_num >= SpiritContent.DAILY_TRIAL_STAGES
		if completed:
			g.profile.daily_trial_record.badges = int(g.profile.daily_trial_record.get("badges", 0)) + 1
			var streak: int = int(g.profile.daily_trial_record.get("streak", 0)) + 1
			g.profile.daily_trial_record.streak = streak
			var streak_claimed: Array = g.profile.daily_trial_record.get("streak_claimed", []).duplicate()
			for target in [3, 7, 14]:
				if streak >= target and not streak_claimed.has(target):
					streak_claimed.append(target)
					var bonus_gold: int = 100 if target == 3 else (250 if target == 7 else 500)
					g.profile.gold += bonus_gold
					g._toast(g.tf("ui.trial_streak_reward_toast", [target, bonus_gold]), g.GOLD)
			g.profile.daily_trial_record.streak_claimed = streak_claimed
		g.pending_rewards = {"mode": "daily_trial", "gold": gold_gain, "equipment": "", "rune": "", "relic": "", "daily_trial": true, "daily_trial_stage": stage_num, "daily_trial_completed": completed}
		SpiritSave.write(g.profile)
		g._advance_quest("win_battles", 1)
		g._advance_quest("earn_gold", gold_gain)
		_grant_mastery_xp(12 + stage_num)
		g._add_season_xp(50)
		return
	if g.in_weekly_challenge:
		g.in_weekly_challenge = false
		var w_stage_num: int = int(g.profile.weekly_challenge_record.stage) + 1
		var reward_mult: float = float(g.active_modifier.get("reward_mult", 1.0))
		var w_gold_gain: int = g._apply_hex_dui_spoils(int(round(g.content.weekly_challenge_encounter(w_stage_num).reward * reward_mult)))
		g.profile.gold += w_gold_gain
		g.profile.weekly_challenge_record.stage = w_stage_num
		g.profile.weekly_challenge_record.best_stage = maxi(int(g.profile.weekly_challenge_record.get("best_stage", 0)), w_stage_num)
		g.profile.health = 60
		var w_completed: bool = w_stage_num >= SpiritContent.WEEKLY_CHALLENGE_STAGES
		if w_completed:
			g.profile.weekly_challenge_record.badges = int(g.profile.weekly_challenge_record.get("badges", 0)) + 1
		g.pending_rewards = {"mode": "weekly_challenge", "gold": w_gold_gain, "equipment": "", "rune": "", "relic": "", "weekly_challenge": true, "weekly_challenge_stage": w_stage_num, "weekly_challenge_completed": w_completed}
		SpiritSave.write(g.profile)
		g._advance_quest("win_battles", 1)
		g._advance_quest("earn_gold", w_gold_gain)
		_grant_mastery_xp(14 + w_stage_num)
		g._add_season_xp(75)
		return
	var encounter: Dictionary = g.content.encounters[g.current_stage]
	var multiplier: float = g.active_modifier.get("reward_scale", 1.0)
	if g.profile.equipment_slots.values().has("fortuneSeal"):
		var fs_tier: int = int(g.profile.get("equipment_tiers", {}).get("fortuneSeal", 0))
		var fs_mult: float = [1.15, 1.25, 1.35, 1.50][clampi(fs_tier, 0, 3)]
		multiplier *= fs_mult
	var inscr_rewards: Dictionary = g.content.aggregate_inscriptions(g.profile.equipment_slots.values(), g.profile.get("equipment_inscriptions", {}))
	if int(inscr_rewards.get("gold", 0)) > 0:
		multiplier *= (1.0 + float(inscr_rewards.gold) / 100.0)
	if int(inscr_rewards.get("dust", 0)) > 0:
		g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + g._apply_hex_dui_spoils(int(inscr_rewards.dust))
	var m_bonuses: Dictionary = g.content.meridian_bonuses(g.profile.get("meridians", {}))
	if float(m_bonuses.get("gold_mult", 1.0)) > 1.0: multiplier *= float(m_bonuses.gold_mult)
	if g.profile.get("relics", []).has("gamblerCoin"): multiplier *= 1.3
	if str(g.profile.get("active_hexagram", "")) == "hex_dui": multiplier *= 1.2
	if int(g.profile.get("familiar_stage", 0)) >= 1: multiplier *= 1.10
	var streak: int = int(g.profile.get("win_streak", 0))
	var streak_mult: float = 1.0 + minf(float(streak) * 0.05, 0.25) if streak >= 2 else 1.0
	multiplier *= streak_mult
	var total_gold := int(round(encounter.reward * multiplier))
	var streak_bonus_gold := int(round(total_gold - (total_gold / streak_mult))) if streak >= 2 else 0
	g.pending_rewards = {"mode": "campaign", "gold": total_gold, "streak_bonus_gold": streak_bonus_gold, "equipment": "", "rune": "", "relic": ""}
	g.profile.gold += int(g.pending_rewards.gold)
	if g.profile.get("relics", []).has("vitalityGourd") and g.combat != null and int(g.combat.state.player.health) >= int(g.combat.state.player.max_health):
		g.profile["vitality_gourd_hp"] = int(g.profile.get("vitality_gourd_hp", 0)) + 1
		g._toast(g.t("ui.vitality_gourd_proc_toast"), g.JADE)
	g.profile.health = 60
	g.profile.unlocked = maxi(int(g.profile.unlocked), mini(g.content.encounters.size(), g.current_stage + 1))
	g.profile.position = g.current_stage
	g._check_feature_unlocks()
	_mark_stage_event_claimed(g.current_stage)

	var kind := g.get_node_kind(g.current_stage)
	g._advance_quest("win_battles", 1)
	g._advance_quest("earn_gold", int(g.pending_rewards.gold))
	if g.content.is_boss_kind(kind) or kind == "elite": g._advance_quest("clear_elite_or_boss", 1)
	if kind == "greatboss": g._advance_quest("defeat_great_boss", 1)
	var mastery_xp: int = 24 if g.content.is_boss_kind(kind) else 12
	_grant_mastery_xp(mastery_xp)
	g._add_season_xp(35)

	# Daily First Win bonus
	var today_day: int = int(Time.get_unix_time_from_system() / 86400.0)
	var dfw: Dictionary = g.profile.get("daily_first_win", {})
	if int(dfw.get("day", -1)) != today_day:
		dfw.day = today_day
		dfw.claimed = true
		g.profile.daily_first_win = dfw
		g.profile.gold += 50
		g.profile.spirit_jade = int(g.profile.get("spirit_jade", 0)) + 5
		g._toast(g.t("ui.daily_first_win_title") + " " + g.t("ui.daily_first_win_desc"), g.GOLD)

	if g.content.is_boss_kind(kind):
		var cur_asc: int = int(g.profile.get("ascension_level", 0))
		var max_asc: int = int(g.profile.get("highest_ascension", 0))
		if cur_asc == max_asc and max_asc < 20:
			g.profile.highest_ascension = max_asc + 1
			g._toast(g.tf("ui.ascension_unlocked", max_asc + 1), Color("ffd700"))
		var boss_jade: int = 20 if kind == "greatboss" else 10
		g.profile.spirit_jade = int(g.profile.get("spirit_jade", 0)) + boss_jade
		var boss_sparks: int = 2 if kind == "greatboss" else 1
		g.profile.astral_sparks = int(g.profile.get("astral_sparks", 0)) + boss_sparks
		g._toast(g.tf("ui.astral_spark_earned_toast", boss_sparks), Color("c084fc"))
		var order := ["emberBlade","jadePlate","soulPendant","moonStaff","thornArmor","tideCharm","stoneSpear","mistCloak","fortuneSeal","stormBow","phoenixMail","focusCharm"]
		var id: String = order[(g.current_stage / 5 + int(g.profile.difficulty) * 2) % order.size()]
		if not g.profile.equipment_owned.has(id): g.profile.equipment_owned.append(id)
		g.pending_rewards.equipment = id
		_mark_discovered("equipment", id)
		# Great Bosses draw exclusively from the high-stakes boss relic pool (cursedTome,
		# titanBell, chaosPrism) so those stay rare and mean something; regular bosses draw
		# from everything else, same rotation as before.
		var relic_pool: Array = SpiritContent.RELICS
		if kind == "greatboss":
			# E2: flags this specific win as recap-worthy — checked by show_reward_details() to
			# offer the shareable Run Recap card. A great boss can only ever be fought once
			# (a cleared stage can't be re-entered), so every kill reaching here is fresh.
			g.pending_rewards.great_boss_kill = true
			# Baked into both languages now (not re-derived from g.current_stage at render
			# time) since show_run_recap() also has to serve the Abyss-milestone trigger
			# (Phase 10), where g.current_stage is left at its Abyss placeholder of 0 by the
			# time this renders and would resolve to the wrong encounter entirely.
			var gb_enc: Dictionary = g.content.encounters[g.current_stage]
			g.pending_rewards.recap_encounter = {
				"boss_name": str(gb_enc.name), "boss_name_en": str(gb_enc.get("name_en", gb_enc.name)),
				"location": g.content.chapter_name(g.current_stage / 5, "zh-Hans"), "location_en": g.content.chapter_name(g.current_stage / 5, "en"),
			}
			relic_pool = SpiritContent.RELICS.filter(func(r): return SpiritContent.BOSS_RELIC_IDS.has(r.id))
		else:
			relic_pool = SpiritContent.RELICS.filter(func(r): return not SpiritContent.BOSS_RELIC_IDS.has(r.id))
		var relic: Dictionary = relic_pool[(g.current_stage / 5) % relic_pool.size()]
		if not g.profile.relics.has(relic.id):
			g.profile.relics.append(relic.id)
			g.pending_rewards.relic = relic.id
		_mark_discovered("relics", relic.id)
	elif kind == "elite":
		var rune: Dictionary = SpiritContent.RUNES[(g.current_stage / 5 + int(g.profile.difficulty)) % SpiritContent.RUNES.size()]
		g.profile.rune_inventory[rune.id] = g.profile.rune_inventory.get(rune.id, 0) + 1
		g.pending_rewards.rune = rune.id
		_mark_discovered("runes", rune.id)
	SpiritSave.write(g.profile)

func show_reward_details() -> void:
	g.current_screen_name = "reward"
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("dab56e"), "lantern-marsh-v1.jpg", 0.16)
	_reward_details_gen = g.screen_generation
	_reward_details_claimed = false
	var page := g._create_page(8)
	page.add_child(g._display_label(g.t("ui.battle_won"), 24, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER))

	var aux_grid := GridContainer.new()
	aux_grid.name = "RewardAuxActionsGrid"
	aux_grid.columns = 2
	aux_grid.add_theme_constant_override("h_separation", 8)
	aux_grid.add_theme_constant_override("v_separation", 6)
	aux_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	if g.battle_log and not g.battle_log.entries.is_empty():
		var log_btn := g._button(g.t("ui.battle_log_view_btn"), show_battle_log, Color("17363e"), Vector2(0, 44))
		log_btn.name = "ViewBattleLogBtn"
		log_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for st_name in ["normal", "hover", "pressed"]:
			var sb := g._button_style(Color("17363e"), 10, g.BTN_BORDER_SLATE, st_name)
			log_btn.add_theme_stylebox_override(st_name, sb)
		aux_grid.add_child(log_btn)

	var vic_card_btn := g._button(g.t("ui.victory_card_btn"), _show_victory_card_modal, g.BTN_ACTIVE_JADE, Vector2(0, 44))
	vic_card_btn.name = "VictoryCardBtn"
	vic_card_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vic_card_btn.add_theme_color_override("font_color", Color("fff5dc"))
	for st_name in ["normal", "hover", "pressed"]:
		var sb := g._button_style(g.BTN_ACTIVE_JADE, 10, Color("7fa68a") if st_name == "normal" else g.GOLD, st_name)
		vic_card_btn.add_theme_stylebox_override(st_name, sb)
	aux_grid.add_child(vic_card_btn)

	var chronicle_btn := g._button(g.t("ui.battle_chronicle_btn"), _show_battle_chronicle_modal, Color("1f2d3d"), Vector2(0, 44))
	chronicle_btn.name = "BattleChronicleBtn"
	chronicle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for st_name in ["normal", "hover", "pressed"]:
		var sb := g._button_style(Color("1f2d3d"), 10, g.BTN_BORDER_SLATE, st_name)
		chronicle_btn.add_theme_stylebox_override(st_name, sb)
	aux_grid.add_child(chronicle_btn)

	if bool(g.pending_rewards.get("great_boss_kill", false)) or bool(g.pending_rewards.get("abyss_milestone", false)):
		var recap_btn := g._button(g.t("ui.run_recap_view_btn"), show_run_recap, g.GOLD, Vector2(0, 44))
		recap_btn.name = "ViewRunRecapBtn"
		recap_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		aux_grid.add_child(recap_btn)

	if aux_grid.get_child_count() > 0:
		page.add_child(aux_grid)

	# The rating ask, at the deepest point a first-session player reaches (the first Great Boss
	# kill — see SpiritRate for why that moment and not launch). Offered as a button rather than
	# by opening the App Store automatically: switching apps out from under a victory screen is
	# the same class of unannounced interruption the shop and dismantle confirmation prompts
	# exist to prevent. Shown at most once per save.
	if bool(g.pending_rewards.get("great_boss_kill", false)) and SpiritRate.should_prompt(g.profile):
		var rate_btn := g._button(g.t("ui.rate_prompt_btn"), _rate_prompt_tapped, g.GOLD, Vector2(0, 44))
		rate_btn.name = "RatePromptBtn"
		page.add_child(rate_btn)
		LogService.event(LogService.EV_RATE_PROMPT_SHOWN, {}, g)

	var stats: Dictionary = g.combat.state.get("stats", {}) if g.combat and g.combat.state else {}
	if not stats.is_empty():
		page.add_child(g._build_victory_recap_card(stats))

	var spoils := HBoxContainer.new()
	spoils.alignment = BoxContainer.ALIGNMENT_CENTER
	spoils.add_theme_constant_override("separation", 14)
	page.add_child(spoils)
	var gold_amt: int = int(g.pending_rewards.get("gold", 0))
	var gold_row := HBoxContainer.new()
	gold_row.name = "RewardGoldRow"
	gold_row.alignment = BoxContainer.ALIGNMENT_CENTER
	gold_row.add_theme_constant_override("separation", 5)
	gold_row.add_child(g._currency_icon("gold", 16))
	gold_row.add_child(g._label(g.tf("ui.reward_gold_line", gold_amt), 15, g.GOLD))
	spoils.add_child(gold_row)
	var s_bonus: int = int(g.pending_rewards.get("streak_bonus_gold", 0))
	if s_bonus > 0:
		var streak_row := HBoxContainer.new()
		streak_row.alignment = BoxContainer.ALIGNMENT_CENTER
		streak_row.add_theme_constant_override("separation", 4)
		streak_row.add_child(g._inline_icon("res://assets/icons/rune_burning.png", 14.0))
		var streak_pill := g._label(g.t("ui.win_streak_bonus") + " (+%d)" % s_bonus, 12, Color("ffa94d"))
		streak_pill.name = "RewardStreakBonusLabel"
		streak_row.add_child(streak_pill)
		spoils.add_child(streak_row)

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var equip_id := str(g.pending_rewards.get("equipment", ""))
	if not equip_id.is_empty():
		var item := g.content.equipment(equip_id)
		if not item.is_empty():
			list.add_child(_reward_item(g.tf("ui.boss_equip_title", [str(item.get("icon", "⚔")), g._equip_name(item)]), g._equip_detail(item), g.GOLD))
	var relic_id := str(g.pending_rewards.get("relic", ""))
	if not relic_id.is_empty():
		var relic := g.content.relic(relic_id)
		if not relic.is_empty():
			list.add_child(_reward_item(g.tf("ui.relic_reward_title", [str(relic.get("icon", "✦")), g._relic_name(relic)]), g._relic_detail(relic), Color(str(relic.get("color", "ffd700")))))
	var rune_id := str(g.pending_rewards.get("rune", ""))
	if not rune_id.is_empty():
		var rune := g.content.rune(rune_id)
		if not rune.is_empty():
			list.add_child(_reward_item(g.tf("ui.elite_rune_title", [str(rune.get("icon", "ᚱ")), g._rune_name(rune)]), g._rune_detail(rune), Color(str(rune.get("color", "5ec880")))))

	if bool(g.pending_rewards.get("daily_trial", false)):
		if bool(g.pending_rewards.get("daily_trial_completed", false)):
			list.add_child(g._label(g.t("ui.daily_trial_complete"), 14, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER, true))
		list.add_child(g._label(g.tf("ui.daily_trial_progress_reward_fmt", int(g.pending_rewards.get("daily_trial_stage", 0))), 12, g.JADE, HORIZONTAL_ALIGNMENT_CENTER))
		var dt_ret := g._button(g.t("ui.return_challenges"), _finish_reward, g.EMBER, Vector2(0, 50))
		dt_ret.name = "RewardReturnChallengesBtn"
		page.add_child(dt_ret)
		return

	if bool(g.pending_rewards.get("weekly_challenge", false)):
		if bool(g.pending_rewards.get("weekly_challenge_completed", false)):
			list.add_child(g._label(g.t("ui.weekly_challenge_complete"), 14, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER, true))
		list.add_child(g._label(g.tf("ui.weekly_challenge_progress_reward_fmt", int(g.pending_rewards.get("weekly_challenge_stage", 0))), 12, g.JADE, HORIZONTAL_ALIGNMENT_CENTER))
		var wk_ret := g._button(g.t("ui.return_challenges"), _finish_reward, g.EMBER, Vector2(0, 50))
		wk_ret.name = "RewardReturnChallengesBtn"
		page.add_child(wk_ret)
		return

	if bool(g.pending_rewards.get("boss_rush", false)):
		list.add_child(g._label(g.tf("ui.boss_rush_progress_reward_fmt", int(g.pending_rewards.get("boss_rush_floor", 0))), 12, g.JADE, HORIZONTAL_ALIGNMENT_CENTER))
		var br_ret := g._button(g.t("ui.return_challenges"), _finish_reward, g.EMBER, Vector2(0, 50))
		br_ret.name = "RewardReturnChallengesBtn"
		page.add_child(br_ret)
		return

	if not _is_campaign_reward():
		var sp_ret := g._button(g.t("ui.return_challenges"), _finish_reward, g.EMBER, Vector2(0, 50))
		sp_ret.name = "RewardReturnChallengesBtn"
		page.add_child(sp_ret)
		return

	list.add_child(g._label(g.t("ui.reward_choose"), 13, g.JADE, HORIZONTAL_ALIGNMENT_CENTER))
	var reward_options := _get_reward_card_options()
	for i in reward_options.size():
		var card: Dictionary = reward_options[i]
		var c_row: Control = _reward_card_row(card)
		list.add_child(c_row)
		c_row.modulate.a = 0.0
		var r_tw := c_row.create_tween()
		r_tw.tween_interval(float(i) * 0.06)
		r_tw.tween_property(c_row, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_QUAD)
	var dust_gain := g._apply_hex_dui_spoils(15)
	var skip_btn := g._button(g.tf("ui.reward_skip_dust", dust_gain), func():
		if _reward_details_claimed:
			return
		_reward_details_claimed = true
		g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + dust_gain
		SpiritSave.write(g.profile)
		g._toast(g.tf("ui.reward_skip_dust_toast", dust_gain), g.GOLD)
		_finish_reward()
	, Color("2d2218"), Vector2(0, 44))
	skip_btn.name = "RewardSkipBtn"
	skip_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	list.add_child(skip_btn)
	if g.auto_battle_active:
		_auto_handle_card_reward()

const CAPSTONE_IDS: Array[String] = [
	"samadhiFire", "spiritSurge",
	"shieldSlam", "bastionForm",
	"thousandBlades", "shadowClone",
	"catalyst", "bloodPact"
]

func _is_capstone_card(card_id: String) -> bool:
	return CAPSTONE_IDS.has(card_id)

func _get_hero_capstone_cards(hero_id: String) -> Array[String]:
	match hero_id:
		"stone_sentinel": return ["shieldSlam", "bastionForm"]
		"shadow_stalker": return ["thousandBlades", "shadowClone"]
		"miasma_witch": return ["catalyst", "bloodPact"]
		_: return ["samadhiFire", "spiritSurge"]

func _get_reward_card_options() -> Array:
	var pool: Array = g.content.cards.filter(func(card): return card.rarity != "Starter" and card.get("rarity", "") != "Curse")
	var result: Array = []

	# P0: Guaranteed Hero Capstone Card on Boss 1 (Chapter 1 Stage 4) or first boss clear
	var is_first_boss := (g.current_stage == 4 or (g.current_stage % 5 == 4 and not bool(g.profile.get("first_boss_capstone_awarded", false))))
	if is_first_boss:
		var hero_id: String = str(g.profile.get("hero_class", "fox_spirit"))
		var cap_ids := _get_hero_capstone_cards(hero_id)
		var chosen_id: String = cap_ids[0]
		if int(g.profile.collection.get(chosen_id, 0)) > 0 and cap_ids.size() > 1:
			chosen_id = cap_ids[1]
		var cap_card: Dictionary = g.content.card(chosen_id)
		if not cap_card.is_empty():
			result.append(cap_card)
			g.profile["first_boss_capstone_awarded"] = true
			SpiritSave.write(g.profile)

	for offset in 3:
		var candidate: Dictionary = pool[(g.current_stage + offset) % pool.size()]
		if not result.has(candidate) and result.size() < 3:
			result.append(candidate)
	while result.size() < 3 and not pool.is_empty():
		for candidate in pool:
			if not result.has(candidate):
				result.append(candidate)
				if result.size() >= 3: break
	return result

# The rating ask's tap handler. Kept out of show_reward_details()'s body (it has to be a
# separate function to be a button callback at all) but placed right after it so the trigger and
# the handler stay adjacent for a reader.
func _rate_prompt_tapped() -> void:
	# Marked as asked, not as rated: no API reports whether a review was actually left, so this
	# flag must never be read as an outcome. Written immediately, before the app switch, because
	# the player may never come back to this screen.
	SpiritRate.mark_prompted(g.profile)
	SpiritSave.write(g.profile)
	LogService.event(LogService.EV_RATE_PROMPT_TAPPED, {}, g)
	SpiritRate.open_review_page()

func _auto_handle_card_reward() -> void:
	var gen: int = g.screen_generation
	if not g.is_inside_tree() or g.get_tree() == null: return
	await g.get_tree().create_timer(g._battle_delay(0.35)).timeout
	if g.screen_generation != gen or _reward_details_gen != gen or _reward_details_claimed or not g.auto_battle_active:
		return
	_reward_details_claimed = true
	var options := _get_reward_card_options()
	var chosen: Dictionary = {}
	var best_score: float = -99999.0
	for candidate in options:
		var sc: float = g._card_build_score(candidate)
		if sc > best_score:
			best_score = sc
			chosen = candidate
	if not chosen.is_empty():
		_smart_add_card(chosen)
	else:
		_finish_reward()

func _reward_card_row(card: Dictionary) -> Control:
	var is_cap := _is_capstone_card(str(card.get("id", "")))
	var accent := Color("ffd700") if is_cap else g._card_color(card)
	var owned: int = int(g.profile.collection.get(card.id, 0))
	var in_deck: int = g.profile.deck.count(card.id)

	var panel := PanelContainer.new()
	panel.custom_minimum_size.y = 126
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color("1a180e") if is_cap else Color("0d1e24")
	p_style.border_color = accent
	p_style.set_border_width_all(2 if is_cap else 1)
	p_style.border_width_top = 2
	p_style.set_corner_radius_all(12)
	p_style.shadow_color = Color(0, 0, 0, 0.45)
	p_style.shadow_size = 4
	p_style.shadow_offset = Vector2(0, 2)
	panel.add_theme_stylebox_override("panel", p_style)

	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 8)
	panel.add_child(pad)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	pad.add_child(row)

	var art_holder := Control.new()
	art_holder.custom_minimum_size = Vector2(76, 106)
	art_holder.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	art_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(art_holder)
	art_holder.add_child(g._card_art_panel(card.id, Vector2(76, 106)))
	var card_rarity: String = str(card.get("rarity", "Common"))
	var frame_tex := g._get_card_frame_texture(card_rarity)
	if frame_tex != null:
		var frame_rect := TextureRect.new()
		frame_rect.texture = frame_tex
		frame_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		frame_rect.stretch_mode = TextureRect.STRETCH_SCALE
		frame_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_holder.add_child(frame_rect)
	var badge := g._cost_badge(int(card.cost), accent, 26)
	badge.position = Vector2(1, 1)
	art_holder.add_child(badge)

	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 3)
	row.add_child(right)

	var card_elem: String = str(card.get("element", "spirit"))
	var is_synergy := false
	if not is_cap and card_elem != "" and card_elem != "spirit" and g.profile.get("deck") is Array and not g.profile.deck.is_empty():
		var elem_counts := {}
		for cid in g.profile.deck:
			var c_obj: Dictionary = g.content.card(cid)
			var el: String = str(c_obj.get("element", "spirit"))
			if el != "" and el != "spirit":
				elem_counts[el] = elem_counts.get(el, 0) + 1
		var max_cnt := 0
		var dominant_el := ""
		for el in elem_counts:
			if elem_counts[el] > max_cnt:
				max_cnt = elem_counts[el]
				dominant_el = el
		if card_elem == dominant_el and max_cnt >= 3:
			is_synergy = true

	if is_cap:
		right.add_child(g._label("✦ " + g.t("ui.capstone_card_badge") + " ✦", 10, Color("ffd700")))
	elif is_synergy:
		right.add_child(g._label(g.t("ui.card_synergy_badge"), 10, Color("6ee7b7")))

	right.add_child(g._label(g.content.text(card.nameKey, g.lang), 14, Color("fff2b2") if is_cap else g.TEXT))
	var rew_kind_lbl := g._label("%s · %s · %s" % [g.t("kind.%s" % card.get("kind", "Skill")), g.t("element.%s" % card.get("element", "spirit")), g.t("rarity.%s" % str(card.get("rarity", "Common")))], 10, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	rew_kind_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(rew_kind_lbl)
	var desc := g._label(g._card_description(card), 10, Color("cfe3e0"), HORIZONTAL_ALIGNMENT_LEFT, true)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(desc)
	var rew_owned_lbl := g._label("%s · %s" % [g.tf("ui.reward_owned", owned), g.tf("ui.reward_in_deck", in_deck)], 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	rew_owned_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(rew_owned_lbl)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	right.add_child(actions)
	var collect := g._button(g.t("ui.reward_collect"), func():
		if _reward_details_claimed:
			return
		_reward_details_claimed = true
		_collect_card(card)
	, Color("24444b"), Vector2(0, 44))
	collect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(collect)
	var add := g._button(g.t("ui.reward_smart_add"), func():
		if _reward_details_claimed:
			return
		_reward_details_claimed = true
		_smart_add_card(card)
	, Color("2f5c3f"), Vector2(0, 44))
	add.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(add)

	return panel

func _collect_card(card: Dictionary) -> void:
	if int(g.profile.collection.get(card.id, 0)) == 0: g._advance_quest("collect_cards", 1)
	g.profile.collection[card.id] = g.profile.collection.get(card.id, 0) + 1
	_mark_discovered("cards", card.id)
	SpiritSave.write(g.profile)
	g._toast(g.tf("ui.reward_collected", g.content.text(card.nameKey, g.lang)), g.JADE)
	_finish_reward()

# Adds the card to the deck, and when the deck is already at 25 drops the weakest card
# to make room — starters first, then whatever scores lowest.
func _smart_add_card(card: Dictionary) -> void:
	if int(g.profile.collection.get(card.id, 0)) == 0: g._advance_quest("collect_cards", 1)
	g.profile.collection[card.id] = g.profile.collection.get(card.id, 0) + 1
	_mark_discovered("cards", card.id)
	if g.profile.deck.size() < 25:
		g.profile.deck.append(card.id)
		SpiritSave.write(g.profile)
		g._toast(g.tf("ui.reward_added", g.content.text(card.nameKey, g.lang)), g.JADE)
		_finish_reward()
		return

	var worst := -1
	var worst_score := INF
	for i in g.profile.deck.size():
		var existing := g.content.card(g.profile.deck[i])
		if existing.is_empty(): continue
		var score := g._card_build_score(existing)
		if str(existing.get("rarity", "")) == "Starter": score -= 100.0
		# Prefer not to cut a copy of the very card being added.
		if str(existing.id) == str(card.id): score += 60.0
		if score < worst_score:
			worst_score = score
			worst = i
	if worst < 0: worst = 0
	var replaced := g.content.card(g.profile.deck[worst])
	g.profile.deck[worst] = card.id
	SpiritSave.write(g.profile)
	g._toast(g.tf("ui.reward_replaced", [g.content.text(card.nameKey, g.lang), g.content.text(replaced.nameKey, g.lang)]), g.JADE)
	_finish_reward()

# Shared card-grant helper for Story Events (blood_pact, gain_capstone): updates collection,
# Compendium discovery, and quests while enforcing the 25-card deck invariant without leaving
# the event flow via _finish_reward().
func _grant_event_card(card: Dictionary) -> void:
	if card.is_empty(): return
	var card_id: String = str(card.get("id", ""))
	if card_id.is_empty(): return
	if int(g.profile.collection.get(card_id, 0)) == 0:
		g._advance_quest("collect_cards", 1)
	g.profile.collection[card_id] = int(g.profile.collection.get(card_id, 0)) + 1
	_mark_discovered("cards", card_id)
	if g.profile.deck.size() < 25:
		g.profile.deck.append(card_id)
		return
	var worst := -1
	var worst_score := INF
	for i in g.profile.deck.size():
		var existing := g.content.card(g.profile.deck[i])
		if existing.is_empty(): continue
		var score := g._card_build_score(existing)
		if str(existing.get("rarity", "")) == "Starter": score -= 100.0
		if str(existing.id) == card_id: score += 60.0
		if score < worst_score:
			worst_score = score
			worst = i
	if worst < 0: worst = 0
	g.profile.deck[worst] = card_id

func _reward_item(title: String, detail: String, color: Color) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 58)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("0d2229", 0.95)
	style.border_color = color
	style.set_border_width_all(1)
	style.border_width_top = 2
	style.set_corner_radius_all(10)
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 3
	style.shadow_offset = Vector2(0, 1)
	style.content_margin_left = 12; style.content_margin_right = 12
	style.content_margin_top = 6; style.content_margin_bottom = 6
	panel.add_theme_stylebox_override("panel", style)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 2)
	panel.add_child(stack)
	stack.add_child(g._label(title, 13, color, HORIZONTAL_ALIGNMENT_CENTER))
	stack.add_child(g._label(detail, 10, Color("cbd5e1"), HORIZONTAL_ALIGNMENT_CENTER, true))
	return panel

func _finish_reward() -> void:
	var gen: int = g.screen_generation
	if _finishing_reward_gen == gen:
		return
	_finishing_reward_gen = gen
	SpiritSave.write(g.profile)
	g.combat = null
	if not _is_campaign_reward():
		if g.auto_battle_active:
			g.auto_battle_active = false
		SpiritSave.write(g.profile)
		_finishing_reward_gen = -1
		g.show_challenges()
		return
	if g.auto_battle_active:
		var next_idx: int = mini(g.current_stage + 1, g.content.encounters.size() - 1)
		if next_idx >= g.content.encounters.size() - 1 and g.current_stage >= g.content.encounters.size() - 1:
			g.stop_auto_battle()
			_finishing_reward_gen = -1
			g.show_map()
			return
		if not g.can_spend_stamina(5):
			g.stop_auto_battle("stamina")
			_finishing_reward_gen = -1
			g.show_map()
			return
		if g.is_inside_tree() and g.get_tree() != null:
			await g.get_tree().create_timer(g._battle_delay(0.35)).timeout
		if g.screen_generation != gen or not g.auto_battle_active:
			if _finishing_reward_gen == gen:
				_finishing_reward_gen = -1
			return
		if not g.can_spend_stamina(5):
			g.stop_auto_battle("stamina")
			_finishing_reward_gen = -1
			g.show_map()
			return
		g.spend_stamina(5)
		g.auto_battle_stats.stages_cleared = int(g.auto_battle_stats.get("stages_cleared", 0)) + 1
		g.auto_battle_stats.gold_earned = int(g.auto_battle_stats.get("gold_earned", 0)) + int(g.pending_rewards.get("gold", 0))
		g.profile.position = next_idx
		SpiritSave.write(g.profile)
		_finishing_reward_gen = -1
		var kind := g.get_node_kind(next_idx)
		if kind in ["event","merchant","rest","bonus"] and not _is_stage_event_claimed(next_idx) and not _is_replay(next_idx):
			show_event(next_idx, kind)
		else:
			g.begin_battle(next_idx)
		return
	_finishing_reward_gen = -1
	g.show_map()

func show_event(index: int, kind: String) -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("83e4c1"), "spirit-world-map-v1.jpg", 0.16)
	if g.pending_rewards is Dictionary and str(g.pending_rewards.get("mode", "campaign")) != "campaign":
		g.pending_rewards = {}
	g._back_action = g.show_map
	var page := g._create_page(12)
	page.alignment = BoxContainer.ALIGNMENT_CENTER
	var title: String
	# `bonus` is the level-4 branch alternative to `rest` — same node slot, and it reuses the
	# rest screen's own purify/upgrade services plus a larger gold payout, so it's strictly a
	# "trade healing for compounding" choice rather than a separate minigame to maintain.
	if kind == "event": title = g.t("ui.event_traveler")
	elif kind == "merchant": title = g.t("ui.event_merchant")
	elif kind == "rest": title = g.t("ui.rest_title")
	elif kind == "bonus": title = g.t("ui.bonus_title")
	else: title = g.t("ui.event_default")
	page.add_child(g._label("✦", 48, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	page.add_child(g._label(title, 21, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	page.add_child(g._label(
		g.t("ui.rest_prompt") if kind == "rest" else (g.t("ui.bonus_prompt") if kind == "bonus" else g.t("ui.event_prompt")),
		11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	if kind == "event":
		var story_ev: Dictionary = g.content.random_story_event(index, int(g.profile.get("unlocked", 0)))
		var ev_icon_kind: String = str(story_ev.get("icon_kind", "scroll"))
		var ev_color := Color(str(story_ev.get("color", "ffd700")))
		var ev_title: String = str(story_ev.get("title_zh" if g.lang == "zh-Hans" else "title_en", "奇遇"))
		var ev_desc: String = str(story_ev.get("desc_zh" if g.lang == "zh-Hans" else "desc_en", ""))

		# Story Narrative Card Panel
		var story_panel := PanelContainer.new()
		story_panel.custom_minimum_size = Vector2(330, 0)
		story_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		story_panel.add_theme_stylebox_override("panel", g._panel(Color("132832"), 12, ev_color))
		var story_vbox := VBoxContainer.new()
		story_vbox.add_theme_constant_override("separation", 8)
		story_panel.add_child(story_vbox)

		var title_row := HBoxContainer.new()
		title_row.alignment = BoxContainer.ALIGNMENT_CENTER
		title_row.add_theme_constant_override("separation", 6)
		story_vbox.add_child(title_row)
		title_row.add_child(g._vector_icon(ev_icon_kind, 20.0, ev_color, "StoryEventIcon"))
		title_row.add_child(g._label(ev_title, 16, g.GOLD))

		var desc_lbl := Label.new()
		desc_lbl.text = ev_desc
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.add_theme_font_size_override("font_size", 11)
		desc_lbl.add_theme_color_override("font_color", Color("d1e5e8"))
		story_vbox.add_child(desc_lbl)
		page.add_child(story_panel)

		# Render choice buttons
		for choice in story_ev.get("choices", []):
			var ch_label: String = str(choice.get("label_zh" if g.lang == "zh-Hans" else "label_en", "选择"))
			var ch_type: String = str(choice.get("type", "leave"))
			if ch_type == "upgrade_two":
				var base_cost_disp: int = int(choice.get("gold_cost", 40))
				var discounted_disp: int = g._card_upgrade_gold_cost(base_cost_disp)
				if discounted_disp != base_cost_disp:
					ch_label = ch_label.replace(str(base_cost_disp), str(discounted_disp))
			var btn := g._button(ch_label, func():
				match ch_type:
					"heal":
						var heal_val: int = int(choice.get("heal_amount", 15))
						g.profile.health = mini(g._computed_max_hp(), int(g.profile.get("health", 60)) + heal_val)
						g._toast(g.tf("ui.heal_toast", heal_val), g.JADE)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"gold":
						var gold_val: int = int(choice.get("gold_amount", 40))
						g.profile.gold = int(g.profile.get("gold", 0)) + gold_val
						g._advance_quest("earn_gold", gold_val)
						g._toast(g.tf("ui.event_gold_gained_toast", gold_val), g.GOLD)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"damage_for_gold":
						var hp_cost: int = int(choice.get("hp_cost", 10))
						var gold_val: int = int(choice.get("gold_amount", 50))
						g.profile.health = maxi(1, int(g.profile.get("health", 60)) - hp_cost)
						g.profile.gold = int(g.profile.get("gold", 0)) + gold_val
						g._advance_quest("earn_gold", gold_val)
						g._toast(g.tf("ui.event_damage_for_gold_toast", [gold_val, hp_cost]), g.EMBER)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"damage_for_relic":
						var hp_cost: int = int(choice.get("hp_cost", 12))
						g.profile.health = maxi(1, int(g.profile.get("health", 60)) - hp_cost)
						var available: Array = g.content.RELICS.filter(func(r): return not g.profile.relics.has(r.id) and not SpiritContent.BOSS_RELIC_IDS.has(r.id))
						if not available.is_empty():
							var relic_picked: Dictionary = available[randi() % available.size()]
							g.profile.relics.append(relic_picked.id)
							_mark_discovered("relics", relic_picked.id)
							g._toast(g.tf("ui.event_relic_gained_toast", g._relic_name(relic_picked)), g.GOLD)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"buy_relic":
						var g_cost: int = int(choice.get("gold_cost", 30))
						if int(g.profile.get("gold", 0)) < g_cost:
							g._toast(g.t("ui.shop_need_gold"), g.EMBER)
							return
						g.profile.gold = int(g.profile.get("gold", 0)) - g_cost
						var available: Array = g.content.RELICS.filter(func(r): return not g.profile.relics.has(r.id) and not SpiritContent.BOSS_RELIC_IDS.has(r.id))
						if not available.is_empty():
							var relic_picked: Dictionary = available[randi() % available.size()]
							g.profile.relics.append(relic_picked.id)
							_mark_discovered("relics", relic_picked.id)
							g._toast(g.tf("ui.event_relic_gained_toast", g._relic_name(relic_picked)), g.GOLD)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"buy_heal":
						var g_cost: int = int(choice.get("gold_cost", 15))
						if int(g.profile.get("gold", 0)) < g_cost:
							g._toast(g.t("ui.shop_need_gold"), g.EMBER)
							return
						g.profile.gold = int(g.profile.get("gold", 0)) - g_cost
						var heal_val: int = int(choice.get("heal_amount", 20))
						g.profile.health = mini(g._computed_max_hp(), int(g.profile.get("health", 60)) + heal_val)
						g._toast(g.tf("ui.heal_toast", heal_val), g.JADE)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"gamble":
						var g_cost: int = int(choice.get("gold_cost", 30))
						if int(g.profile.get("gold", 0)) < g_cost:
							g._toast(g.t("ui.shop_need_gold"), g.EMBER)
							return
						g.profile.gold = int(g.profile.get("gold", 0)) - g_cost
						if randf() < 0.5:
							var win_val: int = int(choice.get("win_gold", 80))
							g.profile.gold = int(g.profile.get("gold", 0)) + win_val
							g._advance_quest("earn_gold", win_val)
							g._toast(g.tf("ui.event_gamble_win_toast", win_val), g.GOLD)
						else:
							g._toast(g.t("ui.event_gamble_lose_toast"), g.MUTED)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"purge", "damage_and_purge":
						var hp_cost: int = int(choice.get("hp_cost", 0))
						if hp_cost > 0: g.profile.health = maxi(1, int(g.profile.get("health", 60)) - hp_cost)
						g.show_deck_purge(func(): show_event(index, "event"), 0, func():
							_mark_stage_event_claimed(index)
							g.begin_battle(index)
						)
					"purge_for_gold":
						var gold_val: int = int(choice.get("gold_amount", 35))
						g.show_deck_purge(func(): show_event(index, "event"), 0, func():
							g.profile.gold = int(g.profile.get("gold", 0)) + gold_val
							g._advance_quest("earn_gold", gold_val)
							g._toast(g.tf("ui.event_purge_for_gold_toast", gold_val), g.GOLD)
							_mark_stage_event_claimed(index)
							SpiritSave.write(g.profile)
							g.begin_battle(index)
						)
					"upgrade", "damage_and_upgrade", "upgrade_and_heal":
						var hp_cost: int = int(choice.get("hp_cost", 0))
						if hp_cost > 0: g.profile.health = maxi(1, int(g.profile.get("health", 60)) - hp_cost)
						var heal_val: int = int(choice.get("heal_amount", 0))
						if heal_val > 0: g.profile.health = mini(g._computed_max_hp(), int(g.profile.get("health", 60)) + heal_val)
						g.show_deck_upgrade(func(): show_event(index, "event"), func():
							_mark_stage_event_claimed(index)
							g.begin_battle(index)
						)
					"pawn_relic":
						var relics: Array = g.profile.get("relics", [])
						if relics.is_empty():
							g._toast(g.t("ui.event_no_relic_pawn_toast"), g.EMBER)
							return
						relics.pop_back()
						var gold_gain: int = int(choice.get("gold_amount", 80))
						g.profile.gold = int(g.profile.get("gold", 0)) + gold_gain
						g._advance_quest("earn_gold", gold_gain)
						g._toast(g.tf("ui.event_pawn_relic_toast", gold_gain), g.GOLD)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"blood_pact":
						var hp_cost: int = int(choice.get("hp_cost", 15))
						g.profile.health = maxi(1, int(g.profile.get("health", 60)) - hp_cost)
						var rare_cards: Array = g.content.cards.filter(func(c): return str(c.get("rarity", "")) == "Rare")
						if not rare_cards.is_empty():
							var picked_card: Dictionary = rare_cards[randi() % rare_cards.size()]
							var picked_id: String = str(picked_card.get("id", ""))
							_grant_event_card(picked_card)
							var card_name: String = g._card_name(picked_card, picked_id)
							g._toast(g.tf("ui.event_blood_pact_toast", card_name), g.EMBER)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"upgrade_two":
						var base_cost: int = int(choice.get("gold_cost", 40))
						var g_cost: int = g._card_upgrade_gold_cost(base_cost)
						if int(g.profile.get("gold", 0)) < g_cost:
							g._toast(g.t("ui.shop_need_gold"), g.EMBER)
							return
						g.show_deck_upgrade(func(): show_event(index, "event"), func():
							g.profile.gold = maxi(0, int(g.profile.get("gold", 0)) - g_cost)
							SpiritSave.write(g.profile)
							var has_upgradable := false
							for cid in g.profile.deck:
								if int(g.profile.upgrades.get(cid, 0)) < SpiritContent.MAX_CARD_UPGRADE:
									has_upgradable = true
									break
							var finish_upgrade_two := func():
								_mark_stage_event_claimed(index)
								SpiritSave.write(g.profile)
								g.begin_battle(index)
							if has_upgradable:
								g.show_deck_upgrade(finish_upgrade_two, finish_upgrade_two)
							else:
								finish_upgrade_two.call()
						)
					"laojun_heal":
						var heal_val: int = int(choice.get("heal_amount", 30))
						g.profile.health = mini(g._computed_max_hp(), int(g.profile.get("health", 60)) + heal_val)
						g._toast(g.tf("ui.event_laojun_heal_toast", heal_val), g.JADE)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"gain_dust":
						var d_amt: int = int(choice.get("dust_amount", 40))
						g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + d_amt
						g._toast(g.tf("ui.event_dust_gained_toast", d_amt), g.GOLD)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"gain_capstone":
						var capstones: Array[String] = SpiritContent.CAPSTONE_CARD_IDS
						var picked_cap: String = capstones[randi() % capstones.size()]
						var c_info: Dictionary = g.content.card(picked_cap)
						_grant_event_card(c_info)
						var c_title: String = g._card_name(c_info, picked_cap)
						g._toast(g.tf("ui.event_capstone_toast", c_title), g.GOLD)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					"gain_peaches":
						g.profile.health = mini(g._computed_max_hp(), int(g.profile.get("health", 60)) + 20)
						g.profile.gold = int(g.profile.get("gold", 0)) + 30
						g._advance_quest("earn_gold", 30)
						g._toast(g.tf("ui.event_peaches_toast", [20, 30]), g.GOLD)
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
					_:
						_mark_stage_event_claimed(index)
						SpiritSave.write(g.profile)
						g.begin_battle(index)
			, Color("1f4a54"), Vector2(320, 44))
			page.add_child(btn)
	elif kind == "bonus":
		page.add_child(g._button(g.t("ui.bonus_gold_choice"), func():
			g.profile.gold += 60
			g._advance_quest("earn_gold", 60)
			_mark_stage_event_claimed(index)
			SpiritSave.write(g.profile)
			g._haptic("tap")
			g.begin_battle(index)
		, g.GOLD, Vector2(300, 48)))
		page.add_child(g._button(g.t("ui.rest_purify_choice"), func():
			g.show_deck_purge(func(): show_event(index, "bonus"), 0, func():
				_mark_stage_event_claimed(index)
				g.begin_battle(index)
			)
		, Color("4a285d"), Vector2(300, 48)))
		page.add_child(g._button(g.t("ui.rest_smith_choice"), func():
			g.show_deck_upgrade(func(): show_event(index, "bonus"), func():
				_mark_stage_event_claimed(index)
				g.begin_battle(index)
			)
		, g.EMBER, Vector2(300, 48)))
	elif kind == "rest":
		g._maybe_show_tutorial("rest_purify")
		page.add_child(g._button(g.t("ui.rest_heal_choice"), func():
			g.profile.health = mini(g._computed_max_hp(), int(g.profile.get("health", 60)) + 25)
			g.profile.gold += 35
			g._advance_quest("earn_gold", 35)
			_mark_stage_event_claimed(index)
			SpiritSave.write(g.profile)
			g._haptic("tap")
			g._toast(g.tf("ui.rest_healed_toast", 25), g.JADE)
			g.begin_battle(index)
		, Color("21594e"), Vector2(300, 48)))
		page.add_child(g._button(g.t("ui.rest_purify_choice"), func():
			g.show_deck_purge(func(): show_event(index, "rest"), 0, func():
				_mark_stage_event_claimed(index)
				g.begin_battle(index)
			)
		, Color("4a285d"), Vector2(300, 48)))
		page.add_child(g._button(g.t("ui.rest_smith_choice"), func():
			g.show_deck_upgrade(func(): show_event(index, "rest"), func():
				_mark_stage_event_claimed(index)
				g.begin_battle(index)
			)
		, g.GOLD, Vector2(300, 48)))
	else:
		page.add_child(g._button(g.t("ui.event_opt_potion"), func():
			g.profile.gold += 25
			g._advance_quest("earn_gold", 25)
			_mark_stage_event_claimed(index)
			SpiritSave.write(g.profile)
			g._haptic("tap")
			g.begin_battle(index)
		, g.EMBER, Vector2(300, 48)))
		page.add_child(g._currency_button([["gold", 50]], func():
			if g.profile.gold >= 50:
				g.show_deck_purge(func(): show_event(index, "merchant"), 50, func():
					_mark_stage_event_claimed(index)
					g.begin_battle(index)
				)
			else:
				g._toast(g.t("ui.shop_no_gold"))
		, Color("3d2154"), g.GOLD, Vector2(300, 48), true, g.t("ui.shop_purge_service") + " · "))
		page.add_child(g._button(g.t("ui.event_opt_direct"), func(): g.begin_battle(index), Color("21594e"), Vector2(300, 48)))

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	var ret_btn := g._button(g.t("ui.return_map"), g.show_map, Color("17363e"), Vector2(170, 44))
	btn_row.add_child(ret_btn)
	var auto_label: String = g.t("ui.auto_battle_active") if g.auto_battle_active else g.t("ui.auto_battle")
	var auto_btn := g._button(auto_label, func():
		g.toggle_auto_battle()
		show_event(index, kind)
	, Color("205944") if g.auto_battle_active else Color("1a3a42"), Vector2(96, 44))
	auto_btn.name = "EventAutoBattleToggle"
	btn_row.add_child(auto_btn)
	page.add_child(btn_row)

	if g.auto_battle_active:
		_auto_handle_stage_event(index, kind)

func _auto_handle_stage_event(index: int, kind: String) -> void:
	var gen: int = g.screen_generation
	if not g.is_inside_tree() or g.get_tree() == null: return
	await g.get_tree().create_timer(g._battle_delay(0.40)).timeout
	if g.screen_generation != gen or not g.auto_battle_active or _is_stage_event_claimed(index): return
	if kind == "event":
		g.profile.gold += 50
		g._advance_quest("earn_gold", 50)
		_mark_stage_event_claimed(index)
		SpiritSave.write(g.profile)
		g._haptic("heavy")
		g._toast(g.t("ui.event_blood_pact") + " +50", g.GOLD)
	elif kind == "rest":
		var heal_val: int = 35
		if int(g.profile.get("ascension_level", 0)) >= 5:
			heal_val = int(round(heal_val * 0.7))
		g.profile.gold += heal_val
		g._advance_quest("earn_gold", heal_val)
		_mark_stage_event_claimed(index)
		SpiritSave.write(g.profile)
		g._haptic("tap")
		g._toast(g.tf("ui.auto_rest_forage_toast", heal_val), g.GOLD)
	elif kind == "bonus":
		g.profile.gold += 60
		g._advance_quest("earn_gold", 60)
		_mark_stage_event_claimed(index)
		SpiritSave.write(g.profile)
		g._haptic("tap")
		g._toast(g.t("ui.bonus_gold_choice"), g.GOLD)
	else:
		g.profile.gold += 25
		g._advance_quest("earn_gold", 25)
		_mark_stage_event_claimed(index)
		SpiritSave.write(g.profile)
		g._haptic("tap")
		g._toast(g.t("ui.event_opt_potion") + " +25", g.GOLD)
	if not g.is_inside_tree() or g.get_tree() == null: return
	await g.get_tree().create_timer(g._battle_delay(0.30)).timeout
	if g.screen_generation != gen or not g.auto_battle_active: return
	g.begin_battle(index)

# A turn-by-turn readout of everything combat.gd's `event` signal fired during the just-
# finished fight (BattleLog just records kind/payload/turn as they happen — see battle_log.gd —
# so this is purely a rendering pass over that structured history, correct in whichever
# language is active now regardless of what was active during the fight). Reachable from
# show_reward_details()'s "View Battle Log" button, which only appears when there's anything
# to show.
func show_battle_log() -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("83e4c1"), "lantern-marsh-v1.jpg", 0.14)
	var page := g._create_page(8)
	page.add_child(g._header(g.t("ui.battle_log_title"), "", show_reward_details))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	var list := VBoxContainer.new()
	list.name = "BattleLogList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 3)
	scroll.add_child(list)

	if not g.battle_log or g.battle_log.entries.is_empty():
		list.add_child(g._label(g.t("ui.battle_log_empty"), 12, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		return

	var last_turn := -1
	for entry in g.battle_log.entries:
		var turn: int = int(entry.get("turn", 0))
		if turn != last_turn:
			list.add_child(g._label(g.tf("ui.log_turn_fmt", turn), 11, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
			last_turn = turn
		var line := _format_battle_log_entry(entry)
		if not line.is_empty():
			list.add_child(g._label(line, 10, g.TEXT, HORIZONTAL_ALIGNMENT_LEFT, true))

# E2: a composed, screenshot-friendly recap card for a Great Boss kill — pure client-side
# rendering (no share-sheet API, no server), matching how this game already treats a
# well-designed screen as "shareable": the player screenshots it themselves. Reuses
func _show_victory_card_modal() -> void:
	if g.overlay == null: return
	var modal := g._modal_dialog("VictoryCardModal", func():
		var ex: Node = g.overlay.get_node_or_null("VictoryCardModal")
		if ex: ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	var pstyle := g._panel(Color("0f1722"), 14, g.GOLD)
	pstyle.content_margin_left = 16
	pstyle.content_margin_right = 16
	pstyle.content_margin_top = 16
	pstyle.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var head := HBoxContainer.new()
	head.add_child(g._label(g.t("ui.victory_card_title"), 15, g.GOLD))
	var close_btn := g._button("✕", func(): modal.queue_free(), Color("221730"), Vector2(44, 44))
	close_btn.name = "VictoryCardCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	vbox.add_child(head)

	var encounter: Dictionary = g._current_encounter()
	var enc_name: String = str(encounter.get("name_en", encounter.name)) if g.lang == "en" else str(encounter.get("name", ""))
	var title_key: String = str(g.profile.get("prestige_title", "ui.title_initiate"))
	var title_str: String = g.t(title_key)
	var turns_val: int = int(g.battle_telemetry.get("turns", 1))
	var dmg_val: int = int(g.battle_telemetry.get("dmg_dealt", 0))
	var blk_val: int = int(g.battle_telemetry.get("dmg_blocked", 0))

	var card_box := PanelContainer.new()
	var cb_style := g._panel(Color("162433"), 10, Color("38bdf8"))
	cb_style.content_margin_left = 12
	cb_style.content_margin_right = 12
	cb_style.content_margin_top = 10
	cb_style.content_margin_bottom = 10
	card_box.add_theme_stylebox_override("panel", cb_style)
	var cb_vbox := VBoxContainer.new()
	cb_vbox.add_theme_constant_override("separation", 6)
	card_box.add_child(cb_vbox)

	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 6)
	title_row.add_child(g._inline_icon("res://assets/icons/crown.png", 15.0))
	title_row.add_child(g._label("%s: %s" % [g.t("ui.title_label"), title_str], 12, Color("e9d5ff")))
	cb_vbox.add_child(title_row)

	var enc_row := HBoxContainer.new()
	enc_row.add_theme_constant_override("separation", 6)
	enc_row.add_child(g._inline_icon("res://assets/icons/swords.png", 15.0))
	enc_row.add_child(g._label(enc_name, 13, Color("fef08a")))
	cb_vbox.add_child(enc_row)

	cb_vbox.add_child(g._label("%d %s · %d %s · %d %s" % [
		turns_val, "回合" if g.lang != "en" else "Turns",
		dmg_val, "伤害" if g.lang != "en" else "DMG",
		blk_val, "抵御" if g.lang != "en" else "Shield"
	], 11, Color("93c5fd")))

	var impacts: Dictionary = g.battle_telemetry.get("card_impact", {})
	var best_card_id := ""
	var best_score := 0
	for cid in impacts:
		if int(impacts[cid]) > best_score:
			best_score = int(impacts[cid])
			best_card_id = cid
	var mvp_card_name := "—"
	if not best_card_id.is_empty():
		var c_data := g.content.card(best_card_id)
		mvp_card_name = g._card_name(c_data, best_card_id)
		cb_vbox.add_child(g._label("★ %s: %s (+%d)" % [g.t("ui.mvp_card"), mvp_card_name, best_score], 11, g.GOLD))

	vbox.add_child(card_box)

	var copy_btn := g._button(g.t("ui.share"), func():
		var share_text := g.tf("ui.victory_card_share_fmt", [
			title_str, enc_name, turns_val, dmg_val, blk_val, mvp_card_name
		])
		g._clipboard_set(share_text)
		g._toast(g.t("ui.victory_card_copied"), g.GOLD)
	, g.GOLD, Vector2(0, 44))
	copy_btn.name = "VictoryCardCopyBtn"
	vbox.add_child(copy_btn)

func _show_battle_chronicle_modal() -> void:
	if g.overlay == null: return
	var modal := g._modal_dialog("BattleChronicleModal", func():
		var ex: Node = g.overlay.get_node_or_null("BattleChronicleModal")
		if ex: ex.queue_free()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	var pstyle := g._panel(Color("0f1722"), 14, Color("38bdf8"))
	pstyle.content_margin_left = 16
	pstyle.content_margin_right = 16
	pstyle.content_margin_top = 16
	pstyle.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	panel.add_child(vbox)

	var head := HBoxContainer.new()
	head.add_child(g._label(g.t("ui.battle_chronicle_title"), 15, Color("38bdf8")))
	var close_btn := g._button("✕", func(): modal.queue_free(), Color("221730"), Vector2(44, 44))
	close_btn.name = "BattleChronicleCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	vbox.add_child(head)

	var stats: Dictionary = g.combat.state.get("stats", {}) if g.combat and g.combat.state else {}
	var dmg_dealt: int = int(stats.get("damage_dealt", 0))
	var sh_blocked: int = int(stats.get("shield_blocked", 0))
	var cards_pl: int = int(stats.get("cards_played", 0))
	var mvp_c: String = str(stats.get("mvp_card", "strike"))
	var mvp_dmg: int = int(stats.get("mvp_card_damage", 0))

	var add_chronicle_row := func(icon_kind: String, icon_name: String, text_str: String, font_sz: int, col: Color):
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var ic := g._vector_icon(icon_kind, 14.0, col, icon_name)
		ic.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(ic)
		var lbl := g._label(text_str, font_sz, col, HORIZONTAL_ALIGNMENT_LEFT, true)
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lbl)
		vbox.add_child(row)

	add_chronicle_row.call("crossed_swords", "ChronicleDmgIcon", g.tf("ui.chronicle_stat_dmg", dmg_dealt), 13, g.EMBER)
	add_chronicle_row.call("shield", "ChronicleBlkIcon", g.tf("ui.chronicle_stat_blk", sh_blocked), 13, Color("67e8f9"))
	add_chronicle_row.call("card_stack", "ChronicleCardsIcon", g.tf("ui.chronicle_stat_cards", cards_pl), 13, g.GOLD)
	var card_data := g.content.card(mvp_c)
	var mvp_name: String = g._card_name(card_data, mvp_c)
	add_chronicle_row.call("crown", "ChronicleMvpIcon", g.tf("ui.chronicle_stat_mvp", [mvp_name, mvp_dmg]), 13, Color("f472b6"))
	var t_dmg: Array = stats.get("turn_damage", [])
	if not t_dmg.is_empty():
		add_chronicle_row.call("star", "ChronicleTurnsIcon", g.tf("ui.chronicle_stat_turns", str(t_dmg)), 11, Color("94a3b8"))

func show_run_recap() -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("dab56e"), "lantern-marsh-v1.jpg", 0.15)
	var page := g._create_page(10)
	page.add_child(g._header(g.t("ui.run_recap_title"), "", show_reward_details))

	var card := PanelContainer.new()
	card.name = "RunRecapCard"
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", g._panel(Color("140f08"), 18, g.GOLD))
	page.add_child(card)

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 18)
	card.add_child(pad)

	var stack := VBoxContainer.new()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 10)
	pad.add_child(stack)

	var hero: Dictionary = g.content.hero_class(str(g.profile.hero_class))
	var portrait := TextureRect.new()
	portrait.name = "RunRecapPortrait"
	portrait.texture = g._get_character_texture(str(hero.get("sprite", "fox")))
	portrait.custom_minimum_size = Vector2(120, 120)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	stack.add_child(portrait)

	stack.add_child(g._label(g.content.hero_name(hero, g.lang), 18, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	var asc_lvl: int = int(g.profile.get("ascension_level", 0))
	if asc_lvl > 0:
		var asc_badge := g._label("✦ " + g.tf("ui.ascension_level_fmt", asc_lvl), 12, Color("c084fc"), HORIZONTAL_ALIGNMENT_CENTER)
		stack.add_child(asc_badge)

	# recap_encounter is baked (both languages) at the moment the win was granted — see
	# _grant_stage_rewards()'s great_boss_kill/abyss_milestone branches — rather than
	# re-derived from g.current_stage here, since an Abyss-triggered recap leaves
	# g.current_stage at its Abyss placeholder of 0, which would resolve to the wrong
	# (chapter 1) encounter entirely.
	var recap_enc: Dictionary = g.pending_rewards.get("recap_encounter", {})
	var boss_name: String = str(recap_enc.get("boss_name_en", "")) if g.lang == "en" else str(recap_enc.get("boss_name", ""))
	var location_label: String = str(recap_enc.get("location_en", "")) if g.lang == "en" else str(recap_enc.get("location", ""))
	stack.add_child(g._label(g.tf("ui.run_recap_defeated_fmt", boss_name), 14, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	stack.add_child(g._label(location_label, 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	var stats: Dictionary = g.combat.state.get("stats", {}) if g.combat and g.combat.state else {}
	var turns_taken: int = int(g.combat.state.get("turn", 1)) if g.combat and g.combat.state else 0
	var stat_row := HBoxContainer.new()
	stat_row.name = "RunRecapStats"
	stat_row.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_row.add_theme_constant_override("separation", 16)
	stat_row.add_child(g._label(g.tf("ui.recap_turns", turns_taken), 12, Color("f0d080")))
	stat_row.add_child(g._label(g.tf("ui.recap_damage", int(stats.get("damage_dealt", 0))), 12, Color("ff8a8a")))
	stat_row.add_child(g._label(g.tf("ui.recap_cards", int(stats.get("cards_played", 0))), 12, Color("a8dcff")))
	stat_row.add_child(g._label(g.tf("ui.recap_shield", int(stats.get("shield_gained", 0))), 12, Color("9fd8ff")))
	stack.add_child(stat_row)

	# Deck highlights: pick up to 3 highest rarity / cost cards from player's deck
	var highlight_panel := VBoxContainer.new()
	highlight_panel.name = "RunRecapDeckHighlights"
	highlight_panel.alignment = BoxContainer.ALIGNMENT_CENTER
	highlight_panel.add_theme_constant_override("separation", 6)
	highlight_panel.add_child(g._label(g.t("ui.run_recap_deck_highlights"), 11, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	var highlight_row := HBoxContainer.new()
	highlight_row.alignment = BoxContainer.ALIGNMENT_CENTER
	highlight_row.add_theme_constant_override("separation", 8)
	highlight_panel.add_child(highlight_row)

	var unique_cards: Array = []
	for cid in g.profile.deck:
		if not unique_cards.has(str(cid)): unique_cards.append(str(cid))
	unique_cards.sort_custom(func(a, b):
		var ca: Dictionary = g.content.card(a)
		var cb: Dictionary = g.content.card(b)
		var r_score := {"Rare": 3, "Uncommon": 2, "Common": 1, "Starter": 0}
		var sa: int = int(r_score.get(str(ca.get("rarity", "Starter")), 0)) * 10 + int(ca.get("cost", 1))
		var sb: int = int(r_score.get(str(cb.get("rarity", "Starter")), 0)) * 10 + int(cb.get("cost", 1))
		return sa > sb
	)
	var shown_cards: Array = unique_cards.slice(0, mini(3, unique_cards.size()))
	for cid in shown_cards:
		var c_data: Dictionary = g.content.card(cid)
		var c_badge := PanelContainer.new()
		var c_col: Color = g._card_color(c_data)
		c_badge.add_theme_stylebox_override("panel", g._panel(Color("16242a"), 8, c_col))
		var c_pad := MarginContainer.new()
		for s in ["left", "right"]: c_pad.add_theme_constant_override("margin_%s" % s, 8)
		for s in ["top", "bottom"]: c_pad.add_theme_constant_override("margin_%s" % s, 4)
		c_badge.add_child(c_pad)
		var c_lbl := g._label(g.content.text(c_data.nameKey, g.lang), 10, c_col)
		c_pad.add_child(c_lbl)
		highlight_row.add_child(c_badge)
	stack.add_child(highlight_panel)

	var recap_data: Dictionary = {
		"hero_sprite": str(hero.get("sprite", "fox")), "hero_name": g.content.hero_name(hero, g.lang),
		"boss_name": boss_name, "location": location_label, "turns": turns_taken,
		"damage_dealt": int(stats.get("damage_dealt", 0)), "cards_played": int(stats.get("cards_played", 0)),
		"shield_gained": int(stats.get("shield_gained", 0)), "deck_highlights": shown_cards,
	}
	var share_btn := g._button(g.t("ui.run_recap_share_btn"), func(): _export_recap_poster(recap_data), g.GOLD, Vector2(200, 44))
	share_btn.name = "RunRecapShareBtn"
	share_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(share_btn)

	var copy_seed_btn := g._button(g.t("ui.run_recap_copy_seed"), func():
		var seed_str: String = "SPIRITBOUND_RUN:%s:%s:T%d:%s" % [
			str(g.profile.hero_class),
			str(g.profile.position),
			int(g.profile.get("ascension_level", 0)),
			",".join(g.profile.deck)
		]
		DisplayServer.clipboard_set(seed_str)
		g._toast(g.t("ui.run_recap_seed_copied"), g.JADE)
	, Color("1e3d34"), Vector2(200, 44))
	copy_seed_btn.name = "RunRecapCopySeedBtn"
	copy_seed_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(copy_seed_btn)

	stack.add_child(g._label(g.t("ui.run_recap_share_hint"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))

	var done_btn := g._button(g.t("ui.run_recap_done"), show_reward_details, g.EMBER, Vector2(200, 46))
	done_btn.name = "RunRecapDoneBtn"
	done_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	page.add_child(done_btn)

# Phase 10 — Battle Recap Share Card: a dedicated 9:16 poster, independent of RunRecapCard
# above (which is laid out for a scrollable reward page, not a shareable image), captured via
# an off-screen SubViewport per the plan's own spec. Confirmed empirically that
# ViewportTexture.get_image() returns null under `godot --headless` (its dummy rendering
# backend has no real framebuffer to read back — logs an engine-level ERROR, but does not
# raise a GDScript exception), so every caller below treats a null image as "capture
# unavailable in this environment," not a bug. The poster's own Control tree still builds
# identically everywhere; only this last capture step is environment-dependent.
const RECAP_POSTER_SIZE := Vector2i(720, 1280)

func _build_recap_poster_control(recap_data: Dictionary) -> Control:
	var root := Panel.new()
	root.name = "RecapPoster"
	root.custom_minimum_size = Vector2(RECAP_POSTER_SIZE)
	root.size = Vector2(RECAP_POSTER_SIZE)
	root.add_theme_stylebox_override("panel", g._panel(Color("0c0a14"), 0, g.GOLD))

	var pad := MarginContainer.new()
	pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 48)
	root.add_child(pad)

	var stack := VBoxContainer.new()
	stack.name = "RecapPosterStack"
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", 24)
	pad.add_child(stack)

	stack.add_child(g._label(g.t("ui.recap_poster_title"), 30, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	var portrait := TextureRect.new()
	portrait.texture = g._get_character_texture(str(recap_data.get("hero_sprite", "fox")))
	portrait.custom_minimum_size = Vector2(240, 240)
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	stack.add_child(portrait)

	stack.add_child(g._label(str(recap_data.get("hero_name", "")), 26, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	stack.add_child(g._label(g.tf("ui.run_recap_defeated_fmt", str(recap_data.get("boss_name", ""))), 22, Color("ffb765"), HORIZONTAL_ALIGNMENT_CENTER))
	stack.add_child(g._label(str(recap_data.get("location", "")), 16, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	var stat_row := HBoxContainer.new()
	stat_row.name = "RecapPosterStats"
	stat_row.alignment = BoxContainer.ALIGNMENT_CENTER
	stat_row.add_theme_constant_override("separation", 26)
	stat_row.add_child(g._label(g.tf("ui.recap_turns", int(recap_data.get("turns", 0))), 18, Color("f0d080")))
	stat_row.add_child(g._label(g.tf("ui.recap_damage", int(recap_data.get("damage_dealt", 0))), 18, Color("ff8a8a")))
	stat_row.add_child(g._label(g.tf("ui.recap_cards", int(recap_data.get("cards_played", 0))), 18, Color("a8dcff")))
	stack.add_child(stat_row)

	var deck_row := HBoxContainer.new()
	deck_row.name = "RecapPosterDeck"
	deck_row.alignment = BoxContainer.ALIGNMENT_CENTER
	deck_row.add_theme_constant_override("separation", 10)
	for cid in recap_data.get("deck_highlights", []):
		var c_data: Dictionary = g.content.card(str(cid))
		if c_data.is_empty(): continue
		var c_col: Color = g._card_color(c_data)
		var badge := PanelContainer.new()
		badge.add_theme_stylebox_override("panel", g._panel(Color("16242a"), 10, c_col))
		badge.add_child(g._label(g.content.text(c_data.nameKey, g.lang), 16, c_col))
		deck_row.add_child(badge)
	stack.add_child(deck_row)

	stack.add_child(g._label(g.t("ui.recap_poster_footer"), 14, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	return root

# Renders recap_data's poster off-screen and reads back its pixels. Returns null wherever the
# rendering backend can't actually produce a framebuffer to read (godot --headless's dummy
# renderer; possibly other constrained environments) — callers must treat that as "not
# available here," never a crash.
#
# g.root gets torn down and rebuilt by the next _clear() (any screen navigation at all — see
# game.gd's own comment on _clear()), which would free this function's own temporary
# SubViewport out from under it if the player backs out mid-capture, same "fire-and-forget
# coroutine resumes into a screen that already moved on" shape AGENTS.md documents at length
# for _resolve_play()/_travel_to(). Guarded the same way: capture g.screen_generation before
# the awaits and re-check it (plus is_instance_valid as a belt-and-braces second check) before
# touching the viewport again afterward.
func _capture_recap_image(recap_data: Dictionary) -> Image:
	var generation := g.screen_generation
	var vp := SubViewport.new()
	vp.size = RECAP_POSTER_SIZE
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.transparent_bg = false
	g.root.add_child(vp)
	vp.add_child(_build_recap_poster_control(recap_data))
	# Two frames: one to let the viewport actually draw its freshly-added children, one for the
	# render thread to hand the frame back — matching the settle time _leak_checker.gd and
	# friends already give animated UI elsewhere in this codebase.
	await g.get_tree().process_frame
	await g.get_tree().process_frame
	if g.screen_generation != generation or not is_instance_valid(vp):
		return null
	var tex: ViewportTexture = vp.get_texture()
	var img: Image = tex.get_image() if tex != null else null
	vp.queue_free()
	return img

# The Share button's actual handler. Saves to user:// (Files app on iOS, or directly on
# desktop) rather than a native share sheet or photo-library export, neither of which is
# reachable from pure GDScript without a platform plugin this project doesn't otherwise use —
# an honest scope for what's achievable standalone, matching this game's "no backend" stance.
func _export_recap_poster(recap_data: Dictionary) -> String:
	var img: Image = await _capture_recap_image(recap_data)
	if img == null:
		g._toast(g.t("ui.run_recap_save_unavailable"), g.MUTED)
		return ""
	var path := "user://recap_%d.png" % int(Time.get_unix_time_from_system())
	var err := img.save_png(path)
	if err != OK:
		g._toast(g.t("ui.run_recap_save_unavailable"), g.MUTED)
		return ""
	g._toast(g.t("ui.run_recap_saved_toast"), g.GOLD)
	return path

# One line of human-readable text per recorded event kind, or "" for kinds not worth a line
# (e.g. "turn" itself, already rendered as the section header above, and "intent" telegraphs,
# already shown live as the actual outcome events — "hit"/"player_hit" — that follow them).
func _format_battle_log_entry(entry: Dictionary) -> String:
	var kind: String = str(entry.get("kind", ""))
	var payload: Dictionary = entry.get("payload", {})
	match kind:
		"card":
			var card: Dictionary = g.content.card(str(payload.get("card", "")))
			var card_name: String = g.content.text(card.nameKey, g.lang) if not card.is_empty() else str(payload.get("card", ""))
			var damage: int = int(payload.get("damage", 0))
			return g.tf("ui.log_card_damage_fmt", [card_name, damage]) if damage > 0 else g.tf("ui.log_card_play_fmt", card_name)
		"hit": return g.tf("ui.log_hit_fmt", int(payload.get("amount", 0)))
		"death": return g.t("ui.log_death")
		"player_hit": return g.tf("ui.log_player_hit_fmt", int(payload.get("amount", 0)))
		"player_burn": return g.tf("ui.log_player_burn_fmt", int(payload.get("amount", 0)))
		"player_poison": return g.tf("ui.log_player_poison_fmt", int(payload.get("amount", 0)))
		"equipment":
			var item: Dictionary = g.content.equipment(str(payload.get("id", "")))
			return g.tf("ui.log_equipment_fmt", g._equip_name(item)) if not item.is_empty() else ""
		"thorns": return g.tf("ui.log_thorns_fmt", int(payload.get("amount", 0)))
		"revive": return g.tf("ui.log_revive_fmt", int(payload.get("amount", 0)))
		"dodge": return g.t("ui.log_dodge")
		"rune_set": return g.t("ui.log_rune_set")
		"boss_phase":
			return "✦ %s" % (str(payload.get("name_en", "")) if g.lang == "en" else str(payload.get("name", "")))
		_: return ""

func _show_victory_scroll_modal() -> void:
	if g.overlay == null: return
	_clear_victory_scroll_modal()
	var modal := g._modal_dialog("VictoryScrollModal", _clear_victory_scroll_modal)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var scroll_panel := PanelContainer.new()
	scroll_panel.custom_minimum_size = Vector2(340, 520)
	var scroll_style := g._panel(Color("2d1e12"), 14, Color("d4af37"))
	scroll_style.border_width_left = 3
	scroll_style.border_width_right = 3
	scroll_style.border_width_top = 8
	scroll_style.border_width_bottom = 8
	scroll_panel.add_theme_stylebox_override("panel", scroll_style)
	scroll_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(scroll_panel)

	var inner_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: inner_pad.add_theme_constant_override("margin_%s" % s, 12)
	scroll_panel.add_child(inner_pad)

	var parchment := PanelContainer.new()
	var p_style := g._panel(Color("fdfbf7"), 8, Color("8b6b4d"))
	p_style.border_width_left = 1
	p_style.border_width_right = 1
	p_style.border_width_top = 1
	p_style.border_width_bottom = 1
	parchment.add_theme_stylebox_override("panel", p_style)
	inner_pad.add_child(parchment)

	var p_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: p_pad.add_theme_constant_override("margin_%s" % s, 14)
	parchment.add_child(p_pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	p_pad.add_child(vbox)

	var header_lbl := g._label(g.t("ui.victory_scroll_title"), 18, Color("4a2810"), HORIZONTAL_ALIGNMENT_CENTER)
	vbox.add_child(header_lbl)

	var sub_lbl := g._label(g.t("ui.victory_scroll_sub"), 10, Color("8c6239"), HORIZONTAL_ALIGNMENT_CENTER)
	vbox.add_child(sub_lbl)

	var div := HSeparator.new()
	vbox.add_child(div)

	var stage_name := g.tf("ui.victory_scroll_stage_fmt", g.current_stage + 1)
	var boss_lbl := g._label(g.tf("ui.victory_scroll_foe_fmt", stage_name), 12, Color("2b1b11"))
	vbox.add_child(boss_lbl)

	var turns: int = int(g.battle_telemetry.get("turns", 1)) if g.battle_telemetry else 1
	var dmg: int = int(g.battle_telemetry.get("dmg_dealt", 0)) if g.battle_telemetry else 0
	var blk: int = int(g.battle_telemetry.get("dmg_blocked", 0)) if g.battle_telemetry else 0

	var stats_col := VBoxContainer.new()
	stats_col.add_theme_constant_override("separation", 4)
	stats_col.add_child(g._label(g.tf("ui.victory_scroll_turns_fmt", turns), 11, Color("423226")))
	stats_col.add_child(g._label(g.tf("ui.victory_scroll_dmg_fmt", dmg), 11, Color("802020")))
	stats_col.add_child(g._label(g.tf("ui.victory_scroll_blk_fmt", blk), 11, Color("205080")))
	vbox.add_child(stats_col)

	var impacts: Dictionary = g.battle_telemetry.get("card_impact", {}) if g.battle_telemetry else {}
	var best_card_id := ""
	var best_score := 0
	for cid in impacts:
		if int(impacts[cid]) > best_score:
			best_score = int(impacts[cid])
			best_card_id = cid
	var mvp_card_name := g.t("ui.victory_scroll_default_mvp")
	if not best_card_id.is_empty():
		var c_data := g.content.card(best_card_id)
		mvp_card_name = g._card_name(c_data, best_card_id)
	var mvp_box := PanelContainer.new()
	var m_style := g._panel(Color("f4eedb"), 6, Color("c29e46"))
	m_style.content_margin_left = 8; m_style.content_margin_right = 8
	m_style.content_margin_top = 4; m_style.content_margin_bottom = 4
	mvp_box.add_theme_stylebox_override("panel", m_style)
	var mvp_text := g._label(g.tf("ui.victory_scroll_mvp_fmt", mvp_card_name), 11, Color("6b4c1b"), HORIZONTAL_ALIGNMENT_CENTER)
	mvp_box.add_child(mvp_text)
	vbox.add_child(mvp_box)

	var seal_box := PanelContainer.new()
	seal_box.custom_minimum_size = Vector2(100, 44)
	seal_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var seal_style := g._panel(Color("c5221f"), 6, Color("e53935"))
	seal_style.border_width_left = 2; seal_style.border_width_right = 2
	seal_style.border_width_top = 2; seal_style.border_width_bottom = 2
	seal_box.add_theme_stylebox_override("panel", seal_style)
	var seal_lbl := g._label(g.t("ui.victory_scroll_seal"), 11, Color("fff176"), HORIZONTAL_ALIGNMENT_CENTER)
	seal_box.add_child(seal_lbl)
	vbox.add_child(seal_box)

	var copy_btn := g._button(g.t("ui.victory_scroll_copy_btn"), func():
		var share_text := g.tf("ui.victory_scroll_share_fmt", [stage_name, turns, dmg, blk, mvp_card_name])
		DisplayServer.clipboard_set(share_text)
		g._toast(g.t("ui.victory_scroll_copied"), g.GOLD)
	, Color("8c2d19"), Vector2(0, 44))
	copy_btn.name = "CopyScrollBtn"
	vbox.add_child(copy_btn)

	var close_btn := g._button(g.t("ui.close"), _clear_victory_scroll_modal, Color("594235"), Vector2(0, 44))
	close_btn.name = "CloseScrollBtn"
	vbox.add_child(close_btn)

func _clear_victory_scroll_modal() -> void:
	if g.overlay == null: return
	var old := g.overlay.get_node_or_null("VictoryScrollModal")
	if old and is_instance_valid(old):
		if old.get_parent(): old.get_parent().remove_child(old)
		old.queue_free()

func _spawn_victory_coin_fountain(parent: Control) -> void:
	if parent == null or not is_instance_valid(parent): return
	if bool(g.profile.get("reduce_motion", false)): return
	var holder := Control.new()
	holder.name = "VictoryCoinFountain"
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.z_index = 280
	holder.position = Vector2(g.MAP_WIDTH * 0.5, 240.0)
	parent.add_child(holder)

	var coin_tex: Texture2D = load("res://assets/icons/hud_gold.png")
	var num_coins := 14
	for i in range(num_coins):
		var coin := TextureRect.new()
		coin.texture = coin_tex
		coin.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		coin.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		coin.custom_minimum_size = Vector2(18, 18)
		coin.size = Vector2(18, 18)
		coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		coin.position = Vector2.ZERO
		coin.modulate.a = 0.0
		holder.add_child(coin)

		var angle: float = randf_range(-PI * 0.85, -PI * 0.15)
		var speed: float = randf_range(70.0, 160.0)
		var burst_vec := Vector2(cos(angle), sin(angle)) * speed
		var target_hud := Vector2(randf_range(-40.0, 40.0), -210.0)

		var tw := coin.create_tween()
		tw.tween_interval(i * 0.035)
		tw.tween_property(coin, "modulate:a", 1.0, 0.08)
		tw.parallel().tween_property(coin, "position", burst_vec, 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.chain().tween_property(coin, "position", target_hud, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tw.parallel().tween_property(coin, "scale", Vector2(0.5, 0.5), 0.32)
		tw.chain().tween_callback(func():
			if i % 3 == 0:
				g._haptic("light")
			coin.queue_free()
		)
	var holder_clean := holder.create_tween()
	holder_clean.tween_interval(1.2)
	holder_clean.tween_callback(holder.queue_free)

func _spawn_victory_spirit_radiance(parent: Control) -> void:
	if parent == null or not is_instance_valid(parent): return
	if bool(g.profile.get("reduce_motion", false)): return
	var p := CPUParticles2D.new()
	p.name = "VictoryRadianceParticles"
	p.position = Vector2(g.MAP_WIDTH * 0.5, 0.0)
	p.emitting = true
	p.amount = 32
	p.lifetime = 2.4
	p.speed_scale = 1.0
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(g.MAP_WIDTH * 0.5, 8.0)
	p.direction = Vector2(0, 1)
	p.spread = 25.0
	p.initial_velocity_min = 60.0
	p.initial_velocity_max = 140.0
	p.gravity = Vector2(0, 30)
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.5
	p.color = Color(1.0, 0.84, 0.35, 0.85)
	parent.add_child(p)
	var tw := p.create_tween()
	tw.tween_interval(2.5)
	tw.tween_property(p, "modulate:a", 0.0, 0.6)
	tw.tween_callback(p.queue_free)




