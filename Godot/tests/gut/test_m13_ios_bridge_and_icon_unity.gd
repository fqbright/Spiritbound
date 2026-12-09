extends GutTest

# ==============================================================================
# Milestone #013: iOS Native Auth Bridge Hardening & Complete Xianxia Icon Unity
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
	SpiritAuth._reset_apple_signin_in_flight()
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
	SpiritAuth._reset_apple_signin_in_flight()
	await get_tree().process_frame
	await get_tree().process_frame

func _settle_frames(count: int = 2) -> void:
	for _i in range(count):
		await get_tree().process_frame

func _collect_texts(node: Node, out: Array[String]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Label:
		out.append((node as Label).text)
	elif node is Button:
		out.append((node as Button).text)
	for child in node.get_children():
		_collect_texts(child, out)

func _collect_texture_paths(node: Node, out: Array[String]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is TextureRect:
		var tex: Texture2D = (node as TextureRect).texture
		if tex != null:
			out.append(tex.resource_path)
	for child in node.get_children():
		_collect_texture_paths(child, out)

func _create_mounted_game(lang_code: String, unlocked_val: int = 25) -> SpiritGame:
	var g := SpiritGame.new()
	g.size = VIEWPORT_SIZE
	g.custom_minimum_size = VIEWPORT_SIZE
	add_child(g)
	g.profile = SpiritSave.defaults(g.content)
	g.profile.account = SpiritSave.new_account()
	g.profile.account.name = "灵界行者" if lang_code == "zh-Hans" else "Spirit Walker"
	g.profile.language = lang_code
	g.profile.unlocked = unlocked_val
	g.profile.difficulty = 0
	g.profile.gold = 600
	g.profile.spirit_jade = 120
	g.profile.spirit_dust = 200
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true}
	g.lang = lang_code
	g.test_day_override = 20000
	g.test_seed_override = 12345
	return g

func _teardown_game(g: SpiritGame) -> void:
	if g != null and is_instance_valid(g):
		g.shutdown_for_exit()
		if g.get_parent() != null:
			g.get_parent().remove_child(g)
		g.free()

# ------------------------------------------------------------------------------
# 1. SpiritAuth In-Flight Guard, Freed-Game Safety & Single Trigger Path Contract
# ------------------------------------------------------------------------------

func test_apple_signin_in_flight_guard_and_reset_paths():
	var g := _create_mounted_game("en", 10)
	SpiritAuth._reset_apple_signin_in_flight()
	assert_false(SpiritAuth.is_apple_signin_in_flight(), "Starts not in flight")

	# Simulate an active sign-in; a duplicate call must be silently ignored
	SpiritAuth._apple_signin_in_flight = true
	assert_true(SpiritAuth.is_apple_signin_in_flight(), "In-flight flag readable via helper")
	SpiritAuth.simulate_mode = true
	var dup_called := [false]
	SpiritAuth.sign_in_with_apple(g, func(_ok: bool, _p: String):
		dup_called[0] = true
	)
	assert_false(dup_called[0], "Duplicate sign_in_with_apple call blocked while in flight")
	assert_false(SpiritSave.is_cloud_linked(g.profile), "Blocked duplicate call does not link account")
	SpiritAuth.simulate_mode = false

	# Error / cancel callback resets in-flight flag
	var err_cb := {"called": false, "ok": true, "prov": ""}
	await SpiritAuth._on_native_apple_login({"status": "error", "error": "User cancelled"}, g, func(ok: bool, prov: String):
		err_cb["called"] = true
		err_cb["ok"] = ok
		err_cb["prov"] = prov
	)
	assert_false(SpiritAuth.is_apple_signin_in_flight(), "Error callback resets _apple_signin_in_flight")
	assert_true(err_cb["called"], "Error callback invoked on_done")
	assert_false(err_cb["ok"], "Error callback reports ok=false")

	# Freed game during callback resets in-flight flag without crashing
	var temp_g := _create_mounted_game("zh-Hans", 5)
	_teardown_game(temp_g)
	SpiritAuth._apple_signin_in_flight = true
	var freed_cb := {"called": false, "ok": true, "msg": ""}
	await SpiritAuth._on_native_apple_login({"status": "success", "user_id": "apple_freed"}, temp_g, func(ok: bool, msg: String):
		freed_cb["called"] = true
		freed_cb["ok"] = ok
		freed_cb["msg"] = msg
	)
	assert_false(SpiritAuth.is_apple_signin_in_flight(), "Freed-game callback resets _apple_signin_in_flight")
	assert_true(freed_cb["called"], "Freed-game callback invokes on_done safely")
	assert_false(freed_cb["ok"], "Freed-game callback reports ok=false")

	# Source contract: single trigger path (user://auth_apple_trigger.json only, zero spiritbound-internal)
	var auth_src := FileAccess.open("res://scripts/auth_service.gd", FileAccess.READ).get_as_text()
	assert_true(auth_src.contains("user://auth_apple_trigger.json"), "auth_service.gd triggers via auth_apple_trigger.json")
	assert_false(auth_src.contains("spiritbound-internal"), "auth_service.gd has zero spiritbound-internal shell_open trigger")
	assert_true(auth_src.contains("await _on_native_apple_login("), "auth_service.gd awaits _on_native_apple_login")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 2. GameIcon Vector Shapes, _vector_icon Non-Stretch & _draw_crossed Transform
# ------------------------------------------------------------------------------

func test_game_icon_new_shapes_shrink_center_and_crossed_draw_transform():
	var g := _create_mounted_game("en", 10)
	var container := VBoxContainer.new()
	container.custom_minimum_size = Vector2(120, 200)
	container.size = Vector2(120, 200)
	g.root.add_child(container)

	var new_kinds: Array[String] = ["search", "bolt", "skull", "warning", "leaf", "friends", "copy", "crossed_swords", "lock"]
	var icons: Array[GameIcon] = []
	for k in new_kinds:
		var ic := g._vector_icon(k, 16.0, Color.WHITE, "Icon_%s" % k)
		container.add_child(ic)
		icons.append(ic)

	await _settle_frames(2)

	for ic in icons:
		assert_eq(ic.size_flags_horizontal, Control.SIZE_SHRINK_CENTER, "%s preserves SIZE_SHRINK_CENTER" % ic.name)
		assert_eq(ic.size_flags_vertical, Control.SIZE_SHRINK_CENTER, "%s preserves vertical SIZE_SHRINK_CENTER" % ic.name)
		assert_eq(ic.mouse_filter, Control.MOUSE_FILTER_IGNORE, "%s ignores mouse input" % ic.name)
		assert_true(absf(ic.size.x - 16.0) <= 0.5 and absf(ic.size.y - 16.0) <= 0.5,
			"%s stays 16x16 inside wide VBoxContainer (got %s)" % [ic.name, str(ic.size)])
		assert_eq(ic.rotation, 0.0, "%s does not mutate Control.rotation" % ic.name)

	# Verify _draw_crossed uses draw_set_transform and never mutates Control.rotation
	var icon_src := FileAccess.open("res://scripts/game_icon.gd", FileAccess.READ).get_as_text()
	assert_true(icon_src.contains("draw_set_transform("), "game_icon.gd uses draw_set_transform for crossed swords")
	assert_false(icon_src.contains("rotation = deg_to_rad"), "game_icon.gd no longer mutates Control.rotation inside _draw")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 3. Map Screen at Stage 0 (ZH & EN): Zero Raw 🔒, All Vector LockIcons
# ------------------------------------------------------------------------------

func test_map_screen_zero_lock_emojis_bilingual():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 0)
		g.profile.position = 0
		g.show_map()
		await _settle_frames(2)

		var texts: Array[String] = []
		_collect_texts(g.root, texts)
		for txt in texts:
			assert_false("🔒" in txt, "[%s] Map screen must contain zero raw 🔒 emojis (found '%s')" % [lang_code, txt])

		# QuestButton & CampButton LockBadge + vector LockIcon
		for btn_name in ["QuestButton", "CampButton"]:
			var btn: Control = g.root.find_child(btn_name, true, false) as Control
			assert_not_null(btn, "[%s] %s exists" % [lang_code, btn_name])
			var badge: Node = btn.get_node_or_null("LockBadge") if btn else null
			assert_true(badge is Panel, "[%s] %s LockBadge is a Panel" % [lang_code, btn_name])
			var lock_ic: GameIcon = badge.find_child("LockIcon", true, false) as GameIcon if badge else null
			assert_not_null(lock_ic, "[%s] %s LockBadge holds vector LockIcon" % [lang_code, btn_name])
			if lock_ic != null:
				assert_eq(lock_ic.kind, "lock", "[%s] %s LockIcon has kind='lock'" % [lang_code, btn_name])

		# Locked dock tabs + locked stage pins render vector LockIcons (at least 3 dock + 4 chapter-1 pins + 2 header = 9)
		var lock_icons: Array[Node] = g.root.find_children("LockIcon", "GameIcon", true, false)
		assert_true(lock_icons.size() >= 9,
			"[%s] Map at stage 0 renders >= 9 vector LockIcons (got %d)" % [lang_code, lock_icons.size()])
		for n in lock_icons:
			var ic := n as GameIcon
			assert_true(ic.size.x <= 18.0 and ic.size.y <= 18.0,
				"[%s] Map LockIcon stays unstretched (got %s)" % [lang_code, str(ic.size)])

		_teardown_game(g)

