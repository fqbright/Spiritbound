extends GutTest

# Milestone #032 Flagship Polish Regression Suite:
# - Pillar 1: Stamina overcap Jade-waste prevention + zh-Hans Stamina (灵力) vs Energy (能量) glossary,
#             centralized Season Pass level helpers + claim/entitlement guards + 0-claimable no-op,
#             Compendium live-pct milestone guard, Alchemy pill actual-effect payload + live stock re-validation.
# - Pillar 2: Painted battle_arena_0..4.jpg showcase (0.78/0.72 alpha, 0.14 tint, 0.12 wash, HUD/hand scrims),
#             clean hero framing (CombatPouchHolder / PlayerTail / FamiliarCompanion / DangerWarningBadge / SidePanel),
#             GameIcon("elixir") QuickPouchIcon, centered PlayerAwakeningAura, Camp HeroSpotlightSceneBg/Vignette.
# - Pillar 3: Single battle_victory fanfare, TONAL_SFX zero detune, pure pentatonic combo ladder (attack_heavy exempt),
#             battle_tension_music cleanup on battle-to-battle stream switches, shutdown-safe play_sfx_delayed(),
#             complete economy & combat event SFX coverage, single-fire locked buttons (sfx_error.wav only).
# - Pillar 4: Zero-shift non-overlapping DeckElementScrollWrap HBox gutters, BTN_BORDER_SLATE & BTN_ACTIVE_JADE parity,
#             ChapterPlaqueBackdrop (>=4.5:1 WCAG AA over white sky for all 10 tints), softened guest HeaderLoginBtn,
#             ChallengeDock "◈ " prefix, and Codex 2-line MilestoneBtn reward previews in en & zh-Hans.

var content: SpiritContent
var _saved_backup: String = ""
var _had_save := false

func before_all():
	content = SpiritContent.new()
	if FileAccess.file_exists(SpiritSave.PATH):
		_had_save = true
		var f := FileAccess.open(SpiritSave.PATH, FileAccess.READ)
		if f != null:
			_saved_backup = f.get_as_text()
			f.close()

func after_each():
	content.clear_custom_cards()
	TouchScrollContainer.is_any_dragging = false
	TouchScrollContainer.last_drag_finish_msec = 0
	await get_tree().process_frame
	await get_tree().process_frame

func after_all():
	content.clear_custom_cards()
	TouchScrollContainer.is_any_dragging = false
	TouchScrollContainer.last_drag_finish_msec = 0
	if _had_save and not _saved_backup.is_empty():
		var f := FileAccess.open(SpiritSave.PATH, FileAccess.WRITE)
		if f != null:
			f.store_string(_saved_backup)
			f.close()
	elif not _had_save:
		SpiritSave.reset()

func _make_game(lang_code := "en") -> SpiritGame:
	var g := SpiritGame.new()
	g.content = content
	add_child_autofree(g)
	g.custom_minimum_size = Vector2(390, 844)
	g.size = Vector2(390, 844)
	g.lang = lang_code
	g.profile = SpiritSave.defaults(content)
	g.profile.language = lang_code
	g.profile.account = {"id": "m32-test", "name": "Tester"}
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true, "rune_resonance": true}
	g.profile.first_battle_hint_seen = true
	g.profile.first_card_drag_hint_seen = true
	g.profile.intro_seen = true
	g.profile.gold = 999
	g.profile.spirit_jade = 99
	g.profile.spirit_dust = 999
	g.profile.unlocked = 30
	g.muted = false
	g.profile.music_muted = false
	g.profile.music_volume = 1.0
	g.sfx_muted = false
	g.profile.sfx_muted = false
	g.profile.sfx_volume = 1.0
	g.test_seed_override = 32032
	g.test_day_override = 20050
	return g

func _cleanup_game(g: SpiritGame) -> void:
	if g != null and is_instance_valid(g):
		g.shutdown_for_exit()
		if not g.is_inside_tree():
			g.free()

func _settle(frames := 2) -> void:
	for _i in frames:
		await get_tree().process_frame

func _sfx_delta(before: int, after: int, pool_size: int) -> int:
	return (after - before + pool_size) % pool_size

func _last_sfx_player(g: SpiritGame) -> AudioStreamPlayer:
	var idx: int = (g._sfx_pool_index - 1 + g._sfx_pool.size()) % g._sfx_pool.size()
	return g._sfx_pool[idx]

func _last_sfx_path(g: SpiritGame) -> String:
	var p := _last_sfx_player(g)
	if p != null and p.stream != null:
		return p.stream.resource_path
	return ""

func _blend_over(fg: Color, bg: Color) -> Color:
	var a: float = clampf(fg.a, 0.0, 1.0)
	return Color(
		fg.r * a + bg.r * (1.0 - a),
		fg.g * a + bg.g * (1.0 - a),
		fg.b * a + bg.b * (1.0 - a),
		1.0
	)

# ==============================================================================
# PILLAR 1: Gameplay, Economy & Claim Integrity
# ==============================================================================

