extends GutTest

# ==============================================================================
# Milestone #025 Regression Suite:
#   1. Shared Battle Session Bootstrap & Complete Teardown (all 13 launchers + begin_battle + _leave_battle)
#   2. Async await Screen-Hijack, Re-Entrancy, and Duplicate-Grant Guards
#   3. Strict Campaign Gating for Auto-Battle & Special-Mode Reward Routing (all 9 modes + Campaign)
#   4. Chapter-Parity Rebalancing for Phantom Arena & World Event (Ch 1, 5, 20, 50)
#   5. Special-Mode Battle HUD Headers & Live Encounter Lookup (zh-Hans & en)
#   6. Card Detail Modal Inscription/Affix Display, FoilConfirmModal, and UI_TEXT Parity
# ==============================================================================

const VIEWPORT_SIZE := Vector2(390, 844)

var content: SpiritContent
var _had_save: bool = false
var _save_backup: String = ""
var _had_bak: bool = false
var _bak_backup: String = ""
var _had_session: bool = false
var _session_backup: String = ""

class FakeBillingProvider:
	var calls: int = 0
	var result: Dictionary = {"ok": true, "receipt": "rcpt_m25", "transaction_id": "tx_m25"}

	func _init(res: Dictionary = {"ok": true, "receipt": "rcpt_m25", "transaction_id": "tx_m25"}) -> void:
		result = res

	func purchase(_product_id: String) -> Dictionary:
		calls += 1
		return result

	func restore() -> Array:
		calls += 1
		return [{"product_id": PurchaseService.PRODUCT_SEASON_PASS, "receipt": "rcpt_m25", "transaction_id": "tx_m25"}]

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
	SupabaseClient.clear_http_request_override()
	SupabaseClient.clear_delete_auth_user_override()
	SupabaseClient.clear_pkce_verifier()
	SupabaseClient.clear_session()
	SupabaseClient.force_offline_for_test = false
	PurchaseService.clear_provider()
	PurchaseService.clear_verify_override()
	PurchaseService.clear_receipts()
	SpiritSave.reset()
	await get_tree().process_frame
	await get_tree().process_frame

func after_all() -> void:
	Engine.time_scale = 1.0
	SupabaseClient.clear_http_request_override()
	SupabaseClient.clear_delete_auth_user_override()
	PurchaseService.clear_provider()
	PurchaseService.clear_verify_override()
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
	g.profile.language = lang_code
	g.profile.tutorial_seen = true
	g.profile.tutorials_seen = {
		"shop_overview": true, "deck_synergies": true, "card_exchange": true,
		"rest_purify": true, "abyss": true, "daily_trial": true
	}
	g.profile.unlocked = 25
	g.profile.difficulty = 2
	g.profile.curse_run = {"selected": str(SpiritContent.MUTATORS[0].id), "floors": {}, "records": {}, "cleared": []}
	g.ghost_arena_target = {"name": "CloudBlade", "character_id": "sentinel", "category": "abyss", "score": 10}
	g.lang = lang_code
	g.test_day_override = 20000
	g.test_seed_override = 25001
	return g

func _pollute_battle_state(g: SpiritGame) -> void:
	g.resolving = true
	g._battle_screen.auto_stepping = true
	g.advancing_to_reward = true
	g.selected_card = 2
	g._last_hand_size = 7
	g.last_played_card_id = "stale_card"
	g.battle_telemetry = {"turns": 9, "dmg_dealt": 999, "dmg_blocked": 500, "card_impact": {"strike": 42}}
	g.active_modifier = {"stale_leak": true}
	Engine.time_scale = 0.25
	g.in_abyss = true
	g.in_daily_trial = true
	g.in_daily_challenge = true
	g.in_weekly_challenge = true
	g.in_draft_battle = true
	g.in_boss_rush = true
	g.in_curse_run = true
	g.in_sandbox = true
	g.in_phantom_arena = true
	g.in_world_event = true
	g.in_ghost_arena = true

func _count_active_mode_flags(g: SpiritGame) -> int:
	var n := 0
	for flag in [
		g.in_abyss, g.in_daily_trial, g.in_daily_challenge, g.in_weekly_challenge,
		g.in_draft_battle, g.in_boss_rush, g.in_curse_run, g.in_sandbox,
		g.in_phantom_arena, g.in_world_event, g.in_ghost_arena
	]:
		if flag:
			n += 1
	return n

func _collect_label_texts(node: Node) -> Array[String]:
	var out: Array[String] = []
	if node is Label:
		out.append((node as Label).text)
	for c in node.get_children():
		out.append_array(_collect_label_texts(c))
	return out

# ==============================================================================
# 1. Shared Battle Session Bootstrap & Complete Teardown
# ==============================================================================

