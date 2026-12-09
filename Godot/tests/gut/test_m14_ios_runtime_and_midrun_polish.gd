extends GutTest

# ==============================================================================
# Milestone #014: iOS Lifecycle, Auth & Bridge Hardening, Battle/Deck UX Polish,
# and Complete Mid-Run Icon & Localization Unity
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)
const FORBIDDEN_MIDRUN_EMOJIS: Array[String] = [
	"📖", "🛒", "⚔️", "⚔", "🗡️", "🔥", "🎴", "❓",
	"❄️", "❄", "⚡", "🌿", "⛈️", "🌨️", "🌧️", "🌫️",
	"👑", "👁", "⚠", "⚠️", "📊", "🪨", "☠️", "☠",
	"🥇", "🥈", "🥉", "💡", "🏆", "🛡", "💥", "♨",
]

var _had_save := false
var _saved_text := ""
var _had_session := false
var _session_text := ""
var _had_marker := false
var _marker_text := ""

func before_all() -> void:
	_had_save = FileAccess.file_exists(SpiritSave.PATH)
	if _had_save:
		_saved_text = FileAccess.open(SpiritSave.PATH, FileAccess.READ).get_as_text()
	_had_session = FileAccess.file_exists(SupabaseClient.SESSION_PATH)
	if _had_session:
		_session_text = FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.READ).get_as_text()
	_had_marker = FileAccess.file_exists(LogService.SESSION_MARKER_PATH)
	if _had_marker:
		_marker_text = FileAccess.open(LogService.SESSION_MARKER_PATH, FileAccess.READ).get_as_text()

func after_all() -> void:
	Engine.time_scale = 1.0
	SpiritAuth.simulate_mode = false
	SpiritAuth._reset_apple_signin_in_flight()
	SpiritAuth._reset_google_signin_in_flight()
	if _had_save:
		FileAccess.open(SpiritSave.PATH, FileAccess.WRITE).store_string(_saved_text)
	else:
		SpiritSave.reset()
	if _had_session:
		FileAccess.open(SupabaseClient.SESSION_PATH, FileAccess.WRITE).store_string(_session_text)
	else:
		SupabaseClient.clear_session()
	if _had_marker:
		FileAccess.open(LogService.SESSION_MARKER_PATH, FileAccess.WRITE).store_string(_marker_text)
	else:
		LogService.clear_session_marker()

func after_each() -> void:
	SupabaseClient.force_offline_for_test = false
	Engine.time_scale = 1.0
	SpiritAuth.simulate_mode = false
	SpiritAuth._reset_apple_signin_in_flight()
	SpiritAuth._reset_google_signin_in_flight()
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

func _assert_no_forbidden_emojis(texts: Array[String], ctx: String) -> void:
	for txt in texts:
		for emoji in FORBIDDEN_MIDRUN_EMOJIS:
			assert_false(emoji in txt, "%s must not contain raw emoji '%s' (found in '%s')" % [ctx, emoji, txt])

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
# 1. iOS Clean-Session Lifecycle via SpiritGame._notification()
# ------------------------------------------------------------------------------

func test_log_service_lifecycle_notifications_populated_and_empty_profile():
	var g := _create_mounted_game("en", 10)

	# Populated profile: PAUSED clears marker, RESUMED restores marker, WM_CLOSE_REQUEST clears marker
	LogService.mark_session_start()
	assert_true(LogService.previous_session_crashed(), "Session marker present after mark_session_start()")

	g._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_false(LogService.previous_session_crashed(), "NOTIFICATION_APPLICATION_PAUSED clears session marker with populated profile")

	g._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_true(LogService.previous_session_crashed(), "NOTIFICATION_APPLICATION_RESUMED restores session marker")

	g._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	assert_false(LogService.previous_session_crashed(), "NOTIFICATION_WM_CLOSE_REQUEST clears session marker")

	# Empty profile (e.g. Title / early startup): PAUSED must STILL clear marker unconditionally
	g.profile = {}
	LogService.mark_session_start()
	assert_true(LogService.previous_session_crashed(), "Session marker re-created before empty-profile pause test")
	g._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_false(LogService.previous_session_crashed(), "NOTIFICATION_APPLICATION_PAUSED clears session marker even when profile is empty")

	g._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	assert_true(LogService.previous_session_crashed(), "NOTIFICATION_APPLICATION_RESUMED restores marker even when profile is empty")
	g._notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	assert_false(LogService.previous_session_crashed(), "NOTIFICATION_WM_CLOSE_REQUEST clears marker even when profile is empty")

	_teardown_game(g)

