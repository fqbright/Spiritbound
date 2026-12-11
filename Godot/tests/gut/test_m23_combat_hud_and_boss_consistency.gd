extends GutTest

# ==============================================================================
# Milestone #023: Combat & Battle HUD Consistency
# Regression coverage for:
#   1. Chapter 30 Shadow Avatar clone & Chapter 50 Cosmic Ember living-count cap,
#      rolled intent, and _execute_intent() empty-intent crash guard
#   2. Multi-enemy Mirror Shield persistence across living adds
#   3. state.player.weak 0.75x damage reduction parity across _resolve_effects(),
#      preview_card_damage(), is_lethal(), and BattleScreen._predict_damage()
#   4. use_alchemy_pill() and activate_familiar_ultimate() terminal-phase guards
#   5. effective_card_cost() across all 5 cost modifiers and parity with play(),
#      ai_best_play(), _has_playable_card(), HandCard cost badge/can_afford,
#      _big_card_face(), and PassTurnBtn confirm
#   6. effective_enemy_intent_breakdown()/damage() & total_incoming_damage() for
#      stunned, weak, vulnerable, and Phase 3 double-attack + Battle HUD badges
#   7. Enemy row width stability when dead adds + spawned clone/add coexist
#   8. Bilingual _show_enemy_intent_popup() (zh-Hans & en), zero literal "%d",
#      zero raw OS emojis ("🛡", "⚡"), accurate breakdowns, and UI_TEXT coverage
#   9. ironThorns <-> enemy thorns / thornArmor non-recursive retaliation guard
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)

var content: SpiritContent
var _had_save := false
var _saved_text := ""

func before_all() -> void:
	content = SpiritContent.new()
	_had_save = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save:
		_saved_text = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()

func after_all() -> void:
	Engine.time_scale = 1.0
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_saved_text)
	else:
		SpiritSave.reset()

func after_each() -> void:
	Engine.time_scale = 1.0
	await get_tree().process_frame
	await get_tree().process_frame

func _make_encounter(hp: int, dmg: int = 8, mechanics: Dictionary = {}, extra: Dictionary = {}) -> Dictionary:
	var enc: Dictionary = {
		"name": "测试妖灵",
		"name_en": "Test Fiend",
		"art_key": "m_s001",
		"health": hp,
		"damage": dmg,
		"mechanics": mechanics.duplicate(true),
		"chapter": 1,
		"level": 1,
		"tier": 1,
	}
	for k in extra.keys():
		enc[k] = extra[k]
	return enc

func _create_mounted_game(lang_code: String = "zh-Hans") -> SpiritGame:
	var g := SpiritGame.new()
	g.size = VIEWPORT_SIZE
	g.custom_minimum_size = VIEWPORT_SIZE
	add_child(g)
	g.profile = SpiritSave.defaults(g.content)
	g.profile.account = SpiritSave.new_account()
	g.profile.account.name = "灵界行者" if lang_code == "zh-Hans" else "Spirit Walker"
	g.profile.language = lang_code
	g.profile.unlocked = 250
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true, "rest_purify": true}
	g.lang = lang_code
	g.test_day_override = 20000
	g.test_seed_override = 23001
	return g

func _teardown_game(g: SpiritGame) -> void:
	if g != null and is_instance_valid(g):
		g.shutdown_for_exit()
		if g.get_parent() != null:
			g.get_parent().remove_child(g)
		g.free()

func _collect_labels(node: Node, out: Array[Label]) -> void:
	if node == null or not is_instance_valid(node): return
	if node is Label:
		out.append(node as Label)
	for child in node.get_children():
		_collect_labels(child, out)

# ==============================================================================
# 1. Chapter 30 Clone, Chapter 50 Summon, and _execute_intent() Empty-Intent Guard
# ==============================================================================