func test_pillar1_stamina_overcap_jade_protection_and_glossary_unity():
	var g := _make_game("zh-Hans")
	g.profile.spirit_jade = 50
	var now: int = int(Time.get_unix_time_from_system())

	# Boundary checks for can_recharge_stamina_with_jade()
	g.profile.stamina = {"current": 150, "max": 100, "last_regen_time": now}
	assert_false(g.can_recharge_stamina_with_jade(10, 50), "cur=150 blocked")
	g.profile.stamina.current = 120
	assert_false(g.can_recharge_stamina_with_jade(10, 50), "cur=120 blocked (would waste Jade over 150)")
	g.profile.stamina.current = 101
	assert_false(g.can_recharge_stamina_with_jade(10, 50), "cur=101 blocked (101+50=151 > 150)")
	g.profile.stamina.current = 100
	assert_true(g.can_recharge_stamina_with_jade(10, 50), "cur=100 allowed (exact 150)")
	assert_false(g.can_recharge_stamina_with_jade(10, 0), "gain<=0 rejected")
	assert_false(g.can_recharge_stamina_with_jade(10, -10), "negative gain rejected")
	assert_false(g.can_recharge_stamina_with_jade(-5, 50), "cost<0 rejected")
	g.profile.spirit_jade = 9
	assert_false(g.can_recharge_stamina_with_jade(10, 50), "insufficient Jade rejected")
	g.profile.spirit_jade = 50

	# Modal disabled & BTN_BORDER_SLATE border check at cur=120
	g.profile.stamina.current = 120
	g.show_treasury_inspector()
	await _settle(1)
	var treas_btn: Button = g.overlay.find_child("TreasuryRechargeStaminaBtn", true, false) as Button
	assert_not_null(treas_btn, "TreasuryRechargeStaminaBtn exists")
	if treas_btn != null:
		assert_true(treas_btn.disabled, "TreasuryRechargeStaminaBtn disabled at cur=120")
		var dsb := treas_btn.get_theme_stylebox("disabled") as StyleBoxFlat
		assert_not_null(dsb, "TreasuryRechargeStaminaBtn has disabled StyleBoxFlat")
		if dsb != null:
			assert_eq(dsb.border_color, SpiritGame.BTN_BORDER_SLATE, "Disabled TreasuryRechargeStaminaBtn uses BTN_BORDER_SLATE")

	g.show_stamina_modal()
	await _settle(1)
	var stam_btn: Button = g.overlay.find_child("StaminaRechargeBtn", true, false) as Button
	assert_not_null(stam_btn, "StaminaRechargeBtn exists")
	if stam_btn != null:
		assert_true(stam_btn.disabled, "StaminaRechargeBtn disabled at cur=120")
		var ssb := stam_btn.get_theme_stylebox("disabled") as StyleBoxFlat
		assert_not_null(ssb, "StaminaRechargeBtn has disabled StyleBoxFlat")
		if ssb != null:
			assert_eq(ssb.border_color, SpiritGame.BTN_BORDER_SLATE, "Disabled StaminaRechargeBtn uses BTN_BORDER_SLATE")

	# Exact +50 recharge at cur=100
	g.profile.stamina.current = 100
	assert_true(g.recharge_stamina_with_jade(10, 50), "cur=100 recharges cleanly")
	assert_eq(int(g.profile.spirit_jade), 40, "10 Jade deducted")
	assert_eq(int(g.profile.stamina.current), 150, "stamina reaches exact 150 (+50 truthful)")

	# Canonical zh-Hans Stamina (灵力) vs Combat Energy (能量) glossary unity
	var unified_stamina_keys: Array[String] = [
		"ui.stamina_recharge_at_cap",
		"ui.stamina_title",
		"ui.sweep_cost",
		"ui.sweep_confirm",
		"ui.auto_push_desc",
		"push.stamina.body",
		"push.return.body",
		"ui.stamina_recharge_overcap_blocked",
	]
	for k in unified_stamina_keys:
		var zh_val: String = content.ui(k, "zh-Hans")
		var en_val: String = content.ui(k, "en")
		assert_ne(zh_val, k, "%s localized in zh-Hans" % k)
		assert_ne(en_val, k, "%s localized in en" % k)
		assert_false("体力" in zh_val, "%s zh-Hans no longer uses legacy 体力: '%s'" % [k, zh_val])
		assert_true("灵力" in zh_val, "%s zh-Hans uses canonical 灵力: '%s'" % [k, zh_val])

	var qi_desc_zh: String = str(SpiritContent.ALCHEMY_RECIPES["qi_pill"].get("desc_zh", ""))
	assert_true("能量" in qi_desc_zh, "qi_pill.desc_zh uses Combat Energy term 能量: '%s'" % qi_desc_zh)
	assert_false("灵力" in qi_desc_zh or "体力" in qi_desc_zh, "qi_pill.desc_zh does not confuse Energy with Stamina")
	_cleanup_game(g)