# ------------------------------------------------------------------------------
# 2. Google OAuth In-Flight Guard & Apple/Google Cancel Localization
# ------------------------------------------------------------------------------

func test_google_signin_in_flight_guard_and_cancel_localization():
	var g := _create_mounted_game("en", 10)
	SpiritAuth._reset_google_signin_in_flight()
	assert_false(SpiritAuth.is_google_signin_in_flight(), "Google sign-in starts not in flight")

	# Duplicate call blocked while in flight
	SpiritAuth._google_signin_in_flight = true
	assert_true(SpiritAuth.is_google_signin_in_flight(), "is_google_signin_in_flight() reflects active state")
	SpiritAuth.simulate_mode = true
	var dup_called := [false]
	SpiritAuth.sign_in_with_google(g, func(_ok: bool, _p: String):
		dup_called[0] = true
	)
	assert_false(dup_called[0], "Duplicate sign_in_with_google call blocked while in flight")
	assert_false(SpiritSave.is_cloud_linked(g.profile), "Blocked duplicate Google call does not link account")
	SpiritAuth.simulate_mode = false

	# Native Google cancel resets flag and invokes callback with google_cancelled
	var g_cancel := {"called": false, "ok": true, "prov": ""}
	await SpiritAuth._on_native_google_login({"status": "cancelled", "code": 1001}, g, func(ok: bool, prov: String):
		g_cancel["called"] = true
		g_cancel["ok"] = ok
		g_cancel["prov"] = prov
	)
	assert_false(SpiritAuth.is_google_signin_in_flight(), "Google cancel callback resets in-flight flag")
	assert_true(g_cancel["called"], "Google cancel invokes on_done")
	assert_false(g_cancel["ok"], "Google cancel reports ok=false")
	assert_eq(g_cancel["prov"], "google_cancelled", "Google cancel reports 'google_cancelled'")

	# Native Google error callback resets flag cleanly
	SpiritAuth._google_signin_in_flight = true
	var g_err := {"called": false, "ok": true}
	await SpiritAuth._on_native_google_login({"status": "error", "error": ""}, g, func(ok: bool, _prov: String):
		g_err["called"] = true
		g_err["ok"] = ok
	)
	assert_false(SpiritAuth.is_google_signin_in_flight(), "Google error callback resets in-flight flag")
	assert_true(g_err["called"] and not g_err["ok"], "Google error callback reports ok=false")

	# Freed game during Google callback resets flag without crashing
	var temp_g := _create_mounted_game("zh-Hans", 5)
	_teardown_game(temp_g)
	SpiritAuth._google_signin_in_flight = true
	var freed_cb := {"called": false, "ok": true, "msg": ""}
	await SpiritAuth._on_native_google_login({"status": "success", "user_id": "google_freed"}, temp_g, func(ok: bool, msg: String):
		freed_cb["called"] = true
		freed_cb["ok"] = ok
		freed_cb["msg"] = msg
	)
	assert_false(SpiritAuth.is_google_signin_in_flight(), "Freed-game Google callback resets in-flight flag")
	assert_true(freed_cb["called"] and not freed_cb["ok"], "Freed-game Google callback safely reports ok=false")
	assert_eq(freed_cb["msg"], "google_cancelled", "Freed-game Google callback reports google_cancelled")

	_teardown_game(g)

