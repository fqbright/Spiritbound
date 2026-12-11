extends GutTest

# ==============================================================================
# Milestone #022: Combat Engine Integrity (Godot/scripts/combat.gd)
# Regression coverage for all 11 verified combat engine audit findings:
#   P1-1: Terminal-phase invariants & post-lethal guards
#   P1-2: Player weak/vulnerable turn decay
#   P1-3 & P2-3: Centralized burn immunity, Blazing Brazier stacking & self-status guard
#   P1-4: DoT isolation from attack-only defenses (Hex Zhen, dodge, thorns)
#   P1-5: Non-accumulating multi-target cleave multipliers
#   P1-6: Deferred cost discount & Hex Qian consumption + undo restoration
#   P1-7: Inscription crit on first normal attack
#   P1-8: Idempotent claim_epiphany() with phase/eligibility/boon validation
#   P2-1: Obsidian Idol shatter clamping & damage stat integrity
#   P2-2: Phase-3 double-attacker shield preservation & phase snapshot
# ==============================================================================

var content: SpiritContent

func before_all() -> void:
	content = SpiritContent.new()

func _make_encounter(hp: int, dmg: int = 5, mechanics: Dictionary = {}, extra: Dictionary = {}) -> Dictionary:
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

func _new_combat(
	seed_val: int,
	enc: Dictionary,
	deck: Array = ["strike", "strike", "strike", "ward", "ward"],
	player_hp: int = 60,
	upgrades: Dictionary = {},
	equipment: Array = [],
	runes: Dictionary = {},
	modifier: Dictionary = {},
	relics: Array = [],
	hero_bonuses: Dictionary = {},
	equipment_tiers: Dictionary = {},
	equipment_inscriptions: Dictionary = {}
) -> SpiritCombat:
	var c := SpiritCombat.new(content)
	c.create(seed_val, enc, deck, player_hp, upgrades, equipment, runes, modifier, relics, hero_bonuses, equipment_tiers, equipment_inscriptions, {})
	return c

# ==============================================================================
# P1-1: Terminal-Phase Invariants & Post-Lethal Guards
# ==============================================================================

func test_p1_1_tribulation_lethal_defeat_does_not_overwrite_with_win() -> void:
	var c := _new_combat(101, _make_encounter(10, 0), ["strike", "ward"], 10, {}, [], {}, {"is_tribulation": true})
	c.state.turn = 2
	c.state.enemies[0].stun = 1
	c.state.enemies[0].health = 10
	c.state.player.health = 10
	c.state.player.shield = 0
	var events: Array[String] = []
	c.event.connect(func(kind: String, _payload: Dictionary) -> void: events.append(kind))

	c.end_turn()

	assert_eq(str(c.state.phase), "lost", "Lethal tribulation must remain 'lost', never overwritten to 'won'")
	assert_eq(int(c.state.enemies[0].health), 10, "Dead player must not trigger enemy tribulation lightning")
	assert_false(events.has("tribulation_lightning"), "tribulation_lightning must not emit after lethal player strike")
	assert_false(events.has("turn"), "turn event must not emit after defeat")

func test_p1_1_lethal_thorns_on_killing_blow_keeps_lost_and_skips_kill_heal() -> void:
	var c := _new_combat(
		102,
		_make_encounter(5, 0, {"thorns": 5}),
		["strike", "strike", "ward"],
		2,
		{},
		["soulPendant", "stormBow"],
		{},
		{"boons": ["boon_blood_lust"]},
		["bloodJade"]
	)
	c.state.player.health = 2
	c.state.player.shield = 0
	c.state.hand = [{"uid": 1, "card_id": "strike"}]
	c.state.energy = 3

	var ok: bool = c.play(0, 0)
	assert_true(ok, "Play returns true when card resolves into lethal thorns")
	assert_eq(str(c.state.phase), "lost", "Lethal thorns on killing blow must end in 'lost', not 'won'")
	assert_eq(int(c.state.player.health), 0, "Dead player must not receive posthumous kill-healing")

func test_p1_1_lethal_damage_player_skips_qi_dragonscale_and_ironthorns() -> void:
	var c := _new_combat(
		103,
		_make_encounter(2, 10),
		["strike", "strike", "ward", "ward", "ward", "strike"],
		5,
		{},
		[],
		{},
		{},
		["dragonScale", "ironThorns"]
	)
	c.state.player.health = 5
	c.state.player.shield = 0
	c.state.qi_gauge = 0
	c.state.enemies[0].health = 2
	c.state.enemies[0].intent = {"kind": "attack", "amount": 10}
	var hand_before: int = c.state.hand.size()
	var events: Array[String] = []
	c.event.connect(func(kind: String, _payload: Dictionary) -> void: events.append(kind))

	c.end_turn()

	assert_eq(str(c.state.phase), "lost", "Lethal enemy attack must keep phase 'lost' and not trigger ironThorns win")
	assert_eq(int(c.state.qi_gauge), 0, "Lethal hit must not grant posthumous Qi")
	assert_eq(int(c.state.enemies[0].health), 2, "ironThorns must not retaliate after player dies")
	assert_eq(c.state.hand.size(), hand_before, "dragonScale must not draw after player dies")
	assert_true(events.has("player_hit"), "player_hit event still emits on lethal hit")