func test_pillar1_season_pass_helpers_guards_claim_all_and_compendium_guard():
	# Centralized Season Pass helper boundary table
	assert_eq(SpiritContent.season_pass_level_for_xp(-10), 1, "xp=-10 -> Lv.1")
	assert_eq(SpiritContent.season_pass_xp_in_level(-10), 0, "xp=-10 -> 0 in-level")
	assert_eq(SpiritContent.season_pass_level_for_xp(0), 1, "xp=0 -> Lv.1")
	assert_eq(SpiritContent.season_pass_xp_in_level(0), 0, "xp=0 -> 0 in-level")
	assert_eq(SpiritContent.season_pass_level_for_xp(199), 1, "xp=199 -> Lv.1")
	assert_eq(SpiritContent.season_pass_xp_in_level(199), 199, "xp=199 -> 199 in-level")
	assert_eq(SpiritContent.season_pass_level_for_xp(200), 2, "xp=200 -> Lv.2")
	assert_eq(SpiritContent.season_pass_xp_in_level(200), 0, "xp=200 -> 0 in-level")
	assert_eq(SpiritContent.season_pass_level_for_xp(399), 2, "xp=399 -> Lv.2")
	assert_eq(SpiritContent.season_pass_xp_in_level(399), 199, "xp=399 -> 199 in-level")
	assert_eq(SpiritContent.season_pass_level_for_xp(400), 3, "xp=400 -> Lv.3")
	assert_eq(SpiritContent.season_pass_xp_in_level(400), 0, "xp=400 -> 0 in-level")
	assert_eq(SpiritContent.season_pass_level_for_xp(3799), 19, "xp=3799 -> Lv.19")
	assert_eq(SpiritContent.season_pass_xp_in_level(3799), 199, "xp=3799 -> 199 in-level")
	assert_eq(SpiritContent.season_pass_level_for_xp(3800), 20, "xp=3800 -> Lv.20")
	assert_eq(SpiritContent.season_pass_xp_in_level(3800), 200, "xp=3800 -> 200 (max) in-level")
	assert_eq(SpiritContent.season_pass_level_for_xp(5000), 20, "xp=5000 -> Lv.20")
	assert_eq(SpiritContent.season_pass_xp_in_level(5000), 200, "xp=5000 -> 200 (max) in-level")

	var g := _make_game("en")
	g.profile.gold = 100
	g.profile.season_pass = {"season_id": 1, "xp": 400, "claimed_free": [], "claimed_premium": [], "is_premium": false}
	g.show_season_pass()
	await _settle(1)

	# Guard 1: locked tier (tier 4 at Lv.3) rejected
	var gen_before: int = g.screen_generation
	var sfx_before: int = g._sfx_pool_index
	g._camp_screen._claim_season_pass_tier(4, false)
	assert_eq(g.profile.season_pass.claimed_free.size(), 0, "Locked tier 4 rejected")
	assert_eq(g.screen_generation, gen_before, "Locked tier rejection does not rebuild screen")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Locked tier rejection plays 0 SFX")

	# Guard 2: premium tier rejected when PurchaseService.has_premium() is false (fail-closed)
	g._camp_screen._claim_season_pass_tier(1, true)
	assert_eq(g.profile.season_pass.claimed_premium.size(), 0, "Non-premium claim strictly fail-closed")
	assert_eq(int(g.profile.gold), 100, "Non-premium claim awards 0 Gold")

	# Bulk claim all unlocked free tiers (1..3): single rebuild + chest_open SFX
	gen_before = g.screen_generation
	sfx_before = g._sfx_pool_index
	g._camp_screen._claim_all_season_pass()
	await _settle(1)
	assert_eq(g.profile.season_pass.claimed_free, [1, 2, 3], "All 3 unlocked free tiers claimed")
	assert_eq(g.profile.season_pass.claimed_premium.size(), 0, "Premium tiers remain unclaimed for non-premium player")
	assert_eq(g.screen_generation, gen_before + 1, "_claim_all_season_pass rebuilds screen exactly once")
	assert_true("sfx_chest_open.wav" in _last_sfx_path(g), "_claim_all_season_pass fires chest_open SFX")

	# 0-claimable state: SeasonPassClaimAllBtn disabled & slate-bordered, and _claim_all_season_pass is a strict no-op
	var claim_all_btn: Button = g.root.find_child("SeasonPassClaimAllBtn", true, false) as Button
	assert_not_null(claim_all_btn, "SeasonPassClaimAllBtn exists")
	if claim_all_btn != null:
		assert_true(claim_all_btn.disabled, "SeasonPassClaimAllBtn disabled when 0 claimable")
		var dsb := claim_all_btn.get_theme_stylebox("disabled") as StyleBoxFlat
		assert_not_null(dsb, "SeasonPassClaimAllBtn disabled StyleBoxFlat exists")
		if dsb != null:
			assert_eq(dsb.border_color, SpiritGame.BTN_BORDER_SLATE, "0-claimable SeasonPassClaimAllBtn uses BTN_BORDER_SLATE")
			assert_eq(dsb.bg_color, Color("1c2b30"), "0-claimable SeasonPassClaimAllBtn uses recessed slate fill")

	gen_before = g.screen_generation
	sfx_before = g._sfx_pool_index
	var gold_after_bulk: int = int(g.profile.gold)
	g._camp_screen._claim_all_season_pass()
	assert_eq(g.screen_generation, gen_before, "0-claimable _claim_all_season_pass does not rebuild")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "0-claimable _claim_all_season_pass plays 0 SFX")
	assert_eq(int(g.profile.gold), gold_after_bulk, "0-claimable _claim_all_season_pass awards 0 Gold")

	# Compendium live-pct milestone guard
	g.profile.compendium_discovered = {}
	g.profile.compendium_milestones_claimed = []
	var gold_before_ms: int = int(g.profile.gold)
	g._claim_compendium_milestone(25)
	g._claim_compendium_milestone(50)
	assert_eq(g.profile.compendium_milestones_claimed.size(), 0, "Compendium milestone rejects invalid target and below-50% discovery")
	assert_eq(int(g.profile.gold), gold_before_ms, "Rejected compendium milestone awards 0 Gold")

	# Populate >= 50% discovery -> 50% milestone succeeds & plays chest_open
	var disc_cards: Dictionary = {}
	for c in content.cards:
		if str(c.get("rarity", "")) != "Curse":
			disc_cards[str(c.id)] = true
	var disc_equip: Dictionary = {}
	for e in SpiritContent.EQUIPMENT:
		disc_equip[str(e.id)] = true
	var disc_relics: Dictionary = {}
	for r in SpiritContent.RELICS:
		disc_relics[str(r.id)] = true
	var disc_bestiary: Dictionary = {}
	for en in SpiritContent.ENEMIES:
		disc_bestiary[str(en.name)] = true
	g.profile.compendium_discovered = {"cards": disc_cards, "equipment": disc_equip, "relics": disc_relics, "bestiary": disc_bestiary}
	sfx_before = g._sfx_pool_index
	g._claim_compendium_milestone(50)
	assert_true(g.profile.compendium_milestones_claimed.has(50), "50% milestone succeeds once live pct >= 50")
	assert_eq(int(g.profile.gold), gold_before_ms + 200, "50% milestone awards +200 Gold")
	assert_true(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()) >= 1, "50% milestone plays reward SFX")
	assert_true("sfx_chest_open.wav" in _last_sfx_path(g), "50% milestone fires chest_open")
	_cleanup_game(g)