func test_all_13_special_mode_launchers_and_campaign_bootstrap_and_teardown() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame

	var puzzle_id: String = str(SpiritContent.LETHAL_PUZZLES[0].id)
	var cases: Array[Dictionary] = [
		{"name": "world_event", "flag": "in_world_event", "launch": func(): g.begin_world_event_battle()},
		{"name": "boss_rush", "flag": "in_boss_rush", "launch": func(): g.begin_boss_rush_battle()},
		{"name": "curse_run", "flag": "in_curse_run", "launch": func(): g.begin_curse_run_battle()},
		{"name": "sandbox", "flag": "in_sandbox", "launch": func(): g.begin_sandbox_battle(2)},
		{"name": "abyss", "flag": "in_abyss", "launch": func(): g.begin_abyss_battle()},
		{"name": "phantom_arena", "flag": "in_phantom_arena", "launch": func(): g.begin_phantom_arena()},
		{"name": "ghost_arena", "flag": "in_ghost_arena", "launch": func(): g.begin_ghost_arena_battle()},
		{"name": "daily_trial", "flag": "in_daily_trial", "launch": func(): g.begin_daily_trial()},
		{"name": "weekly_challenge", "flag": "in_weekly_challenge", "launch": func(): g.begin_weekly_challenge()},
		{"name": "tribulation", "flag": "in_sandbox", "launch": func(): g.begin_tribulation_battle()},
		{"name": "lethal_puzzle", "flag": "in_sandbox", "launch": func(): g.begin_lethal_puzzle_battle(puzzle_id)},
		{"name": "pagoda", "flag": "in_sandbox", "launch": func(): g.begin_pagoda_battle(2)},
		{"name": "training_dummy", "flag": "in_sandbox", "launch": func(): g.begin_training_dummy_battle()},
	]

	for c in cases:
		var mode_name: String = str(c.name)
		_pollute_battle_state(g)
		var prev_session: int = g.battle_session
		(c.launch as Callable).call()
		await get_tree().process_frame

		assert_eq(g.battle_session, prev_session + 1, "[%s] increments battle_session" % mode_name)
		assert_false(g.resolving, "[%s] resets resolving" % mode_name)
		assert_false(g._battle_screen.auto_stepping, "[%s] resets auto_stepping" % mode_name)
		assert_false(g.advancing_to_reward, "[%s] resets advancing_to_reward" % mode_name)
		assert_eq(g.selected_card, -1, "[%s] resets selected_card" % mode_name)
		assert_eq(g.last_played_card_id, "", "[%s] resets last_played_card_id" % mode_name)
		assert_eq(int(g.battle_telemetry.get("dmg_dealt", -1)), 0, "[%s] resets battle_telemetry" % mode_name)
		assert_almost_eq(Engine.time_scale, 1.0, 0.001, "[%s] restores Engine.time_scale to 1.0" % mode_name)
		assert_false(bool(g.active_modifier.get("stale_leak", false)), "[%s] clears stale active_modifier" % mode_name)
		assert_true(bool(g.get(str(c.flag))), "[%s] sets expected flag %s" % [mode_name, str(c.flag)])
		assert_eq(_count_active_mode_flags(g), 1, "[%s] leaves exactly 1 mode flag active" % mode_name)

		# Retreat teardown must clear active_modifier and all 11 flags unconditionally
		g.active_modifier["retreat_leak"] = true
		g.in_daily_challenge = true
		g.advancing_to_reward = true
		var before_leave_session: int = g.battle_session
		g._leave_battle()
		await get_tree().process_frame

		assert_eq(g.battle_session, before_leave_session + 1, "[%s] _leave_battle bumps battle_session" % mode_name)
		assert_eq(_count_active_mode_flags(g), 0, "[%s] _leave_battle clears all 11 mode flags" % mode_name)
		assert_true(g.active_modifier.is_empty(), "[%s] _leave_battle clears active_modifier" % mode_name)
		assert_false(g.advancing_to_reward, "[%s] _leave_battle clears advancing_to_reward" % mode_name)
		assert_almost_eq(Engine.time_scale, 1.0, 0.001, "[%s] _leave_battle restores time_scale" % mode_name)

	# Campaign begin_battle clears stale flags unless in_draft_battle is explicitly set
	_pollute_battle_state(g)
	g.in_draft_battle = false
	var pre_camp_sess: int = g.battle_session
	g.begin_battle(0)
	await get_tree().process_frame
	assert_eq(g.battle_session, pre_camp_sess + 1, "Campaign begin_battle bumps battle_session")
	assert_eq(_count_active_mode_flags(g), 0, "Campaign begin_battle clears all stale special mode flags")

	# Draft battle preserves in_draft_battle while wiping all other stale flags
	_pollute_battle_state(g)
	g.profile.draft_arena = {"deck": g.content.raw.startingDeck.duplicate(), "wins": 0, "losses": 0}
	g.begin_battle(0)
	await get_tree().process_frame
	assert_true(g.in_draft_battle, "Draft begin_battle preserves in_draft_battle")
	assert_eq(_count_active_mode_flags(g), 1, "Draft begin_battle clears all other stale flags")
	g._leave_battle()
	await get_tree().process_frame
	assert_eq(_count_active_mode_flags(g), 0, "Draft _leave_battle clears all mode flags")

	g.queue_free()