func test_1_boss_spawns_living_cap_rolled_intent_and_empty_intent_guard() -> void:
	# Chapter 30: dead adds in state.enemies must NOT block Shadow Avatar spawn
	var c30 := SpiritCombat.new(content)
	c30.create(2301, content.encounters[149], content.raw.startingDeck, 60)
	assert_gte(c30.state.enemies.size(), 3, "Ch30 starts with >= 3 enemies")
	for i in range(1, c30.state.enemies.size()):
		c30.state.enemies[i].health = 0
	var pre_n: int = c30.state.enemies.size()
	c30.state.enemies[0].health = int(round(float(c30.state.enemies[0].max_health) * 0.45))
	c30._damage_enemy(0, 1, false)
	assert_eq(c30.state.enemies.size(), pre_n + 1, "Ch30 Shadow Avatar spawns when < 3 living enemies")
	var clone: Dictionary = c30.state.enemies[c30.state.enemies.size() - 1]
	assert_eq(str(clone.get("id", "")), "boss_clone", "Spawned enemy is boss_clone")
	assert_eq(int(clone.get("chapter", 0)), 30, "Clone carries chapter 30")
	assert_false((clone.get("intent", {}) as Dictionary).is_empty(), "Clone has rolled intent immediately")
	c30.state.player.shield = 500
	c30.end_turn()
	assert_eq(str(c30.state.phase), "player", "end_turn succeeds cleanly after Ch30 clone spawn")

	# Chapter 30: when 3 living enemies already exist, clone does NOT spawn
	var c30_full := SpiritCombat.new(content)
	c30_full.create(2302, content.encounters[149], content.raw.startingDeck, 60)
	while c30_full._living_count() < 3:
		c30_full.state.enemies.append(c30_full._enemy("extra", "Extra", "Extra", "m_s001", 20, 5, {}))
	var pre_full: int = c30_full.state.enemies.size()
	c30_full.state.enemies[0].health = int(round(float(c30_full.state.enemies[0].max_health) * 0.45))
	c30_full._damage_enemy(0, 1, false)
	assert_eq(c30_full.state.enemies.size(), pre_full, "Ch30 does not exceed 3 living enemies")

	# Chapter 50: dead adds in state.enemies must NOT block Cosmic Ember summon
	var c50 := SpiritCombat.new(content)
	c50.create(2303, content.encounters[249], content.raw.startingDeck, 60)
	for i in range(1, c50.state.enemies.size()):
		c50.state.enemies[i].health = 0
	var pre_50: int = c50.state.enemies.size()
	c50.state.turn = 4
	c50._apply_boss_player_turn_start()
	assert_eq(c50.state.enemies.size(), pre_50 + 1, "Ch50 Cosmic Ember spawns despite dead adds in array")
	var ember: Dictionary = c50.state.enemies[c50.state.enemies.size() - 1]
	assert_eq(str(ember.get("id", "")), "boss_add", "Spawned add is boss_add")
	assert_false((ember.get("intent", {}) as Dictionary).is_empty(), "Cosmic Ember has rolled intent immediately")

	# _execute_intent() crash guard on empty and malformed intent dicts
	var guard_c := SpiritCombat.new(content)
	guard_c.create(2304, _make_encounter(50, 7), ["strike", "ward"], 60)
	guard_c.state.player.shield = 0
	guard_c.state.enemies[0].intent = {}
	guard_c._execute_intent(0)
	assert_eq(int(guard_c.state.player.health), 53, "Empty intent falls back safely to enemy.damage (7)")
	guard_c.state.enemies[0].intent = {"kind": "defend"}
	guard_c._execute_intent(0)
	guard_c.state.enemies[0].intent = {"kind": "empower"}
	guard_c._execute_intent(0)
	guard_c.state.enemies[0].intent = {"kind": "curse"}
	guard_c._execute_intent(0)
	assert_eq(str(guard_c.state.phase), "player", "Malformed non-attack intents missing amount never crash")

# ==============================================================================
# 2. Multi-Enemy Mirror Shield Persistence
# ==============================================================================

func test_2_multi_enemy_mirror_shield_not_overwritten_by_living_adds() -> void:
	for stage_idx in [44, 94, 144, 194, 244, 249]:
		var c := SpiritCombat.new(content)
		c.create(2310 + stage_idx, content.encounters[stage_idx], content.raw.startingDeck, 60)
		assert_gte(c.state.enemies.size(), 2, "Stage %d has living add(s)" % stage_idx)
		c.state.enemies[0]["phase"] = 2
		c._apply_boss_player_turn_start()
		assert_true(bool(c.state.get("mirror_shield_active", false)),
			"Stage %d Mirror Shield stays active despite living adds" % stage_idx)
	# And when boss is Phase 1 (or dead), standalone _apply_boss_player_turn_start resets it to false
	var c_reset := SpiritCombat.new(content)
	c_reset.create(2399, content.encounters[249], content.raw.startingDeck, 60)
	c_reset.state.mirror_shield_active = true
	c_reset.state.enemies[0]["phase"] = 1
	c_reset._apply_boss_player_turn_start()
	assert_false(bool(c_reset.state.get("mirror_shield_active", false)),
		"Mirror Shield resets cleanly to false when no living Phase 2 mirror-shield boss exists")