func test_apple_signin_cancel_localization_bilingual():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 10)
		var expected_toast: String = g.t("ui.auth_signin_cancelled")

		# Case A: status == "cancelled"
		SpiritAuth._apple_signin_in_flight = true
		var cb_a := {"ok": true, "prov": ""}
		await SpiritAuth._on_native_apple_login({"status": "cancelled", "code": 1001}, g, func(ok: bool, prov: String):
			cb_a["ok"] = ok
			cb_a["prov"] = prov
		)
		assert_false(SpiritAuth.is_apple_signin_in_flight(), "[%s] Apple status=cancelled resets in-flight" % lang_code)
		assert_false(cb_a["ok"], "[%s] Apple status=cancelled returns ok=false" % lang_code)
		assert_eq(cb_a["prov"], "apple_cancelled", "[%s] Apple status=cancelled returns 'apple_cancelled'" % lang_code)
		var texts_a: Array[String] = []
		_collect_texts(g.overlay, texts_a)
		assert_true(texts_a.has(expected_toast), "[%s] Apple cancel toasts localized '%s' (got %s)" % [lang_code, expected_toast, str(texts_a)])

		# Case B: status == "error" with ASAuthorizationError.canceled code == 1001
		SpiritAuth._apple_signin_in_flight = true
		var cb_b := {"ok": true, "prov": ""}
		await SpiritAuth._on_native_apple_login({"status": "error", "code": 1001, "error": "The operation couldn't be completed."}, g, func(ok: bool, prov: String):
			cb_b["ok"] = ok
			cb_b["prov"] = prov
		)
		assert_false(SpiritAuth.is_apple_signin_in_flight(), "[%s] Apple code=1001 resets in-flight" % lang_code)
		assert_false(cb_b["ok"], "[%s] Apple code=1001 returns ok=false" % lang_code)
		assert_eq(cb_b["prov"], "apple_cancelled", "[%s] Apple code=1001 returns 'apple_cancelled'" % lang_code)
		var texts_b: Array[String] = []
		_collect_texts(g.overlay, texts_b)
		assert_true(texts_b.has(expected_toast), "[%s] Apple code=1001 toasts localized '%s'" % [lang_code, expected_toast])

		_teardown_game(g)

# ------------------------------------------------------------------------------
# 3. iOS Bridge Hygiene Source-Contract Assertions
# ------------------------------------------------------------------------------

func test_ios_bridge_hygiene_source_contracts():
	var game_src := FileAccess.open("res://scripts/game.gd", FileAccess.READ).get_as_text()
	assert_false(game_src.contains("haptic_trigger.json"), "game.gd has zero haptic_trigger.json IPC writes")

	var save_src := FileAccess.open("res://scripts/save_store.gd", FileAccess.READ).get_as_text()
	assert_false(save_src.contains("icloud_trigger.json"), "save_store.gd has zero icloud_trigger.json writes")
	assert_false(save_src.contains("live_activity_trigger.json"), "save_store.gd has zero live_activity_trigger.json writes")

	var auth_src := FileAccess.open("res://scripts/auth_service.gd", FileAccess.READ).get_as_text()
	assert_false(auth_src.contains("gamecenter_trigger.json"), "auth_service.gd has zero gamecenter_trigger.json stubs")
	assert_false(auth_src.contains("sync_game_center"), "auth_service.gd removed dead sync_game_center stub")

	var swift_path: String = ProjectSettings.globalize_path("res://").path_join("../scripts/ios_native_bridge.swift")
	assert_true(FileAccess.file_exists(swift_path), "scripts/ios_native_bridge.swift exists at %s" % swift_path)
	var swift_src := FileAccess.open(swift_path, FileAccess.READ).get_as_text()
	assert_false(swift_src.contains("import GameKit"), "Swift bridge removed import GameKit")
	assert_false(swift_src.contains("ICloudSyncBridge"), "Swift bridge removed ICloudSyncBridge")
	assert_false(swift_src.contains("LiveActivityBridge"), "Swift bridge removed LiveActivityBridge")
	assert_false(swift_src.contains("GameCenterBridge"), "Swift bridge removed GameCenterBridge")
	assert_false(swift_src.contains("TapticBridge"), "Swift bridge removed TapticBridge")
	assert_true(swift_src.contains("ASAuthorizationError"), "Swift bridge checks ASAuthorizationError")
	assert_true(swift_src.contains(".canceled"), "Swift bridge handles ASAuthorizationError.canceled")
	assert_true(swift_src.contains("\"cancelled\""), "Swift bridge writes status='cancelled' on cancel")

# ------------------------------------------------------------------------------
# 4. Battle HUD: Uncharged UltimateQiMeter Popup, ZH Ult Name Fix & Chip Widths
# ------------------------------------------------------------------------------

