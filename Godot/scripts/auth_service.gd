extends RefCounted
class_name SpiritAuth

# Authentication service for Email/Password, Supabase Auth,
# Apple ID, and Google Sign-In.
# Works with native mobile plugins & Supabase REST API, and provides
# safe sandbox emulation when running in editor, headless, or test suites.

static func is_apple_available() -> bool:
	return OS.get_name() == "iOS" or Engine.has_singleton("AppleSignIn") or OS.has_feature("editor") or OS.has_feature("standalone")

static func is_google_available() -> bool:
	return true

const _AUTH_DIR_MARKER_PATH := "user://auth_user_dir_marker.json"
const _AUTH_CLEANUP_TRIGGER_PATH := "user://auth_cleanup_trigger.json"
const _OAUTH_CALLBACK_RESULT_PATH := "user://oauth_callback_result.json"

static var simulate_mode: bool = false
static var _apple_signin_in_flight: bool = false
static var _google_signin_in_flight: bool = false
static var _delete_account_in_flight: bool = false

static func _maybe_flush_sync_queue(game: SpiritGame) -> void:
	if not is_instance_valid(game) or not SupabaseClient.is_authenticated():
		return
	var q_raw: Variant = game.profile.get("pending_sync_queue", [])
	if q_raw is Array and not (q_raw as Array).is_empty():
		await SupabaseClient.flush_sync_queue(game.profile, game)

static func _invoke_done(on_done: Callable, is_sign_in: bool, ok: bool, detail: String = "") -> void:
	if not on_done.is_valid():
		return
	if is_sign_in:
		on_done.call(ok, detail)
	else:
		on_done.call(ok)

static func _resolve_effective_provider(profile: Dictionary) -> String:
	var provider: String = SpiritSave.account_provider(profile)
	if provider in ["apple", "google", "supabase", "email", "device"]:
		return provider
	var sess: Dictionary = SupabaseClient.load_session()
	var sess_provider: String = str(sess.get("provider", "")).strip_edges()
	if sess_provider.is_empty() or sess_provider == "guest":
		var user_raw: Variant = sess.get("user", {})
		if user_raw is Dictionary:
			var app_meta_raw: Variant = (user_raw as Dictionary).get("app_metadata", {})
			if app_meta_raw is Dictionary:
				sess_provider = str((app_meta_raw as Dictionary).get("provider", "")).strip_edges()
	if sess_provider in ["apple", "google", "supabase", "email", "device"]:
		return sess_provider
	return "supabase"

static func _ensure_account_linked(game: SpiritGame, provider: String, uid: String, email: String, display_name: String, is_sign_in: bool) -> void:
	if uid.is_empty():
		return
	var eff_provider: String = provider if (provider in ["apple", "google", "supabase", "email", "device"]) else "supabase"
	var acc_raw: Variant = game.profile.get("account", {})
	var cur_uid: String = str((acc_raw as Dictionary).get("user_id", "")).strip_edges() if acc_raw is Dictionary else ""
	var cur_name: String = str((acc_raw as Dictionary).get("name", "")).strip_edges() if acc_raw is Dictionary else ""
	if is_sign_in or not SpiritSave.is_cloud_linked(game.profile) or cur_uid != uid:
		var eff_name: String = display_name if (is_sign_in or cur_name.is_empty()) else ""
		SpiritSave.link_account(game.profile, eff_provider, uid, email, eff_name, true)
	else:
		if not (game.profile.get("account") is Dictionary):
			game.profile.account = SpiritSave.new_account()
		game.profile.account.owner_user_id = uid

static func _replace_profile_with_remote(game: SpiritGame, remote_save: Dictionary) -> void:
	var prev_lang: String = game.lang
	var base_profile: Dictionary = SpiritSave.defaults(game.content)
	for k in remote_save:
		var v: Variant = remote_save[k]
		base_profile[k] = v.duplicate(true) if (v is Dictionary or v is Array) else v
	if not remote_save.has("language") or str(base_profile.get("language", "")).is_empty():
		base_profile["language"] = prev_lang
	var max_hp_cap: int = SpiritSave.compute_profile_max_hp(base_profile, game.content, false)
	base_profile["health"] = clampi(SpiritSave._safe_int(base_profile.get("health", max_hp_cap), max_hp_cap), 1, max_hp_cap)
	SpiritSave._migrate(base_profile)
	game.profile = base_profile
	game.lang = str(game.profile.get("language", prev_lang))
	if game.profile.get("fused_cards") is Dictionary:
		for fc_id in game.profile.fused_cards:
			game.content.register_custom_card(game.profile.fused_cards[fc_id])