# ==============================================================================
# 3. state.player.weak 0.75x Outgoing Damage Parity
# ==============================================================================

func test_3_player_weak_damage_reduction_and_preview_parity() -> void:
	var g := _create_mounted_game("en")
	var c := SpiritCombat.new(content)
	c.create(2320, _make_encounter(100, 5), ["strike", "strike", "ward", "ward", "strike"], 60)
	c.state.hand = [{"uid": 1, "card_id": "strike"}]
	c.state.energy = 3
	c.state.player.weak = 2
	g.combat = c

	var strike_card: Dictionary = content.card("strike")
	var expected_weak_dmg: int = maxi(1, int(round(6.0 * 0.75))) # 5
	var preview_dmg: int = c.preview_card_damage(0, 0)
	var pred: Dictionary = g._predict_damage(strike_card, 0)
	assert_eq(preview_dmg, expected_weak_dmg, "preview_card_damage applies 0.75x when player is Weak")
	assert_eq(int(pred.damage), expected_weak_dmg, "BattleScreen _predict_damage matches preview_card_damage under Weak")

	# is_lethal must respect player.weak (enemy at 6 HP is NOT lethal when weak strike deals 5)
	c.state.enemies[0].health = 6
	assert_false(c.is_lethal(0, 0), "is_lethal returns false at 6 HP when Weak strike deals 5")
	assert_false(bool(g._predict_damage(strike_card, 0).lethal), "_predict_damage.lethal returns false at 6 HP under Weak")
	c.state.enemies[0].health = expected_weak_dmg
	assert_true(c.is_lethal(0, 0), "is_lethal returns true at 5 HP when Weak strike deals 5")

	# Actual play() deals exact same reduced damage
	c.state.enemies[0].health = 100
	var played: bool = c.play(0, 0)
	assert_true(played, "Weak strike plays cleanly")
	assert_eq(100 - int(c.state.enemies[0].health), expected_weak_dmg,
		"_resolve_effects deals exact 0.75x Weak damage matching preview")

	# Minimum floor of 1 damage under Weak
	c.state.hand = [{"uid": 2, "card_id": "strike"}]
	c.state.enemies[0].health = 100
	c.state.player.weak = 2
	c.state.runes["strike"] = "echo"
	var echo_preview: int = c.preview_card_damage(0, 0)
	var echo_pred: Dictionary = g._predict_damage(strike_card, 0)
	assert_eq(echo_preview, int(echo_pred.damage), "Echo + Weak preview matches _predict_damage")
	c.play(0, 0)
	assert_eq(100 - int(c.state.enemies[0].health), echo_preview, "Echo + Weak actual play matches preview")

	_teardown_game(g)

# ==============================================================================
# 4. Terminal-Phase Guards on use_alchemy_pill() and activate_familiar_ultimate()
# ==============================================================================

func test_4_terminal_phase_guards_on_pill_and_familiar_ultimate() -> void:
	for terminal_phase in ["won", "lost"]:
		var c := SpiritCombat.new(content)
		c.create(2330, _make_encounter(40, 5), ["strike", "ward"], 30)
		c.state.phase = terminal_phase
		c.state.familiar_qi = 100
		var hp_before: int = int(c.state.player.health)
		var sh_before: int = int(c.state.player.shield)
		var en_before: int = int(c.state.energy)

		assert_false(c.use_alchemy_pill("qi_pill"),
			"use_alchemy_pill rejected when phase == '%s'" % terminal_phase)
		assert_false(bool(c.state.get("pill_used_this_combat", false)),
			"pill_used_this_combat untouched in '%s'" % terminal_phase)
		assert_eq(int(c.state.energy), en_before, "energy untouched in '%s'" % terminal_phase)
		assert_eq(int(c.state.player.health), hp_before, "health untouched in '%s'" % terminal_phase)

		var ult_res: Dictionary = c.activate_familiar_ultimate()
		assert_false(bool(ult_res.get("ok", true)),
			"activate_familiar_ultimate rejected when phase == '%s'" % terminal_phase)
		assert_eq(str(ult_res.get("reason", "")), "combat_ended",
			"activate_familiar_ultimate reports combat_ended in '%s'" % terminal_phase)
		assert_eq(int(c.state.familiar_qi), 100, "familiar_qi untouched in '%s'" % terminal_phase)
		assert_eq(int(c.state.player.shield), sh_before, "shield untouched in '%s'" % terminal_phase)