func test_pillar1_alchemy_pill_payload_and_both_modals_live_stock_revalidation():
	# 1. Pure combat.gd payload accuracy (including no_heal modifier reporting healed == 0)
	var c := SpiritCombat.new(content)
	var events: Array = []
	c.event.connect(func(kind: String, payload: Dictionary): events.append({"kind": kind, "payload": payload}))
	var base_deck: Array = SpiritSave.defaults(content).deck
	c.create(32101, content.encounters[0], base_deck, 60, {}, [], {}, {"no_heal": true})
	c.state.player.health = 20
	events.clear()
	assert_true(c.use_alchemy_pill("nine_turn_pill"), "nine_turn_pill succeeds")
	var pill_ev: Dictionary = {}
	for ev in events:
		if str(ev.kind) == "pill_used":
			pill_ev = ev.payload
	assert_eq(int(pill_ev.get("healed", -1)), 0, "no_heal modifier reports healed == 0 (never false +30)")
	assert_true(bool(pill_ev.get("cleansed", false)), "nine_turn_pill reports cleansed == true")

	# Normal heal pill reports actual healed delta
	var c2 := SpiritCombat.new(content)
	var events2: Array = []
	c2.event.connect(func(kind: String, payload: Dictionary): events2.append({"kind": kind, "payload": payload}))
	c2.create(32102, content.encounters[0], base_deck, 60)
	c2.state.player.health = c2.state.player.max_health - 12
	events2.clear()
	assert_true(c2.use_alchemy_pill("nine_turn_pill"), "nine_turn_pill normal succeeds")
	var pill_ev2: Dictionary = {}
	for ev in events2:
		if str(ev.kind) == "pill_used":
			pill_ev2 = ev.payload
	assert_eq(int(pill_ev2.get("healed", -1)), 12, "normal heal reports exact clamped delta (+12)")

	# 2. Live stock zero re-validation in BOTH CombatPillModal and CombatQuickPillConfirmModal
	var g := _make_game("en")
	g.profile.alchemy_pills = {"qi_pill": 1, "iron_shield_pill": 1, "nine_turn_pill": 1}
	g.begin_battle(0)
	await _settle(2)

	# CombatPillModal live stock emptied before confirm
	g._battle_screen._show_combat_pill_modal()
	await _settle(1)
	var pill_use_btn: Button = g.overlay.find_child("CombatPillUseBtn_qi_pill", true, false) as Button
	assert_not_null(pill_use_btn, "CombatPillUseBtn_qi_pill exists")
	g.profile.alchemy_pills["qi_pill"] = 0
	var sfx_before: int = g._sfx_pool_index
	if pill_use_btn != null:
		pill_use_btn.pressed.emit()
	await _settle(1)
	assert_false(bool(g.combat.state.get("pill_used_this_combat", false)), "Out-of-stock pill does not mark pill_used_this_combat")
	assert_true("sfx_error.wav" in _last_sfx_path(g), "CombatPillModal out-of-stock plays sfx_error.wav")
	assert_null(g.overlay.get_node_or_null("CombatPillModal"), "CombatPillModal closed cleanly")

	# CombatQuickPillConfirmModal live stock emptied before confirm
	g.profile.alchemy_pills["iron_shield_pill"] = 1
	g._battle_screen._show_combat_quick_pill_confirm_modal("iron_shield_pill")
	await _settle(1)
	var quick_confirm: Button = g.overlay.find_child("CombatQuickPillConfirmBtn", true, false) as Button
	assert_not_null(quick_confirm, "CombatQuickPillConfirmBtn exists")
	g.profile.alchemy_pills["iron_shield_pill"] = 0
	sfx_before = g._sfx_pool_index
	if quick_confirm != null:
		quick_confirm.pressed.emit()
	await _settle(1)
	assert_false(bool(g.combat.state.get("pill_used_this_combat", false)), "Quick confirm out-of-stock does not mark pill_used_this_combat")
	assert_true("sfx_error.wav" in _last_sfx_path(g), "CombatQuickPillConfirmModal out-of-stock plays sfx_error.wav")

	# CombatQuickPillConfirmModal valid confirm plays tonal shield_gain (NOT card_play!) at pitch_scale == 1.0
	g.profile.alchemy_pills["iron_shield_pill"] = 1
	g._battle_screen._show_combat_quick_pill_confirm_modal("iron_shield_pill")
	await _settle(1)
	quick_confirm = g.overlay.find_child("CombatQuickPillConfirmBtn", true, false) as Button
	assert_not_null(quick_confirm, "CombatQuickPillConfirmBtn reopened with stock")
	if quick_confirm != null:
		quick_confirm.pressed.emit()
	await _settle(1)
	assert_true(bool(g.combat.state.get("pill_used_this_combat", false)), "Valid quick confirm uses pill")
	assert_eq(int(g.profile.alchemy_pills.get("iron_shield_pill", -1)), 0, "Stock decremented to 0")
	assert_true("sfx_shield_gain.wav" in _last_sfx_path(g), "Shield pill plays semantic shield_gain SFX (never card_play)")
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.001, "Tonal shield_gain pill SFX plays at pitch_scale == 1.0")
	_cleanup_game(g)

# ==============================================================================
# PILLAR 2: Graphics, Painted Battle Arenas Showcase & Staging Craft
# ==============================================================================

