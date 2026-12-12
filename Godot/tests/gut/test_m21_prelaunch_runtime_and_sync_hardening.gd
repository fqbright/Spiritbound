extends GutTest

# Milestone #021 Regression Suite:
# Canonical Idle Harvest Runes & Compendium Discovery Integrity,
# Auth/Cloud Sync Split-Brain Elimination, In-Flight Account Deletion & Busy UX,
# HTTP 401 JWT Refresh on Remaining PostgREST Endpoints, IO/Type Guards & Bounded Sync Queue,
# Fresh-Install Settings Timestamp Preservation, Rate Prompt Stat Paths & Battle HUD Badge Anchoring.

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
	SupabaseClient._reset_flush_in_flight()
	SupabaseClient.force_offline_for_test = false
	PurchaseService.clear_provider()
	PurchaseService.clear_verify_override()
	PurchaseService.clear_receipts()
	SpiritAuth._reset_apple_signin_in_flight()
	SpiritAuth._reset_google_signin_in_flight()
	SpiritAuth._reset_delete_account_in_flight()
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
# Workstream 1: Canonical Idle Harvest Runes & Compendium Discovery Integrity
# ------------------------------------------------------------------------------

func test_w1_idle_harvest_canonical_runes_discovery_migration_and_hero_switch() -> void:
	var g := _make_game()
	var valid_rune_ids: Dictionary = {}
	for rdef in SpiritContent.RUNES:
		valid_rune_ids[str(rdef.id)] = true

	# 4h milestone across multiple profile.position values grants ONLY canonical RUNES IDs + marks discovery
	for pos_val in [0, 1, 2, 3, 4, 7, 13, 25]:
		g.profile = SpiritSave.defaults(content)
		g.profile.position = pos_val
		g.profile.idle_harvest = {"last_claim_time": int(Time.get_unix_time_from_system()) - 15000, "last_fast_claim_day": -1}
		g.claim_idle_harvest()
		var expected_id: String = str(SpiritContent.RUNES[pos_val % SpiritContent.RUNES.size()].id)
		assert_true(valid_rune_ids.has(expected_id), "Expected rune '%s' is canonical" % expected_id)
		assert_eq(int(g.profile.rune_inventory.get(expected_id, 0)), 1, "Position %d grants canonical rune '%s'" % [pos_val, expected_id])
		for granted_id in g.profile.rune_inventory.keys():
			assert_true(valid_rune_ids.has(str(granted_id)), "No phantom rune IDs granted at pos %d (got '%s')" % [pos_val, str(granted_id)])
		assert_true(bool(g.profile.compendium_discovered.get("runes", {}).get(expected_id, false)), "4h Idle Harvest marks rune '%s' discovered" % expected_id)

	# 12h milestone marks capstone card discovered in Compendium
	g.profile = SpiritSave.defaults(content)
	g.profile.hero_class = "miasma_witch"
	g.profile.idle_harvest = {"last_claim_time": int(Time.get_unix_time_from_system()) - 45000, "last_fast_claim_day": -1}
	g.claim_idle_harvest()
	assert_eq(int(g.profile.collection.get("catalyst", 0)), 1, "12h milestone grants Miasma Witch capstone card 'catalyst'")
	assert_true(bool(g.profile.compendium_discovered.get("cards", {}).get("catalyst", false)), "12h milestone marks capstone card 'catalyst' discovered")

	# SpiritSave._migrate() remaps legacy r_fire_1..r_void_1 to canonical IDs (summing into existing counts)
	var legacy_profile: Dictionary = SpiritSave.defaults(content)
	legacy_profile.rune_inventory = {
		"r_fire_1": 2,
		"burning": 1,
		"r_water_1": 3,
		"r_wood_1": 1,
		"r_stone_1": 4,
		"r_void_1": 2,
	}
	legacy_profile.compendium_discovered = {"runes": {"r_fire_1": true, "r_void_1": true}}
	SpiritSave._migrate(legacy_profile)
	for phantom_key in ["r_fire_1", "r_water_1", "r_wood_1", "r_stone_1", "r_void_1"]:
		assert_false(legacy_profile.rune_inventory.has(phantom_key), "Phantom key '%s' erased by _migrate()" % phantom_key)
	assert_eq(int(legacy_profile.rune_inventory.get("burning", 0)), 3, "r_fire_1 (2) + burning (1) summed to 3")
	assert_eq(int(legacy_profile.rune_inventory.get("siphon", 0)), 3, "r_water_1 remapped to siphon")
	assert_eq(int(legacy_profile.rune_inventory.get("swift", 0)), 1, "r_wood_1 remapped to swift")
	assert_eq(int(legacy_profile.rune_inventory.get("guardian", 0)), 4, "r_stone_1 remapped to guardian")
	assert_eq(int(legacy_profile.rune_inventory.get("echo", 0)), 2, "r_void_1 remapped to echo")
	assert_true(bool(legacy_profile.compendium_discovered.get("runes", {}).get("burning", false)), "Legacy discovered rune remapped to burning")
	assert_true(bool(legacy_profile.compendium_discovered.get("runes", {}).get("echo", false)), "Legacy discovered rune remapped to echo")

	# Also verify full save/load_profile() path heals phantom runes on load
	var disk_legacy: Dictionary = SpiritSave.defaults(content)
	disk_legacy.rune_inventory = {"r_water_1": 2, "r_stone_1": 1}
	SpiritSave.write(disk_legacy)
	var loaded: Dictionary = SpiritSave.load_profile(content)
	assert_false(loaded.rune_inventory.has("r_water_1"), "load_profile heals r_water_1")
	assert_eq(int(loaded.rune_inventory.get("siphon", 0)), 2, "load_profile remaps r_water_1 -> siphon")
	assert_eq(int(loaded.rune_inventory.get("guardian", 0)), 1, "load_profile remaps r_stone_1 -> guardian")

	# HeroSwitchConfirmOkBtn marks granted signature relic discovered in Compendium
	g.profile = SpiritSave.defaults(content)
	g.profile.unlocked = 30
	g.profile.hero_class = "fox_spirit"
	g.profile.relics = []
	g.profile.compendium_discovered = {}
	g.show_camp()
	await get_tree().process_frame
	var target_hero: Dictionary = {}
	for h in SpiritContent.HERO_CLASSES:
		if str(h.get("id", "")) == "stone_sentinel":
			target_hero = h
			break
	assert_false(target_hero.is_empty(), "stone_sentinel hero archetype exists")
	var expected_relic: String = str(target_hero.get("relic", ""))
	assert_false(expected_relic.is_empty(), "stone_sentinel has signature relic")
	g._camp_screen._request_hero_switch(target_hero)
	await get_tree().process_frame
	var ok_btn: Button = g.overlay.find_child("HeroSwitchConfirmOkBtn", true, false) as Button
	assert_not_null(ok_btn, "HeroSwitchConfirmOkBtn exists")
	if ok_btn != null:
		ok_btn.pressed.emit()
		await get_tree().process_frame
	assert_true(g.profile.relics.has(expected_relic), "Hero switch grants signature relic")
	assert_true(bool(g.profile.compendium_discovered.get("relics", {}).get(expected_relic, false)), "Hero switch marks signature relic discovered in Compendium")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 2: Auth/Cloud Sync Split-Brain Elimination & Upload Failure Handling