# ==============================================================================
# 2. Async await Race, Re-Entrancy, and Duplicate-Grant Guards
# ==============================================================================

func test_advance_to_reward_aborted_by_leave_battle_does_not_hijack_screen() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame
	g.battle_speed = 4.0
	g.begin_battle(0)
	await get_tree().process_frame
	g.combat.state.phase = "won"

	# Start _advance_to_reward without awaiting, then immediately leave battle during the delay.
	g._battle_screen._advance_to_reward()
	assert_true(g.advancing_to_reward, "_advance_to_reward sets advancing_to_reward before await")
	g._leave_battle()
	await get_tree().process_frame
	var gen_after_leave: int = g.screen_generation
	assert_false(g.advancing_to_reward, "_leave_battle resets advancing_to_reward")

	# Wait well past the 0.8s/speed delay; screen must NOT be hijacked to reward screen.
	await get_tree().create_timer(0.35).timeout
	assert_eq(g.screen_generation, gen_after_leave, "Aborted _advance_to_reward does not call show_reward() over Map")
	assert_false(g.advancing_to_reward, "advancing_to_reward remains false after aborted coroutine returns")
	g.queue_free()

func test_animate_finishing_blow_respects_reduce_motion_and_aborts_on_session_change() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame
	g.battle_speed = 4.0
	g.profile.reduce_motion = true
	g.begin_battle(4) # Stage 4 is Chapter 1 boss
	await get_tree().process_frame

	var dummy_box := Control.new()
	g.root.add_child(dummy_box)
	# Start finishing blow with reduce_motion = true: Engine.time_scale must stay 1.0
	g._battle_screen._animate_finishing_blow(dummy_box, null)
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "reduce_motion skips Engine.time_scale slow-motion")
	assert_null(g.overlay.get_node_or_null("BossFinisherFlash"), "reduce_motion skips BossFinisherFlash slow-mo block")

	# Abort mid-sequence via _leave_battle(); banner must be cleaned up cleanly
	g._leave_battle()
	await get_tree().create_timer(0.45).timeout
	assert_null(g.overlay.get_node_or_null("FinishingBlowBanner"), "Session change aborts finishing blow and cleans up banner")
	assert_almost_eq(Engine.time_scale, 1.0, 0.001, "Engine.time_scale stays 1.0 after abort")
	g.queue_free()

func test_rewards_single_claim_guard_blocks_manual_vs_auto_duplicate_grant() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame
	g.battle_speed = 1.0
	g.current_stage = 0
	g.pending_rewards = {"mode": "campaign", "gold": 30, "equipment": "", "rune": "", "relic": ""}
	g.auto_battle_active = true

	var options: Array = g._rewards_screen._get_reward_card_options()
	assert_true(options.size() >= 1, "Reward options exist")
	var total_owned_before: int = 0
	for k in g.profile.collection:
		total_owned_before += int(g.profile.collection[k])

	# Show reward details while auto-battle is active (starts _auto_handle_card_reward 0.35s timer)
	g.show_reward_details()
	var skip_btn: Button = g.root.find_child("RewardSkipBtn", true, false) as Button
	assert_not_null(skip_btn, "RewardSkipBtn present on campaign reward details")

	# Manual tap BEFORE the 0.35s auto-card timer expires, plus immediate double-tap!
	var dust_before: int = int(g.profile.get("spirit_dust", 0))
	skip_btn.pressed.emit()
	skip_btn.pressed.emit()
	# Stop auto-battle only after _auto_handle_card_reward has had a chance to check?
	# Even better: keep auto_battle_active=true across _auto_handle_card_reward's wait
	# while setting stamina=0 so _finish_reward cannot auto-push to Stage 2, proving
	# _auto_handle_card_reward is specifically blocked by _reward_details_claimed!
	g.profile.stamina.current = 0
	await get_tree().create_timer(0.45).timeout

	var dust_after: int = int(g.profile.get("spirit_dust", 0))
	assert_eq(dust_after - dust_before, 15, "Double-tapping RewardSkipBtn grants dust exactly once")
	var total_owned_after: int = 0
	for k in g.profile.collection:
		total_owned_after += int(g.profile.collection[k])
	assert_eq(total_owned_after, total_owned_before, "_auto_handle_card_reward does not grant a duplicate card after manual skip")
	g.auto_battle_active = false
	g.queue_free()