func test_pillar2_painted_arenas_showcase_hero_framing_elixir_and_camp_spotlight():
	# 1. All 5 painted battle_arena_0..4.jpg intact at 780x1688
	for i in range(5):
		var path := "res://assets/backgrounds/battle_arena_%d.jpg" % i
		assert_true(ResourceLoader.exists(path), "battle_arena_%d.jpg exists" % i)
		var tex: Texture2D = load(path) as Texture2D
		assert_not_null(tex, "battle_arena_%d.jpg loads" % i)
		if tex != null:
			assert_eq(tex.get_width(), 780, "battle_arena_%d.jpg width == 780" % i)
			assert_eq(tex.get_height(), 1688, "battle_arena_%d.jpg height == 1688" % i)

	var g := _make_game("en")
	g.profile.hero_class = "fox_spirit"
	g.profile.alchemy_pills = {"qi_pill": 2}
	g.begin_battle(0)
	g.combat.state.player.health = 5
	g.combat.state.player.shield = 0
	g.combat.state["qi_gauge"] = 100
	g.combat.state.enemies[0].intent = {"kind": "attack", "amount": 25}
	g.show_battle()
	await _settle(2)

	# 2. BattleStageBackground normal alpha 0.78, BattleTerrainWash 0.12, HUD/Hand scrims above floor
	var bg_holder: Control = g.root.find_child("BattleBackgroundHolder", true, false) as Control
	var stage_bg: TextureRect = g.root.find_child("BattleStageBackground", true, false) as TextureRect
	var wash: TextureRect = g.root.find_child("BattleTerrainWash", true, false) as TextureRect
	var floor_node: Control = g.root.find_child("BattleArenaStageFloor", true, false) as Control
	var top_scrim: TextureRect = g.root.find_child("BattleTopHudScrim", true, false) as TextureRect
	var bot_scrim: TextureRect = g.root.find_child("BattleBottomHandScrim", true, false) as TextureRect
	assert_not_null(stage_bg, "BattleStageBackground exists")
	assert_not_null(top_scrim, "BattleTopHudScrim exists")
	assert_not_null(bot_scrim, "BattleBottomHandScrim exists")
	if stage_bg != null:
		assert_almost_eq(stage_bg.modulate.a, 0.78, 0.01, "Normal battle arena alpha is 0.78")
	if wash != null:
		assert_almost_eq(wash.modulate.a, 0.12, 0.01, "BattleTerrainWash alpha is 0.12")
	if top_scrim != null and bot_scrim != null and floor_node != null and bg_holder != null:
		assert_eq(top_scrim.mouse_filter, Control.MOUSE_FILTER_IGNORE, "BattleTopHudScrim is MOUSE_FILTER_IGNORE")
		assert_eq(bot_scrim.mouse_filter, Control.MOUSE_FILTER_IGNORE, "BattleBottomHandScrim is MOUSE_FILTER_IGNORE")
		assert_gt(top_scrim.get_index(), floor_node.get_index(), "BattleTopHudScrim layers above BattleArenaStageFloor")
		assert_gt(bot_scrim.get_index(), floor_node.get_index(), "BattleBottomHandScrim layers above BattleArenaStageFloor")

	# 3. Hero framing zero-overlap geometry, elixir icon & centered awakening aura
	var pouch: Control = g.root.find_child("CombatPouchHolder", true, false) as Control
	var tail: Sprite2D = g.root.find_child("PlayerTail", true, false) as Sprite2D
	var hp_bar: Control = g.root.find_child("PlayerHealthBar", true, false) as Control
	var fam: Control = g.root.find_child("FamiliarCompanion", true, false) as Control
	var danger: Control = g.root.find_child("DangerWarningBadge", true, false) as Control
	var side_panel: Control = g.root.find_child("PlayerSidePanel", true, false) as Control
	var ult_aura: Control = g.root.find_child("PlayerAwakeningAura", true, false) as Control
	var quick_icon: GameIcon = g.root.find_child("QuickPouchIcon", true, false) as GameIcon

	assert_not_null(pouch, "CombatPouchHolder exists")
	assert_not_null(tail, "Fox PlayerTail exists")
	assert_not_null(hp_bar, "PlayerHealthBar exists")
	assert_not_null(fam, "FamiliarCompanion exists")
	assert_not_null(danger, "DangerWarningBadge exists")
	assert_not_null(side_panel, "PlayerSidePanel exists")
	assert_not_null(ult_aura, "PlayerAwakeningAura exists at 100 Qi")
	assert_not_null(quick_icon, "QuickPouchIcon is GameIcon")

	if hp_bar != null:
		assert_eq(hp_bar.position, Vector2(14.0, 107.0), "PlayerHealthBar preserved at (14, 107)")
	if pouch != null and tail != null and hp_bar != null:
		var tail_w: float = float(tail.texture.get_width()) * tail.scale.x
		var tail_left: float = tail.position.x - tail_w * 0.5
		var tail_right: float = tail.position.x + tail_w * 0.5
		assert_lte(pouch.position.x + 44.0, tail_left, "CombatPouchHolder (end=%.1f) clears PlayerTail left (%.1f)" % [pouch.position.x + 44.0, tail_left])
		assert_lte(pouch.position.y + 94.0, hp_bar.position.y, "CombatPouchHolder bottom clears PlayerHealthBar top")
		if fam != null:
			assert_lte(tail_right, fam.position.x, "PlayerTail right (%.1f) clears FamiliarCompanion left (%.1f)" % [tail_right, fam.position.x])
	if fam != null and danger != null and side_panel != null:
		assert_lte(danger.position.x + danger.size.x, fam.position.x, "DangerWarningBadge clears FamiliarCompanion")
		assert_lte(fam.position.x + fam.size.x, side_panel.position.x, "FamiliarCompanion clears PlayerSidePanel")
	if quick_icon != null:
		assert_eq(quick_icon.kind, "elixir", "QuickPouchIcon renders 'elixir' gourd")
	if ult_aura != null:
		assert_eq(ult_aura.pivot_offset, ult_aura.size * 0.5, "PlayerAwakeningAura pivot_offset is centered")

	# Boss stage backdrop alpha == 0.72
	g.begin_battle(4)
	await _settle(2)
	var boss_bg: TextureRect = g.root.find_child("BattleStageBackground", true, false) as TextureRect
	assert_not_null(boss_bg, "Boss BattleStageBackground exists")
	if boss_bg != null:
		assert_almost_eq(boss_bg.modulate.a, 0.72, 0.01, "Boss battle arena alpha is 0.72")
	g._leave_battle()
	await _settle(1)

	# 4. Camp HeroSpotlightSceneBg & HeroSpotlightVignette behind halo/pedestal/shadow/portrait
	g.show_camp()
	await _settle(2)
	var holder: Control = g.root.find_child("HeroSpotlightStageHolder", true, false) as Control
	assert_not_null(holder, "HeroSpotlightStageHolder exists")
	if holder != null:
		var scene_bg: TextureRect = holder.get_node_or_null("HeroSpotlightSceneBg") as TextureRect
		var scene_vig: TextureRect = holder.get_node_or_null("HeroSpotlightVignette") as TextureRect
		var halo: Control = holder.get_node_or_null("HeroSpotlightBackdropHalo") as Control
		var pedestal: Control = holder.get_node_or_null("HeroSpotlightPedestalRing") as Control
		var shadow: Control = holder.get_node_or_null("HeroSpotlightContactShadow") as Control
		var portrait: Control = holder.get_node_or_null("HeroPortraitHolder") as Control
		assert_not_null(scene_bg, "HeroSpotlightSceneBg exists")
		assert_not_null(scene_vig, "HeroSpotlightVignette exists")
		if scene_bg != null and scene_vig != null and halo != null and pedestal != null and shadow != null and portrait != null:
			assert_eq(scene_bg.mouse_filter, Control.MOUSE_FILTER_IGNORE, "HeroSpotlightSceneBg ignores mouse")
			assert_eq(scene_vig.mouse_filter, Control.MOUSE_FILTER_IGNORE, "HeroSpotlightVignette ignores mouse")
			assert_eq(scene_bg.get_index(), 0, "HeroSpotlightSceneBg is child index 0")
			assert_eq(scene_vig.get_index(), 1, "HeroSpotlightVignette is child index 1")
			assert_lt(scene_vig.get_index(), halo.get_index(), "Vignette behind BackdropHalo")
			assert_lt(scene_vig.get_index(), pedestal.get_index(), "Vignette behind PedestalRing")
			assert_lt(scene_vig.get_index(), shadow.get_index(), "Vignette behind ContactShadow")
			assert_lt(scene_vig.get_index(), portrait.get_index(), "Vignette behind PortraitHolder")
	_cleanup_game(g)

# ==============================================================================
# PILLAR 3: Flagship Audio Mixing, Zero Detuning & Complete Event SFX
# ==============================================================================