func test_p1_1_lethal_thorns_and_revive_pierce_halt_play_followups() -> void:
	# Part A: Lethal thorns on primary hit halts chain rune, shadow_clone, and secondary card effects
	var enc := _make_encounter(50, 0, {"thorns": 5}, {"adds": 1})
	var c := _new_combat(104, enc, ["emberClaw", "strike"], 3, {}, [], {"emberClaw": "chain"})
	c.state.player.health = 3
	c.state.player.shield = 0
	c.state.enemies[0].health = 50
	c.state.enemies[0].burn = 0
	c.state.enemies[1].health = 30
	c.state.shadow_clone_active = true
	c.state.spirit_surge_active = true
	c.state.hand = [{"uid": 1, "card_id": "emberClaw"}]
	c.state.energy = 3

	c.play(0, 0)

	assert_eq(str(c.state.phase), "lost", "Player died to thorns on first effect of emberClaw")
	assert_eq(int(c.state.enemies[0].burn), 0, "Secondary burn status effect of emberClaw must not execute after lethal thorns")
	assert_eq(int(c.state.enemies[1].health), 30, "Chain rune must not hit second enemy after lethal thorns")
	assert_true(bool(c.state.shadow_clone_active), "shadow_clone must not proc after lethal thorns")

	# Part B: Ch.30 Undying revive pierce kills player and halts shadow_clone / spirit_surge
	var c30 := _new_combat(105, _make_encounter(5, 0, {"revive_hp_pct": 0.3, "revive_attack_pierce": 15}), ["strike", "ward"], 10)
	c30.state.player.health = 10
	c30.state.player.shield = 50
	c30.state.shadow_clone_active = true
	c30.state.spirit_surge_active = true
	c30.state.hand = [{"uid": 2, "card_id": "strike"}]
	c30.state.energy = 3
	var hand_draw_before: int = c30.state.draw.size()

	c30.play(0, 0)

	assert_eq(str(c30.state.phase), "lost", "Undying revive pierce kills player through shield")
	assert_true(bool(c30.state.shadow_clone_active), "shadow_clone must not execute after lethal revive pierce")
	assert_eq(c30.state.draw.size(), hand_draw_before, "spirit_surge must not draw after lethal revive pierce")

func test_p1_1_ch50_lethal_phase2_drain_halts_boss_heal_and_curse() -> void:
	var enc := _make_encounter(100, 10, {}, {"chapter": 50, "is_great_boss": true, "is_boss": true})
	var c := _new_combat(106, enc, ["strike", "ward"], 4)
	c.state.player.health = 4
	c.state.player.shield = 0
	c.state.enemies[0].health = 55
	c.state.enemies[0].shield = 0
	c.state.draw = [{"uid": 10, "card_id": "strike"}]
	var events: Array[String] = []
	c.event.connect(func(kind: String, _payload: Dictionary) -> void: events.append(kind))

	c._damage_enemy(0, 10, true)

	assert_eq(str(c.state.phase), "lost", "Lethal Ch.50 phase-2 drain sets phase to 'lost'")
	assert_eq(int(c.state.enemies[0].health), 45, "Boss must not heal off a lethal phase-2 drain")
	assert_eq(c.state.draw.size(), 1, "void_curse must not be injected into draw pile after lethal drain")
	assert_false(events.has("boss_phase"), "boss_phase event must not emit after lethal drain")

func test_p1_1_end_turn_lethal_void_curse_draw_normal_and_windchime() -> void:
	# Part A: Normal _draw(turn_draw) draws lethal void_curse -> halts reverb_queue, cursedTome, turn event
	var c := _new_combat(107, _make_encounter(40, 0), ["strike", "ward"], 60, {}, [], {}, {}, ["cursedTome"])
	assert_eq(str(c.state.phase), "player", "Setup starts in player phase")
	c.state.player.health = 2
	c.state.player.shield = 0
	c.state.enemies[0].stun = 1
	c.state.hand = []
	c.state.draw = [{"uid": 99, "card_id": "void_curse"}]
	c.state.discard = []
	c.state.reverb_queue = [{"card_id": "strike", "bonus": 0}]
	var events: Array[String] = []
	c.event.connect(func(kind: String, _payload: Dictionary) -> void: events.append(kind))

	c.end_turn()

	assert_eq(str(c.state.phase), "lost", "Lethal void_curse during turn draw sets phase to 'lost'")
	assert_eq(int(c.state.enemies[0].health), 40, "reverb_queue must not fire after lethal void_curse draw")
	assert_false(events.has("turn"), "turn event must not emit after lethal void_curse draw")

	# Part B: windChime reshuffle draws lethal void_curse -> halts res_fox_wind and normal _draw_one()
	var cw := _new_combat(108, _make_encounter(40, 0), ["strike"], 2, {}, [], {}, {}, ["foxCharm", "windChime"])
	cw.state.player.health = 2
	cw.state.player.shield = 0
	cw.state.enemies[0].stun = 1
	cw.state.hand = []
	cw.state.draw = []
	cw.state.discard = [{"uid": 88, "card_id": "void_curse"}]
	var cw_events: Array[String] = []
	cw.event.connect(func(kind: String, _payload: Dictionary) -> void: cw_events.append(kind))

	cw.end_turn()

	assert_eq(str(cw.state.phase), "lost", "Lethal void_curse drawn via windChime reshuffle ends in 'lost'")
	assert_false(cw_events.has("turn"), "turn event must not emit after lethal windChime void_curse")

	# Part C: windChime reshuffle with single non-curse card in discard does not crash on pop_back
	var cw_safe := _new_combat(109, _make_encounter(40, 0), ["strike"], 60, {}, [], {}, {}, ["windChime"])
	cw_safe.state.hand = []
	cw_safe.state.draw = []
	cw_safe.state.discard = [{"uid": 77, "card_id": "strike"}]
	cw_safe._draw(2)
	assert_eq(cw_safe.state.hand.size(), 1, "Single-card discard with windChime draws safely without null pop_back")
	assert_eq(str(cw_safe.state.phase), "player", "Player remains alive")

