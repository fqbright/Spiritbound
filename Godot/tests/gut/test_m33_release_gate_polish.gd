extends GutTest

# Milestone #033 Final Polish & Release Gate Regression Suite:
# - Pillar 1: Paid overcapped stamina (150/100) reload persistence + out-of-range clamping,
#             canonical _claim_single_achievement() validation (rejects locked/unknown/duplicate/spoofed Jade),
#             push.stamina.body 100/100 copy in en & zh-Hans, hidden/disabled empty CombatEffectsInspectBtn.
# - Pillar 2: 5 intact 780x1688 battle_arena_0..4.jpg + 1:1 AtlasTexture crop (0,344,780,1344)->(0,0,390,672),
#             BattleArenaBottomFeather (y=556..672), grounded floor shades (y=175/268/474) & enemy_area=236px,
#             Camp rounded clipped Panel HeroSpotlightStageHolder (0.66 bg alpha, <=0.48 vignette) +
#             HeroQuickActiveBadge on active hero with zero lock badges on inactive heroes,
#             Season Pass 32x32 framed reward icons & zero horizontal overflow in both single & dual track (en/zh-Hans).
# - Pillar 3: TONAL_SFX includes turn_start/coin/chest_open at pitch_scale == 1.0,
#             equal-power BGM crossfade math (midpoint RMS sum == 1.0), mid-crossfade re-entry safety,
#             -52 dB tension drum entry, staggered Mystery Pack SFX, and single-fire SFX across Map/Pills/Treasury/Shop/Camp/Cutscenes.
# - Pillar 4: Zero-overlap ChapterPlaque (y=120..166) & MapBackToCurrentBtn (y=174..218 opposite Stage 5)
#             against all Stage 1-5 pins (including Great Boss ch 9/19/29/39/49) & MapRightActionRail across all 50 chapters,
#             5-card hand fan margins (span_min=14, span_max=240, step=56.5, Card 0 cost badge inside viewport),
#             non-lethal PassTurnLeakBadge LeakDamageIcon within 390px, and ShopRestockHeaderBar + Featured Cards first.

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
	PurchaseService.clear_provider()
	TouchScrollContainer.is_any_dragging = false
	TouchScrollContainer.last_drag_finish_msec = 0
	await get_tree().process_frame
	await get_tree().process_frame

func after_all():
	content.clear_custom_cards()
	PurchaseService.clear_provider()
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
	g.profile.account = {"id": "m33-test", "name": "Tester"}
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true, "rune_resonance": true}
	g.profile.first_battle_hint_seen = true
	g.profile.first_card_drag_hint_seen = true
	g.profile.intro_seen = true
	g.profile.gold = 999
	g.profile.spirit_jade = 99
	g.profile.spirit_dust = 999
	g.profile.unlocked = 249
	g.muted = false
	g.profile.music_muted = false
	g.profile.music_volume = 1.0
	g.sfx_muted = false
	g.profile.sfx_muted = false
	g.profile.sfx_volume = 1.0
	g.test_seed_override = 33033
	g.test_day_override = 20060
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
	var p: AudioStreamPlayer = _last_sfx_player(g)
	if p == null or p.stream == null:
		return ""
	return str(p.stream.resource_path)

func _collect_controls(node: Node, out: Array) -> void:
	if node is Control:
		out.append(node)
	for child in node.get_children():
		_collect_controls(child, out)

# =========================================================================
# PILLAR 1: Gameplay, Paid-Stamina Integrity & Validation Guards
# =========================================================================

