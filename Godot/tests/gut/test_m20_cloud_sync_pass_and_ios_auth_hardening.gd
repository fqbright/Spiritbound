extends GutTest

# Milestone #020 Regression Suite:
# P0 Season Pass Rune Crash & Duplicate Equip Fallback, Fresh-Install Cloud Protection,
# Cross-Account Isolation & Conflict Flow, Supabase HTTP 401 Refresh+Retry,
# Merge Integrity, Late-Game Max HP Alignment, Apple Nonce, Cold-Launch OAuth & Chapter 31.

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
	SupabaseClient.clear_http_request_override()
	SupabaseClient.clear_delete_auth_user_override()
	SupabaseClient.clear_pkce_verifier()
	SupabaseClient.clear_session()
	SupabaseClient.force_offline_for_test = false
	PurchaseService.clear_provider()
	PurchaseService.clear_verify_override()
	PurchaseService.clear_receipts()
	SpiritAuth._reset_apple_signin_in_flight()
	SpiritAuth._reset_google_signin_in_flight()
	SpiritAuth._cleanup_auth_ipc_files(false)
	SpiritSave.reset()

func after_all() -> void:
	SupabaseClient.clear_http_request_override()
	SupabaseClient.clear_delete_auth_user_override()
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

func _make_game() -> SpiritGame:
	var g := SpiritGame.new()
	g.content = content
	add_child_autofree(g)
	return g

# ------------------------------------------------------------------------------
# Workstream 1: Season Pass Lv.5/10/15/20 Rune Crash & Duplicate Equipment Fallback
# ------------------------------------------------------------------------------

func test_w1_season_pass_rune_claims_claim_all_and_duplicate_equip_fallback() -> void:
	var g := _make_game()
	g.profile = SpiritSave.defaults(content)
	g.profile.season_pass = {"season_id": 1, "xp": 4000, "claimed_free": [], "claimed_premium": [], "is_premium": true}
	g.profile.gold = 100
	g.profile.spirit_dust = 5

	# Verify canonical rune IDs exist in SpiritContent.RUNES
	var valid_rune_ids: Dictionary = {}
	for rdef in SpiritContent.RUNES:
		valid_rune_ids[str(rdef.id)] = true

	var expected_runes := {5: "swift", 10: "burning", 15: "chain", 20: "siphon"}
	for tier in expected_runes:
		var expected_id: String = expected_runes[tier]
		var rw: Dictionary = g._camp_screen._get_season_pass_rewards(tier)
		assert_eq(str(rw.free.get("type", "")), "rune", "Tier %d free reward is rune" % tier)
		assert_eq(str(rw.free.get("id", "")), expected_id, "Tier %d rune ID is canonical '%s'" % [tier, expected_id])
		assert_true(valid_rune_ids.has(expected_id), "Rune '%s' exists in SpiritContent.RUNES" % expected_id)

		g._camp_screen._claim_season_pass_tier(tier, false)
		assert_eq(int(g.profile.rune_inventory.get(expected_id, 0)), 1, "Claiming Lv.%d increments rune_inventory['%s']" % [tier, expected_id])
		assert_true(bool(g.profile.compendium_discovered.get("runes", {}).get(expected_id, false)), "Claiming Lv.%d marks rune '%s' discovered" % [tier, expected_id])

	# Verify duplicate equipment fallback awards +150 Gold & +30 Spirit Dust
	g.profile.equipment_owned = ["emberBlade"]
	var gold_before_dup: int = int(g.profile.gold)
	var dust_before_dup: int = int(g.profile.spirit_dust)
	var dup_res: Dictionary = g._camp_screen._apply_pass_reward(g._camp_screen._get_season_pass_rewards(3).premium)
	assert_true(bool(dup_res.get("duplicate", false)), "Already-owned equipment triggers duplicate fallback")
	assert_eq(int(g.profile.gold), gold_before_dup + 150, "Duplicate equipment grants +150 Gold")
	assert_eq(int(g.profile.spirit_dust), dust_before_dup + 30, "Duplicate equipment grants +30 Spirit Dust")
	assert_false(str(dup_res.get("toast", "")).is_empty(), "Duplicate equipment provides localized fallback toast")

	# Verify bilingual UI_TEXT parity for updated Season Pass labels & duplicate toast
	for key in ["ui.season_pass_rune_burning", "ui.season_pass_rune_vampiric", "ui.season_pass_dup_equip_toast_fmt"]:
		var zh: String = content.ui(key, "zh-Hans")
		var en: String = content.ui(key, "en")
		assert_true(zh != key and not zh.is_empty(), "%s localized in zh-Hans" % key)
		assert_true(en != key and not en.is_empty(), "%s localized in en" % key)
	assert_eq(content.ui("ui.season_pass_rune_burning", "zh-Hans"), "符文·灼烧", "Burning rune label matches SpiritContent.RUNES")
	assert_eq(content.ui("ui.season_pass_rune_vampiric", "zh-Hans"), "符文·吸魂", "Siphon rune zh-Hans label matches SpiritContent.RUNES")
	assert_eq(content.ui("ui.season_pass_rune_vampiric", "en"), "Rune · Siphon", "Siphon rune en label matches SpiritContent.RUNES")

	# Verify _claim_all_season_pass() across all 20 free & premium tiers runs cleanly with zero crash
	g.profile.season_pass = {"season_id": 1, "xp": 4000, "claimed_free": [], "claimed_premium": [], "is_premium": true}
	g._camp_screen._claim_all_season_pass()
	assert_eq(g.profile.season_pass.claimed_free.size(), 20, "All 20 free tiers claimed")
	assert_eq(g.profile.season_pass.claimed_premium.size(), 20, "All 20 premium tiers claimed")
	assert_eq(int(g.profile.rune_inventory.get("swift", 0)), 2, "Claim all granted second swift rune")
	assert_eq(int(g.profile.rune_inventory.get("siphon", 0)), 2, "Claim all granted second siphon rune")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 2: Fresh Install Cloud Protection & Timestamp Ordering
# ------------------------------------------------------------------------------