func test_p1_1_end_turn_wins_not_flipped_to_lost_by_cursed_tome() -> void:
	# Part A: venomFlask kill in end_turn() must exit cleanly before cursedTome / draw / heal
	var cv := _new_combat(110, _make_encounter(5, 0), ["strike"], 60, {}, [], {}, {}, ["venomFlask", "cursedTome"])
	assert_eq(str(cv.state.phase), "player", "Setup starts in player phase")
	cv.state.player.health = 1
	cv.state.player.shield = 0
	cv.state.enemies[0].stun = 1
	cv.state.enemies[0].health = 5
	cv.state.enemies[0].poison = 4
	cv.state.draw = [{"uid": 99, "card_id": "void_curse"}]
	var cv_events: Array[String] = []
	cv.event.connect(func(kind: String, _payload: Dictionary) -> void: cv_events.append(kind))

	cv.end_turn()

	assert_eq(str(cv.state.phase), "won", "venomFlask kill must stay 'won', not flipped to 'lost' by cursedTome/void_curse")
	assert_eq(int(cv.state.player.health), 1, "cursedTome and void_curse must not hit player after venomFlask win")
	assert_false(cv_events.has("turn"), "turn event must not emit after venomFlask win")

	# Part B: Tribulation lightning kill in end_turn() must exit before cursedTome
	var ct := _new_combat(111, _make_encounter(20, 0), ["strike"], 60, {}, [], {}, {"is_tribulation": true}, ["cursedTome"])
	assert_eq(str(ct.state.phase), "player", "Setup starts in player phase")
	ct.state.turn = 2
	ct.state.player.health = 16
	ct.state.player.shield = 0
	ct.state.enemies[0].stun = 1
	ct.state.enemies[0].health = 20
	ct.state.draw = [{"uid": 99, "card_id": "void_curse"}]

	ct.end_turn()

	assert_eq(str(ct.state.phase), "won", "Tribulation win must stay 'won' and skip cursedTome")
	assert_eq(int(ct.state.player.health), 1, "Player survives tribulation at 1 HP without cursedTome killing them")

	# Part C: reverb_queue kill in end_turn() must exit before cursedTome
	var cr := _new_combat(112, _make_encounter(4, 0), ["strike"], 60, {}, [], {}, {}, ["cursedTome"])
	assert_eq(str(cr.state.phase), "player", "Setup starts in player phase")
	cr.state.player.health = 1
	cr.state.player.shield = 0
	cr.state.enemies[0].stun = 1
	cr.state.enemies[0].health = 4
	cr.state.draw = [{"uid": 55, "card_id": "strike"}, {"uid": 56, "card_id": "strike"}, {"uid": 57, "card_id": "strike"}]
	cr.state.reverb_queue = [{"card_id": "strike", "bonus": 0}]

	cr.end_turn()

	assert_eq(str(cr.state.phase), "won", "Reverb win must stay 'won', never flipped to 'lost' by cursedTome")
	assert_eq(int(cr.state.player.health), 1, "cursedTome must not hit player after reverb_queue win")
	assert_true(cr.state.reverb_queue.is_empty(), "reverb_queue cleared on execution")

func test_p1_1_kill_draw_void_curse_stormbow_and_nether_pact() -> void:
	# Part A: stormBow draws lethal void_curse on kill -> must remain 'lost' (no sb_shield, no boon_blood_lust, no 'won')
	var cs := _new_combat(113, _make_encounter(4, 0), ["strike"], 60, {}, ["stormBow"], {}, {"boons": ["boon_blood_lust"]}, [], {}, {"stormBow": 2})
	assert_eq(str(cs.state.phase), "player", "Setup starts in player phase")
	cs.state.player.health = 2
	cs.state.player.shield = 0
	cs.state.hand = [{"uid": 1, "card_id": "strike"}]
	cs.state.draw = [{"uid": 99, "card_id": "void_curse"}]
	cs.state.energy = 3

	assert_true(cs.play(0, 0), "Killing blow with stormBow resolves")
	assert_eq(str(cs.state.phase), "lost", "stormBow lethal void_curse draw on kill must stay 'lost', not 'won'")
	assert_eq(int(cs.state.player.shield), 0, "stormBow shield must not apply after lethal draw")
	assert_eq(int(cs.state.player.health), 0, "boon_blood_lust must not heal after lethal stormBow draw")

	# Part B: res_nether_pact draws lethal void_curse on kill -> must remain 'lost'
	var cn := _new_combat(114, _make_encounter(4, 0), ["strike"], 60, {}, [], {}, {"boons": ["boon_blood_lust"]}, ["cursedTome", "bloodJade"])
	assert_eq(str(cn.state.phase), "player", "Setup starts in player phase")
	cn.state.player.max_health = 2
	cn.state.player.health = 2
	cn.state.player.shield = 0
	cn.state.hand = [{"uid": 1, "card_id": "strike"}]
	cn.state.draw = [{"uid": 99, "card_id": "void_curse"}]
	cn.state.energy = 3

	assert_true(cn.play(0, 0), "Killing blow with res_nether_pact resolves")
	assert_eq(str(cn.state.phase), "lost", "res_nether_pact lethal void_curse draw on kill must stay 'lost', not 'won'")
	assert_eq(int(cn.state.player.health), 0, "boon_blood_lust must not heal after lethal res_nether_pact draw")