func test_pillar3_audio_single_fanfare_zero_detune_tension_cleanup_and_delayed_sfx():
	var g := _make_game("en")
	g.show_map()
	await _settle(1)

	# 1. Single battle_victory fanfare: show_reward() plays 0 battle_victory (handoff already played it once)
	var sfx_before: int = g._sfx_pool_index
	g.show_reward()
	await _settle(1)
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "show_reward() does not duplicate battle_victory fanfare")

	# Realm breakthrough ceremony respects play_fanfare=false vs default true
	g.show_camp()
	await _settle(1)
	sfx_before = g._sfx_pool_index
	g._camp_screen._show_realm_breakthrough_ceremony(1, true, false)
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Breakthrough ceremony with play_fanfare=false emits 0 fanfare")
	var cer := g.overlay.get_node_or_null("BreakthroughCeremonyModal")
	if cer != null:
		cer.queue_free()
	await _settle(1)
	sfx_before = g._sfx_pool_index
	g._camp_screen._show_realm_breakthrough_ceremony(1, true, true)
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "Breakthrough ceremony preview plays battle_victory once")
	assert_true("sfx_battle_victory.wav" in _last_sfx_path(g), "Breakthrough ceremony plays battle_victory")
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.001, "battle_victory plays at exact 1.0 pitch")

	# 2. Every TONAL_SFX forced to pitch_scale == 1.0 even with non-zero pitch_range
	for tonal_name in SpiritGame.TONAL_SFX:
		for _trial in 3:
			g.play_sfx(tonal_name, 0.12, 0.0)
			assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.0001, "TONAL_SFX '%s' stays strictly at pitch_scale == 1.0" % tonal_name)

	# Empty sfx_name is safely ignored
	sfx_before = g._sfx_pool_index
	g.play_sfx("")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Empty sfx_name emits 0 SFX")

	# 3. Pure pentatonic ladder for card_play/attack_slash, attack_heavy exempt from 2.0x octave scaling
	g.begin_battle(0)
	await _settle(1)
	g.combat.state["turn_combo_count"] = 3
	g.play_sfx("card_play", 0.08, 0.0)
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.25, 0.0001, "card_play combo=3 uses exact pentatonic 1.25 (zero jitter)")
	g.play_sfx("attack_slash", 0.08, 0.0)
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.25, 0.0001, "attack_slash combo=3 uses exact pentatonic 1.25 (zero jitter)")
	g.combat.state["turn_combo_count"] = 6
	g.play_sfx("attack_heavy", 0.04, 0.0)
	assert_lte(_last_sfx_player(g).pitch_scale, 1.10, "attack_heavy exempt from 2.0x octave scaling (got %.3f)" % _last_sfx_player(g).pitch_scale)

	# 4. Missing combat event SFX coverage
	sfx_before = g._sfx_pool_index
	g._battle_screen._combat_event("shatter", {"enemy": 0, "amount": 8})
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "shatter plays 1 SFX")
	assert_true("sfx_resonance_sunder.wav" in _last_sfx_path(g), "shatter plays resonance_sunder")
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.0001, "shatter tonal pitch == 1.0")

	sfx_before = g._sfx_pool_index
	g._battle_screen._combat_event("dodge", {"enemy": 0})
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "dodge plays 1 SFX")
	assert_true("sfx_tab_switch.wav" in _last_sfx_path(g), "dodge plays tab_switch")

	sfx_before = g._sfx_pool_index
	g._battle_screen._combat_event("mirror_shield_blocked", {})
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "mirror_shield_blocked plays 1 SFX")
	assert_true("sfx_shield_gain.wav" in _last_sfx_path(g), "mirror_shield_blocked plays shield_gain")
	assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.0001, "mirror_shield_blocked tonal pitch == 1.0")

	sfx_before = g._sfx_pool_index
	g._battle_screen._combat_event("boss_mechanic", {"kind": "undying", "enemy": 0})
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "undying boss_mechanic plays 1 SFX")
	assert_true("sfx_boss_phase2.wav" in _last_sfx_path(g), "undying plays boss_phase2")

	# 5. Orphaned battle_tension_music cleanup on battle-to-battle stream switches
	g._play_music(true, 0)
	g._set_boss_phase_music(true)
	assert_true(g.battle_tension_music.playing, "battle_tension_music active in stage 0")
	g._play_music(true, 4)
	assert_false(g._boss_phase_music_active, "battle-to-battle switch clears _boss_phase_music_active")
	assert_false(g._low_hp_tension_active, "battle-to-battle switch clears _low_hp_tension_active")
	await get_tree().create_timer(SpiritGame.MUSIC_CROSSFADE_SEC + 0.15).timeout
	assert_false(g.battle_tension_music.playing, "battle_tension_music stopped cleanly after battle-to-battle crossfade")
	g._leave_battle()
	await _settle(1)

	# 6. Economy claim SFX coverage (login, quest, achievement)
	g.profile.login_reward = {"days": [1, 2, 3], "claimed": []}
	sfx_before = g._sfx_pool_index
	g._claim_login_reward(0)
	assert_true(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()) >= 1, "_claim_login_reward plays SFX")
	assert_true("sfx_coin.wav" in _last_sfx_path(g), "_claim_login_reward plays coin SFX")

	g.profile.daily_quests = [{"id": "q_m32", "type": "win_battles", "progress": 1, "target": 1, "reward": 25, "claimed": false}]
	g.profile.season_pass = {"season_id": 1, "xp": 150, "claimed_free": [], "claimed_premium": [], "is_premium": false}
	sfx_before = g._sfx_pool_index
	g._claim_quest("daily_quests", "q_m32")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "_claim_quest plays coin immediately and defers level-up buff")
	assert_true("sfx_coin.wav" in _last_sfx_path(g), "_claim_quest immediate SFX is coin")
	await get_tree().create_timer(0.22).timeout
	assert_true("sfx_buff.wav" in _last_sfx_path(g), "Deferred Season Pass level-up plays staggered buff SFX")

	g.profile.achievements_unlocked = {}
	g.profile.lifetime_stats = {"win_battles": 100}
	sfx_before = g._sfx_pool_index
	g._refresh_achievements()
	assert_true(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()) >= 1, "_refresh_achievements plays buff SFX")
	assert_true("sfx_buff.wav" in _last_sfx_path(g), "_refresh_achievements plays buff")

	# 7. Single-fire locked buttons (empty click_sfx + sfx_error.wav only, delta == 1)
	g.profile.unlocked = 0
	g.battle_speed = 1.0
	g.auto_battle_active = false
	g.begin_battle(0)
	await _settle(1)
	var speed_btn: Button = g.root.find_child("SpeedToggle", true, false) as Button
	var auto_btn: Button = g.root.find_child("AutoBattleToggle", true, false) as Button
	assert_not_null(speed_btn, "Locked SpeedToggle exists")
	assert_not_null(auto_btn, "Locked AutoBattleToggle exists")
	if speed_btn != null:
		sfx_before = g._sfx_pool_index
		speed_btn.pressed.emit()
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "Locked SpeedToggle emits exactly 1 SFX (no double button+error)")
		assert_true("sfx_error.wav" in _last_sfx_path(g), "Locked SpeedToggle emits sfx_error.wav")
	if auto_btn != null:
		sfx_before = g._sfx_pool_index
		auto_btn.pressed.emit()
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "Locked AutoBattleToggle emits exactly 1 SFX")
		assert_true("sfx_error.wav" in _last_sfx_path(g), "Locked AutoBattleToggle emits sfx_error.wav")
	g._leave_battle()
	await _settle(1)

	g.show_camp()
	await _settle(1)
	var titles_sec: Node = g.root.find_child("PrestigeTitlesSection", true, false)
	assert_not_null(titles_sec, "PrestigeTitlesSection exists")
	var locked_title_btn: Button = null
	if titles_sec != null:
		for ch in titles_sec.find_children("*", "Button", true, false):
			var b := ch as Button
			if b != null and bool(b.get_meta("locked", false)):
				locked_title_btn = b
				break
	assert_not_null(locked_title_btn, "Found locked Prestige Title button")
	if locked_title_btn != null:
		sfx_before = g._sfx_pool_index
		locked_title_btn.pressed.emit()
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "Locked Prestige Title emits exactly 1 SFX")
		assert_true("sfx_error.wav" in _last_sfx_path(g), "Locked Prestige Title emits sfx_error.wav")

	# Direct _bind_touch_guard empty click_sfx check
	var dummy_btn := Button.new()
	g.root.add_child(dummy_btn)
	var dummy_called := [false]
	g._bind_touch_guard(dummy_btn, func(): dummy_called[0] = true, 14.0, "")
	sfx_before = g._sfx_pool_index
	dummy_btn.pressed.emit()
	assert_true(dummy_called[0], "Dummy button callback ran")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Empty click_sfx emits 0 click SFX")

	# 8. play_sfx_delayed() shutdown safety (zero playback after shutdown_for_exit)
	g.play_sfx_delayed("coin", 0.08, 0.04, -1.5)
	g.shutdown_for_exit()
	await get_tree().create_timer(0.14).timeout
	assert_eq(g._sfx_pool.size(), 0, "play_sfx_delayed safely aborted after shutdown_for_exit")