# ==============================================================================
# 5. effective_card_cost() Parity Across All 5 Modifiers & UI Consumers
# ==============================================================================

func test_5_effective_card_cost_modifiers_ai_and_battle_hud_parity() -> void:
	var g := _create_mounted_game("en")
	var storm_card: Dictionary = content.card("stormArc") # base cost 2
	var strike_card: Dictionary = content.card("strike")  # base cost 1
	assert_eq(int(storm_card.cost), 2, "stormArc base cost is 2")
	assert_eq(int(strike_card.cost), 1, "strike base cost is 1")

	# 1. adamantine_body (+1)
	var c := SpiritCombat.new(content)
	c.create(2340, _make_encounter(80, 5), ["strike", "stormArc"], 60, {}, [], {}, {"pagoda_soul_pacts": ["adamantine_body"]})
	assert_eq(c.effective_card_cost(strike_card), 2, "adamantine_body raises 1-cost to 2")
	assert_eq(c.effective_card_cost(storm_card), 3, "adamantine_body raises 2-cost to 3")
	c.state.hand = [{"uid": 1, "card_id": "strike"}]
	c.state.energy = 1
	g.combat = c
	assert_false(g._battle_screen._has_playable_card(), "_has_playable_card false when adamantine_body raises cost > energy")
	assert_eq(int(c.ai_best_play().hand_index), -1, "ai_best_play skips card unaffordable under adamantine_body")

	# 2. next_card_cost_discount (-1)
	c.state.pagoda_soul_pacts = []
	c.state.next_card_cost_discount = 1
	assert_eq(c.effective_card_cost(storm_card), 1, "next_card_cost_discount reduces 2-cost to 1")
	c.state.hand = [{"uid": 2, "card_id": "stormArc"}]
	c.state.energy = 1
	assert_true(g._battle_screen._has_playable_card(), "_has_playable_card true with discount")
	assert_eq(int(c.ai_best_play().hand_index), 0, "ai_best_play sees discounted stormArc as playable at 1 energy")

	# 3. flow branch (-1)
	c.state.next_card_cost_discount = 0
	c.state.card_branches["stormArc"] = "flow"
	assert_eq(c.effective_card_cost(storm_card), 1, "flow branch reduces 2-cost to 1")

	# 4. affix_swift (0 on Turn 1, normal on Turn 2)
	c.state.card_branches.clear()
	c.state.card_affixes["stormArc"] = "affix_swift"
	c.state.turn = 1
	assert_eq(c.effective_card_cost(storm_card), 0, "affix_swift reduces cost to 0 on Turn 1")
	c.state.energy = 0
	assert_true(g._battle_screen._has_playable_card(), "_has_playable_card true for affix_swift at 0 energy on T1")
	assert_eq(int(c.ai_best_play().hand_index), 0, "ai_best_play plays affix_swift card at 0 energy on T1")
	c.state.turn = 2
	assert_eq(c.effective_card_cost(storm_card), 2, "affix_swift returns to base cost on Turn 2")

	# 5. hex_qian (-1 on Turn 1 when ready, restored to normal when consumed)
	c.state.card_affixes.clear()
	c.state.turn = 1
	c.state.active_hexagram = "hex_qian"
	c.state.hex_qian_ready = true
	assert_eq(c.effective_card_cost(storm_card), 1, "hex_qian reduces 2-cost to 1 on Turn 1 when ready")
	assert_eq(c.effective_card_cost(strike_card), 0, "hex_qian reduces 1-cost to 0 on Turn 1 when ready")

	# Battle HUD: cost badge on HandCard & _big_card_face reflects effective cost (1, not 2) & can_afford
	c.state.hand = [{"uid": 3, "card_id": "stormArc"}]
	c.state.energy = 1
	g.show_battle()
	await get_tree().process_frame
	var hand_cards: Array = g.hand_zone.get_children().filter(func(n): return n is HandCard)
	assert_eq(hand_cards.size(), 1, "1 HandCard rendered")
	var tile: HandCard = hand_cards[0] as HandCard
	var badge: Control = tile.get_node_or_null("CardCostBadge") as Control
	assert_not_null(badge, "HandCard has CardCostBadge")
	var badge_lbls: Array[Label] = []
	_collect_labels(badge, badge_lbls)
	assert_eq(badge_lbls[0].text, "1", "HandCard cost badge displays effective cost 1 (not raw 2)")
	assert_almost_eq(tile.modulate.r, 1.0, 0.01, "Affordable discounted HandCard RGB is not dimmed (r)")
	assert_almost_eq(tile.modulate.g, 1.0, 0.01, "Affordable discounted HandCard RGB is not dimmed (g)")
	assert_almost_eq(tile.modulate.b, 1.0, 0.01, "Affordable discounted HandCard RGB is not dimmed (b)")

	var big_face: Panel = g._big_card_face(storm_card, "")
	var big_badge: Control = big_face.get_node_or_null("CardCostBadge") as Control
	var big_lbls: Array[Label] = []
	_collect_labels(big_badge, big_lbls)
	assert_eq(big_lbls[0].text, "1", "_big_card_face displays effective cost 1")
	big_face.free()

	# PassTurnBtn confirm: triggers on discounted 0-cost card when unspent energy > 0,
	# and does NOT trigger when adamantine_body makes hand unaffordable
	c.state.hand = [{"uid": 4, "card_id": "strike"}] # eff_cost 0 under hex_qian
	c.state.energy = 1
	g.show_battle()
	await get_tree().process_frame
	var pass_btn: Button = g.root.find_child("PassTurnBtn", true, false) as Button
	assert_not_null(pass_btn, "PassTurnBtn exists")
	pass_btn.pressed.emit()
	assert_eq(pass_btn.text, g.t("ui.pass_turn_confirm_btn"),
		"PassTurnBtn asks confirmation when discounted 0-cost card is playable with unspent energy")

	# Now play stormArc under hex_qian and confirm consumption restores effective cost to 2
	c.state.hand = [{"uid": 5, "card_id": "stormArc"}]
	c.state.energy = 1
	assert_true(c.play(0, 0), "Discounted stormArc plays at 1 energy")
	assert_eq(int(c.state.energy), 0, "Played discounted stormArc spent exactly 1 energy")
	assert_false(bool(c.state.hex_qian_ready), "hex_qian_ready consumed")
	assert_eq(c.effective_card_cost(storm_card), 2, "After hex_qian consumed, effective_card_cost returns to 2")

	# PassTurnBtn negative check: when adamantine_body raises strike cost (2) above unspent energy (1),
	# pressing PassTurnBtn bypasses the confirmation prompt (does NOT switch to confirm text or toast)
	c.state.pagoda_soul_pacts = ["adamantine_body"]
	c.state.hand = [{"uid": 6, "card_id": "strike"}] # eff_cost 2 > unspent 1
	c.state.energy = 1
	g.show_battle()
	await get_tree().process_frame
	for ov_child in g.overlay.get_children():
		ov_child.free()
	var pass_btn_neg: Button = g.root.find_child("PassTurnBtn", true, false) as Button
	assert_not_null(pass_btn_neg, "PassTurnBtn exists for adamantine_body negative check")
	# Hold g.resolving = true so _pass_turn() doesn't leave a 0.65s coroutine timer past teardown;
	# on_pass_click still evaluates has_playable / confirmation before calling _pass_turn().
	g.resolving = true
	pass_btn_neg.pressed.emit()
	g.resolving = false
	assert_eq(pass_btn_neg.text, g.t("ui.pass_turn"),
		"PassTurnBtn does NOT switch to confirm prompt when adamantine_body makes hand unaffordable")
	var neg_toasts: Array[Label] = []
	_collect_labels(g.overlay, neg_toasts)
	for tl in neg_toasts:
		assert_ne(tl.text, g.t("ui.pass_turn_confirm_toast"),
			"PassTurnBtn emits no confirmation toast when adamantine_body makes hand unaffordable")

	_teardown_game(g)