# ------------------------------------------------------------------------------
# 4. Battle HUD (ZH & EN): UltimateQiMeter, Lethal PassTurnLeakBadge, DangerWarningBadge
# ------------------------------------------------------------------------------

func test_battle_hud_vector_icons_bilingual():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 10)
		g.begin_battle(0)

		# 0% Qi state
		g.combat.state["qi_gauge"] = 0
		g.combat.state.player.shield = 0
		g.combat.state.player.health = 50
		if not g.combat.state.enemies.is_empty():
			g.combat.state.enemies[0]["intent"] = {"kind": "attack", "amount": 10}
		g.show_battle()
		await _settle_frames(2)

		var ult_btn: Button = g.root.find_child("UltimateQiMeter", true, false) as Button
		assert_not_null(ult_btn, "[%s] UltimateQiMeter exists at 0%%" % lang_code)
		assert_eq(ult_btn.text, "", "[%s] UltimateQiMeter button text is empty" % lang_code)
		var bolt0: GameIcon = ult_btn.find_child("QiBoltIcon", true, false) as GameIcon
		var lbl0: Label = ult_btn.find_child("UltimateQiLabel", true, false) as Label
		assert_not_null(bolt0, "[%s] QiBoltIcon present at 0%%" % lang_code)
		assert_not_null(lbl0, "[%s] UltimateQiLabel present at 0%%" % lang_code)
		if bolt0 != null:
			assert_eq(bolt0.kind, "bolt", "[%s] QiBoltIcon kind is 'bolt'" % lang_code)
			assert_true(absf(bolt0.size.x - 13.0) <= 0.5 and absf(bolt0.size.y - 13.0) <= 0.5,
				"[%s] QiBoltIcon stays 13x13 (got %s)" % [lang_code, str(bolt0.size)])
		if lbl0 != null:
			assert_eq(lbl0.text, "0%", "[%s] UltimateQiLabel shows '0%%'" % lang_code)
			assert_false("⚡" in lbl0.text, "[%s] UltimateQiLabel has no ⚡" % lang_code)
		for st in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = ult_btn.get_theme_stylebox(st)
			assert_true(sb != null and sb.content_margin_left <= 4.0 and sb.content_margin_right <= 4.0,
				"[%s] UltimateQiMeter %s horizontal margins <= 4px" % [lang_code, st])

		# Non-lethal PassTurnLeakBadge shows -10 without skull
		var leak_nonlethal: Node = g.root.find_child("PassTurnLeakBadge", true, false)
		assert_not_null(leak_nonlethal, "[%s] Non-lethal PassTurnLeakBadge present" % lang_code)
		if leak_nonlethal != null:
			assert_null(leak_nonlethal.find_child("LethalSkullIcon", true, false), "[%s] Non-lethal badge has no skull" % lang_code)

		# 100% Qi + lethal incoming damage
		g.combat.state["qi_gauge"] = 100
		g.combat.state.player.health = 8
		g.combat.state.player.shield = 0
		if not g.combat.state.enemies.is_empty():
			g.combat.state.enemies[0]["intent"] = {"kind": "attack", "amount": 25}
		g.show_battle()
		await _settle_frames(2)

		var ult_ready: Button = g.root.find_child("UltimateQiMeter", true, false) as Button
		var lbl100: Label = ult_ready.find_child("UltimateQiLabel", true, false) as Label if ult_ready else null
		assert_not_null(lbl100, "[%s] UltimateQiLabel present at 100%%" % lang_code)
		if lbl100 != null:
			var expected_ult := "神通" if lang_code == "zh-Hans" else "Ult"
			assert_eq(lbl100.text, expected_ult, "[%s] UltimateQiLabel shows '%s'" % [lang_code, expected_ult])
			assert_false("⚡" in lbl100.text, "[%s] Ready UltimateQiLabel has no ⚡" % lang_code)

		var leak_lethal: Node = g.root.find_child("PassTurnLeakBadge", true, false)
		assert_not_null(leak_lethal, "[%s] Lethal PassTurnLeakBadge present" % lang_code)
		var skull_ic: GameIcon = leak_lethal.find_child("LethalSkullIcon", true, false) as GameIcon if leak_lethal else null
		assert_not_null(skull_ic, "[%s] Lethal PassTurnLeakBadge renders LethalSkullIcon" % lang_code)
		if skull_ic != null:
			assert_eq(skull_ic.kind, "skull", "[%s] LethalSkullIcon kind is 'skull'" % lang_code)
		var leak_texts: Array[String] = []
		_collect_texts(leak_lethal, leak_texts)
		for t in leak_texts:
			assert_false("💀" in t, "[%s] PassTurnLeakBadge has zero 💀 emojis" % lang_code)

		var danger_badge: Control = g.root.find_child("DangerWarningBadge", true, false) as Control
		assert_not_null(danger_badge, "[%s] DangerWarningBadge present" % lang_code)
		var warn_ic: GameIcon = danger_badge.find_child("DangerWarnIcon", true, false) as GameIcon if danger_badge else null
		assert_not_null(warn_ic, "[%s] DangerWarningBadge renders DangerWarnIcon" % lang_code)
		if warn_ic != null:
			assert_eq(warn_ic.kind, "warning", "[%s] DangerWarnIcon kind is 'warning'" % lang_code)
		var danger_texts: Array[String] = []
		_collect_texts(danger_badge, danger_texts)
		for t in danger_texts:
			assert_false("⚠" in t, "[%s] DangerWarningBadge has zero ⚠ emojis" % lang_code)

		_teardown_game(g)