func test_p1_1_cast_ultimate_terminal_guards() -> void:
	# shadow_stalker winning on 32-dmg hit skips _draw(2) so void_curse cannot flip win to loss
	var cs := _new_combat(115, _make_encounter(10, 0), ["strike"], 2, {}, [], {}, {}, [], {"hero_class": "shadow_stalker"})
	cs.state.player.health = 2
	cs.state.player.shield = 0
	cs.state.qi_gauge = 100
	cs.state.draw = [{"uid": 98, "card_id": "void_curse"}, {"uid": 99, "card_id": "void_curse"}]
	var hand_before: int = cs.state.hand.size()

	assert_true(cs.cast_ultimate(0), "shadow_stalker ultimate casts cleanly")
	assert_eq(str(cs.state.phase), "won", "shadow_stalker winning ultimate remains 'won'")
	assert_eq(int(cs.state.player.health), 2, "shadow_stalker must not draw void_curse after winning")
	assert_eq(cs.state.hand.size(), hand_before, "No cards drawn after shadow_stalker wins combat")

	# fox_spirit & miasma_witch halt AOE loop immediately on lethal thorns from enemy 0
	for hero_id in ["fox_spirit", "miasma_witch"]:
		var enc := _make_encounter(100, 0, {"thorns": 10}, {"adds": 1})
		var cu := _new_combat(116, enc, ["strike"], 5, {}, [], {}, {}, [], {"hero_class": hero_id})
		cu.state.player.health = 5
		cu.state.player.shield = 0
		cu.state.enemies[0].health = 100
		cu.state.enemies[1].health = 100
		cu.state.qi_gauge = 100

		assert_true(cu.cast_ultimate(0), "%s ultimate casts" % hero_id)
		assert_eq(str(cu.state.phase), "lost", "%s dies to enemy 0 thorns" % hero_id)
		assert_eq(int(cu.state.enemies[1].health), 100, "%s AOE loop halts before hitting enemy 1" % hero_id)

# ==============================================================================
# P1-2: Player Weak and Vulnerable Turn Decay
# ==============================================================================

func test_p1_2_player_weak_and_vulnerable_decay_timing() -> void:
	var c := _new_combat(201, _make_encounter(100, 4), ["strike", "ward", "strike", "ward", "strike"], 60, {}, [], {}, {"inflict_debuffs": true})
	assert_true(c.state.player.has("weak"), "state.player initializes weak key")
	assert_true(c.state.player.has("vulnerable"), "state.player initializes vulnerable key")
	assert_eq(int(c.state.player.weak), 0, "Initial player weak is 0")
	assert_eq(int(c.state.player.vulnerable), 0, "Initial player vulnerable is 0")

	# 1. Enemy-applied Weak and Vulnerable both survive into the player's upcoming turn;
	#    Vulnerable amplifies the next enemy attack (+50%) BEFORE decaying to 0.
	var saw_enemy_weak := false
	var saw_enemy_vuln := false
	for attempt in range(80):
		c.state.player.health = 60
		c.state.player.shield = 0
		c.state.player.weak = 0
		c.state.player.vulnerable = 0
		c.state.enemies[0].intent = {"kind": "attack", "amount": 4}
		c.end_turn()
		if int(c.state.player.weak) > 0:
			saw_enemy_weak = true
		if int(c.state.player.vulnerable) > 0:
			saw_enemy_vuln = true
		if saw_enemy_weak and saw_enemy_vuln:
			break
	assert_true(saw_enemy_weak, "Enemy attack with inflict_debuffs applied Weak that survived into player's upcoming turn")
	assert_true(saw_enemy_vuln, "Enemy attack with inflict_debuffs applied Vulnerable that survived into player's upcoming turn")

	# Verify enemy-applied Vulnerable survives into next turn, amplifies the next enemy attack (10 -> 15),
	# and then decays 1 -> 0 after that enemy action phase so the following attack deals normal 10.
	c.state.modifier["inflict_debuffs"] = true
	var got_vuln := false
	for attempt in range(80):
		c.state.player.health = 60
		c.state.player.shield = 0
		c.state.player.weak = 0
		c.state.player.vulnerable = 0
		c.state.enemies[0].intent = {"kind": "attack", "amount": 4}
		c.end_turn()
		if int(c.state.player.vulnerable) == 1:
			got_vuln = true
			break
	assert_true(got_vuln, "Enemy attack inflicted 1 stack of Vulnerable that persisted into next player turn")

	c.state.modifier["inflict_debuffs"] = false
	c.state.player.health = 60
	c.state.player.shield = 0
	c.state.enemies[0].intent = {"kind": "attack", "amount": 10}
	c.end_turn()
	assert_eq(int(c.state.player.health), 45, "Enemy-applied Vulnerable (+50%) amplifies next enemy attack from 10 to 15 before decaying")
	assert_eq(int(c.state.player.vulnerable), 0, "1-stack player Vulnerable decays to 0 after enemy action phase")

	c.state.player.health = 60
	c.state.player.shield = 0
	c.state.enemies[0].intent = {"kind": "attack", "amount": 10}
	c.end_turn()
	assert_eq(int(c.state.player.health), 50, "After Vulnerable decays to 0, next enemy attack deals normal 10 damage")

	# 2. Ch.30/Ch.40 2-stack debuffs: 2-stack Vulnerable amplifies TWO full enemy turns (2 -> 1 -> 0),
	#    and 2-stack Weak decays 2 -> 1 -> 0 across two turns.
	c.state.player.weak = 2
	c.state.player.vulnerable = 2
	c.state.player.health = 60
	c.state.player.shield = 0
	c.state.enemies[0].intent = {"kind": "attack", "amount": 10}
	c.end_turn()
	assert_eq(int(c.state.player.health), 45, "2-stack Vulnerable amplifies Turn 1 enemy attack (10 -> 15)")
	assert_eq(int(c.state.player.weak), 1, "2-stack weak decays to 1 after first turn")
	assert_eq(int(c.state.player.vulnerable), 1, "2-stack vulnerable decays to 1 after first enemy phase")

	c.state.player.health = 60
	c.state.player.shield = 0
	c.state.enemies[0].intent = {"kind": "attack", "amount": 10}
	c.end_turn()
	assert_eq(int(c.state.player.health), 45, "Remaining 1-stack Vulnerable still amplifies Turn 2 enemy attack (10 -> 15)")
	assert_eq(int(c.state.player.weak), 0, "1-stack weak decays to 0 after second turn")
	assert_eq(int(c.state.player.vulnerable), 0, "1-stack vulnerable decays to 0 after second enemy phase")

	c.state.player.health = 60
	c.state.player.shield = 0
	c.state.enemies[0].intent = {"kind": "attack", "amount": 10}
	c.end_turn()
	assert_eq(int(c.state.player.health), 50, "Turn 3 enemy attack deals unamplified 10 damage after 2-stack Vulnerable expires")