# ==============================================================================
# 6. effective_enemy_intent_damage(), total_incoming_damage(), and Battle HUD Parity
# ==============================================================================

func test_6_effective_enemy_intent_damage_and_battle_hud_consistency() -> void:
	var g := _create_mounted_game("en")
	var c := SpiritCombat.new(content)
	c.create(2350, content.encounters[249], ["strike", "ward"], 20)
	c.state.enemies = [c.state.enemies[0]]
	var boss: Dictionary = c.state.enemies[0]
	boss.intent = {"kind": "attack", "amount": 12}
	boss.weak = 0
	boss.stun = 0
	boss["phase"] = 3 # Chapter 50 Phase 3 -> double attack
	c.state.player.health = 20
	c.state.player.shield = 0
	c.state.player.vulnerable = 0
	g.combat = c

	# Phase 3 double attack: 12 * 2 = 24 (lethal against 20 HP!)
	var bd_dbl: Dictionary = c.effective_enemy_intent_breakdown(boss)
	assert_eq(int(bd_dbl.per_hit), 12, "Phase 3 per_hit == 12")
	assert_eq(int(bd_dbl.hits), 2, "Phase 3 hits == 2")
	assert_eq(int(bd_dbl.total), 24, "Phase 3 total == 24")
	assert_eq(c.total_incoming_damage(), 24, "total_incoming_damage includes Phase 3 double attack (24)")

	g.show_battle()
	await get_tree().process_frame
	var enemy_box: Control = g.enemy_boxes[0]
	var amt_lbl: Label = enemy_box.find_child("IntentAmountLabel", true, false) as Label
	assert_not_null(amt_lbl, "IntentAmountLabel present")
	assert_eq(amt_lbl.text, "12×2", "Double-attacking boss shows '12×2' in IntentBanner")
	assert_not_null(enemy_box.find_child("LethalTag", true, false), "LethalTag shown for 12×2 = 24 >= 20 HP")
	assert_not_null(enemy_box.find_child("ThreatWarningRing", true, false), "ThreatWarningRing shown for 24 >= 20 HP")
	assert_not_null(g.root.find_child("DangerWarningBadge", true, false), "DangerWarningBadge shown for 24 >= 20 HP")
	var leak_badge: Control = g.root.find_child("PassTurnLeakBadge", true, false) as Control
	assert_not_null(leak_badge, "PassTurnLeakBadge present for lethal double attack")
	assert_not_null(leak_badge.find_child("LethalSkullIcon", true, false), "PassTurnLeakBadge shows LethalSkullIcon")

	# Weak + Vulnerable combo: raw 12 -> weak 9 -> vuln round(9*1.5)=14 -> ×2 = 28
	boss.weak = 1
	c.state.player.vulnerable = 1
	var bd_combo: Dictionary = c.effective_enemy_intent_breakdown(boss)
	assert_true(bool(bd_combo.weak_applied), "weak_applied is true")
	assert_true(bool(bd_combo.vuln_applied), "vuln_applied is true")
	assert_eq(int(bd_combo.per_hit), 14, "weak(12->9) + vuln(9->14) per_hit == 14")
	assert_eq(int(bd_combo.total), 28, "double-hit weak+vuln total == 28")

	# Stunned enemy: effective damage 0, zero false threat/lethal warnings anywhere on HUD
	boss.stun = 1
	assert_eq(c.effective_enemy_intent_damage(boss), 0, "Stunned enemy effective damage is 0")
	assert_eq(c.total_incoming_damage(), 0, "total_incoming_damage is 0 when all attacking enemies are stunned")
	g.show_battle()
	await get_tree().process_frame
	var stunned_box: Control = g.enemy_boxes[0]
	var stunned_amt: Label = stunned_box.find_child("IntentAmountLabel", true, false) as Label
	assert_eq(stunned_amt.text, "0", "Stunned enemy IntentBanner displays '0'")
	assert_null(stunned_box.find_child("LethalTag", true, false), "Stunned enemy has no LethalTag")
	assert_null(stunned_box.find_child("ThreatWarningRing", true, false), "Stunned enemy has no ThreatWarningRing")
	assert_null(g.root.find_child("DangerWarningBadge", true, false), "No DangerWarningBadge when attacker is stunned")
	assert_null(g.root.find_child("PassTurnLeakBadge", true, false), "No PassTurnLeakBadge when attacker is stunned")

	_teardown_game(g)