# ------------------------------------------------------------------------------

func test_w2_auth_session_rollback_and_upload_failure_consistency() -> void:
	var g := _make_game()
	SupabaseClient.force_offline_for_test = true

	# Case A: Guest sign-in whose cloud save fetch fails MUST roll back Supabase session (no split-brain)
	g.profile = SpiritSave.defaults(content)
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_guest_fail",
				"refresh_token": "ref_guest_fail",
				"user": {"id": "uid_guest_fail", "email": "gf@test.com", "user_metadata": {"display_name": "GuestFail"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": false, "code": 503, "error": "Service Unavailable", "data": null}
		if url.contains("/auth/v1/logout"):
			return {"ok": true, "code": 204, "error": "", "data": null}
		return {"ok": false, "code": 404, "error": "Unexpected: " + url, "data": null}
	)
	var done_a := [true, ""]
	await SpiritAuth.sign_in_with_supabase(g, "gf@test.com", "pw1234", func(ok: bool, info: String): done_a[0] = ok; done_a[1] = info)
	assert_false(done_a[0], "Guest sign-in reports failure when cloud fetch fails")
	assert_false(SupabaseClient.is_authenticated(), "Supabase session rolled back on guest sign-in fetch failure (no split-brain)")
	assert_false(SpiritSave.is_cloud_linked(g.profile), "Profile remains unlinked guest on failed sign-in")

	# Case B: Same-account re-sign-in whose cloud fetch fails ALSO rolls back Supabase session
	g.profile = SpiritSave.defaults(content)
	g.profile.account.owner_user_id = "uid_same_acct"
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_same_fail",
				"refresh_token": "ref_same_fail",
				"user": {"id": "uid_same_acct", "email": "same@test.com", "user_metadata": {"display_name": "SameAcct"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": false, "code": 500, "error": "DB timeout", "data": null}
		if url.contains("/auth/v1/logout"):
			return {"ok": true, "code": 204, "error": "", "data": null}
		return {"ok": false, "code": 404, "error": "Unexpected: " + url, "data": null}
	)
	var done_b := [true, ""]
	await SpiritAuth.sign_in_with_supabase(g, "same@test.com", "pw1234", func(ok: bool, info: String): done_b[0] = ok; done_b[1] = info)
	assert_false(done_b[0], "Same-account sign-in reports failure when cloud fetch fails")
	assert_false(SupabaseClient.is_authenticated(), "Supabase session rolled back on same-account sign-in fetch failure")

	# Case C: needs_upload upload failure during is_sign_in == true keeps account linked,
	# leaves cloud_synced_at unsynced (0), and invokes on_done(true, provider) so AuthModal closes cleanly
	g.profile = SpiritSave.defaults(content)
	g.profile.gold = 222
	g.profile.updated_at = 1700000100
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_up_fail",
				"refresh_token": "ref_up_fail",
				"user": {"id": "uid_up_fail", "email": "upfail@test.com", "user_metadata": {"display_name": "UpFail"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": []}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_POST:
			return {"ok": false, "code": 503, "error": "Upload temporarily unavailable", "data": null}
		return {"ok": false, "code": 404, "error": "Unexpected: " + url, "data": null}
	)
	var done_c := [false, ""]
	await SpiritAuth.sign_in_with_supabase(g, "upfail@test.com", "pw1234", func(ok: bool, info: String): done_c[0] = ok; done_c[1] = info)
	assert_true(done_c[0], "Sign-in needs_upload upload failure invokes on_done(true, provider) so AuthModal closes cleanly")
	assert_eq(done_c[1], "supabase", "Sign-in callback passes provider on linked upload failure")
	assert_true(SpiritSave.is_cloud_linked(g.profile), "Account remains linked after initial upload failure")
	assert_eq(int(g.profile.account.get("cloud_synced_at", -1)), 0, "cloud_synced_at stays 0 so next sync retries upload")

	# Case D: Manual sync_cloud_save upload failure MUST still report false
	var manual_ok := [true]
	await SpiritAuth.sync_cloud_save(g, func(ok: bool): manual_ok[0] = ok)
	assert_false(manual_ok[0], "Manual sync_cloud_save reports false when upload fails")

	# Case E: Conflict-merge upload failure during is_sign_in == true keeps account linked and invokes on_done(true, provider)
	SupabaseClient.clear_session()
	g.profile = SpiritSave.defaults(content)
	g.profile.gold = 300
	g.profile.unlocked = 10
	g.profile.updated_at = 1700000500
	var remote_conflict: Dictionary = SpiritSave.defaults(content)
	remote_conflict.gold = 400
	remote_conflict.unlocked = 12
	remote_conflict.updated_at = 1700000600
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_cf_fail",
				"refresh_token": "ref_cf_fail",
				"user": {"id": "uid_cf_fail", "email": "cf@test.com", "user_metadata": {"display_name": "CfFail"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_cf_fail", "save_data": remote_conflict}]}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_POST:
			return {"ok": false, "code": 503, "error": "Upload failed during merge", "data": null}
		return {"ok": false, "code": 404, "error": "Unexpected: " + url, "data": null}
	)
	var done_e := [false, ""]
	await SpiritAuth.sign_in_with_supabase(g, "cf@test.com", "pw1234", func(ok: bool, info: String): done_e[0] = ok; done_e[1] = info)
	await get_tree().process_frame
	var merge_btn: Button = g.overlay.find_child("ConflictMergeBtn", true, false) as Button
	assert_not_null(merge_btn, "CloudConflictModal opened with ConflictMergeBtn")
	if merge_btn != null:
		merge_btn.pressed.emit()
		await get_tree().process_frame
		await get_tree().process_frame
	assert_true(done_e[0], "Conflict-merge upload failure during sign-in still completes sign-in callback with ok=true")
	assert_eq(done_e[1], "supabase", "Conflict-merge sign-in callback passes provider")
	assert_true(SpiritSave.is_cloud_linked(g.profile), "Account remains linked after conflict-merge upload failure")
	assert_true(int(g.profile.account.get("cloud_synced_at", 0)) < int(g.profile.get("updated_at", 1)), "cloud_synced_at remains unsynced (< updated_at) for retry")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 2 (Part 2): Account Deletion In-Flight Guard, Busy UX & Freed-Node Safety
# ------------------------------------------------------------------------------

class _DeferredGate extends RefCounted:
	signal release

func test_w2_delete_account_in_flight_busy_ux_and_updated_at_zero() -> void:
	var g := _make_game()
	g.lang = "en"
	g.profile = SpiritSave.defaults(content)
	g.profile.gold = 555
	g.profile.updated_at = 1700001234
	SpiritSave.link_account(g.profile, "supabase", "uid_del_busy", "del@test.com", "DelUser", true)
	SupabaseClient.save_session({"access_token": "tok_del_busy", "user": {"id": "uid_del_busy"}})

	var gate := _DeferredGate.new()
	var override_calls := [0]
	SupabaseClient.set_delete_auth_user_override(func(_node: Node) -> Dictionary:
		override_calls[0] += 1
		await gate.release
		return {"ok": true, "error": ""}
	)

	g.show_delete_account_modal()
	await get_tree().process_frame
	var del_modal: Control = g.overlay.get_node_or_null("DeleteAccountModal") as Control
	var confirm_btn: Button = del_modal.find_child("DeleteAccountConfirmBtn", true, false) as Button
	var cancel_btn: Button = del_modal.find_child("DeleteAccountCancelBtn", true, false) as Button
	assert_not_null(del_modal, "DeleteAccountModal opened")
	assert_not_null(confirm_btn, "DeleteAccountConfirmBtn exists")
	assert_not_null(cancel_btn, "DeleteAccountCancelBtn exists")

	# Tap Confirm — modal stays open in busy state while Edge Function is in-flight
	confirm_btn.pressed.emit()
	await get_tree().process_frame
	assert_true(SpiritAuth.is_delete_account_in_flight(), "is_delete_account_in_flight() is true while suspended")
	assert_not_null(g.overlay.get_node_or_null("DeleteAccountModal"), "DeleteAccountModal remains open while deleting")
	assert_true(confirm_btn.disabled, "DeleteAccountConfirmBtn disabled while deleting")
	assert_true(cancel_btn.disabled, "DeleteAccountCancelBtn disabled while deleting")
	assert_eq(confirm_btn.text, g.t("ui.account_deleting"), "DeleteAccountConfirmBtn shows localized ui.account_deleting")

	# Backdrop tap ignored while deleting
	var backdrop_btn: Button = del_modal.get_node_or_null("Backdrop") as Button
	if backdrop_btn != null:
		backdrop_btn.pressed.emit()
		await get_tree().process_frame
		assert_not_null(g.overlay.get_node_or_null("DeleteAccountModal"), "Backdrop tap ignored while deletion is in flight")

	# Concurrent direct call to SpiritAuth.delete_account() rejected
	SpiritAuth.delete_account(g)
	await get_tree().process_frame
	assert_eq(override_calls[0], 1, "Concurrent delete_account() call rejected while in flight")

	# Release the Edge Function — modal closes, profile resets with updated_at == 0
	gate.release.emit()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_false(SpiritAuth.is_delete_account_in_flight(), "is_delete_account_in_flight() cleared after completion")
	assert_null(g.overlay.get_node_or_null("DeleteAccountModal"), "DeleteAccountModal closed after deletion completes")
	assert_false(SpiritSave.is_cloud_linked(g.profile), "Profile unlinked after deletion")
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "Post-deletion reset profile preserves updated_at == 0")

	# Guest deletion also preserves updated_at == 0
	g.profile.gold = 999
	g.profile.updated_at = 1700009999
	var guest_del_ok := [false]
	await SpiritAuth.delete_account(g, func(ok: bool): guest_del_ok[0] = ok)
	assert_true(guest_del_ok[0], "Guest deletion succeeds")
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "Guest deletion preserves updated_at == 0")

	# Post-await freed game handled safely without crash and clears _delete_account_in_flight
	var g2 := _make_game()
	g2.profile = SpiritSave.defaults(content)
	SpiritSave.link_account(g2.profile, "supabase", "uid_del_free", "free@test.com", "FreeUser", true)
	SupabaseClient.save_session({"access_token": "tok_del_free", "user": {"id": "uid_del_free"}})
	var gate2 := _DeferredGate.new()
	SupabaseClient.set_delete_auth_user_override(func(_node: Node) -> Dictionary:
		await gate2.release
		return {"ok": true, "error": ""}
	)
	SpiritAuth.delete_account(g2)
	await get_tree().process_frame
	assert_true(SpiritAuth.is_delete_account_in_flight(), "Second delete in flight")
	g2.queue_free()
	await get_tree().process_frame
	gate2.release.emit()
	await get_tree().process_frame
	assert_false(SpiritAuth.is_delete_account_in_flight(), "In-flight flag cleared safely when game freed mid-await")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 3: HTTP 401 JWT Refresh on 4 PostgREST Endpoints & IO/Type Guards
# ------------------------------------------------------------------------------

func test_w3_postgrest_401_jwt_refresh_and_io_guards() -> void:
	var g := _make_game()
	SupabaseClient.force_offline_for_test = true
	var refresh_count := [0]
	var retried_with_fresh := {"event": false, "lb": false, "score": false, "friends": false}

	var _install_401_mock := func() -> void:
		SupabaseClient.save_session({
			"access_token": "expired_jwt",
			"refresh_token": "valid_refresh_tok",
			"provider": "supabase",
			"user": {"id": "uid_401_test", "email": "r401@test.com"}
		})
		SupabaseClient.set_http_request_override(func(url: String, method: int, headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
			if url.contains("/auth/v1/token?grant_type=refresh_token"):
				refresh_count[0] += 1
				return {"ok": true, "code": 200, "error": "", "data": {
					"access_token": "fresh_jwt",
					"refresh_token": "valid_refresh_tok_2",
					"user": {"id": "uid_401_test", "email": "r401@test.com"}
				}}
			var has_fresh: bool = false
			var has_expired: bool = false
			for h in headers:
				if h.contains("Bearer fresh_jwt"): has_fresh = true
				if h.contains("Bearer expired_jwt"): has_expired = true
			if has_expired and not has_fresh:
				return {"ok": false, "code": 401, "error": "JWT expired", "data": null}
			if url.contains("/rest/v1/client_events") and method == HTTPClient.METHOD_POST:
				retried_with_fresh["event"] = has_fresh
				return {"ok": true, "code": 201, "error": "", "data": null}
			if url.contains("/rest/v1/leaderboards") and method == HTTPClient.METHOD_POST:
				retried_with_fresh["score"] = has_fresh
				return {"ok": true, "code": 201, "error": "", "data": [{"score": 777}]}
			if url.contains("/rest/v1/leaderboards") and url.contains("user_id=in."):
				retried_with_fresh["friends"] = has_fresh
				return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_401_test", "score": 777}]}
			if url.contains("/rest/v1/leaderboards") and method == HTTPClient.METHOD_GET:
				retried_with_fresh["lb"] = has_fresh
				return {"ok": true, "code": 200, "error": "", "data": [{"player_name": "Hero", "score": 900}]}
			return {"ok": false, "code": 404, "error": "Unexpected: " + url, "data": null}
		)

	# 1. post_client_event()
	_install_401_mock.call()
	var ev_res: Dictionary = await SupabaseClient.post_client_event("event", "test_401_ev", {"x": 1}, g)
	assert_true(bool(ev_res.get("ok", false)), "post_client_event succeeds after 401 refresh")
	assert_true(retried_with_fresh["event"], "post_client_event retried with refreshed Bearer token")

	# 2. fetch_leaderboard()
	_install_401_mock.call()
	var lb_res: Dictionary = await SupabaseClient.fetch_leaderboard("abyss", 10, g)
	assert_false(bool(lb_res.get("offline", true)), "fetch_leaderboard returns live data after 401 refresh")
	assert_true(retried_with_fresh["lb"], "fetch_leaderboard retried with refreshed Bearer token")

	# 3. submit_score()
	_install_401_mock.call()
	var sc_res: Dictionary = await SupabaseClient.submit_score("abyss", 777, "Hero", "fox", {}, g)
	assert_true(bool(sc_res.get("ok", false)), "submit_score succeeds after 401 refresh")
	assert_true(retried_with_fresh["score"], "submit_score retried with refreshed Bearer token")

	# 4. fetch_leaderboard_for_users()
	_install_401_mock.call()
	var fr_res: Dictionary = await SupabaseClient.fetch_leaderboard_for_users("abyss", ["uid_401_test"], g)
	assert_true(bool(fr_res.get("ok", false)), "fetch_leaderboard_for_users succeeds after 401 refresh")
	assert_false(bool(fr_res.get("offline", true)), "fetch_leaderboard_for_users online after 401 refresh")
	assert_true(retried_with_fresh["friends"], "fetch_leaderboard_for_users retried with refreshed Bearer token")
	assert_eq(refresh_count[0], 4, "Each of the 4 PostgREST endpoints triggered refresh_session once on 401")

	# 5. fetch_player_save() handles malformed non-Dictionary save_data & non-Dictionary row safely
	SupabaseClient.set_http_request_override(func(_url: String, _method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_401_test", "save_data": "corrupt_string"}]}
	)
	var bad_save_res: Dictionary = await SupabaseClient.fetch_player_save(g)
	assert_true(bool(bad_save_res.get("ok", false)), "fetch_player_save handles non-Dictionary save_data without error")
	assert_true(bad_save_res.get("save") is Dictionary and (bad_save_res.get("save") as Dictionary).is_empty(), "Non-Dictionary save_data safely coerced to empty Dictionary")

	SupabaseClient.set_http_request_override(func(_url: String, _method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		return {"ok": true, "code": 200, "error": "", "data": ["not_a_dict_row"]}
	)
	var bad_row_res: Dictionary = await SupabaseClient.fetch_player_save(g)
	assert_true(bool(bad_row_res.get("ok", false)), "fetch_player_save handles non-Dictionary row element safely")
	assert_true((bad_row_res.get("save") as Dictionary).is_empty(), "Malformed row safely yields empty save Dictionary")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 3 (Part 2): Phantom Guard Imprint & Bounded/Coalesced Sync Queue
# ------------------------------------------------------------------------------

func test_w3_phantom_guard_hero_class_bounded_queue_and_flush() -> void:
	var g := _make_game()
	g.lang = "en"
	g.profile = SpiritSave.defaults(content)
	g.profile.hero_class = "stone_sentinel"
	g.profile.unlocked = 25
	g.profile.updated_at = 1700002222
	SupabaseClient.clear_session()
	SupabaseClient.force_offline_for_test = true

	# Tap PhantomGuardImprintBtn while unauthenticated — verifies hero_class persisted & coalesced
	g.show_challenges()
	await get_tree().process_frame
	var imprint_btn: Button = g.root.find_child("PhantomGuardImprintBtn", true, false) as Button
	assert_not_null(imprint_btn, "PhantomGuardImprintBtn exists on Challenges screen")
	if imprint_btn != null:
		imprint_btn.pressed.emit()
		await get_tree().process_frame
		assert_eq(str(g.profile.phantom_guard.get("hero", "")), "stone_sentinel", "PhantomGuardImprintBtn records profile.hero_class (stone_sentinel), not fox_spirit")
		# Repeated imprint coalesces to 1 entry in pending_sync_queue
		g.profile.hero_class = "miasma_witch"
		imprint_btn.pressed.emit()
		await get_tree().process_frame
		assert_eq(str(g.profile.phantom_guard.get("hero", "")), "miasma_witch", "Second imprint updates hero to miasma_witch")
		var guard_entries := 0
		for qitem in g.profile.pending_sync_queue:
			if qitem is Dictionary and str((qitem as Dictionary).get("action", "")) == "imprint_guard":
				guard_entries += 1
		assert_eq(guard_entries, 1, "Repeated imprint_guard actions coalesce to 1 entry")

	# Cap total queue length at MAX_PENDING_SYNC_QUEUE and preserve updated_at
	var ts_before_queue: int = int(g.profile.get("updated_at", 0))
	for i in range(25):
		SupabaseClient.queue_sync_action(g.profile, "score", {"category": "abyss", "score": 100 + i, "name": "", "hero": "miasma_witch"})
	assert_eq(g.profile.pending_sync_queue.size(), SupabaseClient.MAX_PENDING_SYNC_QUEUE, "pending_sync_queue capped at MAX_PENDING_SYNC_QUEUE (20)")
	assert_eq(int(g.profile.get("updated_at", -1)), ts_before_queue, "queue_sync_action preserves updated_at")

	# Flush queue: verify imprint_guard posts kind == "event" (never "imprint_guard"),
	# empty score name uses localized fallback (not hardcoded Chinese "修士"), and updated_at preserved
	var posted_events: Array = []
	var posted_scores: Array = []
	SupabaseClient.save_session({"access_token": "tok_flush", "user": {"id": "uid_flush"}})
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, body: Variant, _node: Node) -> Dictionary:
		if url.contains("/rest/v1/client_events") and method == HTTPClient.METHOD_POST:
			posted_events.append(body)
			return {"ok": true, "code": 201, "error": "", "data": null}
		if url.contains("/rest/v1/leaderboards") and method == HTTPClient.METHOD_POST:
			posted_scores.append(body)
			return {"ok": true, "code": 201, "error": "", "data": [body]}
		return {"ok": false, "code": 404, "error": "Unexpected: " + url, "data": null}
	)

	g.profile.pending_sync_queue = []
	SupabaseClient.queue_sync_action(g.profile, "imprint_guard", {"hero": "miasma_witch", "power": 300})
	SupabaseClient.queue_sync_action(g.profile, "score", {"category": "abyss", "score": 55, "name": "", "hero": "miasma_witch"})
	var ts_before_flush: int = int(g.profile.get("updated_at", 0))
	var flush_res: Dictionary = await SupabaseClient.flush_sync_queue(g.profile, g)
	assert_true(bool(flush_res.get("ok", false)), "flush_sync_queue succeeds")
	assert_eq(int(flush_res.get("processed", 0)), 2, "Both queued items processed")
	assert_true(g.profile.pending_sync_queue.is_empty(), "Queue empty after successful flush")
	assert_eq(int(g.profile.get("updated_at", -1)), ts_before_flush, "flush_sync_queue preserves updated_at")
	assert_eq(posted_events.size(), 1, "imprint_guard posted once to client_events")
	assert_eq(str((posted_events[0] as Dictionary).get("kind", "")), "event", "imprint_guard posts kind == 'event' (satisfies client_events CHECK constraint)")
	assert_eq(str((posted_events[0] as Dictionary).get("name", "")), "phantom_guard", "imprint_guard posts name == 'phantom_guard'")
	assert_eq(posted_scores.size(), 1, "score action posted once to leaderboards")
	assert_eq(str((posted_scores[0] as Dictionary).get("player_name", "")), g.t("ui.default_player_name"), "Empty score name falls back to localized _default_player_name, not hardcoded '修士'")

	# Verify SpiritAuth._apply_sync_result flushes non-empty pending_sync_queue on successful cloud sync
	posted_events.clear()
	g.profile.pending_sync_queue = [{"action": "imprint_guard", "payload": {"hero": "stone_sentinel"}, "timestamp": 1}]
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, body: Variant, _node: Node) -> Dictionary:
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_flush", "save_data": g.profile.duplicate(true)}]}
		if url.contains("/rest/v1/client_events") and method == HTTPClient.METHOD_POST:
			posted_events.append(body)
			return {"ok": true, "code": 201, "error": "", "data": null}
		return {"ok": false, "code": 404, "error": "Unexpected: " + url, "data": null}
	)
	g.profile.account.owner_user_id = "uid_flush"
	g.profile.account.user_id = "uid_flush"
	g.profile.account.provider = "supabase"
	g.profile.account.cloud_synced_at = int(g.profile.updated_at)
	var sync_done := [false]
	await SpiritAuth.sync_cloud_save(g, func(ok: bool): sync_done[0] = ok)
	assert_true(sync_done[0], "sync_cloud_save succeeded")
	assert_eq(posted_events.size(), 1, "Successful cloud sync automatically flushed pending_sync_queue")
	assert_true(g.profile.pending_sync_queue.is_empty(), "pending_sync_queue drained after cloud sync")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 4: Fresh-Install Settings Timestamp Preservation & Clean Cloud Download
# ------------------------------------------------------------------------------

func test_w4_fresh_install_naming_and_all_settings_preserve_updated_at_zero() -> void:
	SpiritSave.reset()
	var g := _make_game()
	assert_false(SpiritSave.has_meaningful_progress(g.profile, content), "Fresh install has no meaningful progress")
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "Initial updated_at is 0")

	# 1. Account naming on fresh install
	g._create_account("FreshPlayer")
	await get_tree().process_frame
	assert_eq(str(g.profile.account.name), "FreshPlayer", "Account name saved")
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_create_account preserves updated_at == 0 on fresh install")

	# 2. All Settings methods & toggles on fresh install
	await g._change_language("en")
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_change_language preserves updated_at == 0")
	g._change_battle_speed(2.0)
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_change_battle_speed preserves updated_at == 0")
	g._cycle_speed()
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_cycle_speed preserves updated_at == 0")
	g._toggle_music_settings()
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_toggle_music_settings preserves updated_at == 0")
	g._change_music_volume(0.5)
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_change_music_volume preserves updated_at == 0")
	g._toggle_sfx_settings()
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_toggle_sfx_settings preserves updated_at == 0")
	g._change_sfx_volume(0.5)
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_change_sfx_volume preserves updated_at == 0")
	g._toggle_haptics()
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_toggle_haptics preserves updated_at == 0")
	g._toggle_reduce_motion()
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_toggle_reduce_motion preserves updated_at == 0")
	g._change_text_scale(1.1)
	assert_eq(int(g.profile.get("updated_at", -1)), 0, "_change_text_scale preserves updated_at == 0")

	# UI-wired buttons in Settings: FastCombatToggleBtn, OneHandedBtn_left, FpsBtn_30, EcoModeBtn
	g._close_settings()
	g.show_settings()
	await get_tree().process_frame
	for btn_name in ["FastCombatToggleBtn", "OneHandedBtn_left", "FpsBtn_30", "EcoModeBtn"]:
		var btn: Button = g.overlay.find_child(btn_name, true, false) as Button
		assert_not_null(btn, "%s exists in SettingsModal" % btn_name)
		if btn != null:
			btn.pressed.emit()
			await get_tree().process_frame
		assert_eq(int(g.profile.get("updated_at", -1)), 0, "%s preserves updated_at == 0 on fresh install" % btn_name)
	g._close_settings()

	# Sign in to existing cloud save -> downloads cleanly with ZERO CloudConflictModal
	var remote_save: Dictionary = SpiritSave.defaults(content)
	remote_save.gold = 888
	remote_save.unlocked = 35
	remote_save.updated_at = 1700003000
	SupabaseClient.force_offline_for_test = true
	SupabaseClient.set_http_request_override(func(url: String, method: int, _headers: PackedStringArray, _body: Variant, _node: Node) -> Dictionary:
		if url.contains("/auth/v1/token?grant_type=password"):
			return {"ok": true, "code": 200, "error": "", "data": {
				"access_token": "tok_w4",
				"refresh_token": "ref_w4",
				"user": {"id": "uid_w4", "email": "w4@test.com", "user_metadata": {"display_name": "CloudW4"}}
			}}
		if url.contains("/rest/v1/player_saves") and method == HTTPClient.METHOD_GET:
			return {"ok": true, "code": 200, "error": "", "data": [{"user_id": "uid_w4", "save_data": remote_save}]}
		return {"ok": false, "code": 500, "error": "Unexpected upload or URL: " + url, "data": null}
	)
	var done_w4 := [false, ""]
	await SpiritAuth.sign_in_with_supabase(g, "w4@test.com", "pw1234", func(ok: bool, info: String): done_w4[0] = ok; done_w4[1] = info)
	assert_true(done_w4[0], "Sign-in after fresh-install naming & settings succeeds cleanly")
	assert_null(g.overlay.get_node_or_null("CloudConflictModal"), "Zero spurious CloudConflictModal after fresh-install naming & settings")
	assert_eq(int(g.profile.gold), 888, "Remote cloud gold downloaded cleanly")
	assert_eq(int(g.profile.unlocked), 35, "Remote cloud stage downloaded cleanly")

	g.queue_free()
	await get_tree().process_frame