func test_finish_reward_aborts_on_screen_change_or_auto_stop_without_spending_stamina() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame
	g.battle_speed = 1.0
	g.current_stage = 0
	g.profile.position = 0
	g.profile.stamina.current = 50
	g.pending_rewards = {"mode": "campaign", "gold": 25, "equipment": "", "rune": "", "relic": ""}
	g.auto_battle_active = true

	# Case A: stop auto-battle mid-delay
	g._rewards_screen._finish_reward()
	g.auto_battle_active = false
	await get_tree().create_timer(0.45).timeout
	assert_eq(int(g.profile.stamina.current), 50, "Stopping auto-battle mid-_finish_reward delay spends 0 Stamina")
	assert_eq(int(g.profile.position), 0, "Stopping auto-battle mid-_finish_reward does not advance profile.position")

	# Case B: navigate away (screen_generation changes) mid-delay
	g.auto_battle_active = true
	g._rewards_screen._finish_reward()
	g.show_camp()
	var camp_gen: int = g.screen_generation
	await get_tree().create_timer(0.45).timeout
	assert_eq(int(g.profile.stamina.current), 50, "Navigating away mid-_finish_reward delay spends 0 Stamina")
	assert_eq(g.screen_generation, camp_gen, "Navigating away mid-_finish_reward does not hijack Camp screen")
	g.auto_battle_active = false
	g.queue_free()

func test_auto_handle_stage_event_generation_guard_and_rest_forage_toast() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame
	g.battle_speed = 4.0
	g.profile.unlocked = 0
	g.profile.claimed_stage_events = []
	g.auto_battle_active = true

	# Verify navigating away aborts _auto_handle_stage_event before claiming/granting gold
	var gold_before: int = int(g.profile.gold)
	g.show_event(1, "rest")
	g.show_camp()
	await get_tree().create_timer(0.30).timeout
	assert_eq(int(g.profile.gold), gold_before, "Leaving stage event aborts _auto_handle_stage_event before granting gold")
	assert_false(g._is_stage_event_claimed(1), "Aborted _auto_handle_stage_event does not mark stage claimed")

	# Verify completing Rest auto-handle uses dedicated bilingual ui.auto_rest_forage_toast
	g.auto_battle_active = true
	g.current_stage = 1
	g.pending_rewards = {"mode": "campaign", "gold": 0}
	g.show_event(1, "rest")
	await get_tree().create_timer(0.16).timeout
	g.auto_battle_active = false # stop before _finish_reward auto-push
	assert_eq(int(g.profile.gold), gold_before + 35, "Rest auto-handle forages +35 Gold")
	assert_true(g._is_stage_event_claimed(1), "Rest auto-handle marks stage event claimed")
	g.queue_free()

func test_branch_picker_double_tap_and_post_await_generation_guard() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame
	g.profile.relics = ["spiritCompass"]
	g.profile.gold = 100
	g.profile.stamina.current = 50
	g.profile.unlocked = 10
	g.profile.map_choices = {}
	g.show_map()
	await get_tree().process_frame

	var opts: Array[String] = ["battle", "elite"]
	g._map_screen._show_branch_picker(2, opts)
	await get_tree().process_frame
	var picker: Node = g.overlay.get_node_or_null("BranchPicker")
	assert_not_null(picker, "BranchPicker opened")

	var btns: Array[Button] = []
	for c in picker.find_children("*", "Button", true, false):
		btns.append(c as Button)
	assert_eq(btns.size(), 2, "BranchPicker renders 2 branch option cards")

	# Double-tap both option buttons back-to-back
	btns[0].pressed.emit()
	btns[1].pressed.emit()
	# Navigate away before the 0.1s post-show_map await resolves!
	g.show_camp()
	var camp_gen: int = g.screen_generation
	await get_tree().create_timer(0.18).timeout

	assert_eq(int(g.profile.gold), 115, "Double-tapping branch cards grants spiritCompass +15 Gold only once")
	assert_eq(int(g.profile.stamina.current), 50, "Navigating away before branch dispatch spends 0 Stamina")
	assert_eq(g.screen_generation, camp_gen, "Navigating away aborts branch picker dispatch (no battle hijack over Camp)")
	g.queue_free()