func test_p1_1_iron_thorns_killing_vampiric_enemy_does_not_resurrect_it() -> void:
	var enc := _make_encounter(2, 10, {}, {"adds": 1})
	var c := _new_combat(202, enc, ["strike", "ward"], 60, {}, [], {}, {}, ["ironThorns"])
	c.state.player.health = 60
	c.state.player.shield = 0
	c.state.enemies[0].health = 2
	c.state.enemies[0]["mutation"] = "mut_vampiric"
	c.state.enemies[0].intent = {"kind": "attack", "amount": 10}
	c.state.enemies[1].health = 30
	c.state.enemies[1].stun = 1

	c.end_turn()

	assert_eq(str(c.state.phase), "player", "Combat continues because add is alive")
	assert_eq(int(c.state.enemies[0].health), 0, "Vampiric enemy killed by ironThorns must stay at 0 HP and not posthumously heal")

# ==============================================================================
# P1-3 & P2-3: Centralized Burn Immunity, Blazing Brazier Stacking & Self-Status
# ==============================================================================

func test_p1_3_burn_immunity_blocks_all_sources_and_tick() -> void:
	var immune_enc := _make_encounter(120, 0, {"burn_immune": true, "starting_shield": 10})
	var fire_deck := ["foxfire", "emberClaw", "cinderHex", "soulBrand", "samadhiFire", "strike"]
	var c := _new_combat(
		301,
		immune_enc,
		fire_deck,
		60,
		{},
		[],
		{"strike": "burning"},
		{"boons": ["boon_flame_affinity"], "weather_affix": "solar"},
		["cinderBand", "emberCore", "starShard", "blazingBrazier", "frostNeedle"],
		{"hero_class": "fox_spirit", "burn_start": 5, "astral_roots": {"fire": 3}, "awakened_cards": ["samadhiFire"]}
	)
	var enemy: Dictionary = c.state.enemies[0]
	assert_eq(int(enemy.burn), 0, "burn_immune blocks res_phoenix_fire and hero_bonuses.burn_start at create()")

	# fox_spirit ultimate
	c.state.qi_gauge = 100
	c.cast_ultimate(0)
	assert_eq(int(enemy.burn), 0, "burn_immune blocks fox_spirit ultimate burn")

	# archetype_fire + res_star_flame + burning rune on first attack
	c.state.first_attack = false
	c.state.hand = [{"uid": 1, "card_id": "strike"}]
	c.state.energy = 5
	var arch_events := 0
	c.event.connect(func(kind: String, payload: Dictionary) -> void:
		if kind == "archetype_proc" and str(payload.get("type", "")) == "fire":
			arch_events += 1
	)
	c.play(0, 0)
	assert_eq(int(enemy.burn), 0, "burn_immune blocks res_star_flame, archetype_fire, and burning rune")
	assert_eq(arch_events, 0, "archetype_fire does not emit proc when burn_immune blocks it")

	# _resolve_effects burn status with boon_flame_affinity + blazingBrazier + astral_fire_burn + frostNeedle
	enemy.shield = 10
	c.state.hand = [{"uid": 2, "card_id": "cinderHex"}]
	c.state.energy = 5
	c.play(0, 0)
	assert_eq(int(enemy.burn), 0, "burn_immune blocks cinderHex + flame_affinity + blazingBrazier + astral_fire_burn")
	assert_eq(int(enemy.shield), 10, "frostNeedle must not strip shield when burn status is blocked by burn_immune")

	# awakened samadhiFire + samadhi_burst + wood_fire elemental cycle
	c.state.last_element = "wood"
	c.state.hand = [{"uid": 3, "card_id": "samadhiFire"}]
	c.state.energy = 5
	c.play(0, 0)
	assert_eq(int(enemy.burn), 0, "burn_immune blocks awakened samadhiFire AOE burn and wood_fire cycle burn")

	# solar weather + end_turn burn tick safety net (if burn were externally injected)
	enemy.burn = 6
	enemy.stun = 1
	var hp_before: int = int(enemy.health)
	c.end_turn()
	assert_eq(int(enemy.health), hp_before, "burn_immune enemy takes 0 damage from end_turn burn tick")
	assert_eq(int(enemy.burn), 0, "burn_immune clears stale burn and blocks solar weather burn")