func test_battle_hud_uncharged_ultimate_popup_zh_name_and_chip_widths():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 10)
		g.begin_battle(0)
		g.combat.state["qi_gauge"] = 0
		g.combat.state["hero_class"] = "fox_spirit"
		g.combat.state.draw = [{"card_id": "strike"}, {"card_id": "ward"}]
		g.combat.state.discard = [{"card_id": "strike"}]
		g.combat.state["exhaust"] = [{"card_id": "ward"}]
		g.combat.state["undo_state"] = g.combat.state.duplicate(true)
		g.show_battle()
		await _settle_frames(2)

		var ult_btn: Button = g.root.find_child("UltimateQiMeter", true, false) as Button
		var discard_chip: Control = g.root.find_child("DiscardPileChip", true, false) as Control
		var energy_orb: Control = g.root.find_child("EnergyOrb", true, false) as Control
		assert_not_null(ult_btn, "[%s] UltimateQiMeter present" % lang_code)
		assert_not_null(discard_chip, "[%s] DiscardPileChip present" % lang_code)
		assert_not_null(energy_orb, "[%s] EnergyOrb present" % lang_code)
		assert_true(discard_chip.custom_minimum_size.x >= 50.0, "[%s] DiscardPileChip widened >= 50px (got %.1f)" % [lang_code, discard_chip.custom_minimum_size.x])
		assert_true(energy_orb.custom_minimum_size.x >= 50.0, "[%s] EnergyOrb enlarged >= 50px (got %.1f)" % [lang_code, energy_orb.custom_minimum_size.x])

		# Worst-case 7-child status bar <= 366px
		var status_row: HBoxContainer = ult_btn.get_parent() as HBoxContainer
		assert_eq(status_row.get_child_count(), 7, "[%s] Worst-case status row has 7 children" % lang_code)
		assert_true(status_row.get_combined_minimum_size().x <= 366.0,
			"[%s] 7-child status row combined width (%.1f) <= 366px" % [lang_code, status_row.get_combined_minimum_size().x])

		# Tapping uncharged UltimateQiMeter opens InfoPopup with localized hero ult name & charge hint
		ult_btn.pressed.emit()
		await _settle_frames(1)
		var popup: Node = g.overlay.get_node_or_null("InfoPopup")
		assert_not_null(popup, "[%s] Tapping uncharged UltimateQiMeter opens InfoPopup" % lang_code)
		var bolt_badge: GameIcon = popup.find_child("UltimateInfoBoltIcon", true, false) as GameIcon if popup else null
		assert_not_null(bolt_badge, "[%s] Ultimate InfoPopup renders vector bolt icon" % lang_code)
		var popup_texts: Array[String] = []
		_collect_texts(popup, popup_texts)
		var joined := "\n".join(popup_texts)
		var expected_name := "九尾天狐劫" if lang_code == "zh-Hans" else "Nine-Tailed Calamity"
		assert_true(joined.contains(expected_name), "[%s] InfoPopup includes hero ultimate name '%s' (got '%s')" % [lang_code, expected_name, joined])
		assert_true(joined.contains("0%"), "[%s] InfoPopup includes 0%% Qi charge" % lang_code)
		assert_true(joined.contains(g.t("ui.ultimate_charge_hint")), "[%s] InfoPopup includes localized charge hint" % lang_code)
		_assert_no_forbidden_emojis(popup_texts, "[%s] Ultimate InfoPopup" % lang_code)

		# Casting hero ultimate at 100% Qi resolves localized name_zh (never literal "Ultimate" in ZH)
		g.combat.state["qi_gauge"] = 100
		g._battle_screen._cast_hero_ultimate(0)
		await _settle_frames(1)
		var cinem: Node = g.overlay.get_node_or_null("UltimateCinematic")
		assert_not_null(cinem, "[%s] UltimateCinematic spawned on cast" % lang_code)
		var cinem_texts: Array[String] = []
		_collect_texts(cinem, cinem_texts)
		var cinem_joined := "\n".join(cinem_texts)
		assert_true(cinem_joined.contains(expected_name), "[%s] UltimateCinematic displays '%s' (got '%s')" % [lang_code, expected_name, cinem_joined])
		if lang_code == "zh-Hans":
			assert_false(cinem_joined.contains("Ultimate"), "[zh-Hans] UltimateCinematic never falls back to literal 'Ultimate'")

		_teardown_game(g)

# ------------------------------------------------------------------------------
# 5. Mid-Run Icon & Localization Unity (Map, Battle, Leaderboard, Deck Coach)
# ------------------------------------------------------------------------------