func test_pillar1_stamina_achievements_copy_and_empty_effects_guard():
	var g := _make_game("en")
	await _settle(2)

	# 1.1 Paid overcapped stamina (150/100) persists across SpiritSave.write + load_profile
	assert_eq(SpiritSave.STAMINA_OVERCAP_MAX, SpiritGame.STAMINA_OVERCAP_MAX, "SpiritSave.STAMINA_OVERCAP_MAX matches SpiritGame (150)")
	var now_sec: int = int(Time.get_unix_time_from_system())
	var p150: Dictionary = SpiritSave.defaults(content)
	p150.stamina = {"current": 150, "max": 100, "last_regen_time": now_sec}
	SpiritSave.write(p150)
	var r150: Dictionary = SpiritSave.load_profile(content)
	assert_eq(int(r150.stamina.current), 150, "Paid overcapped stamina 150/100 survives reload losslessly")
	assert_eq(int(r150.stamina.max), 100, "Stamina max remains 100 after reload")

	g.profile = r150
	g._ensure_stamina_current()
	assert_eq(int(g.profile.stamina.current), 150, "_ensure_stamina_current preserves overcapped 150/100 stamina")

	# Out-of-range clamping: 200 -> 150, -5 -> 0
	var p200: Dictionary = SpiritSave.defaults(content)
	p200.stamina = {"current": 200, "max": 100, "last_regen_time": now_sec}
	SpiritSave.write(p200)
	var r200: Dictionary = SpiritSave.load_profile(content)
	assert_eq(int(r200.stamina.current), 150, "Corrupted stamina 200 clamps to STAMINA_OVERCAP_MAX (150)")

	var pneg: Dictionary = SpiritSave.defaults(content)
	pneg.stamina = {"current": -5, "max": 100, "last_regen_time": now_sec}
	SpiritSave.write(pneg)
	var rneg: Dictionary = SpiritSave.load_profile(content)
	assert_eq(int(rneg.stamina.current), 0, "Corrupted stamina -5 clamps to 0")

	# 1.2 Canonical Achievement Claim Validation
	g.profile = SpiritSave.defaults(content)
	g.profile.spirit_jade = 50
	g.profile.achievements_unlocked = {}
	g.profile.achievements_claimed = {}
	var first_ach: Dictionary = SpiritContent.ACHIEVEMENTS[0]
	var first_id: String = str(first_ach.id)
	var expected_jade: int = g._camp_screen._ach_reward_jade(str(first_ach.get("tier", "bronze")))

	# Rejects locked achievement
	var sfx_before: int = g._sfx_pool_index
	g._camp_screen._claim_single_achievement(first_id, 9999)
	assert_eq(int(g.profile.spirit_jade), 50, "Locked achievement claim awards 0 Jade")
	assert_false(bool(g.profile.achievements_claimed.get(first_id, false)), "Locked achievement not marked claimed")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Locked achievement claim emits 0 SFX")

	# Rejects unknown achievement ID even if injected into achievements_unlocked
	g.profile.achievements_unlocked["fake_bogus_ach"] = true
	sfx_before = g._sfx_pool_index
	g._camp_screen._claim_single_achievement("fake_bogus_ach", 9999)
	assert_eq(int(g.profile.spirit_jade), 50, "Unknown achievement ID awards 0 Jade")
	assert_false(bool(g.profile.achievements_claimed.get("fake_bogus_ach", false)), "Unknown achievement ID not marked claimed")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Unknown achievement ID emits 0 SFX")

	# Unlocked canonical achievement ignores spoofed _reward_jade and awards canonical tier Jade
	g.profile.achievements_unlocked[first_id] = true
	sfx_before = g._sfx_pool_index
	g._camp_screen._claim_single_achievement(first_id, 99999)
	assert_eq(int(g.profile.spirit_jade), 50 + expected_jade, "Unlocked achievement awards canonical tier Jade (%d), ignoring spoofed 99999" % expected_jade)
	assert_true(bool(g.profile.achievements_claimed.get(first_id, false)), "Unlocked achievement marked claimed")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "Valid achievement claim emits 1 SFX")

	# Duplicate claim rejected
	sfx_before = g._sfx_pool_index
	g._camp_screen._claim_single_achievement(first_id, 99999)
	assert_eq(int(g.profile.spirit_jade), 50 + expected_jade, "Duplicate achievement claim awards 0 Jade")
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Duplicate achievement claim emits 0 SFX")

	# 1.3 push.stamina.body copy in both locales
	var zh_push: String = content.ui("push.stamina.body", "zh-Hans")
	var en_push: String = content.ui("push.stamina.body", "en")
	assert_true("100/100" in zh_push and "灵力" in zh_push, "zh-Hans push.stamina.body uses 100/100 and 灵力")
	assert_false("120/120" in zh_push, "zh-Hans push.stamina.body has no stale 120/120")
	assert_true("100/100" in en_push, "en push.stamina.body uses 100/100")
	assert_false("120/120" in en_push, "en push.stamina.body has no stale 120/120")

	# 1.4 Empty CombatEffectsInspectBtn hidden, disabled, MOUSE_FILTER_IGNORE, 0 SFX & 0 modal
	g.profile = SpiritSave.defaults(content)
	g.profile.tutorial_seen = true
	g.profile.first_battle_hint_seen = true
	g.profile.first_card_drag_hint_seen = true
	g.profile.relics = []
	g.profile.equipment_slots = {}
	g.profile.combat_consumables = {}
	g.begin_battle(0)
	g.combat.state["weather_affix"] = ""
	g.combat.state["relic_resonances"] = []
	g.combat.state["active_hexagram"] = ""
	g.combat.state.player.shield = 0
	g.combat.state.player.focus = 0
	g.combat.state.player.strength = 0
	g.combat.state.player.burn = 0
	g.combat.state.player.thorns = 0
	g.combat.state.player.weak = 0
	g.combat.state.player.vulnerable = 0
	g.combat.state.player.no_heal = 0
	for ed: Dictionary in g.combat.state.enemies:
		ed.shield = 0; ed.burn = 0; ed.poison = 0; ed.stun = 0; ed.vulnerable = 0; ed.weak = 0
	g.active_modifier = {}
	g.show_battle()
	await _settle(2)

	var inspect_empty: Button = g.root.find_child("CombatEffectsInspectBtn", true, false) as Button
	assert_not_null(inspect_empty, "CombatEffectsInspectBtn node exists")
	if inspect_empty != null:
		assert_false(inspect_empty.visible, "Empty CombatEffectsInspectBtn is hidden")
		assert_true(inspect_empty.disabled, "Empty CombatEffectsInspectBtn is disabled")
		assert_eq(inspect_empty.mouse_filter, Control.MOUSE_FILTER_IGNORE, "Empty CombatEffectsInspectBtn is MOUSE_FILTER_IGNORE")
		sfx_before = g._sfx_pool_index
		inspect_empty.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 0, "Empty CombatEffectsInspectBtn emits 0 SFX even on programmatic pressed")
		assert_null(g.overlay.find_child("CombatEffectsModal", true, false), "Empty CombatEffectsInspectBtn opens 0 CombatEffectsModal")

	# Active effects: visible, enabled, >=44x44, CombatEffectsHintBadge adjacent & within 390px, opens modal
	g.combat.state.player.shield = 12
	g.show_battle()
	await _settle(2)
	var inspect_active: Button = g.root.find_child("CombatEffectsInspectBtn", true, false) as Button
	var hint_badge: Control = g.root.find_child("CombatEffectsHintBadge", true, false) as Control
	assert_not_null(inspect_active, "Active CombatEffectsInspectBtn exists")
	assert_not_null(hint_badge, "Active CombatEffectsHintBadge exists")
	if inspect_active != null:
		assert_true(inspect_active.visible and not inspect_active.disabled, "Active CombatEffectsInspectBtn is visible & enabled")
		assert_gte(inspect_active.size.x, 44.0, "Active CombatEffectsInspectBtn width >= 44")
		assert_gte(inspect_active.size.y, 44.0, "Active CombatEffectsInspectBtn height >= 44")
		if hint_badge != null:
			assert_lte(hint_badge.position.x, 154.0, "CombatEffectsHintBadge local x <= 154")
			assert_lte(hint_badge.get_global_rect().end.x, 390.0, "CombatEffectsHintBadge end.x <= 390")
		inspect_active.pressed.emit()
		await _settle(1)
		assert_not_null(g.overlay.find_child("CombatEffectsModal", true, false), "Active CombatEffectsInspectBtn opens CombatEffectsModal")

	g._leave_battle()
	await _settle(1)
	_cleanup_game(g)

# =========================================================================
# PILLAR 2: Grounded Battle Staging, Camp Spotlight & Season Pass Craft
# =========================================================================