static func _finish_conflict_resolution(
	game: SpiritGame,
	choice: String,
	provider: String,
	uid: String,
	email: String,
	display_name: String,
	is_sign_in: bool,
	success_toast_key: String,
	on_done: Callable
) -> void:
	if not is_instance_valid(game):
		return
	if choice == "cancel":
		if is_sign_in:
			SupabaseClient.sign_out_client(game)
			game._toast(game.t("ui.auth_signin_cancelled"), game.MUTED)
		_invoke_done(on_done, is_sign_in, false, game.t("ui.auth_signin_cancelled"))
		return
	if choice == "cloud":
		var max_hp_cap: int = SpiritSave.compute_profile_max_hp(game.profile, game.content, false)
		game.profile["health"] = clampi(SpiritSave._safe_int(game.profile.get("health", max_hp_cap), max_hp_cap), 1, max_hp_cap)
		_ensure_account_linked(game, provider, uid, email, display_name, is_sign_in)
		var now_c: int = int(Time.get_unix_time_from_system())
		if not (game.profile.get("account") is Dictionary):
			game.profile.account = SpiritSave.new_account()
		game.profile.account.cloud_synced_at = maxi(now_c, SpiritSave._safe_int(game.profile.get("updated_at", 0), 0))
		SpiritSave.write(game.profile, true)
		if game.profile.get("fused_cards") is Dictionary:
			for fc_id in game.profile.fused_cards:
				game.content.register_custom_card(game.profile.fused_cards[fc_id])
		await _maybe_flush_sync_queue(game)
		if not is_instance_valid(game):
			return
		game._toast(game.t(success_toast_key), game.JADE if is_sign_in else game.GOLD)
		_invoke_done(on_done, is_sign_in, true, provider)
		return

	# "merge" or "local": ensure updated_at is stamped, link metadata, upload, then record cloud_synced_at
	if choice == "merge" and game.profile.get("fused_cards") is Dictionary:
		for fc_id in game.profile.fused_cards:
			var fc_raw: Variant = game.profile.fused_cards[fc_id]
			if fc_raw is Dictionary:
				game.content.register_custom_card(fc_raw)
	_ensure_account_linked(game, provider, uid, email, display_name, is_sign_in)
	SpiritSave.write(game.profile, false)
	var up_res: Dictionary = await SupabaseClient.upload_player_save(game.profile, game)
	if not is_instance_valid(game):
		return
	if bool(up_res.get("ok", false)):
		var now_u: int = int(Time.get_unix_time_from_system())
		if not (game.profile.get("account") is Dictionary):
			game.profile.account = SpiritSave.new_account()
		game.profile.account.cloud_synced_at = maxi(now_u, SpiritSave._safe_int(game.profile.get("updated_at", 0), 0))
		SpiritSave.write(game.profile, true)
		await _maybe_flush_sync_queue(game)
		if not is_instance_valid(game):
			return
		game._toast(game.t(success_toast_key), game.JADE if is_sign_in else game.GOLD)
		_invoke_done(on_done, is_sign_in, true, provider)
	else:
		var err_msg: String = str(up_res.get("error", game.t("ui.auth_sync_failed")))
		if is_sign_in:
			push_warning("[SpiritAuth] Cloud upload failed after conflict resolution during sign-in: %s" % err_msg)
			game._toast(err_msg, game.MUTED)
			_invoke_done(on_done, true, true, provider)
		else:
			game._toast(err_msg, game.MUTED)
			_invoke_done(on_done, false, false, err_msg)