# ==============================================================================
# 7. Enemy Layout Width Stability With Dead Adds + Spawned Clone
# ==============================================================================

func test_7_enemy_layout_width_uses_living_count_not_total_array_size() -> void:
	var g := _create_mounted_game("zh-Hans")
	var c := SpiritCombat.new(content)
	c.create(2360, content.encounters[149], content.raw.startingDeck, 60)
	# Kill all initial adds, then trigger Phase 2 so 2 living enemies remain while state.enemies.size() >= 4
	for i in range(1, c.state.enemies.size()):
		c.state.enemies[i].health = 0
	c.state.enemies[0].health = int(round(float(c.state.enemies[0].max_health) * 0.45))
	c._damage_enemy(0, 1, false)
	assert_gte(c.state.enemies.size(), 4, "Total enemies array has >= 4 entries (dead + living)")
	assert_eq(c._living_count(), 2, "Exactly 2 living enemies remain (boss + clone)")
	g.combat = c

	g.show_battle()
	await get_tree().process_frame
	assert_eq(g.enemy_boxes.size(), 2, "Exactly 2 living enemy boxes rendered")
	# For 2 living enemies, expected u_width is 140.0 (not shrunk to <= 84.0 by dead entries)
	for box in g.enemy_boxes:
		assert_almost_eq(box.size.x, 140.0, 0.5, "2 living enemies keep full 140px width despite dead entries in state.enemies")
		assert_gte(box.position.x, 0.0, "Enemy box stays within left viewport bound")
		assert_lte(box.position.x + box.size.x, 366.0, "Enemy box stays within 366px enemy_area width")

	_teardown_game(g)