func test_pillar2_grounded_arenas_camp_spotlight_and_season_pass():
	# 2.1 All 5 painted battle_arena_0..4.jpg untouched at 780x1688
	for i in range(5):
		var path := "res://assets/backgrounds/battle_arena_%d.jpg" % i
		assert_true(ResourceLoader.exists(path), "battle_arena_%d.jpg exists" % i)
		var tex: Texture2D = load(path)
		assert_not_null(tex, "battle_arena_%d.jpg loads" % i)
		if tex != null:
			assert_eq(tex.get_width(), 780, "battle_arena_%d.jpg width == 780" % i)
			assert_eq(tex.get_height(), 1688, "battle_arena_%d.jpg height == 1688" % i)

	var g := _make_game("en")
	await _settle(2)

	# Normal stage 0 battle staging
	g.begin_battle(0)
	await _settle(2)

	var bg_holder: Control = g.root.find_child("BattleBackgroundHolder", true, false) as Control
	var stage_bg: TextureRect = g.root.find_child("BattleStageBackground", true, false) as TextureRect
	var feather: TextureRect = g.root.find_child("BattleArenaBottomFeather", true, false) as TextureRect
	var wash: TextureRect = g.root.find_child("BattleTerrainWash", true, false) as TextureRect
	var horizon_mist: TextureRect = g.root.find_child("ArenaHorizonMist", true, false) as TextureRect
	var enemy_shade: TextureRect = g.root.find_child("EnemyArenaFloorShade", true, false) as TextureRect
	var hero_shade: TextureRect = g.root.find_child("HeroArenaFloorShade", true, false) as TextureRect

	assert_not_null(bg_holder, "BattleBackgroundHolder exists")
	if bg_holder != null:
		assert_true(bg_holder.clip_contents, "BattleBackgroundHolder clips contents")
	assert_not_null(stage_bg, "BattleStageBackground exists")
	if stage_bg != null:
		assert_true(stage_bg.texture is AtlasTexture, "BattleStageBackground uses 1:1 AtlasTexture crop")
		if stage_bg.texture is AtlasTexture:
			var at: AtlasTexture = stage_bg.texture as AtlasTexture
			assert_eq(at.region, Rect2(0.0, 344.0, 780.0, 1344.0), "BattleStageBackground AtlasTexture region is (0,344,780,1344)")
		assert_almost_eq(stage_bg.offset_bottom, 672.0, 0.5, "BattleStageBackground offset_bottom == 672.0")
		assert_almost_eq(stage_bg.modulate.a, 0.78, 0.01, "Normal BattleStageBackground alpha == 0.78")
	assert_not_null(wash, "BattleTerrainWash exists")
	if wash != null:
		assert_almost_eq(wash.modulate.a, 0.12, 0.01, "BattleTerrainWash alpha == 0.12")
	assert_not_null(feather, "BattleArenaBottomFeather exists")
	if feather != null and stage_bg != null:
		assert_eq(feather.mouse_filter, Control.MOUSE_FILTER_IGNORE, "BattleArenaBottomFeather ignores mouse")
		assert_eq(feather.get_index(), stage_bg.get_index() + 1, "BattleArenaBottomFeather sits immediately above BattleStageBackground")
		assert_almost_eq(feather.offset_top, 556.0, 0.5, "BattleArenaBottomFeather top == 556")
		assert_almost_eq(feather.offset_bottom, 672.0, 0.5, "BattleArenaBottomFeather bottom == 672")
	if horizon_mist != null:
		assert_almost_eq(horizon_mist.position.y, 175.0, 0.5, "ArenaHorizonMist y == 175")
		assert_almost_eq(horizon_mist.size.y, 160.0, 0.5, "ArenaHorizonMist height == 160")
	if enemy_shade != null:
		assert_almost_eq(enemy_shade.position.y, 268.0, 0.5, "EnemyArenaFloorShade y == 268")
		assert_almost_eq(enemy_shade.size.y, 82.0, 0.5, "EnemyArenaFloorShade height == 82")
	if hero_shade != null:
		assert_almost_eq(hero_shade.position.y, 474.0, 0.5, "HeroArenaFloorShade y == 474")
		assert_almost_eq(hero_shade.size.y, 56.0, 0.5, "HeroArenaFloorShade height == 56")

	# Enemy area height 236px, enemy box shifted +20px, total battle page stays within 844px viewport
	assert_false(g.enemy_boxes.is_empty(), "Battle spawns enemy boxes")
	if not g.enemy_boxes.is_empty():
		var ebox: Control = g.enemy_boxes[0] as Control
		var earea: Control = ebox.get_parent() as Control
		assert_almost_eq(earea.custom_minimum_size.y, 236.0, 0.5, "enemy_area min height == 236")
		assert_gte(ebox.position.y, -6.5, "Enemy box shifted down +20px")
		var page_vbox: Control = earea.get_parent() as Control
		assert_lte(page_vbox.get_combined_minimum_size().y, 776.0, "Battle page minimum vertical budget <= 776px")

	# Boss stage alpha == 0.72 and AtlasTexture intact
	g.begin_battle(4)
	await _settle(2)
	var boss_bg: TextureRect = g.root.find_child("BattleStageBackground", true, false) as TextureRect
	assert_not_null(boss_bg, "Boss BattleStageBackground exists")
	if boss_bg != null:
		assert_almost_eq(boss_bg.modulate.a, 0.72, 0.01, "Boss BattleStageBackground alpha == 0.72")
		assert_true(boss_bg.texture is AtlasTexture, "Boss BattleStageBackground uses AtlasTexture")
	g._leave_battle()
	await _settle(1)

	# 2.2 Camp Hero Spotlight Atmosphere & Active-vs-Inactive Switcher
	g.profile.hero_class = "fox_spirit"
	g.show_camp()
	await _settle(2)
	var holder: Node = g.root.find_child("HeroSpotlightStageHolder", true, false)
	assert_true(holder is Panel, "HeroSpotlightStageHolder upgraded to clipped Panel")
	if holder is Panel:
		var hp: Panel = holder as Panel
		assert_true(hp.clip_contents, "HeroSpotlightStageHolder clips contents")
		assert_eq(hp.mouse_filter, Control.MOUSE_FILTER_IGNORE, "HeroSpotlightStageHolder ignores mouse")
		assert_eq(hp.get_child(0).name, "HeroSpotlightSceneBg", "Child 0 == HeroSpotlightSceneBg")
		assert_eq(hp.get_child(1).name, "HeroSpotlightVignette", "Child 1 == HeroSpotlightVignette")
		assert_eq(hp.get_child(2).name, "HeroSpotlightBackdropHalo", "Child 2 == HeroSpotlightBackdropHalo")
		assert_eq(hp.get_child(3).name, "HeroSpotlightPedestalRing", "Child 3 == HeroSpotlightPedestalRing")
		assert_eq(hp.get_child(4).name, "HeroSpotlightContactShadow", "Child 4 == HeroSpotlightContactShadow")
		assert_eq(hp.get_child(5).name, "HeroPortraitHolder", "Child 5 == HeroPortraitHolder")
		var sbg: TextureRect = hp.get_child(0) as TextureRect
		var svig: TextureRect = hp.get_child(1) as TextureRect
		assert_gte(sbg.modulate.a, 0.62, "HeroSpotlightSceneBg alpha %.2f >= 0.62" % sbg.modulate.a)
		if svig.texture is GradientTexture2D:
			var gtex: GradientTexture2D = svig.texture as GradientTexture2D
			var outer_col: Color = gtex.gradient.colors[gtex.gradient.colors.size() - 1]
			assert_lte(outer_col.a, 0.48, "HeroSpotlightVignette outer alpha %.2f <= 0.48" % outer_col.a)

	for h_entry in content.HERO_CLASSES:
		var hid: String = str(h_entry.id)
		var h_btn: Button = g.root.find_child("HeroQuickSwitchBtn_%s" % hid, true, false) as Button
		assert_not_null(h_btn, "HeroQuickSwitchBtn_%s exists" % hid)
		if h_btn != null:
			var badge: Node = h_btn.find_child("HeroQuickActiveBadge", true, false)
			var port: TextureRect = h_btn.find_child("HeroQuickPortrait", true, false) as TextureRect
			assert_null(h_btn.find_child("LockBadge", true, false), "HeroQuickSwitchBtn_%s has zero misleading LockBadge" % hid)
			if hid == "fox_spirit":
				assert_not_null(badge, "Active HeroQuickSwitchBtn_fox_spirit has HeroQuickActiveBadge")
				assert_eq(port.modulate, Color.WHITE, "Active hero quick portrait is full brightness")
			else:
				assert_null(badge, "Inactive HeroQuickSwitchBtn_%s has no active badge" % hid)
				assert_lt(port.modulate.a, 0.90, "Inactive HeroQuickSwitchBtn_%s portrait gently muted" % hid)

	# 2.3 Season Pass Visual Track & Adaptive Single/Dual-Track Layout (en & zh-Hans)
	g.profile.season_pass = {"xp": 1200, "claimed_free": [], "claimed_premium": [], "is_premium": false}
	for mode_idx in range(2):
		var dual: bool = mode_idx == 1
		if dual:
			g.profile.season_pass["is_premium"] = true
			g.profile.season_pass["verified_receipt"] = {"entitlement": PurchaseService.ENTITLEMENT_SEASON_PASS, "verified_at": int(Time.get_unix_time_from_system())}
		else:
			g.profile.season_pass["is_premium"] = false
			g.profile.season_pass.erase("verified_receipt")
		for lang_code in ["en", "zh-Hans"]:
			g.lang = lang_code
			g.profile.language = lang_code
			g.show_season_pass()
			await _settle(2)
			var mode_lbl: String = "dual" if dual else "single"
			var tier1: Control = g.root.find_child("SeasonPassTier_1", true, false) as Control
			var icon1: Control = g.root.find_child("SeasonPassRewardIcon_free_1", true, false) as Control
			var node1: Control = g.root.find_child("SeasonPassTrackNode_1", true, false) as Control
			assert_not_null(tier1, "[%s/%s] SeasonPassTier_1 exists" % [mode_lbl, lang_code])
			assert_not_null(icon1, "[%s/%s] SeasonPassRewardIcon_free_1 exists" % [mode_lbl, lang_code])
			assert_not_null(node1, "[%s/%s] SeasonPassTrackNode_1 exists" % [mode_lbl, lang_code])
			if icon1 != null:
				assert_eq(icon1.custom_minimum_size, Vector2(32, 32), "[%s/%s] Reward icon is 32x32" % [mode_lbl, lang_code])
			var icon5: Control = g.root.find_child("SeasonPassRewardIcon_free_5", true, false) as Control
			assert_not_null(icon5, "[%s/%s] Rune tier SeasonPassRewardIcon_free_5 exists" % [mode_lbl, lang_code])
			if dual:
				var p_icon3: Control = g.root.find_child("SeasonPassRewardIcon_prem_3", true, false) as Control
				assert_not_null(p_icon3, "[%s/%s] Equip tier SeasonPassRewardIcon_prem_3 exists" % [mode_lbl, lang_code])
				if p_icon3 != null:
					assert_eq(p_icon3.custom_minimum_size, Vector2(32, 32), "[%s/%s] Premium icon is 32x32" % [mode_lbl, lang_code])
			# Check zero horizontal overflow across all 20 tiers on 390px
			var max_end_x: float = 0.0
			for tier_n in range(1, SpiritContent.SEASON_PASS_MAX_LEVEL + 1):
				var card: Control = g.root.find_child("SeasonPassTier_%d" % tier_n, true, false) as Control
				if card != null:
					max_end_x = maxf(max_end_x, card.get_global_rect().end.x)
			assert_lte(max_end_x, 390.5, "[%s/%s] All SeasonPass tiers fit within 390px (max end.x=%.1f)" % [mode_lbl, lang_code, max_end_x])

	_cleanup_game(g)