func test_season_pass_buy_and_restore_inflight_and_generation_guards() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame
	SupabaseClient.save_session({"access_token": "tok_m25", "refresh_token": "ref_m25", "user": {"id": "u_m25"}})
	var provider := FakeBillingProvider.new()
	PurchaseService.set_provider(provider)
	var http_calls := [0]
	var tree := get_tree()
	SupabaseClient.set_http_request_override(func(_url: String, _method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		http_calls[0] = int(http_calls[0]) + 1
		await tree.create_timer(0.10).timeout
		return {"ok": true, "code": 200, "data": {"verified": false, "premium": false}}
	)

	g.show_season_pass()
	await get_tree().process_frame

	# Concurrent double call to _buy_season_pass only fires provider & verify once
	g._camp_screen._buy_season_pass()
	g._camp_screen._buy_season_pass()
	# Navigate away mid-purchase: must NOT hijack back to Season Pass when await finishes
	g.show_map()
	var map_gen: int = g.screen_generation
	await get_tree().create_timer(0.18).timeout

	assert_eq(provider.calls, 1, "In-flight guard blocks concurrent duplicate _buy_season_pass calls")
	assert_eq(int(http_calls[0]), 1, "In-flight guard sends only one verify request for _buy_season_pass")
	assert_eq(g.screen_generation, map_gen, "Navigating away mid-_buy_season_pass prevents show_season_pass() hijack")
	assert_false(PurchaseService.has_premium(g.profile), "Fail-closed purchase gate remains intact")

	# Same check for _restore_season_pass
	provider.calls = 0
	http_calls[0] = 0
	g.show_season_pass()
	await get_tree().process_frame
	g._camp_screen._restore_season_pass()
	g._camp_screen._restore_season_pass()
	g.show_camp()
	var camp_gen: int = g.screen_generation
	await get_tree().create_timer(0.18).timeout

	assert_eq(provider.calls, 1, "In-flight guard blocks concurrent duplicate _restore_season_pass calls")
	assert_eq(int(http_calls[0]), 1, "In-flight guard sends only one verify request for _restore_season_pass")
	assert_eq(g.screen_generation, camp_gen, "Navigating away mid-_restore_season_pass prevents show_season_pass() hijack")
	g.queue_free()

# ==============================================================================
# 3. Strict Campaign Gating for Auto-Battle & Special-Mode Reward Routing
# ==============================================================================

func test_special_mode_auto_battle_isolation_across_all_9_modes() -> void:
	var g := _create_mounted_game("en")
	await get_tree().process_frame
	g.profile.position = 12
	g.profile.stamina.current = 40
	g.profile.draft_arena = {"deck": g.content.raw.startingDeck.duplicate(), "wins": 0, "losses": 0}

	var mode_cases: Array[Dictionary] = [
		{"mode": "phantom_arena", "launch": func(): g.begin_phantom_arena()},
		{"mode": "ghost_arena", "launch": func(): g.begin_ghost_arena_battle()},
		{"mode": "draft_battle", "launch": func(): g.in_draft_battle = true; g.begin_battle(0)},
		{"mode": "boss_rush", "launch": func(): g.begin_boss_rush_battle()},
		{"mode": "curse_run", "launch": func(): g.begin_curse_run_battle()},
		{"mode": "world_event", "launch": func(): g.begin_world_event_battle()},
		{"mode": "abyss", "launch": func(): g.begin_abyss_battle()},
		{"mode": "daily_trial", "launch": func(): g.begin_daily_trial()},
		{"mode": "weekly_challenge", "launch": func(): g.begin_weekly_challenge()},
	]

	for mc in mode_cases:
		var m_name: String = str(mc.mode)
		g.profile.position = 12
		g.profile.stamina.current = 40
		g._ensure_daily_trial_current()
		g._ensure_weekly_challenge_current()
		g.profile.daily_trial_record.stage = 0
		g.profile.weekly_challenge_record.stage = 0
		(mc.launch as Callable).call()
		await get_tree().process_frame

		g.auto_battle_active = true
		g.combat.state.phase = "won"
		g._grant_stage_rewards()
		assert_eq(str(g.pending_rewards.get("mode", "")), m_name, "[%s] pending_rewards tagged with mode='%s'" % [m_name, m_name])
		assert_false(g._rewards_screen._is_campaign_reward(), "[%s] _is_campaign_reward() is false" % m_name)

		g.show_reward_details()
		await get_tree().process_frame
		assert_not_null(g.root.find_child("RewardReturnChallengesBtn", true, false), "[%s] renders RewardReturnChallengesBtn" % m_name)
		assert_null(g.root.find_child("RewardSkipBtn", true, false), "[%s] does not render campaign 3-card picker / RewardSkipBtn" % m_name)

		g._finish_reward()
		await get_tree().process_frame
		assert_false(g.auto_battle_active, "[%s] _finish_reward cleanly stops auto_battle_active" % m_name)
		assert_eq(int(g.profile.stamina.current), 40, "[%s] spends 0 Stamina on _finish_reward" % m_name)
		assert_eq(int(g.profile.position), 12, "[%s] leaves profile.position untouched (no jump to Stage 1-2)" % m_name)

	# Campaign Auto-Push must still advance cleanly
	g.profile.position = 0
	g.profile.stamina.current = 40
	g.battle_speed = 4.0
	g.begin_battle(0)
	await get_tree().process_frame
	g.auto_battle_active = true
	g.combat.state.phase = "won"
	g._grant_stage_rewards()
	assert_eq(str(g.pending_rewards.get("mode", "")), "campaign", "Campaign win tags mode='campaign'")
	assert_true(g._rewards_screen._is_campaign_reward(), "Campaign _is_campaign_reward() is true")
	g._finish_reward()
	await get_tree().create_timer(0.20).timeout
	assert_eq(int(g.profile.stamina.current), 35, "Campaign Auto-Push still spends 5 Stamina")
	assert_eq(int(g.profile.position), 1, "Campaign Auto-Push advances profile.position to stage 1")
	g.auto_battle_active = false
	g._leave_battle()
	await get_tree().process_frame
	g.queue_free()

# ==============================================================================
# 4. Chapter-Parity Rebalancing for Phantom Arena & World Event
# ==============================================================================

func test_phantom_arena_and_world_event_chapter_parity() -> void:
	# Check Chapters 1 (unlocked=0), 5 (unlocked=20), 20 (unlocked=95), 50 (unlocked=245)
	var test_points: Array[Dictionary] = [
		{"chapter": 1, "unlocked": 0, "boss_stage": 4},
		{"chapter": 5, "unlocked": 20, "boss_stage": 24},
		{"chapter": 20, "unlocked": 95, "boss_stage": 99},
		{"chapter": 50, "unlocked": 245, "boss_stage": 249},
	]
	for pt in test_points:
		var ch: int = int(pt.chapter)
		var unlocked_val: int = int(pt.unlocked)
		var boss_enc: Dictionary = content.encounters[int(pt.boss_stage)]
		var boss_hp: float = float(boss_enc.health)
		var boss_dmg: float = float(boss_enc.damage)

		var pa: Dictionary = content.phantom_arena_encounter(unlocked_val, 0)
		assert_eq(int(pa.chapter), 102, "Ch %d Phantom Arena keeps chapter 102 sentinel" % ch)
		assert_eq(int(pa.level), ch, "Ch %d Phantom Arena level equals chapter" % ch)
		assert_false(str(pa.get("art_key", "")).is_empty(), "Ch %d Phantom Arena sets art_key" % ch)
		assert_true(float(pa.health) >= boss_hp * 0.8 and float(pa.health) <= boss_hp * 1.6,
			"Ch %d Phantom Arena HP (%d) tracks Campaign Boss HP (%.0f)" % [ch, int(pa.health), boss_hp])
		assert_true(float(pa.damage) >= boss_dmg * 0.7 and float(pa.damage) <= boss_dmg * 1.4,
			"Ch %d Phantom Arena DMG (%d) tracks Campaign Boss DMG (%.0f)" % [ch, int(pa.damage), boss_dmg])

		var we: Dictionary = content.world_event_encounter(0, unlocked_val)
		assert_eq(int(we.chapter), 103, "Ch %d World Event keeps chapter 103 sentinel" % ch)
		assert_eq(int(we.level), ch, "Ch %d World Event level equals chapter" % ch)
		assert_false(str(we.get("art_key", "")).is_empty(), "Ch %d World Event sets art_key" % ch)
		assert_true(float(we.health) >= boss_hp * 0.8 and float(we.health) <= boss_hp * 1.5,
			"Ch %d World Event HP (%d) tracks Campaign Boss HP (%.0f)" % [ch, int(we.health), boss_hp])
		assert_true(float(we.damage) >= boss_dmg * 0.65 and float(we.damage) <= boss_dmg * 1.35,
			"Ch %d World Event DMG (%d) tracks Campaign Boss DMG (%.0f)" % [ch, int(we.damage), boss_dmg])

# ==============================================================================
# 5. Special-Mode Battle HUD Headers & Live Encounter Lookup
# ==============================================================================

func test_special_mode_battle_stage_label_has_no_sentinel_chapters_both_locales() -> void:
	var sentinels: Array[String] = ["99-", "100-", "101-", "102-", "103-", "777-", "888-", "999-"]
	var puzzle_id: String = str(SpiritContent.LETHAL_PUZZLES[0].id)

	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code)
		await get_tree().process_frame
		g.profile.draft_arena = {"deck": g.content.raw.startingDeck.duplicate(), "wins": 1, "losses": 0}

		# Campaign Stage 1-1 MUST preserve "1-1 " prefix
		g.begin_battle(0)
		await get_tree().process_frame
		var camp_lbl: Label = g.root.find_child("BattleStageLabel", true, false) as Label
		assert_not_null(camp_lbl, "[%s] Campaign BattleStageLabel exists" % lang_code)
		assert_true(camp_lbl.text.begins_with("1-1 "), "[%s] Campaign keeps '1-1 ' prefix (got '%s')" % [lang_code, camp_lbl.text])
		g._leave_battle()
		await get_tree().process_frame

		var special_launchers: Array[Dictionary] = [
			{"name": "abyss", "launch": func(): g.begin_abyss_battle()},
			{"name": "daily_trial", "launch": func(): g.begin_daily_trial()},
			{"name": "weekly_challenge", "launch": func(): g.begin_weekly_challenge()},
			{"name": "boss_rush", "launch": func(): g.begin_boss_rush_battle()},
			{"name": "curse_run", "launch": func(): g.begin_curse_run_battle()},
			{"name": "world_event", "launch": func(): g.begin_world_event_battle()},
			{"name": "phantom_arena", "launch": func(): g.begin_phantom_arena()},
			{"name": "ghost_arena", "launch": func(): g.begin_ghost_arena_battle()},
			{"name": "draft_battle", "launch": func(): g.in_draft_battle = true; g.begin_battle(0)},
			{"name": "sandbox", "launch": func(): g.begin_sandbox_battle(2)},
			{"name": "tribulation", "launch": func(): g.begin_tribulation_battle()},
			{"name": "lethal_puzzle", "launch": func(): g.begin_lethal_puzzle_battle(puzzle_id)},
			{"name": "pagoda", "launch": func(): g.begin_pagoda_battle(3)},
			{"name": "training_dummy", "launch": func(): g.begin_training_dummy_battle()},
		]

		for entry in special_launchers:
			var m_name: String = str(entry.name)
			(entry.launch as Callable).call()
			await get_tree().process_frame
			var lbl: Label = g.root.find_child("BattleStageLabel", true, false) as Label
			assert_not_null(lbl, "[%s/%s] BattleStageLabel exists" % [lang_code, m_name])
			assert_false(lbl.text.strip_edges().is_empty(), "[%s/%s] BattleStageLabel non-empty" % [lang_code, m_name])
			for s_pref in sentinels:
				assert_false(lbl.text.begins_with(s_pref),
					"[%s/%s] BattleStageLabel '%s' must not expose sentinel prefix '%s'" % [lang_code, m_name, lbl.text, s_pref])
			if m_name in ["phantom_arena", "ghost_arena"]:
				assert_false(lbl.text.contains("1-1"),
					"[%s/%s] BattleStageLabel '%s' must not fall back to 1-1 Mistwood" % [lang_code, m_name, lbl.text])
				var enc: Dictionary = g._current_encounter()
				assert_eq(int(enc.get("chapter", -1)), 102 if m_name == "phantom_arena" else 103,
					"[%s/%s] _current_encounter() resolves live encounter instead of encounters[0]" % [lang_code, m_name])
			if m_name == "pagoda":
				var p_enc: Dictionary = g._current_encounter()
				assert_eq(int(p_enc.get("chapter", -1)), 777, "[%s/pagoda] _current_encounter() resolves live pagoda encounter" % lang_code)
			if m_name == "tribulation":
				var t_enc: Dictionary = g._current_encounter()
				assert_eq(int(t_enc.get("chapter", -1)), 888, "[%s/tribulation] _current_encounter() resolves live tribulation encounter" % lang_code)
			g._leave_battle()
			await get_tree().process_frame

		g.queue_free()