static func _apply_sync_result(
	game: SpiritGame,
	sync_res: Dictionary,
	provider: String,
	uid: String,
	email: String,
	display_name: String,
	prev_owner: String,
	is_sign_in: bool,
	success_toast_key: String,
	on_done: Callable
) -> void:
	if not is_instance_valid(game):
		_invoke_done(on_done, is_sign_in, false, "cancelled")
		return

	var is_cross_account: bool = not prev_owner.is_empty() and not uid.is_empty() and prev_owner != uid

	if not bool(sync_res.get("ok", false)):
		var err_msg: String = str(sync_res.get("error", game.t("ui.auth_sync_failed")))
		if is_sign_in:
			# Roll back Supabase session on ANY failed sign-in so disk session never diverges
			# from unlinked/guest local profile state.
			SupabaseClient.sign_out_client(game)
		game._toast(err_msg, game.MUTED)
		_invoke_done(on_done, is_sign_in, false, err_msg)
		return

	var action: String = str(sync_res.get("action", "none"))
	var toast_color: Color = game.JADE if is_sign_in else game.GOLD

	if action == "downloaded":
		if is_cross_account:
			PurchaseService.clear_receipts()
			SpiritSave.reset()
		var remote_raw: Variant = sync_res.get("profile", {})
		var remote: Dictionary = remote_raw as Dictionary if remote_raw is Dictionary else {}
		_replace_profile_with_remote(game, remote)
		_ensure_account_linked(game, provider, uid, email, display_name, is_sign_in)
		var now_dl: int = int(Time.get_unix_time_from_system())
		if not (game.profile.get("account") is Dictionary):
			game.profile.account = SpiritSave.new_account()
		game.profile.account.cloud_synced_at = maxi(now_dl, SpiritSave._safe_int(game.profile.get("updated_at", 0), 0))
		SpiritSave.write(game.profile, true)
		await _maybe_flush_sync_queue(game)
		if not is_instance_valid(game):
			return
		game._toast(game.t(success_toast_key), toast_color)
		_invoke_done(on_done, is_sign_in, true, provider)
		return

	if action == "reset_for_new_account":
		if is_cross_account:
			PurchaseService.clear_receipts()
			SpiritSave.reset()
		var prev_lang: String = game.lang
		game.profile = SpiritSave.defaults(game.content)
		game.profile.language = prev_lang
		var eff_reset_provider: String = provider if (provider in ["apple", "google", "supabase", "email", "device"]) else "supabase"
		SpiritSave.link_account(game.profile, eff_reset_provider, uid, email, display_name, true)
		SpiritSave.write(game.profile, false)
		var up_reset: Dictionary = await SupabaseClient.upload_player_save(game.profile, game)
		if not is_instance_valid(game):
			return
		if bool(up_reset.get("ok", false)):
			var now_r: int = int(Time.get_unix_time_from_system())
			game.profile.account.cloud_synced_at = maxi(now_r, SpiritSave._safe_int(game.profile.get("updated_at", 0), 0))
			SpiritSave.write(game.profile, true)
			await _maybe_flush_sync_queue(game)
			if not is_instance_valid(game):
				return
			game._toast(game.t(success_toast_key), toast_color)
		else:
			var err_reset: String = str(up_reset.get("error", game.t("ui.auth_sync_failed")))
			push_warning("[SpiritAuth] Initial cloud upload failed after account switch: %s" % err_reset)
			game._toast(err_reset, game.MUTED)
		_invoke_done(on_done, is_sign_in, true, provider)
		return

	if action == "needs_upload" or action == "uploaded":
		_ensure_account_linked(game, provider, uid, email, display_name, is_sign_in)
		var has_ts: bool = SpiritSave._safe_int(game.profile.get("updated_at", 0), 0) > 0
		SpiritSave.write(game.profile, has_ts)
		var up_res: Dictionary = await SupabaseClient.upload_player_save(game.profile, game)
		if not is_instance_valid(game):
			return
		if bool(up_res.get("ok", false)):
			var now_up: int = int(Time.get_unix_time_from_system())
			if not (game.profile.get("account") is Dictionary):
				game.profile.account = SpiritSave.new_account()
			game.profile.account.cloud_synced_at = maxi(now_up, SpiritSave._safe_int(game.profile.get("updated_at", 0), 0))
			SpiritSave.write(game.profile, true)
			await _maybe_flush_sync_queue(game)
			if not is_instance_valid(game):
				return
			game._toast(game.t(success_toast_key), toast_color)
			_invoke_done(on_done, is_sign_in, true, provider)
		else:
			var err_up: String = str(up_res.get("error", game.t("ui.auth_sync_failed")))
			if is_sign_in:
				push_warning("[SpiritAuth] Cloud upload failed after sign-in: %s" % err_up)
				game._toast(err_up, game.MUTED)
				_invoke_done(on_done, true, true, provider)
			else:
				game._toast(err_up, game.MUTED)
				_invoke_done(on_done, false, false, err_up)
		return

	if action == "up_to_date":
		_ensure_account_linked(game, provider, uid, email, display_name, is_sign_in)
		var now_utd: int = int(Time.get_unix_time_from_system())
		if not (game.profile.get("account") is Dictionary):
			game.profile.account = SpiritSave.new_account()
		game.profile.account.cloud_synced_at = maxi(now_utd, SpiritSave._safe_int(game.profile.get("updated_at", 0), 0))
		SpiritSave.write(game.profile, true)
		await _maybe_flush_sync_queue(game)
		if not is_instance_valid(game):
			return
		game._toast(game.t(success_toast_key), toast_color)
		_invoke_done(on_done, is_sign_in, true, provider)
		return

	if action == "conflict":
		var local_raw: Variant = sync_res.get("local_profile", game.profile)
		var remote_raw2: Variant = sync_res.get("remote_profile", {})
		var local_copy: Dictionary = (local_raw as Dictionary).duplicate(true) if local_raw is Dictionary else game.profile.duplicate(true)
		var remote_copy: Dictionary = (remote_raw2 as Dictionary).duplicate(true) if remote_raw2 is Dictionary else {}
		game.show_cloud_conflict_modal(local_copy, remote_copy, func(_resolved: Dictionary, choice: String) -> void:
			_finish_conflict_resolution(game, choice, provider, uid, email, display_name, is_sign_in, success_toast_key, on_done)
		)
		return

	if is_sign_in:
		SupabaseClient.sign_out_client(game)
	game._toast(game.t("ui.auth_sync_failed"), game.MUTED)
	_invoke_done(on_done, is_sign_in, false, "sync_unknown_action")

static func _complete_cloud_sign_in(
	game: SpiritGame,
	provider: String,
	uid: String,
	email: String,
	display_name: String,
	success_toast_key: String = "ui.auth_login_success",
	on_done: Callable = Callable()
) -> void:
	if not is_instance_valid(game):
		_invoke_done(on_done, true, false, "cancelled")
		return
	# Capture previous owner BEFORE sync_save_two_way; never link_account() before sync!
	var prev_owner: String = SpiritSave.owner_user_id(game.profile)
	var sync_res: Dictionary = await SupabaseClient.sync_save_two_way(game.profile, game, prev_owner)
	await _apply_sync_result(game, sync_res, provider, uid, email, display_name, prev_owner, true, success_toast_key, on_done)