func test_p2_3_flame_affinity_blazing_brazier_stack_and_self_burn_unamplified() -> void:
	# 1. Non-immune enemy: boon_flame_affinity (+2) + blazingBrazier (50% +2) + astral_fire_burn (+2) stack
	var saw_stacked_11 := false
	for s in range(1, 25):
		var c := _new_combat(
			300 + s,
			_make_encounter(100, 0),
			["cinderHex"],
			60,
			{},
			[],
			{},
			{"boons": ["boon_flame_affinity"]},
			["blazingBrazier"],
			{"astral_roots": {"fire": 2}}
		)
		c.state.hand = [{"uid": 1, "card_id": "cinderHex"}]
		c.state.energy = 3
		c.play(0, 0)
		var applied_burn: int = int(c.state.enemies[0].burn)
		assert_true(applied_burn == 9 or applied_burn == 11, "cinderHex burn with affinity+brazier+astral must be 9 or 11 (got %d)" % applied_burn)
		if applied_burn == 11:
			saw_stacked_11 = true
			break
	assert_true(saw_stacked_11, "boon_flame_affinity and blazingBrazier must stack independently to reach 11 burn")

	# 2. Self-status burn (effect.target == "actor") must NOT receive enemy burn amplifiers
	var cs := _new_combat(
		350,
		_make_encounter(100, 0),
		["strike"],
		60,
		{},
		[],
		{},
		{"boons": ["boon_flame_affinity"]},
		["blazingBrazier"],
		{"astral_roots": {"fire": 3}}
	)
	var self_burn_card: Dictionary = {
		"id": "synthetic_self_burn",
		"effects": [{"operation": "status", "target": "actor", "status": "burn", "amount": 2}],
	}
	cs._resolve_effects(self_burn_card, 0, 0, 1.0)
	assert_eq(int(cs.state.player.burn), 2, "Self-inflicted burn must not be amplified by enemy burn bonuses")

# ==============================================================================
# P1-4: DoT Isolation from Attack-Only Defenses
# ==============================================================================

func test_p1_4_dot_ignores_hex_zhen_dodge_and_thorns() -> void:
	var c := _new_combat(
		401,
		_make_encounter(50, 0, {"dodge_every": 1, "thorns": 5}),
		["strike", "ward"],
		60,
		{},
		[],
		{},
		{"active_hexagram": "hex_zhen"}
	)
	c.state.turn = 1
	c.state.enemies[0].health = 50
	c.state.enemies[0].shield = 0
	c.state.enemies[0].burn = 4
	c.state.enemies[0].poison = 3
	c.state.enemies[0].hits = 0
	c.state.enemies[0].stun = 1
	c.state.player.health = 60
	c.state.player.shield = 0

	c.end_turn()

	assert_eq(int(c.state.enemies[0].health), 43, "Burn (4) + Poison (3) deal exact 7 DoT damage without Hex Zhen (+3) or dodge")
	assert_eq(int(c.state.enemies[0].hits), 0, "DoT ticks must not increment enemy.hits counter")
	assert_eq(int(c.state.player.health), 60, "DoT ticks must not trigger enemy thorns retaliation")

# ==============================================================================
# P1-5: Non-Accumulating Multi-Target Cleave Multipliers
# ==============================================================================

func test_p1_5_cleave_multipliers_do_not_compound_across_targets() -> void:
	var enc := _make_encounter(100, 0, {}, {"adds": 2})
	var c := _new_combat(501, enc, ["stormArc"], 60, {}, [], {}, {}, ["celestialBell", "serpentFang"])
	assert_eq(c.state.enemies.size(), 3, "Encounter has 3 enemies")
	for e in c.state.enemies:
		e.health = 100
		e.max_health = 100
		e.shield = 0
		e.poison = 3
	c.state.turn = 1
	c.state.hand = [{"uid": 1, "card_id": "stormArc"}]
	c.state.energy = 3

	c.play(0, 0)

	# stormArc base 5 * 1.25 (celestialBell) * 1.35 (serpentFang) = 8.4375 -> 8 on EVERY target
	for i in range(3):
		assert_eq(int(c.state.enemies[i].health), 92, "Enemy %d takes exact non-compounding 8 cleave damage" % i)