func test_w2_fresh_install_preserves_updated_at_zero_and_downloads_cloud_save() -> void:
	SpiritSave.reset()
	var g := _make_game()
	# _ready() already ran _track_return_days, _ensure_quests_current, _ensure_daily_trial_current,
	# _ensure_weekly_challenge_current, _ensure_world_event_current, _ensure_login_reward_current.
	assert_false(SpiritSave.has_meaningful_progress(g.profile, content), "Fresh install has no meaningful progress")
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "Housekeeping writes during _ready() preserve updated_at == 0")

	# Simulate intro_seen completion, TitleLangBtn toggle, and app backgrounding (Safari OAuth switch)
	g.profile.intro_seen = true
	SpiritSave.write(g.profile, not SpiritSave.has_meaningful_progress(g.profile, content))
	g.show_title_screen()
	await get_tree().process_frame
	var lang_btn: Button = g.root.find_child("TitleLangBtn", true, false) as Button
	assert_not_null(lang_btn, "TitleLangBtn exists")
	if lang_btn != null:
		lang_btn.pressed.emit()
	g._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "intro_seen, TitleLangBtn, and APPLICATION_PAUSED preserve updated_at == 0 on fresh install")

	# Now sign in to an existing cloud account with saved progress
	var remote_save: Dictionary = SpiritSave.defaults(content)
	remote_save.gold = 999
	remote_save.unlocked = 42
	remote_save.updated_at = 1700001000
	var uploads := [0]

	SupabaseClient.force_offline_for_test = true
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_fresh_dl",
				"refresh_token": "ref_fresh_dl",
				"user": {"id": "uid_cloud_owner", "email": "cloud@test.com", "user_metadata": {"display_name": "CloudHero"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_cloud_owner", "save_data": remote_save}]}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_POST:
			uploads[0] += 1
			return {"ok": true, "code": 200, "error": "", "data": []}
		return {"ok": false, "code": 404, "error": "Unexpected URL: " + url, "data": null}
	)

	var done := [false, ""]
	await SpiritAuth.sign_in_with_supabase(g, "cloud@test.com", "secret123", func(ok: bool, info: String): done[0] = ok; done[1] = info)
	assert_true(done[0], "Fresh install sign-in succeeds")
	assert_eq(uploads[0], 0, "Fresh install NEVER overwrites remote cloud save")
	assert_eq(int(g.profile.gold), 999, "Downloaded cloud gold applied")
	assert_eq(int(g.profile.unlocked), 42, "Downloaded cloud unlocked stage applied")
	assert_eq(int(g.profile.updated_at), 1700001000, "Downloaded save preserves remote updated_at")
	assert_true(int(g.profile.account.cloud_synced_at) >= int(g.profile.updated_at), "cloud_synced_at >= remote updated_at prevents false future conflicts")

	# Subsequent newer remote update (lacking linked account metadata & with stale over-cap health)
	# downloads cleanly without opening CloudConflictModal, keeps cloud link intact, and clamps health
	var newer_remote: Dictionary = remote_save.duplicate(true)
	newer_remote.gold = 1450
	newer_remote.health = 9999
	newer_remote.updated_at = int(g.profile.account.cloud_synced_at) + 500
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_cloud_owner", "save_data": newer_remote}]}
		return {"ok": false, "code": 500, "error": "Unexpected", "data": null}
	)
	var sync_ok := [false]
	await SpiritAuth.sync_cloud_save(g, func(ok: bool): sync_ok[0] = ok)
	assert_true(sync_ok[0], "Subsequent newer remote update syncs cleanly")
	assert_null(g.overlay.get_node_or_null("CloudConflictModal"), "No false CloudConflictModal opened on clean newer remote update")
	assert_eq(int(g.profile.gold), 1450, "Newer remote gold downloaded cleanly")
	assert_true(SpiritSave.is_cloud_linked(g.profile), "Cloud link remains true after sync_cloud_save() downloads remote save without account metadata")
	assert_eq(str(g.profile.account.user_id), "uid_cloud_owner", "account.user_id preserved after sync_cloud_save() download")
	assert_eq(str(g.profile.account.provider), "supabase", "account.provider preserved after sync_cloud_save() download")
	assert_eq(int(g.profile.health), SpiritSave.compute_profile_max_hp(g.profile, content, false), "Downloaded remote save health clamped to computed Max HP")

	# Verify sync_cloud_save() falls back to session provider when local profile provider was reset to guest
	g.profile.account.provider = "guest"
	g.profile.account.user_id = ""
	SupabaseClient.save_session({"access_token": "tok_fb", "provider": "google", "user": {"id": "uid_cloud_owner", "email": "cloud@test.com"}})
	newer_remote.updated_at = int(g.profile.account.cloud_synced_at) + 1000
	var fb_ok := [false]
	await SpiritAuth.sync_cloud_save(g, func(ok: bool): fb_ok[0] = ok)
	assert_true(fb_ok[0], "sync_cloud_save succeeds when repairing guest local provider from active session")
	assert_true(SpiritSave.is_cloud_linked(g.profile), "Cloud link restored from active session provider")
	assert_eq(str(g.profile.account.provider), "google", "Session provider fallback applied cleanly")

	g.queue_free()
	await get_tree().process_frame