static func sign_in_with_supabase(game: SpiritGame, email: String, password: String, on_done: Callable = Callable()) -> void:
	var res = await SupabaseClient.sign_in(email, password, game)
	if not is_instance_valid(game):
		if on_done.is_valid():
			on_done.call(false, "cancelled")
		return
	if res.get("ok", false):
		var uid := SupabaseClient.get_user_id()
		var uemail := SupabaseClient.get_email()
		var uname := SupabaseClient.get_display_name(game.lang)
		if uname.is_empty(): uname = email.split("@")[0]
		await _complete_cloud_sign_in(game, "supabase", uid, uemail, uname, "ui.auth_login_success", on_done)
	else:
		var err: String = str(res.get("error", "Login failed"))
		var err_lower := err.to_lower()
		var user_friendly := ""
		if err_lower.contains("email not confirmed"):
			user_friendly = game.t("ui.auth_email_not_confirmed")
		elif err_lower.contains("invalid login") or err_lower.contains("invalid_grant"):
			user_friendly = game.t("ui.auth_wrong_credentials")
		elif err_lower.contains("rate limit"):
			user_friendly = game.t("ui.auth_rate_limited")
		else:
			user_friendly = err
		game._toast(user_friendly, game.MUTED)
		if on_done.is_valid():
			on_done.call(false, user_friendly)

static func sign_up_with_supabase(game: SpiritGame, email: String, password: String, display_name: String, on_done: Callable = Callable()) -> void:
	var res = await SupabaseClient.sign_up(email, password, display_name, game)
	if not is_instance_valid(game):
		if on_done.is_valid():
			on_done.call(false, "cancelled")
		return
	if res.get("ok", false):
		var clean_email := email.strip_edges()
		var clean_name := display_name.strip_edges()
		if clean_name.is_empty(): clean_name = clean_email.split("@")[0]
		if res.get("need_confirm", false):
			game._toast(game.t("ui.auth_signup_check_email"), game.GOLD)
			if on_done.is_valid():
				on_done.call(false, "need_confirm")
		else:
			var uid := SupabaseClient.get_user_id()
			var uemail := SupabaseClient.get_email()
			await _complete_cloud_sign_in(game, "supabase", uid, uemail, clean_name, "ui.auth_login_success", on_done)
	else:
		var err: String = str(res.get("error", "Registration failed"))
		var err_lower := err.to_lower()
		var user_friendly := ""
		if err_lower.contains("rate limit"):
			user_friendly = game.t("ui.auth_rate_limited")
		elif err_lower.contains("already registered") or err_lower.contains("user already exists"):
			user_friendly = game.t("ui.auth_email_taken")
		else:
			user_friendly = err
		game._toast(user_friendly, game.MUTED)
		if on_done.is_valid():
			on_done.call(false, user_friendly)

static func sign_in_with_device(game: SpiritGame, on_done: Callable = Callable()) -> void:
	if not is_instance_valid(game):
		if on_done.is_valid():
			on_done.call(false, "cancelled")
		return
	game._toast(game.t("ui.auth_syncing"), game.MUTED)
	var res = await SupabaseClient.sign_in_with_device(game, game.lang)
	if not is_instance_valid(game):
		if on_done.is_valid():
			on_done.call(false, "cancelled")
		return
	if res.get("ok", false):
		var uid := SupabaseClient.get_user_id()
		var uemail := SupabaseClient.get_email()
		var uname := SupabaseClient.get_display_name(game.lang)
		if uname.is_empty(): uname = game.t("ui.default_player_name")
		await _complete_cloud_sign_in(game, "device", uid, uemail, uname, "ui.auth_login_success", on_done)
	else:
		var err: String = str(res.get("error", "Device login failed"))
		game._toast(err, game.MUTED)
		if on_done.is_valid():
			on_done.call(false, err)

static func reset_password(game: SpiritGame, email: String, on_done: Callable = Callable()) -> void:
	var res = await SupabaseClient.reset_password(email, game)
	if not is_instance_valid(game):
		if on_done.is_valid():
			on_done.call(false)
		return
	if res.get("ok", false):
		game._toast(game.t("ui.auth_reset_sent"), game.GOLD)
		if on_done.is_valid():
			on_done.call(true)
	else:
		game._toast(str(res.get("error", game.t("ui.auth_request_failed"))), game.MUTED)
		if on_done.is_valid():
			on_done.call(false)