# ------------------------------------------------------------------------------
# 5. Deck, Camp Achievements, Sanctuary Garden, Leaderboard, Friends, Chronicles & Rewards
# ------------------------------------------------------------------------------

func test_deck_camp_social_chronicles_and_rewards_icon_unity():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 25)

		# 5a. Deck InspectBtn_<id>
		g.show_deck()
		await _settle_frames(2)
		var deck_insp: Button = g.root.find_child("InspectBtn_strike", true, false) as Button
		assert_not_null(deck_insp, "[%s] Deck InspectBtn_strike exists" % lang_code)
		if deck_insp != null:
			assert_eq(deck_insp.text, "", "[%s] Deck InspectBtn_strike text is empty" % lang_code)
			var ic: GameIcon = deck_insp.find_child("InspectIcon", true, false) as GameIcon
			assert_not_null(ic, "[%s] Deck InspectBtn_strike renders InspectIcon" % lang_code)
			if ic != null:
				assert_eq(ic.kind, "search", "[%s] Deck InspectIcon kind is 'search'" % lang_code)

		# 5b. Camp Achievements (ClaimAllAchievementsBtn, ClaimAchBtn_<id>, locked jade icon, zero 💎)
		var first_ach_id: String = str(SpiritContent.ACHIEVEMENTS[0].id)
		g.profile.achievements_unlocked = {first_ach_id: true}
		g.profile.achievements_claimed = {}
		g.compendium_tab = "achievements"
		g.show_compendium()
		await _settle_frames(2)

		var ach_texts: Array[String] = []
		_collect_texts(g.root, ach_texts)
		for txt in ach_texts:
			assert_false("💎" in txt, "[%s] Achievements screen has zero raw 💎 emojis (found '%s')" % [lang_code, txt])

		var claim_all: Button = g.root.find_child("ClaimAllAchievementsBtn", true, false) as Button
		assert_not_null(claim_all, "[%s] ClaimAllAchievementsBtn exists" % lang_code)
		if claim_all != null:
			assert_eq(claim_all.text, "", "[%s] ClaimAllAchievementsBtn uses child row instead of raw text" % lang_code)
			var ca_tex: Array[String] = []
			_collect_texture_paths(claim_all, ca_tex)
			assert_true(ca_tex.any(func(p: String): return p.ends_with("hud_jade.png")),
				"[%s] ClaimAllAchievementsBtn renders hud_jade.png" % lang_code)

		var claim_one: Button = g.root.find_child("ClaimAchBtn_%s" % first_ach_id, true, false) as Button
		assert_not_null(claim_one, "[%s] ClaimAchBtn_%s exists" % [lang_code, first_ach_id])
		if claim_one != null:
			assert_eq(claim_one.text, "", "[%s] ClaimAchBtn uses child row instead of raw text" % lang_code)
			var cb_tex: Array[String] = []
			_collect_texture_paths(claim_one, cb_tex)
			assert_true(cb_tex.any(func(p: String): return p.ends_with("hud_jade.png")),
				"[%s] ClaimAchBtn renders hud_jade.png" % lang_code)

		# 5c. Sanctuary Garden HarvestHerbsBtn
		g.camp_tab = "character"
		g.show_camp()
		await _settle_frames(2)
		var harvest_btn: Button = g.root.find_child("HarvestHerbsBtn", true, false) as Button
		assert_not_null(harvest_btn, "[%s] HarvestHerbsBtn exists" % lang_code)
		if harvest_btn != null:
			assert_eq(harvest_btn.text, "", "[%s] HarvestHerbsBtn uses child row" % lang_code)
			var leaf_ic: GameIcon = harvest_btn.find_child("HarvestLeafIcon", true, false) as GameIcon
			assert_not_null(leaf_ic, "[%s] HarvestHerbsBtn renders HarvestLeafIcon" % lang_code)
			if leaf_ic != null:
				assert_eq(leaf_ic.kind, "leaf", "[%s] HarvestLeafIcon kind is 'leaf'" % lang_code)
			var hv_texts: Array[String] = []
			_collect_texts(harvest_btn, hv_texts)
			for t in hv_texts:
				assert_false("🧺" in t, "[%s] HarvestHerbsBtn has zero 🧺 emojis" % lang_code)

		# 5d. Leaderboard GhostDuelBtn_0 & DeckInspectBtn_0 (resolve pending HTTPRequest deterministically to offline fallback)
		g.show_leaderboard("abyss")
		for ch in g.get_children():
			if ch is HTTPRequest:
				var req := ch as HTTPRequest
				req.cancel_request()
				req.request_completed.emit(HTTPRequest.RESULT_CANT_CONNECT, 0, PackedStringArray(), PackedByteArray())
		await _settle_frames(3)
		var lb_modal: Node = g.overlay.get_node_or_null("LeaderboardModal")
		assert_not_null(lb_modal, "[%s] LeaderboardModal opened" % lang_code)
		if lb_modal != null:
			var duel0: Button = lb_modal.find_child("GhostDuelBtn_0", true, false) as Button
			var insp0: Button = lb_modal.find_child("DeckInspectBtn_0", true, false) as Button
			assert_not_null(duel0, "[%s] GhostDuelBtn_0 exists" % lang_code)
			assert_not_null(insp0, "[%s] DeckInspectBtn_0 exists" % lang_code)
			if duel0 != null:
				assert_eq(duel0.text, "", "[%s] GhostDuelBtn_0 has no raw ⚔ text" % lang_code)
				var d_ic: GameIcon = duel0.find_child("DuelIcon", true, false) as GameIcon
				assert_not_null(d_ic, "[%s] GhostDuelBtn_0 renders DuelIcon" % lang_code)
				if d_ic != null:
					assert_eq(d_ic.kind, "crossed_swords", "[%s] DuelIcon kind is 'crossed_swords'" % lang_code)
			if insp0 != null:
				assert_eq(insp0.text, "", "[%s] DeckInspectBtn_0 has no raw 🔍 text" % lang_code)
				var s_ic: GameIcon = insp0.find_child("InspectIcon", true, false) as GameIcon
				assert_not_null(s_ic, "[%s] DeckInspectBtn_0 renders InspectIcon" % lang_code)
				if s_ic != null:
					assert_eq(s_ic.kind, "search", "[%s] Leaderboard InspectIcon kind is 'search'" % lang_code)
			lb_modal.get_parent().remove_child(lb_modal)
			lb_modal.free()

		# 5e. Friends modal header
		g.show_friends_modal()
		await _settle_frames(2)
		var friends_modal: Node = g.overlay.get_node_or_null("FriendsModal")
		assert_not_null(friends_modal, "[%s] FriendsModal opened" % lang_code)
		if friends_modal != null:
			var f_ic: GameIcon = friends_modal.find_child("FriendsHeaderIcon", true, false) as GameIcon
			assert_not_null(f_ic, "[%s] FriendsModal renders FriendsHeaderIcon" % lang_code)
			if f_ic != null:
				assert_eq(f_ic.kind, "friends", "[%s] FriendsHeaderIcon kind is 'friends'" % lang_code)
			var f_texts: Array[String] = []
			_collect_texts(friends_modal, f_texts)
			for t in f_texts:
				assert_false("👥" in t, "[%s] FriendsModal has zero 👥 emojis" % lang_code)
			friends_modal.get_parent().remove_child(friends_modal)
			friends_modal.free()

		# 5f. Chronicles ChroniclesCopyBtn
		g.profile["run_history"] = [
			{"stage": 3, "result": "victory", "turns": 5, "hero_class": "fox_spirit", "deck_size": 15}
		]
		g._camp_screen._show_run_history_modal()
		await _settle_frames(2)
		var chron_modal: Node = g.overlay.get_node_or_null("ChroniclesModal")
		assert_not_null(chron_modal, "[%s] ChroniclesModal opened" % lang_code)
		if chron_modal != null:
			var copy_btn: Button = chron_modal.find_child("ChroniclesCopyBtn", true, false) as Button
			assert_not_null(copy_btn, "[%s] ChroniclesCopyBtn exists" % lang_code)
			if copy_btn != null:
				assert_eq(copy_btn.text, "", "[%s] ChroniclesCopyBtn has no raw 📋 text" % lang_code)
				var c_ic: GameIcon = copy_btn.find_child("CopyIcon", true, false) as GameIcon
				assert_not_null(c_ic, "[%s] ChroniclesCopyBtn renders CopyIcon" % lang_code)
				if c_ic != null:
					assert_eq(c_ic.kind, "copy", "[%s] CopyIcon kind is 'copy'" % lang_code)
			chron_modal.get_parent().remove_child(chron_modal)
			chron_modal.free()

		# 5g. Rewards _spawn_victory_coin_fountain (hud_gold.png TextureRects, zero 🪙)
		g.profile["reduce_motion"] = false
		g._rewards_screen._spawn_victory_coin_fountain(g.overlay)
		var fountain: Node = g.overlay.get_node_or_null("VictoryCoinFountain")
		assert_not_null(fountain, "[%s] VictoryCoinFountain spawned" % lang_code)
		if fountain != null:
			assert_eq(fountain.get_child_count(), 14, "[%s] VictoryCoinFountain spawns 14 coins" % lang_code)
			var coin_tex_paths: Array[String] = []
			_collect_texture_paths(fountain, coin_tex_paths)
			assert_eq(coin_tex_paths.size(), 14, "[%s] All 14 coins are TextureRects" % lang_code)
			for p in coin_tex_paths:
				assert_true(p.ends_with("hud_gold.png"), "[%s] Coin particle uses hud_gold.png (got '%s')" % [lang_code, p])
			var coin_texts: Array[String] = []
			_collect_texts(fountain, coin_texts)
			assert_eq(coin_texts.size(), 0, "[%s] VictoryCoinFountain has zero emoji Labels" % lang_code)
			fountain.get_parent().remove_child(fountain)
			fountain.free()

		_teardown_game(g)