# =========================================================================
# PILLAR 3: Flagship Audio Mixing, Equal-Power Crossfades & Single-Fire SFX
# =========================================================================

func test_pillar3_audio_mixing_equal_power_and_single_fire_sfx():
	var g := _make_game("en")
	await _settle(2)

	# 3.1 TONAL_SFX includes turn_start, coin, chest_open at exact pitch_scale == 1.0
	for k in ["turn_start", "coin", "chest_open"]:
		assert_true(SpiritGame.TONAL_SFX.has(k), "TONAL_SFX contains '%s'" % k)
		g.play_sfx(k, 0.25, -2.0)
		assert_almost_eq(_last_sfx_player(g).pitch_scale, 1.0, 0.0001, "TONAL_SFX '%s' locked at pitch_scale == 1.0" % k)

	# 3.2 Equal-power BGM crossfade math: midpoint t=0.5 RMS sum == 1.0 (+-0.001)
	var mid_in_db: float = SpiritGame.equal_power_fade_in_db(0.5, 0.0)
	var mid_out_db: float = SpiritGame.equal_power_fade_out_db(0.5, 0.0)
	var rms_sum: float = sqrt(pow(db_to_linear(mid_in_db), 2.0) + pow(db_to_linear(mid_out_db), 2.0))
	assert_almost_eq(mid_in_db, -3.0103, 0.01, "equal_power_fade_in_db(0.5, 0.0) == -3.01 dB")
	assert_almost_eq(mid_out_db, -3.0103, 0.01, "equal_power_fade_out_db(0.5, 0.0) == -3.01 dB")
	assert_almost_eq(rms_sum, 1.0, 0.001, "Equal-power midpoint RMS sum == 1.0")
	assert_almost_eq(SpiritGame.equal_power_fade_in_db(0.0, -6.0), SpiritGame.MUSIC_SILENT_DB, 0.01, "fade_in(0) == silent floor")
	assert_almost_eq(SpiritGame.equal_power_fade_in_db(1.0, -6.0), -6.0, 0.01, "fade_in(1) == target_db")
	assert_almost_eq(SpiritGame.equal_power_fade_out_db(0.0, -6.0), -6.0, 0.01, "fade_out(0) == start_db")
	assert_almost_eq(SpiritGame.equal_power_fade_out_db(1.0, -6.0), SpiritGame.MUSIC_SILENT_DB, 0.01, "fade_out(1) == silent floor")

	# Mid-crossfade re-entry safety (incoming_needs_start == false while map_music is still fading out)
	g._play_music(false, 0)
	await get_tree().create_timer(0.10).timeout
	assert_true(g.map_music.playing, "map_music playing before battle entry")
	g._play_music(true, 0) # starts battle_music and fades out map_music
	await get_tree().create_timer(0.12).timeout
	assert_true(g.battle_music.playing, "battle_music playing mid-crossfade")
	assert_true(g.map_music.playing, "map_music still fading out mid-crossfade")
	# Re-enter _play_music(true, 0) while map_music is still fading out (incoming_needs_start == false)
	g._play_music(true, 0)
	await get_tree().create_timer(SpiritGame.MUSIC_CROSSFADE_SEC + 0.15).timeout
	assert_true(g.battle_music.playing, "battle_music remains playing after mid-crossfade re-entry")
	assert_false(g.map_music.playing, "map_music still finishes fading out and stops cleanly after mid-crossfade re-entry")

	# Click-free tension drum entry at -52.0 dB
	g._set_low_hp_tension_audio(false)
	g.battle_tension_music.stop()
	g.battle_tension_music.volume_db = SpiritGame.MUSIC_SILENT_DB
	g._set_low_hp_tension_audio(true)
	assert_true(g.battle_tension_music.playing, "battle_tension_music starts playing on low HP")
	assert_lte(g.battle_tension_music.volume_db, -51.5, "battle_tension_music starts at <= -52 dB (actual %.1f dB)" % g.battle_tension_music.volume_db)
	g._set_low_hp_tension_audio(false)

	# 3.3 Staggered Mystery Pack Opening SFX (chest_open on frame 0, card_draw staggered at 0.16s)
	g.profile.gold = 500
	var sfx_before: int = g._sfx_pool_index
	g._shop_deck_screen._buy_booster_pack(120, 12)
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "Mystery pack emits exactly 1 SFX on frame 0 (chest_open)")
	assert_true(_last_sfx_path(g).ends_with("sfx_chest_open.wav"), "Mystery pack frame-0 SFX is sfx_chest_open.wav")
	await get_tree().create_timer(0.24).timeout
	assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 2, "Mystery pack emits staggered 2nd SFX after 0.16s")
	assert_true(_last_sfx_path(g).ends_with("sfx_card_draw.wav"), "Mystery pack delayed SFX is sfx_card_draw.wav")

	# 3.4 Single-Fire SFX Hygiene across Map, Alchemy Pills, Treasury/Stamina, Shop/Craft/Temper/Foil/UpgradeStone, Achievements, Season Pass, Cutscenes
	# Map locked buttons (unlocked = 0)
	g.profile.unlocked = 0
	g.current_map_chapter = 0
	g.show_map()
	await _settle(2)
	for locked_btn_name in ["MapAutoPushBtn", "QuestButton", "CampButton"]:
		var lb: Button = g.root.find_child(locked_btn_name, true, false) as Button
		assert_not_null(lb, "%s exists on locked Map" % locked_btn_name)
		if lb != null:
			sfx_before = g._sfx_pool_index
			lb.pressed.emit()
			assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "Locked %s fires exactly 1 SFX" % locked_btn_name)
			assert_true(_last_sfx_path(g).ends_with("sfx_error.wav"), "Locked %s fires sfx_error.wav" % locked_btn_name)

	# Battle Alchemy Pills (modal Use & Quick Confirm, both success and else error fallback)
	g.profile.unlocked = 30
	g.profile.alchemy_pills = {"qi_pill": 3, "iron_shield_pill": 3}
	g.begin_battle(0)
	await _settle(2)
	g._battle_screen._show_combat_pill_modal()
	await _settle(1)
	var pill_use_btn: Button = g.overlay.find_child("CombatPillUseBtn_qi_pill", true, false) as Button
	assert_not_null(pill_use_btn, "CombatPillUseBtn_qi_pill exists")
	if pill_use_btn != null:
		sfx_before = g._sfx_pool_index
		pill_use_btn.pressed.emit()
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "CombatPillUseBtn_qi_pill emits exactly 1 SFX on success")

	# Else error fallback when g.resolving == true
	g.combat.state["pill_used_this_combat"] = false
	g._battle_screen._show_combat_pill_modal()
	await _settle(1)
	pill_use_btn = g.overlay.find_child("CombatPillUseBtn_qi_pill", true, false) as Button
	if pill_use_btn != null:
		g.resolving = true
		sfx_before = g._sfx_pool_index
		pill_use_btn.pressed.emit()
		g.resolving = false
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "CombatPillUseBtn else fallback emits 1 error SFX")
		assert_true(_last_sfx_path(g).ends_with("sfx_error.wav"), "CombatPillUseBtn else fallback plays sfx_error.wav")

	g.combat.state["pill_used_this_combat"] = false
	g._battle_screen._show_combat_quick_pill_confirm_modal("qi_pill")
	await _settle(1)
	var quick_confirm_btn: Button = g.overlay.find_child("CombatQuickPillConfirmBtn", true, false) as Button
	assert_not_null(quick_confirm_btn, "CombatQuickPillConfirmBtn exists")
	if quick_confirm_btn != null:
		g.resolving = true
		sfx_before = g._sfx_pool_index
		quick_confirm_btn.pressed.emit()
		g.resolving = false
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "CombatQuickPillConfirmBtn else fallback emits 1 error SFX")
		assert_true(_last_sfx_path(g).ends_with("sfx_error.wav"), "CombatQuickPillConfirmBtn else fallback plays sfx_error.wav")
	g._leave_battle()
	await _settle(1)

	# Treasury & Stamina modals
	g.profile.gold = 300
	g.profile.spirit_jade = 50
	g.profile.stamina = {"current": 50, "max": 100, "last_regen_time": int(Time.get_unix_time_from_system())}
	g.show_treasury_inspector()
	await _settle(1)
	for tbtn_name in ["TreasuryConvertDustBtn", "TreasuryConvertGoldBtn", "TreasuryRechargeStaminaBtn"]:
		var tb: Button = g.overlay.find_child(tbtn_name, true, false) as Button
		assert_not_null(tb, "%s exists" % tbtn_name)
		if tb != null:
			sfx_before = g._sfx_pool_index
			tb.pressed.emit()
			await _settle(1)
			assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "%s fires exactly 1 SFX" % tbtn_name)
	var tm_old: Node = g.overlay.get_node_or_null("TreasuryModal")
	if tm_old != null:
		tm_old.queue_free()
	await _settle(1)

	g.profile.stamina.current = 50
	g.show_stamina_modal()
	await _settle(1)
	var stam_btn: Button = g.overlay.find_child("StaminaRechargeBtn", true, false) as Button
	assert_not_null(stam_btn, "StaminaRechargeBtn exists")
	if stam_btn != null:
		sfx_before = g._sfx_pool_index
		stam_btn.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "StaminaRechargeBtn fires exactly 1 SFX")

	# Shop Restock (success & insufficient gold), Upgrade Stone confirm, Craft confirm, Temper confirm, Foil confirm
	g.shop_tab = "curated"
	g.profile.gold = 200
	g.show_shop()
	await _settle(2)
	var restock_btn: Button = g.root.find_child("ShopRestockBtn", true, false) as Button
	assert_not_null(restock_btn, "ShopRestockBtn exists")
	if restock_btn != null:
		sfx_before = g._sfx_pool_index
		restock_btn.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "ShopRestockBtn success fires exactly 1 SFX")
		assert_true(_last_sfx_path(g).ends_with("sfx_coin.wav"), "ShopRestockBtn success plays sfx_coin.wav")
	g.profile.gold = 0
	g.show_shop()
	await _settle(2)
	restock_btn = g.root.find_child("ShopRestockBtn", true, false) as Button
	if restock_btn != null:
		sfx_before = g._sfx_pool_index
		restock_btn.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "ShopRestockBtn insufficient gold fires exactly 1 error SFX")
		assert_true(_last_sfx_path(g).ends_with("sfx_error.wav"), "ShopRestockBtn insufficient gold plays sfx_error.wav")

	# ShopConfirmItem_upgrade_stone emits exactly 1 button SFX on confirm
	g.profile.gold = 500
	g.profile.upgraded_cards = []
	g.show_shop()
	await _settle(2)
	var upg_item_btn: Button = g.root.find_child("ShopSpecialtyBtn_upgrade_stone", true, false) as Button
	if upg_item_btn == null:
		# Invoke _confirm_purchase directly via _buy_consumable dialog path if button name differs
		g._shop_deck_screen._confirm_purchase("ShopConfirmItem_upgrade_stone", "Upgrade Stone", ["Test"], 80, 8, g.GOLD,
			func(): g._shop_deck_screen._buy_consumable({"id": "upgrade_stone"}, 80, 8, "Upgrade Stone"))
	else:
		upg_item_btn.pressed.emit()
	await _settle(1)
	var upg_confirm_btn: Button = g.overlay.find_child("ShopConfirmItem_upgrade_stoneConfirmBtn", true, false) as Button
	assert_not_null(upg_confirm_btn, "ShopConfirmItem_upgrade_stoneConfirmBtn exists")
	if upg_confirm_btn != null:
		sfx_before = g._sfx_pool_index
		upg_confirm_btn.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "ShopConfirmItem_upgrade_stoneConfirmBtn emits exactly 1 SFX")
		assert_true(_last_sfx_path(g).ends_with("sfx_button.wav"), "Upgrade Stone confirm emits sfx_button.wav")

	# Craft confirm
	g.shop_tab = "exchange"
	g.profile.spirit_dust = 500
	g.show_shop()
	await _settle(2)
	var craft_card_id: String = ""
	for c in content.cards:
		if str(c.get("rarity", "")) != "Starter" and str(c.get("rarity", "")) != "Curse":
			craft_card_id = str(c.id)
			break
	var craft_btn: Button = g.root.find_child("CraftBtn_%s" % craft_card_id, true, false) as Button
	assert_not_null(craft_btn, "CraftBtn exists")
	if craft_btn != null:
		craft_btn.pressed.emit()
		await _settle(1)
		var craft_ok: Button = g.overlay.find_child("ShopConfirmCraftConfirmBtn", true, false) as Button
		assert_not_null(craft_ok, "ShopConfirmCraftConfirmBtn exists")
		if craft_ok != null:
			sfx_before = g._sfx_pool_index
			craft_ok.pressed.emit()
			await _settle(1)
			assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "ShopConfirmCraftConfirmBtn fires exactly 1 SFX")

	# Temper Affix & Foil Confirm buttons
	var sample_card: Dictionary = content.card("strike")
	g.profile.spirit_dust = 500
	g.profile.foil_cards = []
	g._shop_deck_screen._request_temper_affix(sample_card)
	await _settle(1)
	var temper_ok: Button = g.overlay.find_child("TemperAffixConfirmBtn", true, false) as Button
	assert_not_null(temper_ok, "TemperAffixConfirmBtn exists")
	if temper_ok != null:
		sfx_before = g._sfx_pool_index
		temper_ok.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "TemperAffixConfirmBtn fires exactly 1 SFX")

	g._shop_deck_screen._request_foil_reforge(sample_card)
	await _settle(1)
	var foil_ok: Button = g.overlay.find_child("FoilConfirmBtn", true, false) as Button
	assert_not_null(foil_ok, "FoilConfirmBtn exists")
	if foil_ok != null:
		sfx_before = g._sfx_pool_index
		foil_ok.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "FoilConfirmBtn fires exactly 1 SFX")

	# Achievements & Season Pass single-fire SFX
	g.profile.achievements_unlocked = {str(SpiritContent.ACHIEVEMENTS[0].id): true, str(SpiritContent.ACHIEVEMENTS[1].id): true}
	g.profile.achievements_claimed = {}
	g.compendium_tab = "achievements"
	g.show_compendium()
	await _settle(2)
	var claim_ach_btn: Button = g.root.find_child("ClaimAchBtn_%s" % str(SpiritContent.ACHIEVEMENTS[0].id), true, false) as Button
	assert_not_null(claim_ach_btn, "ClaimAchBtn exists")
	if claim_ach_btn != null:
		sfx_before = g._sfx_pool_index
		claim_ach_btn.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "Single achievement Claim fires exactly 1 SFX")
	var claim_all_ach: Button = g.root.find_child("ClaimAllAchievementsBtn", true, false) as Button
	assert_not_null(claim_all_ach, "ClaimAllAchievementsBtn exists")
	if claim_all_ach != null:
		sfx_before = g._sfx_pool_index
		claim_all_ach.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "ClaimAllAchievementsBtn fires exactly 1 SFX")

	g.profile.season_pass = {"xp": 1000, "claimed_free": [], "claimed_premium": [], "is_premium": false}
	g.show_season_pass()
	await _settle(2)
	var claim_t1: Button = g.root.find_child("ClaimFreeTierBtn_1", true, false) as Button
	assert_not_null(claim_t1, "ClaimFreeTierBtn_1 exists")
	if claim_t1 != null:
		sfx_before = g._sfx_pool_index
		claim_t1.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "ClaimFreeTierBtn_1 fires exactly 1 SFX")
	var sp_claim_all: Button = g.root.find_child("SeasonPassClaimAllBtn", true, false) as Button
	assert_not_null(sp_claim_all, "SeasonPassClaimAllBtn exists")
	if sp_claim_all != null:
		sfx_before = g._sfx_pool_index
		sp_claim_all.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "SeasonPassClaimAllBtn fires exactly 1 frame-0 SFX")

	# Chapter Transition screen_btn emits 1 button SFX
	g._map_screen.show_chapter_transition(0, 1, func(): pass)
	await _settle(1)
	var trans_layer: Node = g.root.find_child("ChapterTransitionLayer", true, false)
	if trans_layer == null:
		for ch_n in g.root.get_children():
			if ch_n.get_child_count() > 0 and ch_n.get_child(0) is Button and (ch_n.get_child(0) as Button).flat:
				trans_layer = ch_n
				break
	assert_not_null(trans_layer, "ChapterTransition overlay exists")
	if trans_layer != null:
		var screen_btn: Button = trans_layer.get_child(0) as Button
		assert_not_null(screen_btn, "ChapterTransition screen_btn exists")
		if screen_btn != null:
			sfx_before = g._sfx_pool_index
			screen_btn.pressed.emit()
			await _settle(1)
			assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "ChapterTransition screen_btn emits 1 button SFX")
			assert_true(_last_sfx_path(g).ends_with("sfx_button.wav"), "ChapterTransition screen_btn plays sfx_button.wav")

	# IntroCutscene skip emits 1 button SFX
	var cutscene: IntroCutscene = g.play_intro_cutscene(func(): pass)
	await _settle(1)
	var skip_btn: Button = cutscene.find_child("IntroSkipBtn", true, false) as Button
	assert_not_null(skip_btn, "IntroSkipBtn exists")
	if skip_btn != null:
		sfx_before = g._sfx_pool_index
		skip_btn.pressed.emit()
		await _settle(1)
		assert_eq(_sfx_delta(sfx_before, g._sfx_pool_index, g._sfx_pool.size()), 1, "IntroCutscene skip emits 1 button SFX")
		assert_true(_last_sfx_path(g).ends_with("sfx_button.wav"), "IntroCutscene skip plays sfx_button.wav")

	_cleanup_game(g)