static func _write_auth_dir_marker() -> void:
	var f := FileAccess.open(_AUTH_DIR_MARKER_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string("1")
		f.close()

static func _cleanup_auth_ipc_files(signal_native: bool = false) -> void:
	for p in ["user://auth_apple_result.json", "user://oauth_callback_result.json", _AUTH_DIR_MARKER_PATH]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
	if signal_native and OS.get_name() == "iOS":
		var cf := FileAccess.open(_AUTH_CLEANUP_TRIGGER_PATH, FileAccess.WRITE)
		if cf != null:
			cf.store_string("1")
			cf.close()

static func is_apple_signin_in_flight() -> bool:
	return _apple_signin_in_flight

static func _reset_apple_signin_in_flight() -> void:
	_apple_signin_in_flight = false

static func is_google_signin_in_flight() -> bool:
	return _google_signin_in_flight

static func _reset_google_signin_in_flight() -> void:
	_google_signin_in_flight = false

static func is_delete_account_in_flight() -> bool:
	return _delete_account_in_flight

static func _reset_delete_account_in_flight() -> void:
	_delete_account_in_flight = false

# Disconnects any prior connection for `method_name` on `plugin`'s `sig_name` before attaching
# `bound_callable`. In Godot 4 an unbound Callable never compares equal to a `.bind(...)` one,
# so `is_connected(sig, Callable(SpiritAuth, method))` always returned false and stacked a new
# bound callback on every sign-in retry.
static func _connect_unique_native_signal(plugin: Object, sig_name: String, method_name: String, bound_callable: Callable) -> void:
	if plugin == null or not plugin.has_signal(sig_name):
		return
	var conns: Array = plugin.get_signal_connection_list(sig_name)
	for c in conns:
		if c is Dictionary:
			var cb = c.get("callable")
			if cb is Callable and (cb as Callable).get_method() == method_name:
				plugin.disconnect(sig_name, cb)
	plugin.connect(sig_name, bound_callable)

static func sign_in_with_apple(game: SpiritGame, on_done: Callable = Callable()) -> void:
	if _apple_signin_in_flight:
		return

	if simulate_mode:
		# Test sandbox emulation only
		var account: Dictionary = game.profile.get("account", {})
		var current_name: String = str(account.get("name", "")).strip_edges()
		if current_name.is_empty():
			current_name = game.t("ui.default_player_name")

		var user_id: String = ""
		if str(account.get("provider", "")) == "apple" and not str(account.get("user_id", "")).is_empty():
			user_id = str(account.get("user_id"))
		else:
			var dev_uuid: String = OS.get_unique_id().strip_edges()
			if dev_uuid.is_empty():
				dev_uuid = "%08x%08x" % [int(Time.get_unix_time_from_system()), randi()]
			user_id = "apple_" + dev_uuid.substr(0, 16)

		var email: String = "%s@privaterelay.appleid.com" % current_name.to_lower().replace(" ", "_")
		SpiritSave.link_account(game.profile, "apple", user_id, email, current_name)
		game._toast(game.t("ui.auth_link_success"), game.JADE)
		if on_done.is_valid():
			on_done.call(true, "apple")
		return

	if Engine.has_singleton("AppleSignIn"):
		var apple_plugin = Engine.get_singleton("AppleSignIn")
		var sig_name := "signin_completed" if apple_plugin.has_signal("signin_completed") else "login_completed"
		if apple_plugin.has_signal(sig_name) and (apple_plugin.has_method("initiate_signin") or apple_plugin.has_method("start_login")):
			_apple_signin_in_flight = true
			_connect_unique_native_signal(apple_plugin, sig_name, "_on_native_apple_login", Callable(SpiritAuth, "_on_native_apple_login").bind(game, on_done))
			if apple_plugin.has_method("initiate_signin"):
				apple_plugin.call("initiate_signin")
			else:
				apple_plugin.call("start_login")
			return

	if DisplayServer.get_name() == "headless":
		game._toast(game.t("ui.auth_apple_unavailable"), game.MUTED)
		if on_done.is_valid():
			on_done.call(false, "apple_unavailable")
		return

	if OS.get_name() == "iOS":
		_apple_signin_in_flight = true
		# Clear any stale result and mark the active Godot user:// directory for the native bridge
		_cleanup_auth_ipc_files(false)
		_write_auth_dir_marker()

		# Trigger native iOS ASAuthorizationController via single file IPC path
		game._toast(game.t("ui.auth_syncing"), game.MUTED)
		var trigger_file := FileAccess.open("user://auth_apple_trigger.json", FileAccess.WRITE)
		if trigger_file != null:
			trigger_file.store_string("1")
			trigger_file = null

		# Poll for auth_apple_result.json written by Swift ASAuthorizationController
		var waited := 0.0
		while waited < 45.0:
			if not is_instance_valid(game) or not game.is_inside_tree():
				_cleanup_auth_ipc_files(true)
				_apple_signin_in_flight = false
				return
			if FileAccess.file_exists("user://auth_apple_result.json"):
				var file := FileAccess.open("user://auth_apple_result.json", FileAccess.READ)
				var text := file.get_as_text() if file != null else ""
				file = null
				DirAccess.remove_absolute("user://auth_apple_result.json")
				_cleanup_auth_ipc_files(true)
				var parsed = JSON.parse_string(text)
				if parsed is Dictionary:
					await _on_native_apple_login(parsed, game, on_done)
					return
				_apple_signin_in_flight = false
				if on_done.is_valid():
					on_done.call(false, "apple_invalid_result")
				return
			var tree := game.get_tree()
			if tree == null:
				_cleanup_auth_ipc_files(true)
				_apple_signin_in_flight = false
				return
			await tree.create_timer(0.2).timeout
			waited += 0.2

		_cleanup_auth_ipc_files(true)
		_apple_signin_in_flight = false
		if is_instance_valid(game):
			game._toast(game.t("ui.auth_signin_cancelled"), game.MUTED)
		if on_done.is_valid():
			on_done.call(false, "apple_cancelled")
		return

	# Desktop / Editor fallback without simulate mode
	game._toast(game.t("ui.auth_apple_unavailable"), game.MUTED)
	if on_done.is_valid():
		on_done.call(false, "apple_unavailable")

static func _on_native_apple_login(result: Dictionary, game: Variant, on_done: Callable) -> void:
	if not is_instance_valid(game) or not (game is SpiritGame):
		_apple_signin_in_flight = false
		if on_done.is_valid(): on_done.call(false, "apple_cancelled")
		return
	var spirit_game: SpiritGame = game as SpiritGame
	if result.get("status") == "success":
		var user_id: String = str(result.get("user_id", ""))
		var email: String = str(result.get("email", ""))
		var display_name: String = str(result.get("display_name", ""))
		var id_token: String = str(result.get("id_token", result.get("identity_token", "")))
		var raw_nonce: String = str(result.get("nonce", result.get("raw_nonce", "")))
		if not id_token.is_empty():
			var s_res = await SupabaseClient.sign_in_with_id_token("apple", id_token, raw_nonce, spirit_game)
			if not is_instance_valid(spirit_game):
				_apple_signin_in_flight = false
				if on_done.is_valid(): on_done.call(false, "apple_cancelled")
				return
			if not s_res.get("ok", false):
				var err_msg: String = str(s_res.get("error", spirit_game.t("ui.auth_apple_verify_failed")))
				_apple_signin_in_flight = false
				spirit_game._toast(err_msg, spirit_game.MUTED)
				if on_done.is_valid(): on_done.call(false, err_msg)
				return
			user_id = SupabaseClient.get_user_id()
			var supa_email := SupabaseClient.get_email()
			if not supa_email.is_empty(): email = supa_email
		if not SupabaseClient.is_authenticated():
			SpiritSave.link_account(spirit_game.profile, "apple", user_id, email, display_name, true)
			_apple_signin_in_flight = false
			spirit_game._toast(spirit_game.t("ui.auth_link_success"), spirit_game.JADE)
			if on_done.is_valid(): on_done.call(true, "apple")
			return
		await _complete_cloud_sign_in(spirit_game, "apple", user_id, email, display_name, "ui.auth_link_success", on_done)
		_apple_signin_in_flight = false
	else:
		var status_str: String = str(result.get("status", ""))
		var err_code: int = int(result.get("code", 0))
		_apple_signin_in_flight = false
		if status_str == "cancelled" or err_code == 1001:
			spirit_game._toast(spirit_game.t("ui.auth_signin_cancelled"), spirit_game.MUTED)
			if on_done.is_valid(): on_done.call(false, "apple_cancelled")
			return
		var raw_err: String = str(result.get("error", "")).strip_edges()
		var err_msg: String = spirit_game.t("ui.auth_signin_cancelled") if raw_err.is_empty() else raw_err
		spirit_game._toast(err_msg, spirit_game.MUTED)
		if on_done.is_valid(): on_done.call(false, "apple")

static func has_pending_oauth_callback() -> bool:
	return FileAccess.file_exists(_OAUTH_CALLBACK_RESULT_PATH)

static func consume_pending_oauth_callback(game: SpiritGame, on_done: Callable = Callable()) -> bool:
	if not FileAccess.file_exists(_OAUTH_CALLBACK_RESULT_PATH):
		return false
	if _google_signin_in_flight:
		return false
	if not is_instance_valid(game):
		return false
	_google_signin_in_flight = true
	var file := FileAccess.open(_OAUTH_CALLBACK_RESULT_PATH, FileAccess.READ)
	var text: String = file.get_as_text() if file != null else ""
	file = null
	DirAccess.remove_absolute(_OAUTH_CALLBACK_RESULT_PATH)
	_cleanup_auth_ipc_files(true)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary) or not (parsed as Dictionary).has("url"):
		_google_signin_in_flight = false
		if on_done.is_valid():
			on_done.call(false, "google_invalid_result")
		return false
	var cb_url: String = str((parsed as Dictionary)["url"]).strip_edges()
	if cb_url.is_empty():
		_google_signin_in_flight = false
		if on_done.is_valid():
			on_done.call(false, "google_invalid_result")
		return false
	var parse_res = await SupabaseClient.parse_oauth_callback_url(cb_url, "google", game)
	if not is_instance_valid(game):
		_google_signin_in_flight = false
		if on_done.is_valid(): on_done.call(false, "google_cancelled")
		return false
	if not bool(parse_res.get("ok", false)):
		var err_msg: String = str(parse_res.get("error", game.t("ui.auth_google_parse_failed")))
		_google_signin_in_flight = false
		game._toast(err_msg, game.MUTED)
		if on_done.is_valid(): on_done.call(false, err_msg)
		return false
	var uid := SupabaseClient.get_user_id()
	var uemail := SupabaseClient.get_email()
	var uname := SupabaseClient.get_display_name(game.lang)
	await _complete_cloud_sign_in(game, "google", uid, uemail, uname, "ui.auth_link_success", on_done)
	_google_signin_in_flight = false
	return true