# ==============================================================================
# 8. Bilingual _show_enemy_intent_popup() & Monochrome UI_TEXT Coverage
# ==============================================================================

func test_8_bilingual_enemy_intent_popup_and_ui_text_hygiene() -> void:
	var required_keys := [
		"ui.intent_title_attack", "ui.intent_title_critical", "ui.intent_title_defend",
		"ui.intent_title_empower", "ui.intent_title_curse", "ui.intent_title_attack_defend",
		"ui.intent_calc_dmg", "ui.intent_calc_double_hit", "ui.intent_calc_stunned",
		"ui.intent_calc_weak_mod", "ui.intent_calc_vuln_mod", "ui.intent_calc_shield_absorb",
		"ui.intent_calc_hp_loss", "ui.intent_calc_lethal", "ui.intent_calc_shield_gain",
		"ui.intent_calc_buff", "ui.intent_calc_curse",
	]
	for key in required_keys:
		assert_true(SpiritContent.UI_TEXT.has(key), "UI_TEXT defines '%s'" % key)
		var entry: Dictionary = SpiritContent.UI_TEXT[key]
		for lang_code in ["zh-Hans", "en"]:
			var txt: String = str(entry.get(lang_code, ""))
			assert_false(txt.strip_edges().is_empty(), "[%s] UI_TEXT['%s'] non-empty" % [lang_code, key])
			assert_false("🛡" in txt, "[%s] UI_TEXT['%s'] has no raw shield emoji" % [lang_code, key])
			assert_false("⚡" in txt, "[%s] UI_TEXT['%s'] has no raw lightning emoji" % [lang_code, key])

	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code)
		var c := SpiritCombat.new(content)
		c.create(2370, content.encounters[249], ["strike", "ward"], 20)
		c.state.enemies = [c.state.enemies[0]]
		var boss: Dictionary = c.state.enemies[0]
		boss.name = "测试魔君"
		boss.name_en = "Test Demon Lord"
		boss["phase"] = 3
		boss.weak = 1
		boss.stun = 0
		boss.intent = {"kind": "attack_defend", "amount": 12, "shield": 8}
		c.state.player.vulnerable = 1
		c.state.player.shield = 5
		c.state.player.health = 20
		g.combat = c
		g.show_battle()
		await get_tree().process_frame

		# Case A: Double-hit attack_defend with weak + vulnerable + shield absorb + lethal
		g._battle_screen._show_enemy_intent_popup(boss)
		await get_tree().process_frame
		var popup: Control = g.overlay.get_node_or_null("InfoPopup") as Control
		assert_not_null(popup, "[%s] InfoPopup created" % lang_code)
		var labels: Array[Label] = []
		_collect_labels(popup, labels)
		var joined := ""
		for l in labels: joined += l.text + "\n"
		var expected_name: String = "Test Demon Lord" if lang_code == "en" else "测试魔君"
		assert_true(expected_name in joined, "[%s] Popup shows localized enemy name '%s'" % [lang_code, expected_name])
		assert_true(g.t("ui.intent_title_attack_defend") in joined, "[%s] Popup shows non-format intent title" % lang_code)
		assert_false("%d" in joined, "[%s] Popup contains zero literal '%%d'" % lang_code)
		assert_false("🛡" in joined, "[%s] Popup contains zero raw shield emojis" % lang_code)
		assert_false("⚡" in joined, "[%s] Popup contains zero raw lightning emojis" % lang_code)
		assert_true(g.tf("ui.intent_calc_double_hit", [14, 28]) in joined, "[%s] Popup shows double-hit breakdown (14×2=28)" % lang_code)
		assert_true(g.t("ui.intent_calc_weak_mod") in joined, "[%s] Popup shows weak modifier note" % lang_code)
		assert_true(g.t("ui.intent_calc_vuln_mod") in joined, "[%s] Popup shows vulnerable modifier note" % lang_code)
		assert_true(g.tf("ui.intent_calc_shield_gain", 8) in joined, "[%s] Popup shows attack_defend shield gain" % lang_code)
		assert_true(g.t("ui.intent_calc_lethal") in joined, "[%s] Popup shows lethal warning for 28-5=23 >= 20 HP" % lang_code)

		# Case B: Stunned enemy popup shows stunned line and NO lethal warning
		boss.stun = 1
		g._battle_screen._show_enemy_intent_popup(boss)
		await get_tree().process_frame
		var stunned_popup: Control = g.overlay.get_node_or_null("InfoPopup") as Control
		var stunned_lbls: Array[Label] = []
		_collect_labels(stunned_popup, stunned_lbls)
		var stunned_txt := ""
		for l in stunned_lbls: stunned_txt += l.text + "\n"
		assert_true(g.t("ui.intent_calc_stunned") in stunned_txt, "[%s] Stunned popup shows stunned note" % lang_code)
		assert_false(g.t("ui.intent_calc_lethal") in stunned_txt, "[%s] Stunned popup does NOT show false lethal warning" % lang_code)

		_teardown_game(g)