# ==============================================================================
# 6. Card Detail Modal Inscription/Affix, FoilConfirmModal, and UI_TEXT Parity
# ==============================================================================

func test_card_detail_inscription_affix_and_foil_confirmation_modal() -> void:
	for lang_code in ["zh-Hans", "en"]:
		var g := _create_mounted_game(lang_code)
		await get_tree().process_frame
		var card: Dictionary = g.content.card("strike")
		g.profile.card_runes["strike"] = "swift"
		g.profile.card_inscriptions["strike"] = "rune_iron_wall"
		g.profile.card_affixes["strike"] = "affix_swift"
		g.profile.spirit_dust = 20 # insufficient dust first
		g.profile.foil_cards = []

		g.show_deck()
		await get_tree().process_frame
		g._shop_deck_screen._show_card_detail_modal(card)
		await get_tree().process_frame

		var modal: Node = g.overlay.get_node_or_null("CardDetailModal")
		assert_not_null(modal, "[%s] CardDetailModal opens" % lang_code)
		var inscr_lbl: Label = modal.find_child("CardDetailInscriptionLabel", true, false) as Label
		var affix_lbl: Label = modal.find_child("CardDetailAffixLabel", true, false) as Label
		assert_not_null(inscr_lbl, "[%s] CardDetailInscriptionLabel rendered" % lang_code)
		assert_not_null(affix_lbl, "[%s] CardDetailAffixLabel rendered" % lang_code)
		var expected_inscr: String = str(SpiritContent.CARD_INSCRIPTIONS["rune_iron_wall"]["name_en" if lang_code == "en" else "name_zh"])
		assert_true(inscr_lbl.text.contains(expected_inscr), "[%s] inscription label contains %s" % [lang_code, expected_inscr])
		var expected_affix: String = "Swift" if lang_code == "en" else "迅捷"
		assert_true(affix_lbl.text.contains(expected_affix), "[%s] affix label contains %s" % [lang_code, expected_affix])

		# Clicking FoilBtn with insufficient dust (< 50) must NOT open FoilConfirmModal
		var foil_btn: Button = modal.find_child("FoilBtn_strike", true, false) as Button
		assert_not_null(foil_btn, "[%s] FoilBtn_strike exists" % lang_code)
		foil_btn.pressed.emit()
		await get_tree().process_frame
		assert_null(g.overlay.get_node_or_null("FoilConfirmModal"), "[%s] <50 dust does not open FoilConfirmModal" % lang_code)
		assert_eq(int(g.profile.spirit_dust), 20, "[%s] dust unchanged when <50" % lang_code)

		# Give 100 dust -> clicking FoilBtn opens FoilConfirmModal
		g.profile.spirit_dust = 100
		foil_btn.pressed.emit()
		await get_tree().process_frame
		var confirm_modal: Node = g.overlay.get_node_or_null("FoilConfirmModal")
		assert_not_null(confirm_modal, "[%s] FoilConfirmModal opens when dust >= 50" % lang_code)
		var cancel_btn: Button = confirm_modal.find_child("FoilCancelBtn", true, false) as Button
		var ok_btn: Button = confirm_modal.find_child("FoilConfirmBtn", true, false) as Button
		assert_not_null(cancel_btn, "[%s] FoilCancelBtn present" % lang_code)
		assert_not_null(ok_btn, "[%s] FoilConfirmBtn present" % lang_code)
		assert_true(cancel_btn.custom_minimum_size.y >= 44.0, "[%s] FoilCancelBtn >= 44pt HIG" % lang_code)
		assert_true(ok_btn.custom_minimum_size.y >= 44.0, "[%s] FoilConfirmBtn >= 44pt HIG" % lang_code)

		# Cancel spends 0 dust and does not foil
		cancel_btn.pressed.emit()
		await get_tree().process_frame
		assert_null(g.overlay.get_node_or_null("FoilConfirmModal"), "[%s] FoilCancelBtn closes FoilConfirmModal" % lang_code)
		assert_eq(int(g.profile.spirit_dust), 100, "[%s] Cancel spends 0 Spirit Dust" % lang_code)
		assert_false(g.profile.foil_cards.has("strike"), "[%s] Cancel does not foil card" % lang_code)

		# Confirm spends 50 dust and foils card
		foil_btn.pressed.emit()
		await get_tree().process_frame
		confirm_modal = g.overlay.get_node_or_null("FoilConfirmModal")
		ok_btn = confirm_modal.find_child("FoilConfirmBtn", true, false) as Button
		ok_btn.pressed.emit()
		await get_tree().process_frame
		assert_eq(int(g.profile.spirit_dust), 50, "[%s] Confirm deducts 50 Spirit Dust" % lang_code)
		assert_true(g.profile.foil_cards.has("strike"), "[%s] Confirm foils card" % lang_code)

		# Clicking FoilBtn again when already foil must NOT open FoilConfirmModal
		var refreshed_modal: Node = g.overlay.get_node_or_null("CardDetailModal")
		assert_not_null(refreshed_modal, "[%s] CardDetailModal reopens after confirm" % lang_code)
		var refreshed_foil_btn: Button = refreshed_modal.find_child("FoilBtn_strike", true, false) as Button
		refreshed_foil_btn.pressed.emit()
		await get_tree().process_frame
		assert_null(g.overlay.get_node_or_null("FoilConfirmModal"), "[%s] Already-foiled card does not open FoilConfirmModal" % lang_code)
		assert_eq(int(g.profile.spirit_dust), 50, "[%s] Already-foiled tap spends 0 Dust" % lang_code)

		g.queue_free()