static func sign_in_with_google(game: SpiritGame, on_done: Callable = Callable()) -> void:
	if _google_signin_in_flight:
		return

	if simulate_mode:
		# Test sandbox emulation only
		var account: Dictionary = game.profile.get("account", {})
		var current_name: String = str(account.get("name", "")).strip_edges()
		if current_name.is_empty():
			current_name = game.t("ui.default_player_name")

		var user_id: String = ""
		if str(account.get("provider", "")) == "google" and not str(account.get("user_id", "")).is_empty():
			user_id = str(account.get("user_id"))
		else:
			var dev_uuid: String = OS.get_unique_id().strip_edges()
			if dev_uuid.is_empty():
				dev_uuid = "%08x%08x" % [int(Time.get_unix_time_from_system()), randi()]
			user_id = "google_" + dev_uuid.substr(0, 16)

		var email: String = "%s@gmail.com" % current_name.to_lower().replace(" ", "_")
		SpiritSave.link_account(game.profile, "google", user_id, email, current_name)
		game._toast(game.t("ui.auth_link_success"), game.JADE)
		if on_done.is_valid():
			on_done.call(true, "google")
		return

	if Engine.has_singleton("GoogleSignIn"):
		var google_plugin = Engine.get_singleton("GoogleSignIn")
		if google_plugin.has_signal("login_completed"):
			_google_signin_in_flight = true
			_connect_unique_native_signal(google_plugin, "login_completed", "_on_native_google_login", Callable(SpiritAuth, "_on_native_google_login").bind(game, on_done))
			google_plugin.call("start_login")
			return

	if DisplayServer.get_name() == "headless":
		game._toast(game.t("ui.auth_google_unavailable"), game.MUTED)
		if on_done.is_valid():
			on_done.call(false, "google_unavailable")
		return

	# Cold-launch OAuth recovery: if a valid callback result + PKCE verifier already sit on disk,
	# consume them instead of wiping them with _cleanup_auth_ipc_files(false).
	if FileAccess.file_exists(_OAUTH_CALLBACK_RESULT_PATH) and not SupabaseClient.get_pending_pkce_verifier().is_empty():
		await consume_pending_oauth_callback(game, on_done)
		return

	# OAuth 2.0 Web Authorization flow with deep link redirect
	_google_signin_in_flight = true
	_cleanup_auth_ipc_files(false)
	_write_auth_dir_marker()

	var auth_url := SupabaseClient.get_oauth_authorize_url("google", "spiritbound://auth-callback")
	game._toast(game.t("ui.auth_syncing"), game.MUTED)
	OS.shell_open(auth_url)

	# Poll for oauth_callback_result.json written upon Safari redirect back to app
	var waited := 0.0
	while waited < 90.0:
		if not is_instance_valid(game) or not game.is_inside_tree():
			_cleanup_auth_ipc_files(true)
			_google_signin_in_flight = false
			return
		if FileAccess.file_exists(_OAUTH_CALLBACK_RESULT_PATH):
			var file := FileAccess.open(_OAUTH_CALLBACK_RESULT_PATH, FileAccess.READ)
			var text := file.get_as_text() if file != null else ""
			file = null
			DirAccess.remove_absolute(_OAUTH_CALLBACK_RESULT_PATH)
			_cleanup_auth_ipc_files(true)
			var parsed = JSON.parse_string(text)
			if not (parsed is Dictionary) or not parsed.has("url"):
				_google_signin_in_flight = false
				if on_done.is_valid():
					on_done.call(false, "google_invalid_result")
				return
			var cb_url: String = str(parsed["url"])
			var parse_res = await SupabaseClient.parse_oauth_callback_url(cb_url, "google", game)
			if not is_instance_valid(game):
				_google_signin_in_flight = false
				if on_done.is_valid(): on_done.call(false, "google_cancelled")
				return
			if parse_res.get("ok", false):
				var uid := SupabaseClient.get_user_id()
				var uemail := SupabaseClient.get_email()
				var uname := SupabaseClient.get_display_name(game.lang)
				await _complete_cloud_sign_in(game, "google", uid, uemail, uname, "ui.auth_link_success", on_done)
				_google_signin_in_flight = false
				return
			else:
				var err_msg: String = str(parse_res.get("error", game.t("ui.auth_google_parse_failed")))
				_google_signin_in_flight = false
				game._toast(err_msg, game.MUTED)
				if on_done.is_valid(): on_done.call(false, err_msg)
				return
		var tree := game.get_tree()
		if tree == null:
			_cleanup_auth_ipc_files(true)
			_google_signin_in_flight = false
			return
		await tree.create_timer(0.3).timeout
		waited += 0.3

	_cleanup_auth_ipc_files(true)
	_google_signin_in_flight = false
	if is_instance_valid(game):
		game._toast(game.t("ui.auth_google_cancelled"), game.MUTED)
	if on_done.is_valid():
		on_done.call(false, "google_cancelled")