func test_game_icon_m14_new_shapes():
	var g := _create_mounted_game("en", 10)
	var container := VBoxContainer.new()
	container.custom_minimum_size = Vector2(120, 200)
	container.size = Vector2(120, 200)
	g.root.add_child(container)

	var shapes: Array[String] = ["flame", "snowflake", "drop", "eye", "mist"]
	var icons: Array[GameIcon] = []
	for k in shapes:
		var ic := g._vector_icon(k, 16.0, Color.WHITE, "M14Icon_%s" % k)
		container.add_child(ic)
		icons.append(ic)
	await _settle_frames(2)

	for ic in icons:
		assert_true(absf(ic.size.x - 16.0) <= 0.5 and absf(ic.size.y - 16.0) <= 0.5,
			"%s stays 16x16 (got %s)" % [ic.name, str(ic.size)])
		assert_eq(ic.mouse_filter, Control.MOUSE_FILTER_IGNORE, "%s ignores mouse" % ic.name)

	_teardown_game(g)

func test_map_midrun_fork_pills_branch_picker_and_affix_badges_emoji_free():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 15)
		g.current_map_chapter = 0
		g.show_map()
		await _settle_frames(2)

		var fork_btns: Array[Node] = g.root.find_children("ForkOptBtn_*", "Button", true, false)
		assert_true(fork_btns.size() >= 2, "[%s] Map renders ForkOptBtn buttons" % lang_code)
		for fb_node in fork_btns:
			var fb := fb_node as Button
			assert_eq(fb.text, "", "[%s] %s uses vector icon + label child instead of raw emoji text" % [lang_code, fb.name])
			assert_true(fb.size.y >= 44.0, "[%s] %s maintains >= 44pt HIG height" % [lang_code, fb.name])
			assert_true(fb.find_children("", "GameIcon", true, false).size() >= 1, "[%s] %s contains GameIcon" % [lang_code, fb.name])
			var fb_texts: Array[String] = []
			_collect_texts(fb, fb_texts)
			_assert_no_forbidden_emojis(fb_texts, "[%s] %s" % [lang_code, fb.name])

		var affix_badges: Array[Node] = g.root.find_children("AffixBadge_*", "", true, false)
		assert_true(affix_badges.size() >= 1, "[%s] Map renders AffixBadge nodes" % lang_code)
		for ab in affix_badges:
			assert_true(ab.find_children("", "GameIcon", true, false).size() >= 1, "[%s] %s contains GameIcon" % [lang_code, ab.name])
			var ab_texts: Array[String] = []
			_collect_texts(ab, ab_texts)
			_assert_no_forbidden_emojis(ab_texts, "[%s] %s" % [lang_code, ab.name])

		# Branch picker modal
		g._map_screen._show_branch_picker(1, ["event", "merchant"])
		await _settle_frames(1)
		var picker: Node = g.overlay.get_node_or_null("BranchPicker")
		assert_not_null(picker, "[%s] BranchPicker opened" % lang_code)
		assert_true(picker.find_children("", "GameIcon", true, false).size() >= 2, "[%s] BranchPicker renders vector GameIcons" % lang_code)
		var picker_texts: Array[String] = []
		_collect_texts(picker, picker_texts)
		_assert_no_forbidden_emojis(picker_texts, "[%s] BranchPicker" % lang_code)

		_teardown_game(g)