func test_w2_genuine_conflict_exercises_merge_keep_local_and_keep_cloud() -> void:
	SupabaseClient.force_offline_for_test = true
	for choice in ["merge", "local", "cloud"]:
		var g := _make_game()
		g.profile = SpiritSave.defaults(content)
		g.profile.gold = 333
		g.profile.unlocked = 12
		g.profile.relics = ["foxCharm"]
		g.profile.updated_at = 2000
		SpiritSave.link_account(g.profile, "supabase", "uid_conflict", "c@test.com", "Hero", true)
		g.profile.account.cloud_synced_at = 1000

		var remote_p: Dictionary = SpiritSave.defaults(content)
		remote_p.gold = 888
		remote_p.unlocked = 18
		remote_p.relics = ["windChime"]
		remote_p.fused_cards = {
			"fused_cloud_m20": {
				"id": "fused_cloud_m20",
				"name": "云霄灵刃",
				"name_en": "Cloud Spirit Blade",
				"cost": 1,
				"damage": 10
			}
		}
		remote_p.updated_at = 3000
		content.custom_cards.erase("fused_cloud_m20")

		SupabaseClient.save_session({"access_token": "tok_c", "user": {"id": "uid_conflict", "email": "c@test.com"}})
		var upload_count := [0]
		SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
			if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
				return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_conflict", "save_data": remote_p}]}
			if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_POST:
				upload_count[0] += 1
				return {"ok": true, "code": 200, "error": "", "data": []}
			return {"ok": false, "code": 404, "error": "Unexpected", "data": null}
		)

		var resolved := [false]
		await SpiritAuth.sync_cloud_save(g, func(ok: bool): resolved[0] = ok)
		await get_tree().process_frame
		var modal: Node = g.overlay.get_node_or_null("CloudConflictModal")
		assert_not_null(modal, "Genuine two-sided divergence opens CloudConflictModal (%s)" % choice)
		if modal != null:
			var btn_name: String = "ConflictMergeBtn" if choice == "merge" else ("ConflictKeepLocalBtn" if choice == "local" else "ConflictKeepCloudBtn")
			var btn: Button = modal.find_child(btn_name, true, false) as Button
			assert_not_null(btn, "%s exists in CloudConflictModal" % btn_name)
			if btn != null:
				btn.pressed.emit()
				await get_tree().process_frame
				await get_tree().process_frame

		assert_true(resolved[0], "Conflict resolution callback succeeded (%s)" % choice)
		assert_true(SpiritSave.is_cloud_linked(g.profile), "Cloud link remains true after %s conflict resolution" % choice)
		assert_eq(str(g.profile.account.user_id), "uid_conflict", "account.user_id preserved after %s conflict resolution" % choice)
		assert_true(int(g.profile.account.cloud_synced_at) >= int(g.profile.updated_at), "cloud_synced_at >= updated_at after %s" % choice)
		if choice == "merge":
			assert_eq(upload_count[0], 1, "Merge uploads merged save")
			assert_true(g.profile.relics.has("foxCharm") and g.profile.relics.has("windChime"), "Merge unions both relics")
			assert_eq(int(g.profile.unlocked), 18, "Merge preserves higher unlocked stage")
			assert_false(g.content.card("fused_cloud_m20").is_empty(), "Merge registers cloud-only fused cards immediately in content")
		elif choice == "local":
			assert_eq(upload_count[0], 1, "Keep Local uploads local save")
			assert_eq(int(g.profile.gold), 333, "Keep Local preserves local gold")
		elif choice == "cloud":
			assert_eq(upload_count[0], 0, "Keep Cloud does not overwrite cloud save")
			assert_eq(int(g.profile.gold), 888, "Keep Cloud adopts cloud gold")
			assert_eq(int(g.profile.updated_at), 3000, "Keep Cloud preserves remote updated_at")
			assert_false(g.content.card("fused_cloud_m20").is_empty(), "Keep Cloud registers cloud-only fused cards immediately in content")
		content.custom_cards.erase("fused_cloud_m20")

		g.queue_free()
		await get_tree().process_frame

func test_w2_conflict_modal_backdrop_cancel_unlocks_auth_modal_and_rolls_back_session() -> void:
	SupabaseClient.force_offline_for_test = true
	var g := _make_game()
	# Local guest with progress signs in via AuthModal and hits a genuine conflict
	g.profile = SpiritSave.defaults(content)
	g.profile.gold = 222
	g.profile.unlocked = 9
	g.profile.updated_at = 2000

	var remote_p: Dictionary = SpiritSave.defaults(content)
	remote_p.gold = 777
	remote_p.unlocked = 15
	remote_p.updated_at = 3000

	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_cancel_test",
				"refresh_token": "ref_cancel_test",
				"user": {"id": "uid_cancel_test", "email": "cancel@test.com"}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_cancel_test", "save_data": remote_p}]}
		return {"ok": false, "code": 404, "error": "Unexpected", "data": null}
	)

	g.show_auth_modal()
	await get_tree().process_frame
	var auth_modal: Node = g.overlay.get_node_or_null("AuthModal")
	assert_not_null(auth_modal, "AuthModal opened")
	var email_in: LineEdit = auth_modal.find_child("AuthEmailInput", true, false) as LineEdit
	var pass_in: LineEdit = auth_modal.find_child("AuthPasswordInput", true, false) as LineEdit
	var submit_btn: Button = auth_modal.find_child("AuthSubmitBtn", true, false) as Button
	var hint_lbl: Label = auth_modal.find_child("AuthHintLabel", true, false) as Label
	email_in.text = "cancel@test.com"
	pass_in.text = "secret123"
	submit_btn.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame

	var conflict_modal: Node = g.overlay.get_node_or_null("CloudConflictModal")
	assert_not_null(conflict_modal, "Conflict during AuthModal sign-in opens CloudConflictModal")
	assert_true(submit_btn.disabled, "AuthSubmitBtn is disabled while conflict resolution is pending")

	# Dismiss CloudConflictModal via backdrop tap
	var dim_btn: Button = conflict_modal.find_child("ModalBackdropDim", true, false) as Button
	assert_not_null(dim_btn, "CloudConflictModal has ModalBackdropDim")
	dim_btn.pressed.emit()
	await get_tree().process_frame
	await get_tree().process_frame

	assert_null(g.overlay.get_node_or_null("CloudConflictModal"), "CloudConflictModal closed on backdrop tap")
	assert_false(submit_btn.disabled, "AuthSubmitBtn re-enabled after cancelling CloudConflictModal")
	assert_eq(hint_lbl.text, g.t("ui.auth_signin_cancelled"), "AuthHintLabel displays localized cancellation message")
	assert_false(SupabaseClient.is_authenticated(), "Supabase session signed out cleanly on sign-in conflict cancel")
	assert_false(SpiritSave.is_cloud_linked(g.profile), "Local guest profile remains unlinked after cancel")
	assert_eq(int(g.profile.gold), 222, "Local guest progress untouched after cancel")

	# Also verify backdrop cancel during manual sync_cloud_save() invokes on_done(false) without signing out
	SpiritSave.link_account(g.profile, "supabase", "uid_cancel_sync", "sync@test.com", "SyncHero", true)
	g.profile.account.cloud_synced_at = 1000
	SupabaseClient.save_session({"access_token": "tok_sync_keep", "provider": "supabase", "user": {"id": "uid_cancel_sync", "email": "sync@test.com"}})
	var sync_res_cb := [true]
	await SpiritAuth.sync_cloud_save(g, func(ok: bool): sync_res_cb[0] = ok)
	await get_tree().process_frame
	var sync_modal: Node = g.overlay.get_node_or_null("CloudConflictModal")
	assert_not_null(sync_modal, "Manual sync conflict opens CloudConflictModal")
	if sync_modal != null:
		var dim2: Button = sync_modal.find_child("ModalBackdropDim", true, false) as Button
		dim2.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
	assert_false(sync_res_cb[0], "Manual sync backdrop cancel invokes on_done(false)")
	assert_true(SupabaseClient.is_authenticated(), "Manual sync cancel keeps existing Supabase session authenticated")
	assert_true(SpiritSave.is_cloud_linked(g.profile), "Manual sync cancel keeps profile cloud-linked")

	g.queue_free()
	await get_tree().process_frame