static func _on_native_google_login(result: Dictionary, game: Variant, on_done: Callable) -> void:
	if not is_instance_valid(game) or not (game is SpiritGame):
		_google_signin_in_flight = false
		if on_done.is_valid(): on_done.call(false, "google_cancelled")
		return
	var spirit_game: SpiritGame = game as SpiritGame
	if result.get("status") == "success":
		var user_id: String = str(result.get("user_id", ""))
		var email: String = str(result.get("email", ""))
		var display_name: String = str(result.get("display_name", ""))
		var id_token: String = str(result.get("id_token", ""))
		if not id_token.is_empty():
			var s_res = await SupabaseClient.sign_in_with_id_token("google", id_token, "", spirit_game)
			if not is_instance_valid(spirit_game):
				_google_signin_in_flight = false
				if on_done.is_valid(): on_done.call(false, "google_cancelled")
				return
			if not s_res.get("ok", false):
				var err_msg: String = str(s_res.get("error", spirit_game.t("ui.auth_google_verify_failed")))
				_google_signin_in_flight = false
				spirit_game._toast(err_msg, spirit_game.MUTED)
				if on_done.is_valid(): on_done.call(false, err_msg)
				return
			user_id = SupabaseClient.get_user_id()
			var supa_email := SupabaseClient.get_email()
			if not supa_email.is_empty(): email = supa_email
		if not SupabaseClient.is_authenticated():
			SpiritSave.link_account(spirit_game.profile, "google", user_id, email, display_name, true)
			_google_signin_in_flight = false
			spirit_game._toast(spirit_game.t("ui.auth_link_success"), spirit_game.JADE)
			if on_done.is_valid(): on_done.call(true, "google")
			return
		await _complete_cloud_sign_in(spirit_game, "google", user_id, email, display_name, "ui.auth_link_success", on_done)
		_google_signin_in_flight = false
	else:
		var status_str: String = str(result.get("status", ""))
		var err_code: int = int(result.get("code", 0))
		_google_signin_in_flight = false
		if status_str == "cancelled" or err_code == 1001:
			spirit_game._toast(spirit_game.t("ui.auth_signin_cancelled"), spirit_game.MUTED)
			if on_done.is_valid(): on_done.call(false, "google_cancelled")
			return
		var raw_err: String = str(result.get("error", "")).strip_edges()
		var err_msg: String = spirit_game.t("ui.auth_signin_cancelled") if raw_err.is_empty() else raw_err
		spirit_game._toast(err_msg, spirit_game.MUTED)
		if on_done.is_valid(): on_done.call(false, "google")