# ==============================================================================
# PILLAR 4: Visual Hierarchy, Zero-Shift Deck Scroll, Map Plaque & Typography
# ==============================================================================

func test_pillar4_deck_scroll_gutters_palette_plaque_challenges_and_codex_milestones():
	var g := _make_game("en")

	# 1. Zero-shift non-overlapping DeckElementScrollWrap HBox gutters
	g.show_deck()
	await _settle(1)
	g.deck_tools_expanded = true
	g.show_deck()
	await _settle(2)
	var wrap := g.root.find_child("DeckElementScrollWrap", true, false) as HBoxContainer
	var left_gutter := g.root.find_child("DeckElementScrollLeftGutter", true, false) as Control
	var right_gutter := g.root.find_child("DeckElementScrollRightGutter", true, false) as Control
	var elem_scroll := g.root.find_child("DeckElementScroll", true, false) as TouchScrollContainer
	var hint_l := g.root.find_child("DeckElementScrollHintLeft", true, false) as Control
	var hint_r := g.root.find_child("DeckElementScrollHintRight", true, false) as Control
	assert_not_null(wrap, "DeckElementScrollWrap is an HBoxContainer")
	assert_not_null(left_gutter, "DeckElementScrollLeftGutter exists")
	assert_not_null(right_gutter, "DeckElementScrollRightGutter exists")
	assert_not_null(elem_scroll, "DeckElementScroll exists")
	if wrap != null and left_gutter != null and right_gutter != null and elem_scroll != null:
		assert_true(left_gutter.visible and right_gutter.visible, "Both gutters always visible")
		assert_false(hint_l.visible, "Left hint pill hidden at scroll=0")
		assert_true(hint_r.visible, "Right hint pill visible at scroll=0")
		var w0: float = elem_scroll.size.x
		assert_gt(w0, 200.0, "DeckElementScroll has usable width")
		# Non-overlap between gutters and DeckElementScroll
		assert_false(left_gutter.get_global_rect().intersects(elem_scroll.get_global_rect()), "Left gutter does not overlap DeckElementScroll")
		assert_false(right_gutter.get_global_rect().intersects(elem_scroll.get_global_rect()), "Right gutter does not overlap DeckElementScroll")
		elem_scroll.scroll_horizontal = 120
		await _settle(2)
		assert_true(left_gutter.visible and right_gutter.visible, "Both gutters stay visible after scroll")
		assert_almost_eq(elem_scroll.size.x, w0, 0.5, "DeckElementScroll width never shifts on scroll")

	# 2. AutoBattleToggle active-jade parity (initial + live toggle) & locked slate borders
	g.profile.unlocked = 20
	g.auto_battle_active = false
	g.begin_battle(0)
	await _settle(2)
	var auto_btn: Button = g.root.find_child("AutoBattleToggle", true, false) as Button
	assert_not_null(auto_btn, "Unlocked AutoBattleToggle exists")
	if auto_btn != null:
		var sb_off := auto_btn.get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(sb_off.border_color, SpiritGame.BTN_BORDER_SLATE, "Inactive AutoBattleToggle uses BTN_BORDER_SLATE")
		auto_btn.pressed.emit()
		await _settle(1)
		var sb_on := auto_btn.get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(sb_on.bg_color, SpiritGame.BTN_ACTIVE_JADE, "Active AutoBattleToggle uses BTN_ACTIVE_JADE")
		assert_eq(sb_on.border_color, SpiritGame.GOLD, "Active AutoBattleToggle uses GOLD border")
		assert_eq(sb_on.border_width_left, 2, "Active AutoBattleToggle uses 2px border")
	g.auto_battle_active = false
	g._leave_battle()
	await _settle(1)

	# 3. RewardsScreen harmonized VictoryCardBtn + slate secondary buttons
	g.show_reward_details()
	await _settle(1)
	var vic_btn: Button = g.root.find_child("VictoryCardBtn", true, false) as Button
	var chron_btn: Button = g.root.find_child("BattleChronicleBtn", true, false) as Button
	assert_not_null(vic_btn, "VictoryCardBtn exists")
	assert_not_null(chron_btn, "BattleChronicleBtn exists")
	if vic_btn != null:
		var vsb := vic_btn.get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(vsb.bg_color, SpiritGame.BTN_ACTIVE_JADE, "VictoryCardBtn harmonized to BTN_ACTIVE_JADE")
	if chron_btn != null:
		var csb := chron_btn.get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(csb.border_color, SpiritGame.BTN_BORDER_SLATE, "BattleChronicleBtn uses BTN_BORDER_SLATE")

	# 4. Map ChapterPlaqueBackdrop (index 0, MOUSE_FILTER_IGNORE, >= 4.5:1 WCAG AA for all 10 tints over white sky) + softened guest login
	g.profile.account = {}
	g.show_map()
	await _settle(2)
	var plaque: Control = g.root.find_child("ChapterPlaque", true, false) as Control
	var backdrop: Panel = g.root.find_child("ChapterPlaqueBackdrop", true, false) as Panel
	assert_not_null(plaque, "ChapterPlaque exists")
	assert_not_null(backdrop, "ChapterPlaqueBackdrop exists")
	if plaque != null and backdrop != null:
		assert_eq(backdrop.get_parent(), plaque, "ChapterPlaqueBackdrop is child of ChapterPlaque")
		assert_eq(backdrop.get_index(), 0, "ChapterPlaqueBackdrop is child index 0")
		assert_eq(backdrop.mouse_filter, Control.MOUSE_FILTER_IGNORE, "ChapterPlaqueBackdrop is MOUSE_FILTER_IGNORE")
		var pbsb := backdrop.get_theme_stylebox("panel") as StyleBoxFlat
		assert_not_null(pbsb, "ChapterPlaqueBackdrop has StyleBoxFlat")
		if pbsb != null:
			# Worst-case bright mountain sky = pure white behind the semi-transparent plaque backdrop
			var eff_bg: Color = _blend_over(pbsb.bg_color, Color.WHITE)
			assert_gte(g.contrast_ratio(Color("fff8eb"), eff_bg), 4.5, "Chapter title #fff8eb >= 4.5:1 over ChapterPlaqueBackdrop on white sky")
			for ti in SpiritGame.CHAPTER_TINTS.size():
				var tint: Color = SpiritGame.CHAPTER_TINTS[ti]
				var ratio: float = g.contrast_ratio(tint, eff_bg)
				assert_gte(ratio, 4.5, "CHAPTER_TINTS[%d] contrast %.2f >= 4.5:1 over ChapterPlaqueBackdrop" % [ti, ratio])

	var login_btn: Button = g.root.find_child("HeaderLoginBtn", true, false) as Button
	assert_not_null(login_btn, "HeaderLoginBtn exists")
	if login_btn != null:
		var lsb := login_btn.get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(lsb.bg_color, Color("17343b"), "Guest HeaderLoginBtn uses calm ink-jade #17343b")
		assert_eq(lsb.border_color, Color("b89658"), "Guest HeaderLoginBtn uses antique-gold hairline #b89658")

	# 5. Challenges "◈ " prefix + active BTN_ACTIVE_JADE
	g.show_challenges()
	await _settle(2)
	for band in ["daily", "competitive", "endgame", "practice"]:
		var dbtn: Button = g.root.find_child("ChallengeDock_%s" % band, true, false) as Button
		assert_not_null(dbtn, "ChallengeDock_%s exists" % band)
		if dbtn != null:
			assert_true(dbtn.text.begins_with("◈ "), "ChallengeDock_%s uses '◈ ' prefix: '%s'" % [band, dbtn.text])
	var daily_dock: Button = g.root.find_child("ChallengeDock_daily", true, false) as Button
	if daily_dock != null:
		var dsb := daily_dock.get_theme_stylebox("normal") as StyleBoxFlat
		assert_eq(dsb.bg_color, SpiritGame.BTN_ACTIVE_JADE, "Active ChallengeDock uses BTN_ACTIVE_JADE")

	# 6. Codex 2-line MilestoneBtn_50/80/100 reward previews in both en and zh-Hans (no overflow)
	for lang_code: String in ["en", "zh-Hans"]:
		g.lang = lang_code
		g.profile.language = lang_code
		g.profile.compendium_discovered = {}
		g.profile.compendium_milestones_claimed = []
		g.show_compendium()
		await _settle(2)
		for target in [50, 80, 100]:
			var mbtn: Button = g.root.find_child("MilestoneBtn_%d" % target, true, false) as Button
			assert_not_null(mbtn, "[%s] MilestoneBtn_%d exists" % [lang_code, target])
			if mbtn != null:
				assert_true(bool(mbtn.get_meta("locked", false)), "[%s] MilestoneBtn_%d locked meta == true" % [lang_code, target])
				assert_gte(mbtn.custom_minimum_size.y, 46.0, "[%s] MilestoneBtn_%d height >= 46" % [lang_code, target])
				var holder := mbtn.find_child("MilestoneContentHolder", true, false) as Control
				var preview := mbtn.find_child("MilestoneRewardPreview", true, false) as Label
				assert_not_null(holder, "[%s] MilestoneBtn_%d has MilestoneContentHolder" % [lang_code, target])
				assert_not_null(preview, "[%s] MilestoneBtn_%d has MilestoneRewardPreview" % [lang_code, target])
				if preview != null and g.font_cjk != null and mbtn.size.x > 0.0:
					var fs: int = preview.get_theme_font_size("font_size")
					var tw: float = g.font_cjk.get_string_size(preview.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
					assert_lte(tw, mbtn.size.x - 6.0,
						"[%s] MilestoneBtn_%d preview '%s' width (%.1f) fits button width (%.1f)" % [lang_code, target, preview.text, tw, mbtn.size.x])

	_cleanup_game(g)