# ==============================================================================
# P1-6: Deferred Cost Discount & Hex Qian Consumption + Undo Restoration
# ==============================================================================

func test_p1_6_discount_and_hex_qian_preserved_on_failed_or_blocked_play_and_restored_on_undo() -> void:
	var enc := _make_encounter(100, 0, {}, {"adds": 1})
	var c := _new_combat(601, enc, ["finalFlare", "stormArc"], 60, {}, [], {}, {"active_hexagram": "hex_qian"})
	c.state.turn = 1
	c.state.next_card_cost_discount = 1
	c.state.hex_qian_ready = true
	c.state.hand = [{"uid": 1, "card_id": "finalFlare"}, {"uid": 2, "card_id": "stormArc"}]

	# 1. Failed play: insufficient energy (finalFlare cost 3 - 1 - 1 = 1 > energy 0)
	c.state.energy = 0
	assert_false(c.play(0, 0), "Play fails with insufficient energy")
	assert_eq(int(c.state.next_card_cost_discount), 1, "Discount preserved after insufficient-energy rejection")
	assert_true(bool(c.state.hex_qian_ready), "hex_qian_ready preserved after insufficient-energy rejection")

	# 2. Failed play: invalid target (dead enemy)
	c.state.energy = 3
	c.state.enemies[1].health = 0
	assert_false(c.play(1, 1), "Play fails when targeting dead enemy")
	assert_eq(int(c.state.next_card_cost_discount), 1, "Discount preserved after invalid-target rejection")
	assert_true(bool(c.state.hex_qian_ready), "hex_qian_ready preserved after invalid-target rejection")

	# 3. Mirror Shield negated play
	c.state.mirror_shield_active = true
	c.state.mirror_shield_consumed = false
	assert_true(c.play(1, 0), "Mirror Shield play returns true as handled")
	assert_true(bool(c.state.mirror_shield_consumed), "Mirror Shield consumed")
	assert_eq(int(c.state.next_card_cost_discount), 1, "Discount preserved when Mirror Shield negates play")
	assert_true(bool(c.state.hex_qian_ready), "hex_qian_ready preserved when Mirror Shield negates play")

	# 4. Valid play consumes both discounts (stormArc cost 2 -> 0)
	assert_true(c.play(1, 0), "Valid stormArc play succeeds")
	assert_eq(int(c.state.energy), 3, "stormArc cost reduced from 2 to 0 by discount + hex_qian")
	assert_eq(int(c.state.next_card_cost_discount), 0, "Discount consumed on valid play")
	assert_false(bool(c.state.hex_qian_ready), "hex_qian_ready consumed on valid play")

	# 5. Undo restores both flags
	assert_true(c.undo_last_card(), "undo_last_card succeeds")
	assert_eq(int(c.state.next_card_cost_discount), 1, "Discount restored by undo_last_card")
	assert_true(bool(c.state.hex_qian_ready), "hex_qian_ready restored by undo_last_card")

# ==============================================================================
# P1-7: Inscription Crit on First Normal Attack
# ==============================================================================

func test_p1_7_inscription_crit_procs_on_first_attack_only() -> void:
	var c := _new_combat(701, _make_encounter(100, 0), ["strike", "strike"], 60)
	c.state.inscr_bonuses = {"crit": 100}
	c.state.first_attack = false
	c.state.hand = [{"uid": 1, "card_id": "strike"}, {"uid": 2, "card_id": "strike"}]
	c.state.energy = 3

	assert_true(c.play(0, 0), "First strike plays")
	assert_eq(int(c.state.enemies[0].health), 88, "First normal attack with crit=100 deals 2x (12 damage)")

	assert_true(c.play(0, 0), "Second strike plays")
	assert_eq(int(c.state.enemies[0].health), 82, "Second attack does not crit (6 damage)")

# ==============================================================================
# P1-8: Idempotent claim_epiphany()
# ==============================================================================

func test_p1_8_claim_epiphany_guards_and_idempotency() -> void:
	var c := _new_combat(801, _make_encounter(50, 0), ["strike"], 60)
	c.state.player.shield = 0
	c.state.energy = 2

	# 1. Non-player phase rejected
	c.state.phase = "won"
	assert_false(c.claim_epiphany("shield"), "claim_epiphany rejected when phase != 'player'")
	assert_eq(int(c.state.player.shield), 0, "No shield granted in non-player phase")

	# 2. Explicit epiphany_triggered == false rejected
	c.state.phase = "player"
	c.state["epiphany_triggered"] = false
	assert_false(c.claim_epiphany("shield"), "claim_epiphany rejected when epiphany_triggered is explicitly false")
	assert_false(bool(c.state.get("epiphany_claimed", false)), "epiphany_claimed remains false")

	# 3. Invalid boon_id rejected without consuming claim
	c.state["epiphany_triggered"] = true
	assert_false(c.claim_epiphany("nonexistent_boon"), "Invalid boon_id rejected")
	assert_false(bool(c.state.get("epiphany_claimed", false)), "Invalid boon_id does not set epiphany_claimed")

	# 4. Valid claim succeeds once, second claim is idempotently rejected
	assert_true(c.claim_epiphany("shield"), "Valid epiphany claim succeeds")
	assert_eq(int(c.state.player.shield), 15, "Epiphany shield boon grants +15 shield")
	assert_true(bool(c.state.get("epiphany_claimed", false)), "epiphany_claimed set to true")

	assert_false(c.claim_epiphany("energy"), "Second claim_epiphany call rejected")
	assert_eq(int(c.state.energy), 2, "Second claim does not grant extra energy")