func test_battle_midrun_badges_boss_phase_status_pile_and_turn_banner_emoji_free():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 25)
		g.profile.win_streak = 4
		g.begin_battle(49) # Tier 4 Great World Boss
		g.combat.state["weather_affix"] = "thunderstorm"
		g.show_battle()
		await _settle_frames(2)

		# BattleWinStreakBadge & BattleWeatherBadge
		var streak_badge: Node = g.root.find_child("BattleWinStreakBadge", true, false)
		assert_not_null(streak_badge, "[%s] BattleWinStreakBadge exists" % lang_code)
		assert_true(streak_badge.find_children("", "GameIcon", true, false).size() >= 1, "[%s] BattleWinStreakBadge uses GameIcon" % lang_code)
		var streak_texts: Array[String] = []
		_collect_texts(streak_badge, streak_texts)
		_assert_no_forbidden_emojis(streak_texts, "[%s] BattleWinStreakBadge" % lang_code)

		var w_badge: Node = g.root.find_child("BattleWeatherBadge", true, false)
		assert_not_null(w_badge, "[%s] BattleWeatherBadge exists" % lang_code)
		assert_true(w_badge.find_children("", "GameIcon", true, false).size() >= 1, "[%s] BattleWeatherBadge uses GameIcon" % lang_code)
		var w_texts: Array[String] = []
		_collect_texts(w_badge, w_texts)
		_assert_no_forbidden_emojis(w_texts, "[%s] BattleWeatherBadge" % lang_code)

		# BossCrownHalo uses GameIcon
		var crown: Node = g.root.find_child("BossCrownHalo", true, false)
		assert_true(crown is GameIcon, "[%s] BossCrownHalo is a vector GameIcon" % lang_code)

		# BossPhaseBanner has vector crossed_swords and localized phase text (no "PHASE II" in ZH)
		g._show_boss_phase_banner("烬火狂怒" if lang_code == "zh-Hans" else "Ember Berserk", "测试副标题" if lang_code == "zh-Hans" else "Test subtitle", 2)
		await _settle_frames(1)
		var phase_banner: Node = g.overlay.get_node_or_null("BossPhaseBanner")
		assert_not_null(phase_banner, "[%s] BossPhaseBanner rendered" % lang_code)
		assert_eq(phase_banner.find_children("", "GameIcon", true, false).size(), 2, "[%s] BossPhaseBanner has 2 flanking crossed_swords GameIcons" % lang_code)
		var pb_texts: Array[String] = []
		_collect_texts(phase_banner, pb_texts)
		_assert_no_forbidden_emojis(pb_texts, "[%s] BossPhaseBanner" % lang_code)
		var pb_joined := "\n".join(pb_texts)
		if lang_code == "zh-Hans":
			assert_false(pb_joined.contains("PHASE"), "[zh-Hans] BossPhaseBanner must not contain English 'PHASE' (got '%s')" % pb_joined)
			assert_true(pb_joined.contains("第 2 阶段"), "[zh-Hans] BossPhaseBanner displays '第 2 阶段'")
		else:
			assert_true(pb_joined.contains("PHASE 2"), "[en] BossPhaseBanner displays 'PHASE 2'")

		# Status detail formulas contain zero 📊 emoji
		for st_key in ["shield", "burn", "poison", "vulnerable", "weak", "focus", "strength", "stun"]:
			var det: String = g._battle_screen._status_detail_text(st_key, 3)
			_assert_no_forbidden_emojis([det], "[%s] _status_detail_text(%s)" % [lang_code, st_key])

		# Pile inspector element summary uses GameIcons
		var sample_pile: Array = [{"card_id": "ember"}, {"card_id": "frost"}, {"card_id": "spark"}, {"card_id": "stone_skin"}, {"card_id": "venom_fang"}]
		var pile_summary: Control = g._battle_screen._build_pile_element_summary(sample_pile, false)
		g.root.add_child(pile_summary)
		await _settle_frames(1)
		var pile_texts: Array[String] = []
		_collect_texts(pile_summary, pile_texts)
		_assert_no_forbidden_emojis(pile_texts, "[%s] Pile element summary" % lang_code)
		pile_summary.queue_free()

		# Turn banner (player & enemy) uses localized text and zero ⚡
		g._battle_screen._show_turn_banner(true)
		await _settle_frames(1)
		var tb_p := g.overlay.get_node_or_null("TurnBanner")
		var tb_p_texts: Array[String] = []
		_collect_texts(tb_p, tb_p_texts)
		_assert_no_forbidden_emojis(tb_p_texts, "[%s] Player TurnBanner" % lang_code)
		assert_true("\n".join(tb_p_texts).contains(g.t("ui.turn_banner_player")), "[%s] Player TurnBanner localized" % lang_code)

		g._battle_screen._show_turn_banner(false)
		await _settle_frames(1)
		var tb_e := g.overlay.get_node_or_null("TurnBanner")
		var tb_e_texts: Array[String] = []
		_collect_texts(tb_e, tb_e_texts)
		_assert_no_forbidden_emojis(tb_e_texts, "[%s] Enemy TurnBanner" % lang_code)
		assert_true("\n".join(tb_e_texts).contains(g.t("ui.turn_banner_enemy")), "[%s] Enemy TurnBanner localized" % lang_code)

		_teardown_game(g)