static func sync_cloud_save(game: SpiritGame, on_done: Callable = Callable()) -> void:
	if not is_instance_valid(game):
		if on_done.is_valid():
			on_done.call(false)
		return
	if SupabaseClient.is_authenticated():
		game._toast(game.t("ui.auth_syncing"), game.MUTED)
		var prev_owner: String = SpiritSave.owner_user_id(game.profile)
		var uid: String = SupabaseClient.get_user_id()
		var provider: String = _resolve_effective_provider(game.profile)
		var email: String = SupabaseClient.get_email()
		var display_name: String = str(game.profile.get("account", {}).get("name", ""))
		var sync_res = await SupabaseClient.sync_save_two_way(game.profile, game, prev_owner)
		if not is_instance_valid(game):
			if on_done.is_valid():
				on_done.call(false)
			return
		await _apply_sync_result(game, sync_res, provider, uid, email, display_name, prev_owner, false, "ui.auth_cloud_success", on_done)
		return

	# Offline / unauthenticated session: fail honestly instead of faking a cloud sync.
	game._toast(game.t("ui.auth_sync_offline_error"), Color("ff9868"))
	if on_done.is_valid():
		on_done.call(false)

static func sign_out(game: SpiritGame, on_done: Callable = Callable()) -> void:
	SupabaseClient.sign_out_client(game)
	PurchaseService.clear_receipts()
	game.profile.language = game.lang
	SpiritSave.unlink_account(game.profile)
	game._toast(game.t("ui.auth_sign_out_confirm"), game.MUTED)
	if on_done.is_valid():
		on_done.call(true)

# Account deletion (Docs/LAUNCH_READINESS.md Section 1, Apple Guideline 5.1.1(v)).
# Fail-closed: for a cloud-linked account, the server-side delete-account Edge Function MUST
# succeed in removing the Supabase auth.users record and all server-side user data before the
# client signs out or resets the local profile. Never fall back to partial client-side row
# deletes or wipe local state on failure — the player must retain their session/save to retry.
static func delete_account(game: SpiritGame, on_done: Callable = Callable()) -> void:
	if _delete_account_in_flight:
		return
	if not is_instance_valid(game):
		return
	_delete_account_in_flight = true
	if not SpiritSave.is_cloud_linked(game.profile):
		# Nothing cloud-side to remove for a guest — just clear local progress and receipts.
		PurchaseService.clear_receipts()
		game.profile = SpiritSave.defaults(game.content)
		game.profile.language = game.lang
		SpiritSave.reset()
		SpiritSave.write(game.profile, true)
		_delete_account_in_flight = false
		game._toast(game.t("ui.account_delete_success_toast"), game.GOLD)
		if on_done.is_valid(): on_done.call(true)
		return

	var auth_res: Dictionary = await SupabaseClient.delete_auth_user(game)
	_delete_account_in_flight = false
	if not is_instance_valid(game):
		return
	if not bool(auth_res.get("ok", false)):
		game._toast(game.t("ui.account_delete_failed_toast"), game.EMBER)
		if on_done.is_valid(): on_done.call(false)
		return

	SupabaseClient.sign_out_client(game)
	PurchaseService.clear_receipts()
	game.profile = SpiritSave.defaults(game.content)
	game.profile.language = game.lang
	SpiritSave.reset()
	SpiritSave.write(game.profile, true)
	game._toast(game.t("ui.account_delete_success_toast"), game.GOLD)
	if on_done.is_valid(): on_done.call(true)