func test_w2_cross_account_isolation_and_receipt_cleanup() -> void:
	SupabaseClient.force_offline_for_test = true
	var g := _make_game()

	# Seed Account A with rich progress, premium, and cached IAP receipt
	g.profile = SpiritSave.defaults(content)
	g.profile.gold = 5000
	g.profile.unlocked = 60
	g.profile.season_pass.is_premium = true
	g.profile.updated_at = 1700002000
	SpiritSave.link_account(g.profile, "supabase", "uid_acct_a", "a@test.com", "AccountA", true)
	SupabaseClient.save_session({"access_token": "tok_a", "user": {"id": "uid_acct_a", "email": "a@test.com"}})
	PurchaseService.save_receipt(PurchaseService.PRODUCT_SEASON_PASS, "tx_a", "rcpt_a")
	assert_false(PurchaseService.load_receipts().is_empty(), "Receipt cached for Account A")

	# (a) Sign out Account A: receipts cleared, owner_user_id preserved, local progress intact
	SpiritAuth.sign_out(g)
	assert_true(PurchaseService.load_receipts().is_empty(), "sign_out clears cached receipts to prevent cross-account bleed")
	assert_eq(SpiritSave.owner_user_id(g.profile), "uid_acct_a", "sign_out preserves owner_user_id for isolation")
	assert_eq(int(g.profile.gold), 5000, "sign_out preserves local progress")

	# Account B signs in with existing remote save -> downloads Account B cleanly (zero Account A bleed)
	var save_b: Dictionary = SpiritSave.defaults(content)
	save_b.gold = 420
	save_b.unlocked = 7
	save_b.updated_at = 1700000500
	var uploads_b := [0]
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_b",
				"refresh_token": "ref_b",
				"user": {"id": "uid_acct_b", "email": "b@test.com", "user_metadata": {"display_name": "AccountB"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_acct_b", "save_data": save_b}]}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_POST:
			uploads_b[0] += 1
			return {"ok": true, "code": 200, "error": "", "data": []}
		return {"ok": false, "code": 404, "error": "Unexpected", "data": null}
	)
	var done_b := [false]
	await SpiritAuth.sign_in_with_supabase(g, "b@test.com", "secret123", func(ok: bool, _i: String): done_b[0] = ok)
	assert_true(done_b[0], "Account B sign-in succeeds")
	assert_eq(uploads_b[0], 0, "Account A's save is NOT uploaded to Account B")
	assert_eq(int(g.profile.gold), 420, "Account B's gold downloaded cleanly")
	assert_false(bool(g.profile.season_pass.get("is_premium", false)), "Account A's is_premium did NOT bleed into Account B")
	assert_eq(SpiritSave.owner_user_id(g.profile), "uid_acct_b", "owner_user_id updated to Account B")

	# (b) Account B signs out -> Account C signs UP (need_confirm=false, empty remote) -> resets to clean defaults
	g.profile.gold = 8888
	g.profile.season_pass.is_premium = true
	SpiritAuth.sign_out(g)
	var uploaded_c_body: Array = []
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/signup"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_c",
				"refresh_token": "ref_c",
				"user": {"id": "uid_acct_c", "email": "c@test.com", "user_metadata": {"display_name": "AccountC"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": []}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_POST:
			uploaded_c_body.append(body)
			return {"ok": true, "code": 200, "error": "", "data": []}
		return {"ok": false, "code": 404, "error": "Unexpected", "data": null}
	)
	var done_c := [false]
	await SpiritAuth.sign_up_with_supabase(g, "c@test.com", "secret123", "AccountC", func(ok: bool, _i: String): done_c[0] = ok)
	assert_true(done_c[0], "Account C sign-up succeeds")
	assert_eq(int(g.profile.gold), 30, "Account C starts with clean default gold (no Account B bleed)")
	assert_false(bool(g.profile.season_pass.get("is_premium", false)), "Account C starts non-premium")
	assert_eq(uploaded_c_body.size(), 1, "Account C's clean save uploaded once")
	assert_eq(int((uploaded_c_body[0] as Dictionary).save_data.gold), 30, "Uploaded Account C save contains clean default gold")

	# (c) Direct switch without prior sign_out() isolates via account.user_id fallback (legacy save without owner_user_id)
	# and clears previous account's cached IAP receipts on both reset_for_new_account and downloaded transitions.
	g.profile.gold = 9191
	g.profile.account.owner_user_id = ""
	g.profile.account.user_id = "uid_legacy_a"
	PurchaseService.save_receipt(PurchaseService.PRODUCT_SEASON_PASS, "tx_legacy_a", "rcpt_legacy_a")
	assert_false(PurchaseService.load_receipts().is_empty(), "Receipt cached before direct switch (reset_for_new_account)")
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_d",
				"refresh_token": "ref_d",
				"user": {"id": "uid_acct_d", "email": "d@test.com"}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": []}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_POST:
			return {"ok": true, "code": 200, "error": "", "data": []}
		return {"ok": false, "code": 404, "error": "Unexpected", "data": null}
	)
	var done_d := [false]
	await SpiritAuth.sign_in_with_supabase(g, "d@test.com", "secret123", func(ok: bool, _i: String): done_d[0] = ok)
	assert_true(done_d[0], "Direct account switch succeeds")
	assert_eq(int(g.profile.gold), 30, "Direct account switch resets to clean defaults via user_id fallback")
	assert_true(PurchaseService.load_receipts().is_empty(), "Direct switch (reset_for_new_account) clears previous account's cached receipts")

	# Direct switch into an existing cloud account (downloaded path) without prior sign_out() also clears receipts
	PurchaseService.save_receipt(PurchaseService.PRODUCT_SEASON_PASS, "tx_acct_d", "rcpt_acct_d")
	assert_false(PurchaseService.load_receipts().is_empty(), "Receipt cached before direct switch (downloaded)")
	var save_f: Dictionary = SpiritSave.defaults(content)
	save_f.gold = 650
	save_f.updated_at = 1700000900
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_f",
				"refresh_token": "ref_f",
				"user": {"id": "uid_acct_f", "email": "f@test.com"}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_acct_f", "save_data": save_f}]}
		return {"ok": false, "code": 404, "error": "Unexpected", "data": null}
	)
	var done_f := [false]
	await SpiritAuth.sign_in_with_supabase(g, "f@test.com", "secret123", func(ok: bool, _i: String): done_f[0] = ok)
	assert_true(done_f[0], "Direct account switch (downloaded) succeeds")
	assert_eq(int(g.profile.gold), 650, "Direct account switch downloads target account save")
	assert_true(PurchaseService.load_receipts().is_empty(), "Direct switch (downloaded) clears previous account's cached receipts")

	# (d) Cross-account switch fetch failure aborts cleanly without touching previous account or its cached receipts
	g.profile.gold = 4444
	PurchaseService.save_receipt(PurchaseService.PRODUCT_SEASON_PASS, "tx_keep_on_abort", "rcpt_keep_on_abort")
	assert_false(PurchaseService.load_receipts().is_empty(), "Receipt cached before aborted cross-account switch")
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_e",
				"refresh_token": "ref_e",
				"user": {"id": "uid_acct_e", "email": "e@test.com"}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": false, "code": 503, "error": "Service Unavailable", "data": null}
		return {"ok": true, "code": 200, "error": "", "data": {}}
	)
	var done_e := [true]
	await SpiritAuth.sign_in_with_supabase(g, "e@test.com", "secret123", func(ok: bool, _i: String): done_e[0] = ok)
	assert_false(done_e[0], "Cross-account switch fails cleanly when cloud fetch fails")
	assert_false(SupabaseClient.is_authenticated(), "Supabase session cleared on aborted cross-account switch")
	assert_eq(int(g.profile.gold), 4444, "Previous account's local save untouched on fetch failure")
	assert_false(PurchaseService.load_receipts().is_empty(), "Previous account's cached receipts preserved on aborted cross-account fetch failure")
	PurchaseService.clear_receipts()

	# (e) delete_account() preserves receipts on server failure and clears receipts on success
	SpiritSave.link_account(g.profile, "supabase", "uid_del_rcpt", "del@test.com", "DelUser", true)
	SupabaseClient.save_session({"access_token": "tok_del", "user": {"id": "uid_del_rcpt"}})
	PurchaseService.save_receipt(PurchaseService.PRODUCT_SEASON_PASS, "tx_del", "rcpt_del")
	SupabaseClient.set_delete_auth_user_override(func(_n): return {"ok": false, "error": "500"})
	var del_fail := [true]
	await SpiritAuth.delete_account(g, func(ok: bool): del_fail[0] = ok)
	assert_false(del_fail[0], "delete_account fails closed on server error")
	assert_false(PurchaseService.load_receipts().is_empty(), "Receipts preserved when server deletion fails")

	SupabaseClient.set_delete_auth_user_override(func(_n): return {"ok": true, "error": ""})
	var del_ok := [false]
	await SpiritAuth.delete_account(g, func(ok: bool): del_ok[0] = ok)
	assert_true(del_ok[0], "delete_account succeeds on verified server deletion")
	assert_true(PurchaseService.load_receipts().is_empty(), "Receipts cleared on verified account deletion")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 3: Supabase HTTP 401 Token Refresh + Retry