func test_m25_ui_text_keys_bilingual_completeness() -> void:
	var required_keys: Array[String] = [
		"ui.card_detail_cost_fmt",
		"ui.card_detail_branch_fmt",
		"ui.card_detail_branch_flow",
		"ui.card_detail_branch_surge",
		"ui.card_detail_branch_base",
		"ui.card_detail_deck_owned_fmt",
		"ui.card_detail_remove_btn",
		"ui.card_detail_add_btn",
		"ui.card_detail_inscription_fmt",
		"ui.card_detail_affix_fmt",
		"ui.foil_confirm_title",
		"ui.foil_confirm_desc_fmt",
		"ui.foil_confirm_btn",
		"ui.meridian_stat_hp_fmt",
		"ui.meridian_stat_shield_fmt",
		"ui.meridian_stat_atk_fmt",
		"ui.meridian_stat_str_fmt",
		"ui.meridian_stat_draw_fmt",
		"ui.meridian_stat_energy_fmt",
		"ui.duration_hm_fmt",
		"ui.return_challenges",
		"ui.ghost_arena_stage_label_fmt",
		"ui.draft_stage_label_fmt",
		"ui.auto_rest_forage_toast",
	]
	for k in required_keys:
		assert_true(SpiritContent.UI_TEXT.has(k), "UI_TEXT contains key '%s'" % k)
		var zh: String = content.ui(k, "zh-Hans")
		var en: String = content.ui(k, "en")
		assert_false(zh.is_empty() or zh == k, "UI_TEXT['%s'] has non-empty zh-Hans" % k)
		assert_false(en.is_empty() or en == k, "UI_TEXT['%s'] has non-empty en" % k)