# ==============================================================================
# 9. ironThorns <-> Enemy Thorns / thornArmor Non-Recursive Retaliation Guard
# ==============================================================================

func test_9_iron_thorns_and_enemy_thorns_do_not_ping_pong() -> void:
	# Stage 70 (Ch 15-1) has thorns: 3; player has ironThorns relic + thornArmor
	var c := SpiritCombat.new(content)
	c.create(2380, _make_encounter(80, 7, {"thorns": 3}), ["strike", "ward"], 60, {}, ["thornArmor"], {}, {}, ["ironThorns"])
	c.state.enemies[0].intent = {"kind": "attack", "amount": 7}
	c.state.player.shield = 0
	c.state.hand = [{"uid": 1, "card_id": "strike"}]
	c.state.energy = 2

	# Player attacks thorns enemy: takes 3 thorns damage once; ironThorns must NOT retaliate back into an infinite loop
	assert_true(c.play(0, 0), "Strike plays cleanly against thorns enemy")
	assert_eq(int(c.state.player.health), 57, "Player takes exactly 3 thorns damage once (60 -> 57), no ping-pong")
	assert_eq(int(c.state.enemies[0].health), 74, "Enemy takes exactly 6 strike damage (80 -> 74), no ironThorns ping-pong")

	# Enemy attacks player: player takes 7, ironThorns reflects 3 and thornArmor reflects 2; enemy thorns must NOT bounce back
	c._execute_intent(0)
	assert_eq(int(c.state.player.health), 50, "Player takes exactly 7 attack damage (57 -> 50), no thorns bounce-back")
	assert_eq(int(c.state.enemies[0].health), 69, "Enemy takes 3 (ironThorns) + 2 (thornArmor) = 5 reflection (74 -> 69)")
