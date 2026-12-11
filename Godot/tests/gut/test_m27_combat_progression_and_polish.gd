extends GutTest

# ==============================================================================
# Milestone #027 Regression Suite:
#   1. [P0] Fused-Card Combat Crash Fix (`exhaust` key normalization & legacy healing)
#   2. [P0] Auto-Battle Stage Event Progression & Single Stamina Deduction
#   3. [P1] Unified Hall of Fame Schema, Boss Rush `boss_rush_floor`, & Dual-Renderer Parity
#   4. [P1] Bestiary Kill Tracking (+5% DMG Mastery) & Familiar Stage 1/2 Perks
#   5. [P1] Canonical Damage Preview & Lethal Prediction Unification
#   6. [P1] Card Mastery Integrity, `current_playing_affix` Cleanup, & Card Affix Tempering
#   7. [P1/P2] Camp Email Provider, ReforgeModal UX/Contrast, Deck Synergy Starter Filter,
#      & Bilingual Localization/VFX Polish
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)

var content: SpiritContent
var _had_save: bool = false
var _save_backup: String = ""
var _had_bak: bool = false
var _bak_backup: String = ""
var _had_session: bool = false
var _session_backup: String = ""

func before_all() -> void:
	content = SpiritContent.new()
	_had_save = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save:
		_save_backup = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()
	_had_bak = FileAccess.file_exists(SpiritSave.PATH + ".bak")
	if _had_bak:
		_bak_backup = FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.READ).get_as_text()
	_had_session = FileAccess.file_exists(SupabaseClient.SESSION_PATH)
	if _had_session:
		_session_backup = FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.READ).get_as_text()

func after_each() -> void:
	Engine.time_scale = 1.0
	SpiritSave.reset()
	await get_tree().process_frame
	await get_tree().process_frame

func after_all() -> void:
	Engine.time_scale = 1.0
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_save_backup)
	elif FileAccess.file_exists(SpiritSave.PATH):
		DirAccess.remove_absolute(SpiritSave.PATH)
	if _had_bak:
		FileAccess.open(SpiritSave.PATH + ".bak", FileAccess.WRITE).store_string(_bak_backup)
	elif FileAccess.file_exists(SpiritSave.PATH + ".bak"):
		DirAccess.remove_absolute(SpiritSave.PATH + ".bak")
	if _had_session:
		FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.WRITE).store_string(_session_backup)
	else:
		SupabaseClient.clear_session()

func _create_mounted_game(lang_code: String = "zh-Hans") -> SpiritGame:
	var g := SpiritGame.new()
	g.size = VIEWPORT_SIZE
	g.custom_minimum_size = VIEWPORT_SIZE
	add_child_autofree(g)
	g.profile = SpiritSave.defaults(g.content)
	g.profile.account = SpiritSave.new_account()
	g.profile.account.name = "灵界行者" if lang_code == "zh-Hans" else "Spirit Walker"
	g.lang = lang_code
	g.profile.language = lang_code
	g.profile.intro_seen = true
	g.profile.tutorial_seen = true
	g.test_seed_override = 2727
	g.test_day_override = 20000
	return g

func _settle_frames(count: int = 2) -> void:
	for _i in count:
		await get_tree().process_frame