# ==============================================================================
# P2-1: Obsidian Idol Shatter Clamping & Stat Integrity
# ==============================================================================

func test_p2_1_obsidian_idol_overkill_shatter_clamped_and_stats_clean() -> void:
	# Case 1: Overkill shatter (enemy HP 4 < shatter 8)
	var c := _new_combat(901, _make_encounter(4, 0, {"starting_shield": 5}), ["strike"], 60, {}, [], {}, {}, ["obsidianIdol"])
	c.state.enemies[0].health = 4
	c.state.enemies[0].shield = 5
	var shatter_amounts: Array[int] = []
	c.event.connect(func(kind: String, payload: Dictionary) -> void:
		if kind == "shatter":
			shatter_amounts.append(int(payload.get("amount", -1)))
	)

	var dealt: int = c._damage_enemy(0, 10, false)

	assert_eq(int(c.state.enemies[0].health), 0, "Enemy HP clamped cleanly to 0 on overkill shatter")
	assert_eq(dealt, 0, "Remaining non-shatter dealt is 0 when shatter already killed enemy")
	assert_eq(shatter_amounts.size(), 1, "shatter event emitted once")
	assert_eq(shatter_amounts[0], 4, "shatter event emits clamped shatter_dealt (4), not raw 8")
	assert_eq(int(c.state.stats.damage_dealt), 5, "stats.damage_dealt stays non-negative (5 absorbed)")
	assert_eq(int(c.state.stats.direct_damage), 5, "stats.direct_damage stays non-negative (5 absorbed)")
	assert_eq(str(c.state.phase), "won", "Overkill shatter cleanly wins combat")

	# Case 2: Non-overkill shatter (enemy HP 20, shield 5, damage 10 -> shatter 8 + 5 overflow = 13 HP lost -> 7 HP left)
	var c2 := _new_combat(902, _make_encounter(20, 0, {"starting_shield": 5}), ["strike"], 60, {}, [], {}, {}, ["obsidianIdol"])
	c2.state.enemies[0].health = 20
	c2.state.enemies[0].shield = 5
	var shatter_2: Array[int] = []
	c2.event.connect(func(kind: String, payload: Dictionary) -> void:
		if kind == "shatter":
			shatter_2.append(int(payload.get("amount", -1)))
	)
	var dealt2: int = c2._damage_enemy(0, 10, false)
	assert_eq(shatter_2[0], 8, "Non-overkill shatter emits full 8")
	assert_eq(dealt2, 5, "Overflow damage after 5 shield is 5")
	assert_eq(int(c2.state.enemies[0].health), 7, "20 - 8 shatter - 5 overflow = 7 HP remaining")

# ==============================================================================
# P2-2: Double-Attacking Boss Shield Preservation & Phase Snapshot
# ==============================================================================

func test_p2_2_phase3_double_attacker_preserves_shield_and_snapshots_phase() -> void:
	# Part A: Phase-3 double attacker with attack_defend stacks shield_per_turn + 5 + 5
	var mech_a := {"shield_per_turn": 4, "phase3_double_attack": true}
	var c := _new_combat(1001, _make_encounter(100, 5, mech_a), ["strike", "ward"], 60)
	c.state.enemies[0]["phase"] = 3
	c.state.enemies[0].intent = {"kind": "attack_defend", "amount": 5, "shield": 5}
	c.state.player.health = 60
	c.state.player.shield = 0

	c.end_turn()

	assert_eq(int(c.state.player.health), 50, "Phase-3 boss attacks twice (5 + 5 = 10 damage)")
	assert_eq(int(c.state.enemies[0].shield), 14, "Swing 1 attack_defend shield preserved: 4 (shield_per_turn) + 5 + 5 = 14")

	# Part B: Phase-2 boss pushed into Phase 3 mid-turn by thornArmor takes only 1 swing that turn
	var mech_b := {"phase3_threshold": 0.25, "phase3_damage_boost": 15, "phase3_double_attack": true}
	var cb := _new_combat(1002, _make_encounter(100, 5, mech_b), ["strike", "ward"], 60, {}, ["thornArmor"])
	cb.state.enemies[0]["phase"] = 2
	cb.state.enemies[0]["mech_phase2"] = true
	cb.state.enemies[0].health = 26
	cb.state.enemies[0].shield = 0
	cb.state.enemies[0].intent = {"kind": "attack", "amount": 5}
	cb.state.player.health = 60
	cb.state.player.shield = 0

	cb.end_turn()

	assert_eq(int(cb.state.enemies[0].phase), 3, "thornArmor retaliation pushed boss from 26 to 24 HP (Phase 3)")
	assert_eq(int(cb.state.player.health), 55, "Boss entering Phase 3 mid-turn takes only 1 swing this turn (5 dmg, not 10)")

	# On the next turn, now starting in Phase 3, it takes 2 swings as telegraphed
	cb.state.enemies[0].intent = {"kind": "attack", "amount": 5}
	cb.state.player.shield = 0
	cb.end_turn()
	assert_eq(int(cb.state.player.health), 45, "Starting turn in Phase 3 executes both swings (5 + 5 = 10 dmg)")