func test_leaderboard_rank_badges_sample_notice_and_deck_polish():
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code, 25)

		# Leaderboard sample notice & submit toast strings have zero raw ⚠️ / 🏆 emojis
		_assert_no_forbidden_emojis([g.t("ui.leaderboard_sample_notice"), g.t("ui.leaderboard_submit_toast")],
			"[%s] Leaderboard UI_TEXT" % lang_code)

		# Force deterministic offline fallback so this unit test never races live Supabase HTTP latency in CI
		SupabaseClient.force_offline_for_test = true
		g.show_leaderboard()
		await _settle_frames(4)
		var lb_modal: Node = g.overlay.get_node_or_null("LeaderboardModal")
		assert_not_null(lb_modal, "[%s] LeaderboardModal opened" % lang_code)
		if lb_modal != null:
			var sample_notice: Node = lb_modal.find_child("LeaderboardSampleNotice", true, false)
			assert_not_null(sample_notice, "[%s] LeaderboardSampleNotice exists" % lang_code)
			if sample_notice != null:
				assert_true(sample_notice.find_children("", "GameIcon", true, false).size() >= 1,
					"[%s] LeaderboardSampleNotice includes warning GameIcon" % lang_code)
			var rank0: Node = lb_modal.find_child("RankBadge_0", true, false)
			assert_not_null(rank0, "[%s] RankBadge_0 exists" % lang_code)
			if rank0 != null:
				assert_true(rank0.find_children("", "GameIcon", true, false).size() >= 1,
					"[%s] RankBadge_0 uses vector crown GameIcon" % lang_code)
			var lb_texts: Array[String] = []
			_collect_texts(lb_modal, lb_texts)
			_assert_no_forbidden_emojis(lb_texts, "[%s] LeaderboardModal" % lang_code)

		SupabaseClient.force_offline_for_test = false

		# Deck screen: DeckInscribeBtn centered icon + label, disabled + button contrast, Deck Coach advice emoji-free
		g.show_deck()
		g.deck_tools_expanded = true
		g.show_deck()
		await _settle_frames(2)

		var inscribe_btn: Button = g.root.find_child("DeckInscribeBtn", true, false) as Button
		assert_not_null(inscribe_btn, "[%s] DeckInscribeBtn exists" % lang_code)
		if inscribe_btn != null:
			assert_eq(inscribe_btn.text, "", "[%s] DeckInscribeBtn text is empty (uses centered HBoxContainer)" % lang_code)
			var insc_row: HBoxContainer = inscribe_btn.find_child("DeckInscribeRow", true, false) as HBoxContainer
			var insc_lbl: Label = inscribe_btn.find_child("DeckInscribeLabel", true, false) as Label
			var insc_icon: TextureRect = inscribe_btn.find_child("DeckInscribeIcon", true, false) as TextureRect
			assert_not_null(insc_row, "[%s] DeckInscribeRow HBoxContainer exists" % lang_code)
			assert_not_null(insc_lbl, "[%s] DeckInscribeLabel exists" % lang_code)
			assert_not_null(insc_icon, "[%s] DeckInscribeIcon exists" % lang_code)
			if insc_icon != null and insc_icon.texture != null:
				assert_true(insc_icon.texture.resource_path.ends_with("hud_dust.png"),
					"[%s] DeckInscribeIcon uses hud_dust.png" % lang_code)

		var plus_btn: Button = g.root.find_child("DeckPlusBtn_strike", true, false) as Button
		assert_not_null(plus_btn, "[%s] DeckPlusBtn_strike exists" % lang_code)
		if plus_btn != null:
			var dis_col: Color = plus_btn.get_theme_color("font_disabled_color")
			assert_true(dis_col.get_luminance() >= 0.40,
				"[%s] DeckPlusBtn_strike has legible font_disabled_color (luminance=%.2f)" % [lang_code, dis_col.get_luminance()])

		# Deck Coach modal (DeckLensModal) uses localized advice + vector star icon (zero 💡)
		g._shop_deck_screen._show_deck_lens_modal()
		await _settle_frames(1)
		var lens_modal: Node = g.overlay.get_node_or_null("DeckLensModal")
		assert_not_null(lens_modal, "[%s] DeckLensModal opened" % lang_code)
		if lens_modal != null:
			var coach_row: Node = lens_modal.find_child("DeckCoachAdviceRow", true, false)
			assert_not_null(coach_row, "[%s] DeckCoachAdviceRow exists" % lang_code)
			if coach_row != null:
				assert_true(coach_row.find_children("", "GameIcon", true, false).size() >= 1,
					"[%s] DeckCoachAdviceRow includes vector star GameIcon" % lang_code)
			var lens_texts: Array[String] = []
			_collect_texts(lens_modal, lens_texts)
			_assert_no_forbidden_emojis(lens_texts, "[%s] DeckLensModal" % lang_code)

		_teardown_game(g)