func _collect_texts(node: Node, out: Array[String]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Label:
		var t: String = (node as Label).text.strip_edges()
		if not t.is_empty():
			out.append(t)
	elif node is Button:
		var t: String = (node as Button).text.strip_edges()
		if not t.is_empty():
			out.append(t)
	for child in node.get_children():
		_collect_texts(child, out)

func _collect_labels(node: Node, out: Array[Label]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Label:
		out.append(node as Label)
	for child in node.get_children():
		_collect_labels(child, out)

func _make_test_encounter(hp: int = 60, art_key: String = "m_s001", mech: Dictionary = {}, shield: int = 0) -> Dictionary:
	return {
		"name": "测试妖灵",
		"name_en": "Test Fiend",
		"art": "res://assets/characters/monsters/%s.png" % art_key,
		"art_key": art_key,
		"health": hp,
		"damage": 6,
		"chapter": 1,
		"level": 1,
		"tier": 1,
		"adds": 0,
		"starting_shield": shield,
		"mechanics": mech,
	}

# ==============================================================================
# 1. [P0] Fused-Card Synthesis, Exhaust Inheritance, Legacy Normalization & Play
# ==============================================================================
func test_m27_fused_card_synthesis_and_combat_play() -> void:
	var g := _create_mounted_game("zh-Hans")
	await _settle_frames(2)

	# 1a. Non-exhaust fused card synthesis (strike + ward)
	g.profile.gold = 1000
	g.profile.spirit_dust = 500
	g.profile.deck = ["strike", "ward", "strike", "ward", "strike", "ward", "strike", "ward", "strike", "ward",
		"strike", "ward", "strike", "ward", "strike", "ward", "strike", "ward", "strike", "ward",
		"strike", "ward", "strike", "ward", "strike"]
	g.profile.collection = {"strike": 15, "ward": 15, "foxfire": 2}
	g._camp_screen.show_card_fusion_modal()
	await _settle_frames(2)
	var opt0: Button = g.overlay.find_child("CardFusionOptBtn_0", true, false) as Button
	var opt1: Button = g.overlay.find_child("CardFusionOptBtn_1", true, false) as Button
	var synth_btn: Button = g.overlay.find_child("CardFusionSynthesizeBtn", true, false) as Button
	assert_not_null(opt0, "CardFusionOptBtn_0 exists")
	assert_not_null(opt1, "CardFusionOptBtn_1 exists")
	assert_not_null(synth_btn, "CardFusionSynthesizeBtn exists")
	opt0.pressed.emit()
	opt1.pressed.emit()
	synth_btn.pressed.emit()
	await _settle_frames(2)

	var fused_id_non_ex: String = "fused_strike_ward"
	assert_true(g.profile.fused_cards.has(fused_id_non_ex), "fused_strike_ward saved in profile.fused_cards")
	var fc_non_ex: Dictionary = g.content.card(fused_id_non_ex)
	assert_true(fc_non_ex.has("exhaust"), "fused_strike_ward has explicit exhaust key")
	assert_false(bool(fc_non_ex.exhaust), "strike + ward fused card has exhaust=false")

	# Play non-exhaust fused card in combat -> goes to discard, not exhaust, zero crash
	var c := SpiritCombat.new(g.content)
	c.create(101, _make_test_encounter(50), [fused_id_non_ex, "strike", "ward", "strike", "ward"], 60)
	c.state.hand = [{"uid": 900, "card_id": fused_id_non_ex}]
	c.state.energy = 3
	var played_non_ex: bool = c.play(0, 0)
	assert_true(played_non_ex, "Non-exhaust fused card plays cleanly in combat")
	assert_eq(c.state.discard.size(), 1, "Non-exhaust fused card lands in discard pile")
	assert_eq(c.state.exhaust.size(), 0, "Non-exhaust fused card does not exhaust")
	assert_lt(int(c.state.enemies[0].health), 50, "Fused card deals damage")
	assert_gt(int(c.state.player.shield), 0, "Fused card grants shield")

	# 1b. Inherited exhaust fused card synthesis (foxfire [exhaust=true] + strike [exhaust=false])
	g.profile.gold = 1000
	g.profile.spirit_dust = 500
	g.profile.deck[0] = "foxfire"
	g.profile.deck[1] = "strike"
	g._camp_screen.show_card_fusion_modal()
	await _settle_frames(2)
	var opt_ex0: Button = g.overlay.find_child("CardFusionOptBtn_0", true, false) as Button
	var opt_ex1: Button = g.overlay.find_child("CardFusionOptBtn_1", true, false) as Button
	var synth_ex: Button = g.overlay.find_child("CardFusionSynthesizeBtn", true, false) as Button
	opt_ex0.pressed.emit()
	opt_ex1.pressed.emit()
	synth_ex.pressed.emit()
	await _settle_frames(2)

	var fused_id_ex: String = "fused_foxfire_strike"
	var fc_ex: Dictionary = g.content.card(fused_id_ex)
	assert_true(bool(fc_ex.get("exhaust", false)), "foxfire + strike inherits exhaust=true")

	var c_ex := SpiritCombat.new(g.content)
	c_ex.create(102, _make_test_encounter(50), [fused_id_ex, "strike", "ward", "strike", "ward"], 60, {}, [], {}, {}, ["soulLantern"])
	c_ex.state.hand = [{"uid": 901, "card_id": fused_id_ex}]
	c_ex.state.energy = 3
	assert_true(c_ex.play(0, 0), "Exhaust-inherited fused card plays cleanly")
	assert_eq(c_ex.state.exhaust.size(), 1, "Exhaust-inherited fused card moves to exhaust pile")
	assert_eq(int(c_ex.state.get("soul_lantern_pending", 0)), 1, "soulLantern triggers on exhaust-inherited fused card")

	# 1c. Legacy saved custom card missing both `exhaust` and `effects` keys
	var legacy_card: Dictionary = {
		"id": "fused_legacy_missing_keys",
		"nameKey": "card.fused_legacy_missing_keys",
		"name": "古旧合卡",
		"name_en": "Legacy Fused",
		"cost": 1,
		"kind": "Attack",
		"element": "fire",
		"rarity": "Rare",
	}
	g.content.register_custom_card(legacy_card)
	var reg_legacy: Dictionary = g.content.card("fused_legacy_missing_keys")
	assert_true(reg_legacy.has("exhaust") and not bool(reg_legacy.exhaust), "register_custom_card normalizes missing exhaust=false")
	assert_true(reg_legacy.has("effects") and reg_legacy.effects is Array, "register_custom_card normalizes missing effects=[]")
	var c_leg := SpiritCombat.new(g.content)
	c_leg.create(103, _make_test_encounter(40), ["fused_legacy_missing_keys", "strike", "ward", "strike", "ward"], 60)
	c_leg.state.hand = [{"uid": 902, "card_id": "fused_legacy_missing_keys"}]
	c_leg.state.energy = 3
	assert_true(c_leg.play(0, 0), "Legacy fused card without original exhaust/effects plays without crashing")

# ==============================================================================
# 2. [P0] Auto-Battle Stage Event Progression & Single 5-Stamina Drain
# ==============================================================================
func test_m27_auto_battle_stage_event_no_double_stamina_or_skip() -> void:
	var g := _create_mounted_game("zh-Hans")
	await _settle_frames(2)

	# Pick a campaign stage with a pre-battle event/rest/bonus/merchant node
	var event_stage: int = -1
	for s_idx in range(1, 20):
		var nk: String = g.get_node_kind(s_idx)
		if nk in ["event", "rest", "bonus", "merchant"]:
			event_stage = s_idx
			break
	assert_gt(event_stage, 0, "Found a campaign stage with a pre-battle event node")
	var event_kind: String = g.get_node_kind(event_stage)

	g.profile.unlocked = event_stage
	g.current_stage = event_stage - 1
	g.profile.stamina = {"current": 50, "max": 100, "last_regen_time": int(Time.get_unix_time_from_system())}
	g.profile.claimed_stage_events = []
	g.profile.battle_speed = 10.0
	g.profile.fast_combat = true
	g.auto_battle_active = true
	g.auto_battle_stats = {"stages_cleared": 0, "gold_earned": 0}

	# Simulate _finish_reward's auto-advance entry: deducts 5 stamina once and enters show_event(event_stage)
	assert_true(g.spend_stamina(5), "Initial 5 stamina spent entering stage")
	g._rewards_screen.show_event(event_stage, event_kind)
	# Wait for _auto_handle_stage_event's 0.40 + 0.30 scaled timers (fast_combat shrinks _battle_delay)
	var elapsed := 0.0
	while elapsed < 2.5 and g.current_stage != event_stage:
		await get_tree().create_timer(0.05).timeout
		elapsed += 0.05

	assert_eq(g.current_stage, event_stage, "Auto-battle enters begin_battle(event_stage) instead of skipping to event_stage+1")
	assert_not_null(g.combat, "Battle combat instance was started for event_stage")
	assert_eq(int(g.profile.stamina.current), 45, "Exactly 5 stamina deducted total (no second 5-stamina drain)")
	assert_eq(int(g.auto_battle_stats.get("stages_cleared", 0)), 0, "stages_cleared not double-incremented by event claim")
	g.auto_battle_active = false

# ==============================================================================
# 3. [P1] Unified Hall of Fame Schema, Boss Rush Floor, & Dual-Renderer Parity
# ==============================================================================
func test_m27_unified_hall_of_fame_and_dual_renderer_parity() -> void:
	var g := _create_mounted_game("zh-Hans")
	await _settle_frames(2)

	# 3a. Great Boss win writes exactly ONE unified entry (no duplicate from _grant_stage_rewards)
	var great_boss_stage: int = -1
	for s_idx in range(g.content.encounters.size()):
		if g.get_node_kind(s_idx) == "greatboss":
			great_boss_stage = s_idx
			break
	assert_gt(great_boss_stage, 0, "Found a greatboss stage")

	g.profile.career_stats.hall_of_fame = []
	g.profile.relics = ["starShard", "bloodJade"]
	g.profile.hero_class = "stone_sentinel"
	g._battle_screen.prepare_battle_session("")
	g.current_stage = great_boss_stage
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(201, g.content.encounters[great_boss_stage], g.profile.deck, 60)
	g.combat.state.turn = 4
	g.combat.state.enemies[0].health = 0
	g.combat.state.phase = "won"
	g._rewards_screen._grant_stage_rewards()

	var hof: Array = g.profile.career_stats.get("hall_of_fame", [])
	assert_eq(hof.size(), 1, "Great Boss victory appends exactly 1 Hall of Fame entry")
	var gb_entry: Dictionary = hof[0]
	assert_eq(str(gb_entry.get("mode", "")), "campaign", "Great Boss HoF mode is campaign")
	assert_eq(int(gb_entry.get("chapter", 0)), int(g.content.encounters[great_boss_stage].chapter), "Great Boss HoF stores real chapter")
	assert_eq(str(gb_entry.get("hero", "")), "stone_sentinel", "HoF has hero field")
	assert_eq(str(gb_entry.get("hero_class", "")), "stone_sentinel", "HoF has hero_class field")
	assert_eq((gb_entry.get("relics", []) as Array).size(), 2, "HoF preserves relics array")

	# 3b. Boss Rush win records boss_rush_floor and mode="boss_rush"
	g._battle_screen.prepare_battle_session("boss_rush")
	g.profile.boss_rush_floor = 7
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(202, _make_test_encounter(30), g.profile.deck, 60)
	g.combat.state.turn = 3
	g.combat.state.enemies[0].health = 0
	g._record_battle_result(true)
	hof = g.profile.career_stats.get("hall_of_fame", [])
	assert_eq(hof.size(), 2, "Boss Rush victory pushes 2nd HoF entry")
	assert_eq(str(hof[0].get("mode", "")), "boss_rush", "Boss Rush HoF mode is boss_rush")
	assert_eq(int(hof[0].get("stage", 0)), 7, "Boss Rush HoF stage records boss_rush_floor (7)")

	# 3c. Abyss win records abyss_floor and mode="abyss"
	g._battle_screen.prepare_battle_session("abyss")
	g.profile.abyss_floor = 12
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(203, _make_test_encounter(30), g.profile.deck, 60)
	g.combat.state.turn = 5
	g.combat.state.enemies[0].health = 0
	g._record_battle_result(true)
	g._battle_screen._clear_all_mode_flags()

	# 3d. Render Camp Career & Codex HoF in both zh-Hans and en -> zero "Chapter 0" / "第0章"
	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.language = lang_code

		var career_box := VBoxContainer.new()
		g.root.add_child(career_box)
		g._camp_screen._build_compendium_career(career_box)
		await _settle_frames(1)
		var career_texts: Array[String] = []
		_collect_texts(career_box, career_texts)
		var career_joined := " | ".join(career_texts)
		assert_false(career_joined.contains("Chapter 0"), "[%s] Camp Career never renders 'Chapter 0' (%s)" % [lang_code, career_joined])
		assert_false(career_joined.contains("第0章"), "[%s] Camp Career never renders '第0章' (%s)" % [lang_code, career_joined])
		assert_true(career_joined.contains(g.tf("ui.boss_rush_stage_label_fmt", 7)), "[%s] Camp Career renders localized Boss Rush bout" % lang_code)
		assert_true(career_joined.contains(g.tf("ui.abyss_stage_label_fmt", 12)), "[%s] Camp Career renders localized Abyss floor" % lang_code)
		career_box.queue_free()

		var codex_box := VBoxContainer.new()
		g.root.add_child(codex_box)
		g._camp_screen._build_compendium_codex(codex_box)
		await _settle_frames(1)
		var codex_texts: Array[String] = []
		_collect_texts(codex_box, codex_texts)
		var codex_joined := " | ".join(codex_texts)
		assert_true(codex_joined.contains(g.tf("ui.boss_rush_stage_label_fmt", 7)), "[%s] Codex HoF renders localized Boss Rush bout" % lang_code)
		assert_true(codex_joined.contains(g.tf("ui.abyss_stage_label_fmt", 12)), "[%s] Codex HoF renders localized Abyss floor" % lang_code)
		assert_false(codex_joined.contains("Stage 8"), "[%s] Codex HoF does not fall back to hardcoded Stage label for Boss Rush" % lang_code)
		codex_box.queue_free()
		await _settle_frames(1)

# ==============================================================================
# 4. [P1] Bestiary Kill Tracking (+5% DMG) & Familiar Stage 1/2 Perks
# ==============================================================================
func test_m27_bestiary_tracking_mastery_and_familiar_perks() -> void:
	var g := _create_mounted_game("en")
	await _settle_frames(2)

	# 4a. Valid MONSTER_ROSTER lookup
	assert_true(g.content.is_valid_monster_id("m_s001"), "m_s001 is a valid monster ID")
	assert_false(g.content.is_valid_monster_id("sentinel"), "Hero key 'sentinel' is rejected by is_valid_monster_id")

	# 4b. Campaign win increments bestiary_kills for defeated MONSTER_ROSTER enemy
	g.profile.bestiary_kills = {}
	g._battle_screen.prepare_battle_session("")
	g.current_stage = 0
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(301, _make_test_encounter(20, "m_s001"), g.profile.deck, 60)
	g.combat.state.enemies[0].health = 0
	g._record_battle_result(true)
	assert_eq(int(g.profile.bestiary_kills.get("m_s001", 0)), 1, "Campaign victory increments bestiary_kills['m_s001']")

	# 4c. Phantom Arena, Ghost Arena, and Training Dummy/Sandbox do NOT pollute bestiary_kills
	g._battle_screen.prepare_battle_session("phantom_arena")
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(302, _make_test_encounter(20, "m_s001"), g.profile.deck, 60)
	g.combat.state.enemies[0].health = 0
	g._record_battle_result(true)
	assert_eq(int(g.profile.bestiary_kills.get("m_s001", 0)), 1, "Phantom Arena win does not increment bestiary_kills")

	g._battle_screen.prepare_battle_session("ghost_arena")
	g.combat = SpiritCombat.new(g.content)
	var ghost_enc := _make_test_encounter(20, "m_s001")
	ghost_enc["is_ghost"] = true
	g.combat.create(303, ghost_enc, g.profile.deck, 60)
	g.combat.state.enemies[0].health = 0
	g._record_battle_result(true)
	assert_eq(int(g.profile.bestiary_kills.get("m_s001", 0)), 1, "Ghost Arena win does not increment bestiary_kills")

	g._battle_screen.prepare_battle_session("sandbox")
	g.active_modifier = {"is_training_dummy": true}
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(304, _make_test_encounter(20, "m_s001"), g.profile.deck, 60)
	g.combat.state.enemies[0].health = 0
	g._record_battle_result(true)
	assert_eq(int(g.profile.bestiary_kills.get("m_s001", 0)), 1, "Training Dummy/Sandbox win does not increment bestiary_kills")
	g._battle_screen._clear_all_mode_flags()

	# 4d. Bestiary >= 5 kills applies +5% damage in combat and preview
	# Base 20-dmg card (e.g. strike with +14 strength = 20 -> 20 * 1.05 = 21)
	var c_base := SpiritCombat.new(g.content)
	c_base.create(305, _make_test_encounter(100, "m_s001"), ["strike", "strike", "strike", "strike", "strike"], 60, {}, [], {}, {}, [], {"bestiary_kills": {"m_s001": 4}})
	c_base.state.player.strength = 14
	var pred_below: int = c_base.preview_card_damage(0, 0)
	assert_eq(pred_below, 20, "4 kills (< 5) does not grant +5% bestiary bonus")

	var c_master := SpiritCombat.new(g.content)
	c_master.create(305, _make_test_encounter(100, "m_s001"), ["strike", "strike", "strike", "strike", "strike"], 60, {}, [], {}, {}, [], {"bestiary_kills": {"m_s001": 5}})
	c_master.state.player.strength = 14
	var pred_master: int = c_master.preview_card_damage(0, 0)
	assert_eq(pred_master, 21, "5 kills (>= 5) grants +5% bestiary bonus in preview (20 -> 21)")
	var hp_before: int = int(c_master.state.enemies[0].health)
	c_master.play(0, 0)
	assert_eq(hp_before - int(c_master.state.enemies[0].health), 21, "5 kills (>= 5) grants +5% bestiary bonus in combat.play()")

	# 4e. Familiar Stage 1 (+10% Gold) in _grant_stage_rewards()
	g.profile.familiar_stage = 0
	g.profile.win_streak = 0
	g.profile.relics = []
	g.profile.equipment_slots = {}
	g.profile.active_hexagram = ""
	g.active_modifier = {}
	g.current_stage = 0
	g._battle_screen.prepare_battle_session("")
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(306, g.content.encounters[0], g.profile.deck, 60)
	g.combat.state.enemies[0].health = 0
	g._rewards_screen._grant_stage_rewards()
	var gold_stg0: int = int(g.pending_rewards.get("gold", 0))

	g.profile.familiar_stage = 1
	g.profile.win_streak = 0
	g._battle_screen.prepare_battle_session("")
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(306, g.content.encounters[0], g.profile.deck, 60)
	g.combat.state.enemies[0].health = 0
	g._rewards_screen._grant_stage_rewards()
	var gold_stg1: int = int(g.pending_rewards.get("gold", 0))
	assert_eq(gold_stg1, int(round(float(g.content.encounters[0].reward) * 1.10)), "Familiar Stage 1 grants +10%% campaign gold (%d -> %d)" % [gold_stg0, gold_stg1])

	# 4f. Familiar Stage 2 (+1 Turn-1 draw)
	var c_fam1 := SpiritCombat.new(g.content)
	c_fam1.create(307, _make_test_encounter(40), g.profile.deck, 60, {}, [], {}, {}, [], {"familiar_stage": 1})
	var c_fam2 := SpiritCombat.new(g.content)
	c_fam2.create(307, _make_test_encounter(40), g.profile.deck, 60, {}, [], {}, {}, [], {"familiar_stage": 2})
	assert_eq(c_fam1.state.hand.size(), 5, "Familiar Stage 1 draws base 5 cards on Turn 1")
	assert_eq(c_fam2.state.hand.size(), 6, "Familiar Stage 2 draws +1 extra card (6) on Turn 1")

# ==============================================================================
# 5. [P1] Canonical Damage Preview Parity vs Actual combat.play()
# ==============================================================================
func _assert_preview_matches_actual(c: SpiritCombat, g: SpiritGame, hand_idx: int, target_idx: int, label: String) -> int:
	g.combat = c
	var card: Dictionary = g.content.card(str(c.state.hand[hand_idx].card_id))
	var state_before: Dictionary = c.state.duplicate(true)
	var bd: Dictionary = c.preview_card_damage_breakdown(card, target_idx)
	var pred_ui: Dictionary = g._predict_damage(card, target_idx)
	assert_eq(bd, pred_ui, "%s: BattleScreen._predict_damage matches preview_card_damage_breakdown" % label)
	assert_eq(c.state, state_before, "%s: preview_card_damage_breakdown does not mutate combat state" % label)
	assert_eq(c.preview_card_damage(hand_idx, target_idx), int(bd.damage), "%s: preview_card_damage matches breakdown.damage" % label)
	assert_eq(c.is_lethal(hand_idx, target_idx), bool(bd.lethal), "%s: is_lethal matches breakdown.lethal" % label)

	var hp_before: int = int(c.state.enemies[target_idx].health)
	var sh_before: int = int(c.state.enemies[target_idx].shield)
	var played: bool = c.play(hand_idx, target_idx)
	assert_true(played, "%s: card played successfully" % label)
	var actual_hp_lost: int = hp_before - int(c.state.enemies[target_idx].health)
	var actual_lethal: bool = int(c.state.enemies[target_idx].health) <= 0
	assert_eq(int(bd.damage), actual_hp_lost, "%s: predicted HP damage (%d) == actual (%d) [sh_before=%d]" % [label, int(bd.damage), actual_hp_lost, sh_before])
	assert_eq(bool(bd.lethal), actual_lethal, "%s: predicted lethal (%s) == actual (%s)" % [label, str(bd.lethal), str(actual_lethal)])
	return actual_hp_lost

func test_m27_canonical_damage_preview_exact_parity() -> void:
	var g := _create_mounted_game("en")
	await _settle_frames(2)

	# 5a. frost_armor subtracted BEFORE vulnerable 1.5x
	var c1 := SpiritCombat.new(g.content)
	c1.create(401, _make_test_encounter(80, "m_s001", {"frost_armor": 3}), ["strike", "strike", "strike", "strike", "strike"], 60)
	c1.state.enemies[0].vulnerable = 2
	c1.state.player.strength = 4 # 6 + 4 = 10 -> frost(-3)=7 -> vuln(round(7*1.5)=11)
	var d1 := _assert_preview_matches_actual(c1, g, 0, 0, "frost_armor + vulnerable order")
	assert_eq(d1, 11, "frost_armor subtracted before vulnerable gives 11 (not 12)")

	# 5b. thunderstorm weather (+3 pierce) pushes enemy <= 25% HP BEFORE execute (1.5x) evaluates
	var c2 := SpiritCombat.new(g.content)
	var thunder_card: String = "gale_thunder" # element thunder/metal or let's use a custom thunder card with 10 dmg
	var test_th_card: Dictionary = {
		"id": "m27_thunder_bolt", "nameKey": "card.m27_thunder_bolt", "name": "雷击", "name_en": "Thunder Bolt",
		"cost": 1, "kind": "Attack", "element": "thunder", "rarity": "Common", "exhaust": false,
		"effects": [{"operation": "damage", "target": "opponent", "amount": 10}],
	}
	g.content.register_custom_card(test_th_card)
	c2.create(402, _make_test_encounter(100), ["m27_thunder_bolt", "strike", "strike", "strike", "strike"], 60, {}, [], {"m27_thunder_bolt": "execute"}, {"weather_affix": "thunderstorm"})
	c2.state.hand = [{"uid": 1, "card_id": "m27_thunder_bolt"}]
	c2.state.enemies[0].health = 27 # 27 - 3 (thunderstorm) = 24 <= 25 (25% of 100) -> execute 1.5x triggers (15) -> total 18!
	var d2 := _assert_preview_matches_actual(c2, g, 0, 0, "thunderstorm before execute")
	assert_eq(d2, 18, "thunderstorm 3 pierce + execute 15 = 18 total")

	# 5c. thunder weather 3rd attack (+8 piercing before main hit)
	var c3 := SpiritCombat.new(g.content)
	c3.create(403, _make_test_encounter(80), ["strike", "strike", "strike", "strike", "strike"], 60, {}, [], {}, {"weather_affix": "thunder"})
	c3.state.turn_attack_count = 2
	c3.state.first_attack = true
	var d3 := _assert_preview_matches_actual(c3, g, 0, 0, "thunder weather 3rd attack")
	assert_eq(d3, 14, "thunder 3rd attack adds 8 pierce + 6 strike = 14")

	# 5d. obsidianIdol shatter (+8 HP on shield break)
	var c4 := SpiritCombat.new(g.content)
	c4.create(404, _make_test_encounter(50, "m_s001", {}, 4), ["strike", "strike", "strike", "strike", "strike"], 60, {}, [], {}, {}, ["obsidianIdol"])
	c4.state.enemies[0].shield = 4 # 6 dmg -> 4 absorbed (breaks shield -> +8 shatter), 2 HP -> total 10 HP lost
	var d4 := _assert_preview_matches_actual(c4, g, 0, 0, "obsidianIdol shatter")
	assert_eq(d4, 10, "obsidianIdol shatter deals 8 + 2 overflow = 10 HP lost")

	# 5e. chaosPrism multi-hit (echo rune) vulnerable escalation
	var c5 := SpiritCombat.new(g.content)
	c5.create(405, _make_test_encounter(80), ["strike", "strike", "strike", "strike", "strike"], 60, {}, [], {"strike": "echo"}, {}, ["chaosPrism"])
	c5.state.enemies[0].shield = 0
	var d5 := _assert_preview_matches_actual(c5, g, 0, 0, "chaosPrism echo vulnerable escalation")
	# Hit 1: 6 -> chaosPrism applies vuln=1 -> Hit 2 (echo 0.5 -> 3) * 1.5 = round(4.5)=5 -> total 11
	assert_eq(d5, 11, "chaosPrism escalates vulnerable for echo 2nd hit (6 + 5 = 11)")

	# 5f. Tiered emberBlade (tier 3 = +10) & stoneSpear (tier 3 = +4 + pierce)
	var c6 := SpiritCombat.new(g.content)
	c6.create(406, _make_test_encounter(80, "m_s001", {}, 20), ["strike", "strike", "strike", "strike", "strike"], 60, {}, ["emberBlade", "stoneSpear"], {}, {}, [], {}, {"emberBlade": 3, "stoneSpear": 3})
	c6.state.enemies[0].shield = 20
	var d6 := _assert_preview_matches_actual(c6, g, 0, 0, "tiered emberBlade + stoneSpear pierce")
	assert_eq(d6, 20, "strike(6) + emberBlade T3(10) + stoneSpear T3(4) = 20 piercing")

	# 5g. Soul Pact (ten_thousand_swords 2.0x) + Destiny Boons (sword_heart 1.5x, convergence_of_all)
	var c7 := SpiritCombat.new(g.content)
	c7.create(407, _make_test_encounter(100), ["strike", "strike", "strike", "strike", "strike"], 60, {}, [], {}, {}, [], {
		"pagoda_soul_pacts": ["ten_thousand_swords"],
		"destiny_boons": ["sword_heart", "convergence_of_all"],
	})
	c7.state.elements = {"fire": 1, "water": 1} # +2 surge_bonus -> 8 * 2.0 * 1.5 = 24
	var d7 := _assert_preview_matches_actual(c7, g, 0, 0, "ten_thousand_swords + sword_heart + convergence_of_all")
	assert_eq(d7, 24, "Soul Pact + Destiny Boons yield 24 exact damage")

	# 5h. Echo (0.5x) + Shadow Clone (1.0x) parity with opponent status effects (vulnerable + burn/set_flame)
	var vuln_strike_card: Dictionary = {
		"id": "m27_vuln_echo_strike", "nameKey": "card.m27_vuln_echo_strike", "name": "破甲斩", "name_en": "Sunder Slash",
		"cost": 1, "kind": "Attack", "element": "", "rarity": "Common", "exhaust": false,
		"effects": [
			{"operation": "damage", "target": "opponent", "amount": 6},
			{"operation": "status", "target": "opponent", "status": "vulnerable", "amount": 1},
		],
	}
	g.content.register_custom_card(vuln_strike_card)
	var c8 := SpiritCombat.new(g.content)
	c8.create(408, _make_test_encounter(100), ["m27_vuln_echo_strike", "strike", "strike", "strike", "strike"], 60, {}, [], {"m27_vuln_echo_strike": "echo"})
	c8.state.hand = [{"uid": 1, "card_id": "m27_vuln_echo_strike"}]
	c8.state.shadow_clone_active = true
	var d8 := _assert_preview_matches_actual(c8, g, 0, 0, "echo + shadow_clone with opponent vulnerable status")
	# Pass 1 (1.0): 6 (no vuln) -> applies vuln=1; Pass 2 (echo 0.5): round(3*1.5)=5 -> vuln=2; Pass 3 (shadow_clone 1.0): round(6*1.5)=9 -> total 20
	assert_eq(d8, 20, "echo + shadow_clone with vulnerable status deals 6 + 5 + 9 = 20 exact damage")

	var burn_strike_card: Dictionary = {
		"id": "m27_burn_clone_strike", "nameKey": "card.m27_burn_clone_strike", "name": "灼魂斩", "name_en": "Sear Slash",
		"cost": 1, "kind": "Attack", "element": "", "rarity": "Common", "exhaust": false,
		"effects": [
			{"operation": "damage", "target": "opponent", "amount": 6},
			{"operation": "status", "target": "opponent", "status": "burn", "amount": 2},
		],
	}
	g.content.register_custom_card(burn_strike_card)
	var c9 := SpiritCombat.new(g.content)
	c9.create(409, _make_test_encounter(100), ["m27_burn_clone_strike", "strike", "strike", "strike", "strike"], 60, {}, [], {"m27_burn_clone_strike": "echo"})
	c9.state.hand = [{"uid": 1, "card_id": "m27_burn_clone_strike"}]
	c9.state.rune_sets = ["set_flame"]
	c9.state.shadow_clone_active = true
	var d9 := _assert_preview_matches_actual(c9, g, 0, 0, "echo + shadow_clone with opponent burn status & set_flame")
	# Pass 1 (1.0): 6 (not burning yet) -> applies burn=2; Pass 2 (echo 0.5): 3 + 3(set_flame) = 6; Pass 3 (shadow_clone 1.0): 6 + 3(set_flame) = 9 -> total 21
	assert_eq(d9, 21, "echo + shadow_clone with burn status & set_flame deals 6 + 6 + 9 = 21 exact damage")

# ==============================================================================
# 6. [P1] Card Mastery Integrity, `current_playing_affix` Cleanup, & Tempering
# ==============================================================================
func test_m27_card_mastery_affix_cleanup_and_tempering_ui() -> void:
	var g := _create_mounted_game("zh-Hans")
	await _settle_frames(2)

	# 6a. Playing a card does NOT increment profile.card_mastery immediately; Undo excludes it; zero-stakes excluded
	g.profile.card_mastery = {}
	g._battle_screen.prepare_battle_session("sandbox")
	g.active_modifier = {"is_training_dummy": true}
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(501, _make_test_encounter(60), ["strike", "strike", "strike", "strike", "strike"], 60)
	g.combat.state.hand = [{"uid": 1, "card_id": "strike"}, {"uid": 2, "card_id": "strike"}]
	g._battle_screen._attempt_play_card(0, 0)
	assert_eq(int(g.profile.card_mastery.get("strike", 0)), 0, "Zero immediate mastery increment on play")
	g._record_battle_result(true)
	assert_eq(int(g.profile.card_mastery.get("strike", 0)), 0, "Zero-stakes sandbox/dummy victory does not settle mastery")

	# 6b. Real campaign victory: undo removes from tally, and _record_battle_result + show_reward does NOT double-count
	g._battle_screen.prepare_battle_session("")
	g.current_stage = 0
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(502, _make_test_encounter(60), ["strike", "strike", "strike", "strike", "strike"], 60)
	g.combat.state.hand = [{"uid": 1, "card_id": "strike"}, {"uid": 2, "card_id": "strike"}]
	g.combat.state.energy = 4
	assert_true(g.combat.play(0, 0), "Play 1st strike")
	assert_true(g.combat.play(0, 0), "Play 2nd strike")
	assert_true(g.combat.undo_last_card(), "Undo 2nd strike")
	assert_eq(int(g.combat.state.played_cards_tally.get("strike", 0)), 1, "Undo reverts played_cards_tally back to 1")
	g._record_battle_result(true)
	assert_eq(int(g.profile.card_mastery.get("strike", 0)), 1, "_record_battle_result settles exact non-undone mastery (1)")
	g._rewards_screen.show_reward()
	await _settle_frames(1)
	assert_eq(int(g.profile.card_mastery.get("strike", 0)), 1, "show_reward() does not double-count mastery")

	# 6c. Demon Pagoda & Realm Tribulation victories DO settle mastery
	g._battle_screen.prepare_battle_session("sandbox")
	g.active_modifier = {"is_pagoda": true, "pagoda_floor": 1}
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(503, _make_test_encounter(60), ["strike", "strike", "strike", "strike", "strike"], 60)
	g.combat.state.hand = [{"uid": 1, "card_id": "strike"}]
	assert_true(g.combat.play(0, 0), "Pagoda play")
	g._record_battle_result(true)
	assert_eq(int(g.profile.card_mastery.get("strike", 0)), 2, "Demon Pagoda victory settles card mastery (+1 -> 2)")

	g._battle_screen.prepare_battle_session("sandbox")
	g.active_modifier = {"is_tribulation": true}
	g.combat = SpiritCombat.new(g.content)
	g.combat.create(504, _make_test_encounter(60), ["strike", "strike", "strike", "strike", "strike"], 60)
	g.combat.state.hand = [{"uid": 1, "card_id": "strike"}]
	assert_true(g.combat.play(0, 0), "Tribulation play")
	g._record_battle_result(true)
	assert_eq(int(g.profile.card_mastery.get("strike", 0)), 3, "Realm Tribulation victory settles card mastery (+1 -> 3)")
	g._battle_screen._clear_all_mode_flags()

	# 6d. `current_playing_affix` cleanup prevents `affix_leech` leak to subsequent card kill
	var c_aff := SpiritCombat.new(g.content)
	c_aff.create(505, _make_test_encounter(10), ["ward", "strike", "strike", "strike", "strike"], 40, {}, [], {}, {}, [], {"card_affixes": {"ward": "affix_leech"}})
	c_aff.state.hand = [{"uid": 1, "card_id": "ward"}, {"uid": 2, "card_id": "strike"}]
	c_aff.state.energy = 3
	c_aff.state.enemies[0].health = 6
	assert_true(c_aff.play(0, -1), "Play ward with affix_leech")
	assert_eq(str(c_aff.state.get("current_playing_affix", "")), "", "current_playing_affix cleared after play()")
	assert_eq(str(c_aff.state.get("current_card_id", "")), "", "current_card_id cleared after play()")
	assert_true(c_aff.play(0, 0), "Kill enemy with non-leech strike")
	assert_eq(int(c_aff.state.player.health), 40, "Non-leech strike kill does NOT leak affix_leech +4 HP heal")

	# 6e. CardDetailModal scroll + TemperAffixBtn + TemperAffixConfirmModal + sync reopen
	g.profile.spirit_dust = 100
	g.profile.card_affixes = {}
	g.profile.collection["strike"] = 5
	var strike_card: Dictionary = g.content.card("strike")
	g._shop_deck_screen._show_card_detail_modal(strike_card)
	await _settle_frames(2)

	var detail_modal: Node = g.overlay.get_node_or_null("CardDetailModal")
	assert_not_null(detail_modal, "CardDetailModal opens")
	assert_not_null(detail_modal.find_child("CardDetailScroll", true, false), "CardDetailModal body uses TouchScrollContainer")
	var temper_btn: Button = detail_modal.find_child("TemperAffixBtn_strike", true, false) as Button
	assert_not_null(temper_btn, "TemperAffixBtn_strike present for owned non-Curse card")
	assert_gte(temper_btn.custom_minimum_size.y, 44.0, "TemperAffixBtn meets 44pt HIG height")

	temper_btn.pressed.emit()
	await _settle_frames(2)
	var confirm_modal: Node = g.overlay.get_node_or_null("TemperAffixConfirmModal")
	assert_not_null(confirm_modal, "TemperAffixConfirmModal opens")
	var confirm_btn: Button = confirm_modal.find_child("TemperAffixConfirmBtn", true, false) as Button
	assert_not_null(confirm_btn, "TemperAffixConfirmBtn present")
	confirm_btn.pressed.emit()
	await _settle_frames(2)

	var first_affix: String = str(g.profile.card_affixes.get("strike", ""))
	assert_true(SpiritContent.CARD_AFFIXES.has(first_affix), "Valid affix rolled and saved (%s)" % first_affix)
	assert_eq(int(g.profile.spirit_dust), 70, "30 Spirit Dust deducted (100 -> 70)")
	var reopened: Node = g.overlay.get_node_or_null("CardDetailModal")
	assert_not_null(reopened, "CardDetailModal synchronously reopened under exact name 'CardDetailModal'")
	assert_not_null(reopened.find_child("CardDetailAffixLabel", true, false), "Refreshed CardDetailModal shows CardDetailAffixLabel")

	# Reroll excludes current affix
	var reroll_btn: Button = reopened.find_child("TemperAffixBtn_strike", true, false) as Button
	reroll_btn.pressed.emit()
	await _settle_frames(2)
	var confirm_btn2: Button = g.overlay.find_child("TemperAffixConfirmBtn", true, false) as Button
	confirm_btn2.pressed.emit()
	await _settle_frames(2)
	var second_affix: String = str(g.profile.card_affixes.get("strike", ""))
	assert_ne(second_affix, first_affix, "Reroll guarantees a fresh affix different from prior (%s -> %s)" % [first_affix, second_affix])
	assert_eq(int(g.profile.spirit_dust), 40, "Second reroll deducts 30 Spirit Dust (70 -> 40)")

# ==============================================================================
# 7. [P1/P2] Camp Provider Label, ReforgeModal UX/Contrast, Starter Filter, & L10N
# ==============================================================================
func test_m27_camp_provider_reforge_synergy_and_localization_polish() -> void:
	var g := _create_mounted_game("zh-Hans")
	await _settle_frames(2)

	# 7a. Camp account provider label for email/Supabase, Apple, and Google in zh-Hans & en
	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.language = lang_code
		SpiritSave.link_account(g.profile, "email", "uid-email-m27", "walker@example.com")
		var email_panel := g._camp_screen._account_panel()
		g.root.add_child(email_panel)
		await _settle_frames(1)
		var email_texts: Array[String] = []
		_collect_texts(email_panel, email_texts)
		var email_joined := " | ".join(email_texts)
		assert_true(email_joined.contains(g.t("ui.auth_provider_email")), "[%s] Email account shows localized Email provider (%s)" % [lang_code, email_joined])
		assert_false(email_joined.contains("Google"), "[%s] Email account never mislabels as Google" % lang_code)
		email_panel.queue_free()

		SpiritSave.link_account(g.profile, "apple", "uid-apple-m27", "apple@example.com")
		var apple_panel := g._camp_screen._account_panel()
		g.root.add_child(apple_panel)
		await _settle_frames(1)
		var apple_texts: Array[String] = []
		_collect_texts(apple_panel, apple_texts)
		assert_true(" | ".join(apple_texts).contains("Apple"), "[%s] Apple provider renders Apple" % lang_code)
		apple_panel.queue_free()

		SpiritSave.link_account(g.profile, "google", "uid-google-m27", "google@example.com")
		var google_panel := g._camp_screen._account_panel()
		g.root.add_child(google_panel)
		await _settle_frames(1)
		var google_texts: Array[String] = []
		_collect_texts(google_panel, google_texts)
		assert_true(" | ".join(google_texts).contains("Google"), "[%s] Google provider renders Google" % lang_code)
		google_panel.queue_free()
		await _settle_frames(1)

	# 7b. ReforgeModal scroll, zero 9pt labels, brightened contrast, synchronous close
	g.lang = "en"
	g.profile.language = "en"
	g.profile.equipment_owned = ["emberBlade"]
	g.profile.equipment_tiers = {"emberBlade": 1}
	g.profile.equipment_inscriptions = {}
	g._shop_deck_screen.show_reforge_modal("emberBlade")
	await _settle_frames(2)
	var reforge_modal: Node = g.overlay.get_node_or_null("ReforgeModal")
	assert_not_null(reforge_modal, "ReforgeModal opens")
	assert_not_null(reforge_modal.find_child("ReforgeModalScroll", true, false), "ReforgeModal wraps body in TouchScrollContainer")
	var r_labels: Array[Label] = []
	_collect_labels(reforge_modal, r_labels)
	var found_small_font := false
	for lbl in r_labels:
		var fs: int = lbl.get_theme_font_size("font_size")
		if fs > 0 and fs < 10:
			found_small_font = true
	assert_false(found_small_font, "ReforgeModal has zero labels below 10pt")
	g._shop_deck_screen._close_reforge_modal()
	assert_null(g.overlay.get_node_or_null("ReforgeModal"), "_close_reforge_modal removes node synchronously")

	# 7c. Deck Synergy Compass & archetype evaluators ignore Starter cards for stance while keeping full pills
	g.profile.deck = g.content.raw.startingDeck.duplicate()
	var eval_start: Dictionary = g._shop_deck_screen._evaluate_deck_archetype(g.profile.deck)
	assert_eq(str(eval_start.get("name", "")), g.t("ui.archetype_balanced"), "_evaluate_deck_archetype treats startingDeck as Balanced")
	var preset_start: String = g._shop_deck_screen._calc_preset_archetype(g.profile.deck)
	assert_eq(preset_start, g.t("ui.preset_arch_balanced"), "_calc_preset_archetype treats startingDeck as Balanced")

	var holder := VBoxContainer.new()
	g.root.add_child(holder)
	var compass: Control = g._shop_deck_screen._render_archetype_synergy_compass(holder)
	await _settle_frames(1)
	var compass_texts: Array[String] = []
	_collect_texts(compass, compass_texts)
	assert_true(compass_texts.has(g.t("ui.stance_balanced")), "DeckSynergyCompass treats startingDeck as Balanced stance")
	var pills_box: Node = compass.find_child("DeckSynergyElementPills", true, false)
	assert_not_null(pills_box, "DeckSynergyElementPills present")
	var pill_texts: Array[String] = []
	_collect_texts(pills_box, pill_texts)
	assert_gt(pill_texts.size(), 0, "DeckSynergyElementPills still displays full-deck element breakdown")
	holder.queue_free()

	# 7d. Localized crit popup format, countdown format, Title-Case Rare rarity check, and UI_TEXT parity
	g.lang = "zh-Hans"
	assert_eq(g.tf("ui.crit_dmg_fmt", 28), "暴击 −28", "zh-Hans crit popup localized")
	g.lang = "en"
	assert_eq(g.tf("ui.crit_dmg_fmt", 28), "CRIT −28", "en crit popup localized")

	var reset_12h: int = g._now_unix() + 12 * 3600
	var reset_2d: int = g._now_unix() + 48 * 3600
	g.lang = "zh-Hans"
	assert_eq(g._format_countdown(reset_12h), "12时00分", "zh-Hans countdown hours/mins")
	assert_eq(g._format_countdown(reset_2d), "2天", "zh-Hans countdown days")
	g.lang = "en"
	assert_eq(g._format_countdown(reset_12h), "12h00m", "en countdown hours/mins")
	assert_eq(g._format_countdown(reset_2d), "2d", "en countdown days")

	var rare_card := g.content.card("foxBlessing")
	assert_eq(str(rare_card.get("rarity", "")), "Rare", "Title-Case 'Rare' card exists in content")
	assert_true(str(rare_card.get("rarity", "")).to_lower() in ["rare", "capstone", "legendary"], "Lowercased Title-Case 'Rare' triggers shockwave check")

	var m27_keys: Array[String] = [
		"ui.career_hof_mode_entry_fmt",
		"ui.stage_num_fmt",
		"ui.temper_affix_btn",
		"ui.temper_affix_reroll_btn",
		"ui.temper_affix_confirm_title",
		"ui.temper_affix_confirm_desc_fmt",
		"ui.temper_affix_confirm_btn",
		"ui.temper_affix_need_dust_fmt",
		"ui.temper_affix_success_toast",
		"ui.auth_provider_email",
		"ui.crit_dmg_fmt",
		"ui.countdown_days_fmt",
		"ui.countdown_hours_mins_fmt",
	]
	for k in m27_keys:
		var entry: Dictionary = SpiritContent.UI_TEXT.get(k, {})
		assert_false(str(entry.get("zh-Hans", "")).strip_edges().is_empty(), "UI_TEXT[%s] has zh-Hans" % k)
		assert_false(str(entry.get("en", "")).strip_edges().is_empty(), "UI_TEXT[%s] has en" % k)