# ------------------------------------------------------------------------------
# Workstream 4 & 5: Rate Prompt Stat Paths, Battle HUD Badge Anchoring & Localization
# ------------------------------------------------------------------------------

func test_w4_w5_rate_prompt_hud_badge_anchoring_and_bilingual_keys() -> void:
	# 1. Bilingual ui.account_deleting exists in both zh-Hans and en
	var del_zh: String = content.ui("ui.account_deleting", "zh-Hans")
	var del_en: String = content.ui("ui.account_deleting", "en")
	assert_true(del_zh != "ui.account_deleting" and not del_zh.is_empty(), "ui.account_deleting localized in zh-Hans")
	assert_true(del_en != "ui.account_deleting" and not del_en.is_empty(), "ui.account_deleting localized in en")

	# 2. SpiritRate._has_earned_prompt() stat paths + real APP_STORE_ID (6814284993)
	var fresh: Dictionary = SpiritSave.defaults(content)
	assert_false(SpiritRate._has_earned_prompt(fresh), "Fresh profile has not earned rating prompt")
	assert_false(SpiritRate.should_prompt(fresh), "Fresh profile should not prompt before earning Great Boss")

	var p_career: Dictionary = SpiritSave.defaults(content)
	p_career.career_stats.bosses_slain = 1
	assert_true(SpiritRate._has_earned_prompt(p_career), "career_stats.bosses_slain > 0 earns prompt")
	assert_true(SpiritRate.should_prompt(p_career), "should_prompt activates once earned with live APP_STORE_ID")

	var p_lifetime: Dictionary = SpiritSave.defaults(content)
	p_lifetime.lifetime_stats = {"defeat_great_boss": 1}
	assert_true(SpiritRate._has_earned_prompt(p_lifetime), "lifetime_stats.defeat_great_boss > 0 earns prompt")
	assert_true(SpiritRate.should_prompt(p_lifetime), "should_prompt activates for lifetime_stats boss kill with live APP_STORE_ID")

	var p_legacy: Dictionary = SpiritSave.defaults(content)
	p_legacy.lifetime_stats = {"bosses_slain": 1}
	assert_true(SpiritRate._has_earned_prompt(p_legacy), "Legacy lifetime_stats.bosses_slain > 0 earns prompt")

	var p_stage: Dictionary = SpiritSave.defaults(content)
	p_stage.unlocked = SpiritRate.FIRST_GREAT_BOSS_STAGE
	assert_true(SpiritRate._has_earned_prompt(p_stage), "unlocked >= FIRST_GREAT_BOSS_STAGE earns prompt")

	# 3. Battle HUD CombatEffectsHintBadge anchoring (0 cols, 1 col, 4 cols)
	var g := _make_game()
	g.test_seed_override = 2121
	g.profile = SpiritSave.defaults(content)
	g.profile.relics = []
	g.profile.equipment_slots = {}
	g.begin_battle(0)

	# 0 columns in PlayerSidePanel (only weather affix inspectable)
	g.combat.state.player.shield = 0
	g.combat.state.player.focus = 0
	g.combat.state.player.strength = 0
	g.combat.state.player.burn = 0
	g.combat.state.player.poison = 0
	g.combat.state.player.vulnerable = 0
	g.combat.state.player.weak = 0
	g.active_modifier = {}
	g.combat.state.equipment = []
	g.combat.state.relics = []
	g.combat.state.relic_resonances = []
	g.combat.state["weather_affix"] = "solar"
	g.show_battle()
	await get_tree().process_frame
	var badge_0: Control = g.root.find_child("CombatEffectsHintBadge", true, false) as Control
	assert_not_null(badge_0, "CombatEffectsHintBadge exists with 0 player columns and weather affix")
	if badge_0 != null:
		assert_lt(badge_0.position.x, 154.0, "0-column badge does not float at x=154")
		assert_almost_eq(badge_0.position.x, 0.0, 1.0, "0-column badge anchors at left edge of PlayerSidePanel")

	# 1 column in PlayerSidePanel (1 status chip)
	g.combat.state.player.shield = 10
	g.show_battle()
	await get_tree().process_frame
	var badge_1: Control = g.root.find_child("CombatEffectsHintBadge", true, false) as Control
	assert_not_null(badge_1, "CombatEffectsHintBadge exists with 1 player column")
	if badge_1 != null:
		assert_lt(badge_1.position.x, 100.0, "1-column badge sits immediately adjacent to column 1 (not floating at x=154)")
		assert_gt(badge_1.position.x, 20.0, "1-column badge sits to the right of column 1 without overlapping it")

	# 4 columns in PlayerSidePanel (endgame statuses + relics) stays within 390px viewport & <= 154px local
	g.combat.state.player.shield = 12
	g.combat.state.player.focus = 2
	g.combat.state.player.strength = 3
	g.combat.state.player.burn = 1
	g.combat.state.player.poison = 1
	g.combat.state.player.vulnerable = 1
	g.combat.state.player.weak = 1
	var many_relics: Array = []
	for r_idx in range(mini(10, SpiritContent.RELICS.size())):
		many_relics.append(str(SpiritContent.RELICS[r_idx].id))
	g.combat.state.relics = many_relics
	g.show_battle()
	await get_tree().process_frame
	var badge_4: Control = g.root.find_child("CombatEffectsHintBadge", true, false) as Control
	var inspect_btn: Control = g.root.find_child("CombatEffectsInspectBtn", true, false) as Control
	assert_not_null(badge_4, "CombatEffectsHintBadge exists with 4 populated columns")
	assert_not_null(inspect_btn, "CombatEffectsInspectBtn exists")
	if badge_4 != null and inspect_btn != null:
		assert_true(inspect_btn.size.x >= 44.0 and inspect_btn.size.y >= 44.0, "CombatEffectsInspectBtn preserves >= 44x44 HIG hit target")
		assert_lte(badge_4.position.x, 154.0, "4-column badge clamped within <= 154px local offset")
		assert_lte(badge_4.get_global_rect().end.x, 390.0, "4-column badge stays strictly within 390px viewport width")

	g.combat.state.phase = "lost"
	g._leave_battle()
	g.queue_free()
	await get_tree().process_frame