# =========================================================================
# PILLAR 4: Mobile Layout, Map Clearance, Hand Fan Margins & Shop Hierarchy
# =========================================================================

func test_pillar4_map_clearance_battle_fan_shop_hierarchy():
	var g := _make_game("en")
	await _settle(2)

	# 4.1 Zero-Overlap Map ChapterPlaque & MapBackToCurrentBtn across ALL 50 chapters
	var plaque_rect := Rect2((SpiritGame.MAP_WIDTH - 236.0) / 2.0, 120.0, 236.0, 46.0)
	var rail_rect := Rect2(SpiritGame.MAP_WIDTH - 62.0, 102.0, 50.0, 160.0)
	assert_false(plaque_rect.intersects(rail_rect), "ChapterPlaque clears MapRightActionRail horizontally")

	for ch in range(50):
		var wps: Array = SpiritGame.CHAPTER_PATH_WAYPOINTS[ch]
		assert_eq(wps.size(), 5, "Chapter %d has 5 waypoints" % ch)
		# Monotonicity bottom-to-top
		for s in range(4):
			assert_gt(float((wps[s] as Vector2).y), float((wps[s + 1] as Vector2).y), "Chapter %d stage %d below stage %d" % [ch, s + 1, s + 2])
		var stage5: Vector2 = wps[4]
		var back_x: float = 12.0 if stage5.x >= 195.0 else 202.0
		var back_rect := Rect2(back_x, 174.0, 116.0, 44.0)
		assert_false(back_rect.intersects(plaque_rect), "Ch %d MapBackToCurrentBtn clears ChapterPlaque" % ch)
		assert_false(back_rect.intersects(rail_rect), "Ch %d MapBackToCurrentBtn clears MapRightActionRail" % ch)
		for s_idx in range(5):
			var pt: Vector2 = wps[s_idx]
			var global_idx: int = ch * 5 + s_idx
			var kind: String = g.get_node_kind(global_idx)
			var is_boss: bool = content.is_boss_kind(kind)
			var is_great: bool = kind == "greatboss"
			var pin_size := Vector2(62.0, 54.0)
			if is_boss:
				pin_size = Vector2(84.0, 72.0) if is_great else Vector2(72.0, 62.0)
			var pin_rect := Rect2(pt.x - pin_size.x * 0.5, pt.y - 11.0 - pin_size.y, pin_size.x, pin_size.y)
			assert_false(plaque_rect.intersects(pin_rect), "Ch %d Stage %d pin clears ChapterPlaque" % [ch, s_idx + 1])
			assert_false(back_rect.intersects(pin_rect), "Ch %d Stage %d pin clears MapBackToCurrentBtn" % [ch, s_idx + 1])
			if s_idx == 4:
				assert_gte(pin_rect.position.y - plaque_rect.end.y, 25.0, "Ch %d Stage 5 pin has >=25px vertical clearance below ChapterPlaque" % ch)

	# Verify live Map rendering on both stage5_x >= 195 (Ch 0) and stage5_x < 195 (Ch 9 Great Boss)
	g.profile.position = 25 # Ch 5
	for test_ch in [0, 9]:
		g.current_map_chapter = test_ch
		g.show_map()
		await _settle(2)
		var plaque: Control = g.root.find_child("ChapterPlaque", true, false) as Control
		var back_btn: Control = g.root.find_child("MapBackToCurrentBtn", true, false) as Control
		assert_not_null(plaque, "Ch %d live ChapterPlaque exists" % test_ch)
		assert_not_null(back_btn, "Ch %d live MapBackToCurrentBtn exists" % test_ch)
		if plaque != null:
			assert_almost_eq(plaque.position.y, 120.0, 0.5, "Ch %d ChapterPlaque y == 120" % test_ch)
			assert_almost_eq(plaque.size.y, 46.0, 0.5, "Ch %d ChapterPlaque height == 46" % test_ch)
			assert_almost_eq(plaque.size.x, 236.0, 0.5, "Ch %d ChapterPlaque width == 236" % test_ch)
		if back_btn != null:
			var expected_bx: float = 12.0 if test_ch == 0 else 202.0
			assert_almost_eq(back_btn.position.x, expected_bx, 0.5, "Ch %d MapBackToCurrentBtn anchored opposite Stage 5 (x=%.1f)" % [test_ch, expected_bx])
			assert_almost_eq(back_btn.position.y, 174.0, 0.5, "Ch %d MapBackToCurrentBtn y == 174" % test_ch)

	# 4.2 Battle 5-Card Hand Fan Margins & PassTurnLeakBadge Clarity
	g.profile.one_handed_mode = "off"
	g.begin_battle(0)
	# Ensure exact 5 cards in hand and non-lethal incoming enemy damage
	while g.combat.state.hand.size() > 5:
		g.combat.state.hand.pop_back()
	while g.combat.state.hand.size() < 5:
		g.combat.state.hand.append({"card_id": "strike", "uid": 900 + g.combat.state.hand.size()})
	g.combat.state.player.health = 80
	g.combat.state.player.max_health = 80
	g.combat.state.player.shield = 0
	if not g.combat.state.enemies.is_empty():
		g.combat.state.enemies[0].intent = {"kind": "attack", "amount": 12, "hits": 1}
		for ei in range(1, g.combat.state.enemies.size()):
			g.combat.state.enemies[ei].health = 0
	g.show_battle()
	await _settle(2)

	var fan_cards: Array = []
	var all_ctrls: Array = []
	_collect_controls(g.root, all_ctrls)
	for c in all_ctrls:
		if c is HandCard:
			fan_cards.append(c)
	assert_eq(fan_cards.size(), 5, "5-card hand rendered")
	if fan_cards.size() == 5:
		var x0: float = (fan_cards[0] as HandCard).home_pos.x
		var x1: float = (fan_cards[1] as HandCard).home_pos.x
		var x2: float = (fan_cards[2] as HandCard).home_pos.x
		var x4: float = (fan_cards[4] as HandCard).home_pos.x
		assert_almost_eq(x0, 14.0, 0.1, "5-card fan span_min == 14.0")
		assert_almost_eq(x4, 240.0, 0.1, "5-card fan span_max == 240.0")
		assert_almost_eq(x1 - x0, 56.5, 0.1, "5-card fan uniform step == 56.5px")
		assert_almost_eq(x2 - x1, 56.5, 0.1, "5-card fan step uniform across adjacent pairs")
		var cost_badge: Control = (fan_cards[0] as HandCard).find_child("CardCostBadge", true, false) as Control
		if cost_badge != null:
			assert_eq(cost_badge.position, Vector2(-3.0, -4.0), "Card 0 cost_badge positioned at (-3, -4)")
			assert_gte(cost_badge.get_global_rect().position.x, 0.0, "Card 0 cost_badge stays inside left viewport edge")

	var leak_badge: Control = g.root.find_child("PassTurnLeakBadge", true, false) as Control
	assert_not_null(leak_badge, "Non-lethal PassTurnLeakBadge present")
	if leak_badge != null:
		var leak_icon: GameIcon = leak_badge.find_child("LeakDamageIcon", true, false) as GameIcon
		assert_not_null(leak_icon, "Non-lethal PassTurnLeakBadge renders sword LeakDamageIcon")
		if leak_icon != null:
			assert_eq(leak_icon.kind, "sword", "LeakDamageIcon is a sword vector icon")
		assert_lte(leak_badge.get_global_rect().end.x, 390.0, "Non-lethal PassTurnLeakBadge fits within 390px viewport")

	# Lethal keeps LethalSkullIcon
	g.combat.state.player.health = 5
	g.show_battle()
	await _settle(2)
	var lethal_badge: Control = g.root.find_child("PassTurnLeakBadge", true, false) as Control
	assert_not_null(lethal_badge, "Lethal PassTurnLeakBadge present")
	if lethal_badge != null:
		assert_not_null(lethal_badge.find_child("LethalSkullIcon", true, false), "Lethal PassTurnLeakBadge preserves LethalSkullIcon")
		assert_lte(lethal_badge.get_global_rect().end.x, 390.0, "Lethal PassTurnLeakBadge fits within 390px viewport")

	g._leave_battle()
	await _settle(1)

	# 4.3 Shop Curated Stock Above-the-Fold Cards & Framed Restock Header
	assert_eq(content.ui("ui.shop_featured_cards", "zh-Hans"), "精选灵卡", "ui.shop_featured_cards localized in zh-Hans")
	assert_eq(content.ui("ui.shop_featured_cards", "en"), "Featured Cards", "ui.shop_featured_cards localized in en")
	g.shop_tab = "curated"
	for lang_code in ["en", "zh-Hans"]:
		g.lang = lang_code
		g.profile.language = lang_code
		g.show_shop()
		await _settle(2)
		var restock_bar: Control = g.root.find_child("ShopRestockHeaderBar", true, false) as Control
		var featured_grid: Control = g.root.find_child("ShopFeaturedCardsGrid", true, false) as Control
		var specialties: Control = g.root.find_child("ShopSpecialtiesShelf", true, false) as Control
		assert_not_null(restock_bar, "[%s] ShopRestockHeaderBar exists" % lang_code)
		assert_not_null(featured_grid, "[%s] ShopFeaturedCardsGrid exists" % lang_code)
		assert_not_null(specialties, "[%s] ShopSpecialtiesShelf exists" % lang_code)
		if featured_grid != null and specialties != null:
			assert_lt(featured_grid.get_index(), specialties.get_index(), "[%s] ShopFeaturedCardsGrid renders before ShopSpecialtiesShelf" % lang_code)

	_cleanup_game(g)