# ------------------------------------------------------------------------------

func test_w3_http_401_token_refresh_and_retry_for_delete_and_verify_purchase() -> void:
	SupabaseClient.force_offline_for_test = true
	SupabaseClient.save_session({
		"access_token": "expired_jwt_1",
		"refresh_token": "valid_refresh_1",
		"provider": "supabase",
		"user": {"id": "uid_401"}
	})

	# 1. delete_auth_user: 401 -> refresh -> retry with new Bearer token -> 200 ok
	var del_calls: Array = []
	SupabaseClient.set_http_request_override(func(url: String, _method: int, headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/functions/v1/delete-account"):
			var auth_hdr: String = ""
			for h in headers:
				if h.begins_with("Authorization:"):
					auth_hdr = h
			del_calls.append(auth_hdr)
			if auth_hdr == "Authorization: Bearer expired_jwt_1":
				return {"ok": false, "code": 401, "error": "JWT expired", "data": null}
			if auth_hdr == "Authorization: Bearer refreshed_jwt_1":
				return {"ok": true, "code": 200, "error": "", "data": {"ok": true}}
		if url.contains("/auth/v1/token?grant_type=refresh_token"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "refreshed_jwt_1",
				"refresh_token": "valid_refresh_2",
				"user": {"id": "uid_401"}
			}}
		return {"ok": false, "code": 500, "error": "Unexpected", "data": null}
	)
	var del_res: Dictionary = await SupabaseClient.delete_auth_user()
	assert_true(bool(del_res.get("ok", false)), "delete_auth_user succeeds after 401 refresh + retry")
	assert_eq(del_calls.size(), 2, "delete_auth_user attempted exactly 2 calls")
	assert_eq(del_calls[0], "Authorization: Bearer expired_jwt_1", "First call used expired token")
	assert_eq(del_calls[1], "Authorization: Bearer refreshed_jwt_1", "Retry used refreshed token")

	# 2. delete_auth_user fail-closed when refresh fails
	SupabaseClient.save_session({"access_token": "expired_jwt_fail", "refresh_token": "bad_refresh", "user": {"id": "uid_401"}})
	SupabaseClient.set_http_request_override(func(url: String, _method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/functions/v1/delete-account"):
			return {"ok": false, "code": 401, "error": "JWT expired", "data": null}
		if url.contains("/auth/v1/token?grant_type=refresh_token"):
			return {"ok": false, "code": 400, "error": "Invalid refresh token", "data": null}
		return {"ok": false, "code": 500, "error": "Unexpected", "data": null}
	)
	var del_fail: Dictionary = await SupabaseClient.delete_auth_user()
	assert_false(bool(del_fail.get("ok", false)), "delete_auth_user fails closed when refresh fails")

	# 3. verify_purchase: 401 -> refresh -> retry with new Bearer token -> verified premium
	SupabaseClient.save_session({"access_token": "expired_jwt_iap", "refresh_token": "valid_ref_iap", "user": {"id": "uid_401"}})
	var iap_calls: Array = []
	SupabaseClient.set_http_request_override(func(url: String, _method: int, headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/functions/v1/verify-purchase"):
			var auth_hdr: String = ""
			for h in headers:
				if h.begins_with("Authorization:"):
					auth_hdr = h
			iap_calls.append(auth_hdr)
			if auth_hdr == "Authorization: Bearer expired_jwt_iap":
				return {"ok": false, "code": 401, "error": "JWT expired", "data": null}
			if auth_hdr == "Authorization: Bearer refreshed_jwt_iap":
				return {"ok": true, "code": 200, "error": "", "data": {"ok": true, "premium": true}}
		if url.contains("/auth/v1/token?grant_type=refresh_token"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "refreshed_jwt_iap",
				"refresh_token": "valid_ref_iap_2",
				"user": {"id": "uid_401"}
			}}
		return {"ok": false, "code": 500, "error": "Unexpected", "data": null}
	)
	var iap_res: Dictionary = await SupabaseClient.verify_purchase(PurchaseService.PRODUCT_SEASON_PASS, "rcpt_401", "tx_401")
	assert_true(bool(iap_res.get("ok", false)) and bool(iap_res.get("premium", false)), "verify_purchase succeeds after 401 refresh + retry")
	assert_eq(iap_calls.size(), 2, "verify_purchase attempted exactly 2 calls")
	assert_eq(iap_calls[1], "Authorization: Bearer refreshed_jwt_iap", "verify_purchase retry sent refreshed Bearer token")

	# 4. verify_purchase fail-closed when refresh fails
	SupabaseClient.save_session({"access_token": "expired_jwt_iap2", "refresh_token": "bad_ref", "user": {"id": "uid_401"}})
	SupabaseClient.set_http_request_override(func(url: String, _method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/functions/v1/verify-purchase"):
			return {"ok": false, "code": 401, "error": "JWT expired", "data": null}
		if url.contains("/auth/v1/token?grant_type=refresh_token"):
			return {"ok": false, "code": 400, "error": "Refresh denied", "data": null}
		return {"ok": false, "code": 500, "error": "Unexpected", "data": null}
	)
	var iap_fail: Dictionary = await SupabaseClient.verify_purchase(PurchaseService.PRODUCT_SEASON_PASS, "rcpt_fail", "tx_fail")
	assert_false(bool(iap_fail.get("ok", false)), "verify_purchase fails closed on failed refresh")
	assert_false(bool(iap_fail.get("premium", false)), "verify_purchase never grants premium on failed refresh")

# ------------------------------------------------------------------------------
# Workstream 4: Merge Integrity & Late-Game Max HP Alignment
# ------------------------------------------------------------------------------

func test_w4_merge_integrity_samsara_premium_revocation_and_missing_fields() -> void:
	# 1. Samsara-coupled unlocked/position prevents NG+ stage skipping
	var local_ng0: Dictionary = SpiritSave.defaults(content)
	local_ng0.updated_at = 1000
	local_ng0.samsara_count = 0
	local_ng0.unlocked = 249
	local_ng0.position = 249

	var cloud_ng1: Dictionary = SpiritSave.defaults(content)
	cloud_ng1.updated_at = 2000
	cloud_ng1.samsara_count = 1
	cloud_ng1.unlocked = 3
	cloud_ng1.position = 2

	var merged_ng: Dictionary = SpiritSave.merge_profiles(local_ng0, cloud_ng1)
	assert_eq(int(merged_ng.samsara_count), 1, "Higher samsara_count preserved")
	assert_eq(int(merged_ng.unlocked), 3, "Unlocked taken from higher-Samsara snapshot (prevents NG+ stage skip)")
	assert_eq(int(merged_ng.position), 2, "Position taken from higher-Samsara snapshot")

	# 2. Revoked is_premium is NOT resurrected from older snapshot
	var local_revoked: Dictionary = SpiritSave.defaults(content)
	local_revoked.updated_at = 5000
	local_revoked.season_pass.is_premium = false
	local_revoked["entitlements"] = {PurchaseService.ENTITLEMENT_SEASON_PASS: false}
	local_revoked.compendium_discovered = {"runes": {"swift": true}, "legacy_cards": ["strike"]}
	local_revoked["weekly_challenge_record"] = {"week": 100, "stage": 2, "badges": 1, "best_stage": 4}
	local_revoked.card_branches = {"strike": "flow"}
	local_revoked.career_stats.total_battles = 20
	local_revoked.career_stats.victories = 15
	local_revoked.career_stats.favorite_cards = {"strike": 50}
	local_revoked.career_stats.hall_of_fame = ["run_a"]
	local_revoked.hero_skins = {"fox_spirit": "default", "stone_sentinel": "obsidian"}

	var cloud_stale_prem: Dictionary = SpiritSave.defaults(content)
	cloud_stale_prem.updated_at = 3000
	cloud_stale_prem.season_pass.is_premium = true
	cloud_stale_prem["entitlements"] = {PurchaseService.ENTITLEMENT_SEASON_PASS: true}
	cloud_stale_prem.compendium_discovered = {"runes": {"burning": true}, "legacy_cards": ["foxfire"]}
	cloud_stale_prem["weekly_challenge_record"] = {"week": 100, "stage": 5, "badges": 3, "best_stage": 7}
	cloud_stale_prem.card_branches = {"ward": "surge"}
	cloud_stale_prem.career_stats.total_battles = 35
	cloud_stale_prem.career_stats.bosses_slain = 8
	cloud_stale_prem.career_stats.favorite_cards = {"strike": 30, "foxfire": 40}
	cloud_stale_prem.career_stats.hall_of_fame = ["run_b"]
	cloud_stale_prem.hero_skins = {"fox_spirit": "celestial", "stone_sentinel": "default"}

	var merged_all: Dictionary = SpiritSave.merge_profiles(local_revoked, cloud_stale_prem)
	assert_false(bool(merged_all.season_pass.get("is_premium", false)), "Stale cloud is_premium is NOT resurrected over newer revoked local")
	assert_false(bool(merged_all.entitlements.get(PurchaseService.ENTITLEMENT_SEASON_PASS, false)), "Entitlement follows authoritative newer snapshot")
	assert_true(bool(merged_all.compendium_discovered.get("runes", {}).get("swift", false)) and bool(merged_all.compendium_discovered.get("runes", {}).get("burning", false)), "Dictionary compendium_discovered categories unioned cleanly")
	assert_true((merged_all.compendium_discovered.get("legacy_cards", []) as Array).has("strike") and (merged_all.compendium_discovered.get("legacy_cards", []) as Array).has("foxfire"), "Legacy Array compendium_discovered categories unioned cleanly")
	assert_eq(int(merged_all.weekly_challenge_record.best_stage), 7, "weekly_challenge_record best_stage takes maxi")
	assert_eq(int(merged_all.weekly_challenge_record.badges), 3, "weekly_challenge_record badges takes maxi")
	assert_eq(int(merged_all.weekly_challenge_record.stage), 5, "weekly_challenge_record same-week stage takes maxi")
	assert_eq(str(merged_all.card_branches.get("strike", "")), "flow", "Local card_branches preserved")
	assert_eq(str(merged_all.card_branches.get("ward", "")), "surge", "Other card_branches merged")
	assert_eq(int(merged_all.career_stats.total_battles), 35, "career_stats total_battles takes maxi")
	assert_eq(int(merged_all.career_stats.bosses_slain), 8, "career_stats bosses_slain takes maxi")
	assert_eq(int(merged_all.career_stats.favorite_cards.get("strike", 0)), 50, "favorite_cards takes maxi")
	assert_eq(int(merged_all.career_stats.favorite_cards.get("foxfire", 0)), 40, "favorite_cards preserves other keys")
	assert_true(merged_all.career_stats.hall_of_fame.has("run_a") and merged_all.career_stats.hall_of_fame.has("run_b"), "hall_of_fame unioned")
	assert_eq(str(merged_all.hero_skins.get("fox_spirit", "")), "celestial", "Non-default hero_skin preserved over default")
	assert_eq(str(merged_all.hero_skins.get("stone_sentinel", "")), "obsidian", "Existing non-default hero_skin kept")

func test_w4_late_game_max_hp_alignment_on_load_and_breakthrough() -> void:
	var p: Dictionary = SpiritSave.defaults(content)
	p.cultivation_realm = 3 # +30 -> 90
	p.vitality_gourd_hp = 25 # +25 -> 115
	p.relics = ["titanBell"] # +20 -> 135
	p.astral_roots = {"metal": 0, "wood": 2, "water": 0, "fire": 0, "earth": 0} # +10 -> 145
	p.health = 145
	SpiritSave.write(p)

	var computed: int = SpiritSave.compute_profile_max_hp(p, content, false)
	assert_eq(computed, 145, "compute_profile_max_hp sums realm + gourd + titanBell + wood root")

	var loaded: Dictionary = SpiritSave.load_profile(content)
	assert_eq(int(loaded.health), 145, "load_profile() preserves late-game HP > 100 without truncating to 100")

	var g := _make_game()
	g.profile = loaded
	assert_eq(g._computed_max_hp(), 145, "SpiritGame._computed_max_hp() delegates to SpiritSave.compute_profile_max_hp()")

	# Advancing cultivation realm from 3 -> 4 raises cap to 155 and heals +10 to 155 without clamping at 100
	var advanced: bool = SpiritSave.advance_cultivation_realm(loaded, content)
	assert_true(advanced, "advance_cultivation_realm(profile, content) advances realm 3 -> 4")
	assert_eq(int(loaded.health), 155, "advance_cultivation_realm preserves HP > 100 up to unified Max HP cap")

	# 1-arg minimal-dict call still works cleanly without crash
	var min_prof: Dictionary = {"cultivation_realm": 0, "health": 60}
	var min_adv: bool = SpiritSave.advance_cultivation_realm(min_prof)
	assert_true(min_adv, "1-arg advance_cultivation_realm works on minimal dictionary")
	assert_eq(int(min_prof.health), 70, "1-arg minimal advance_cultivation_realm bumps health to 70")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 5: Apple Nonce, Cold-Launch OAuth, Chapter 31 & Account Setup Wording
# ------------------------------------------------------------------------------

func test_w5_apple_nonce_cold_launch_oauth_chapter31_and_auth_wording() -> void:
	SupabaseClient.force_offline_for_test = true
	var g := _make_game()
	g.profile = SpiritSave.defaults(content)

	# 1. _on_native_apple_login forwards nonce to sign_in_with_id_token
	var captured_bodies: Array = []
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=id_token"):
			captured_bodies.append(body)
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_apple",
				"refresh_token": "ref_apple",
				"user": {"id": "uid_apple_nonce", "email": "a@privaterelay.appleid.com"}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": []}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_POST:
			return {"ok": true, "code": 200, "error": "", "data": []}
		return {"ok": false, "code": 404, "error": "Unexpected", "data": null}
	)
	var apple_done := [false]
	await SpiritAuth._on_native_apple_login({
		"status": "success",
		"user_id": "apple_sub_1",
		"email": "a@privaterelay.appleid.com",
		"display_name": "NonceHero",
		"id_token": "apple_jwt_abc",
		"nonce": "raw_crypto_nonce_32chars"
	}, g, func(ok: bool, _p: String): apple_done[0] = ok)
	assert_true(apple_done[0], "Apple sign-in with nonce succeeds")
	assert_eq(captured_bodies.size(), 1, "sign_in_with_id_token called once")
	assert_eq(str((captured_bodies[0] as Dictionary).get("nonce", "")), "raw_crypto_nonce_32chars", "Raw nonce forwarded to Supabase id_token exchange")
	assert_false(SpiritAuth.is_apple_signin_in_flight(), "_apple_signin_in_flight reset after completion")

	# 2. Cold-launch OAuth recovery consumes user://oauth_callback_result.json and resets _google_signin_in_flight
	SupabaseClient.clear_session()
	g.profile = SpiritSave.defaults(content)
	var _auth_url: String = SupabaseClient.get_oauth_authorize_url("google", "spiritbound://auth-callback")
	var cb_file := FileAccess.open("user://oauth_callback_result.json", FileAccess.WRITE)
	cb_file.store_string(JSON.stringify({"url": "spiritbound://auth-callback?code=pkce_cold_code_123"}))
	cb_file.close()
	assert_true(SpiritAuth.has_pending_oauth_callback(), "Pending cold-launch OAuth callback detected")

	var remote_goog: Dictionary = SpiritSave.defaults(content)
	remote_goog.gold = 777
	remote_goog.updated_at = 1700003000
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=pkce"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_goog_cold",
				"refresh_token": "ref_goog_cold",
				"expires_in": 3600,
				"user": {"id": "uid_goog_cold", "email": "cold@gmail.com", "user_metadata": {"full_name": "ColdUser"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_goog_cold", "save_data": remote_goog}]}
		return {"ok": false, "code": 404, "error": "Unexpected", "data": null}
	)
	var cold_done := [false]
	var consumed: bool = await SpiritAuth.consume_pending_oauth_callback(g, func(ok: bool, _p: String): cold_done[0] = ok)
	assert_true(consumed and cold_done[0], "Cold-launch OAuth callback consumed and signed in")
	assert_false(SpiritAuth.is_google_signin_in_flight(), "_google_signin_in_flight reset on success")
	assert_false(SpiritAuth.has_pending_oauth_callback(), "Callback IPC file removed after consumption")
	assert_eq(int(g.profile.gold), 777, "Cold-launch OAuth downloaded cloud save")

	# Error exit paths (missing url & failed PKCE exchange) also reset _google_signin_in_flight cleanly
	var bad_cb := FileAccess.open("user://oauth_callback_result.json", FileAccess.WRITE)
	bad_cb.store_string(JSON.stringify({"missing_url": true}))
	bad_cb.close()
	var bad_res: bool = await SpiritAuth.consume_pending_oauth_callback(g)
	assert_false(bad_res, "Missing-url cold-launch OAuth returns false")
	assert_false(SpiritAuth.is_google_signin_in_flight(), "_google_signin_in_flight reset on missing-url error path")

	var fail_cb := FileAccess.open("user://oauth_callback_result.json", FileAccess.WRITE)
	fail_cb.store_string(JSON.stringify({"url": "spiritbound://auth-callback?code=no_verifier_code"}))
	fail_cb.close()
	SupabaseClient.clear_pkce_verifier()
	var fail_res: bool = await SpiritAuth.consume_pending_oauth_callback(g)
	assert_false(fail_res, "PKCE exchange without verifier returns false")
	assert_false(SpiritAuth.is_google_signin_in_flight(), "_google_signin_in_flight reset on PKCE failure exit path")

	# 3. All 50 CHAPTER_PATH_WAYPOINTS progress strictly bottom-to-top (including Chapter 31)
	assert_eq(SpiritGame.CHAPTER_PATH_WAYPOINTS.size(), 50, "All 50 chapters have waypoint definitions")
	for ch_idx in range(SpiritGame.CHAPTER_PATH_WAYPOINTS.size()):
		var wps: Array = SpiritGame.CHAPTER_PATH_WAYPOINTS[ch_idx]
		assert_eq(wps.size(), 5, "Chapter %d has 5 waypoints" % ch_idx)
		for i in range(wps.size() - 1):
			assert_gt(float((wps[i] as Vector2).y), float((wps[i + 1] as Vector2).y), "Chapter %d waypoint %d->%d ascends bottom-to-top" % [ch_idx, i, i + 1])

	# 4. Account Setup SignInWithEmailBtn uses consistent ui.auth_cloud_account wording in both languages
	for lang_code in ["zh-Hans", "en"]:
		g.lang = lang_code
		g.profile.language = lang_code
		g.show_account_setup()
		await get_tree().process_frame
		var email_btn: Button = g.root.find_child("SignInWithEmailBtn", true, false) as Button
		assert_not_null(email_btn, "SignInWithEmailBtn rendered on Account Setup (%s)" % lang_code)
		if email_btn != null:
			var expected_txt: String = content.ui("ui.auth_cloud_account", lang_code)
			var btn_lbls: Array = email_btn.find_children("*", "Label", true, false)
			var actual_txt: String = (btn_lbls[0] as Label).text if not btn_lbls.is_empty() else email_btn.text
			assert_eq(actual_txt, expected_txt, "SignInWithEmailBtn uses ui.auth_cloud_account in %s" % lang_code)

	g.queue_free()
	await get_tree().process_frame
