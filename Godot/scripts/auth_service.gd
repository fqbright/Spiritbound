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

static func sign_in_with_supabase(game: SpiritGame, email: String, password: String, on_done: Callable = Callable()) -> void:
	var res = await SupabaseClient.sign_in(email, password, game)
	if res.get("ok", false):
		var uid := SupabaseClient.get_user_id()
		var uemail := SupabaseClient.get_email()
		var uname := SupabaseClient.get_display_name(game.lang)
		if uname.is_empty(): uname = email.split("@")[0]
		SpiritSave.link_account(game.profile, "supabase", uid, uemail, uname)
		
		# Cloud save two-way sync
		var sync_res = await SupabaseClient.sync_save_two_way(game.profile, game)
		if sync_res.get("ok", false) and sync_res.get("action") == "downloaded":
			var remote: Dictionary = sync_res.get("profile", {})
			for k in remote:
				game.profile[k] = remote[k]
			SpiritSave.write(game.profile)
		else:
			await SupabaseClient.upload_player_save(game.profile, game)
		
		game._toast(game.t("ui.auth_login_success"), game.JADE)
		if on_done.is_valid():
			on_done.call(true, "supabase")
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
			SpiritSave.link_account(game.profile, "supabase", uid, uemail, clean_name)
			await SupabaseClient.upload_player_save(game.profile, game)
			game._toast(game.t("ui.auth_login_success"), game.JADE)
			if on_done.is_valid():
				on_done.call(true, "supabase")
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
	game._toast(game.t("ui.auth_syncing"), game.MUTED)
	var res = await SupabaseClient.sign_in_with_device(game, game.lang)
	if res.get("ok", false):
		var uid := SupabaseClient.get_user_id()
		var uemail := SupabaseClient.get_email()
		var uname := SupabaseClient.get_display_name(game.lang)
		if uname.is_empty(): uname = game.t("ui.default_player_name")
		SpiritSave.link_account(game.profile, "device", uid, uemail, uname)
		
		# Cloud save two-way sync
		var sync_res = await SupabaseClient.sync_save_two_way(game.profile, game)
		if sync_res.get("ok", false) and sync_res.get("action") == "downloaded":
			var remote: Dictionary = sync_res.get("profile", {})
			for k in remote:
				game.profile[k] = remote[k]
			SpiritSave.write(game.profile)
		else:
			await SupabaseClient.upload_player_save(game.profile, game)
		
		game._toast(game.t("ui.auth_login_success"), game.JADE)
		if on_done.is_valid():
			on_done.call(true, "device")
	else:
		var err: String = str(res.get("error", "Device login failed"))
		game._toast(err, game.MUTED)
		if on_done.is_valid():
			on_done.call(false, err)

static func reset_password(game: SpiritGame, email: String, on_done: Callable = Callable()) -> void:
	var res = await SupabaseClient.reset_password(email, game)
	if res.get("ok", false):
		game._toast(game.t("ui.auth_reset_sent"), game.GOLD)
		if on_done.is_valid():
			on_done.call(true)
	else:
		game._toast(str(res.get("error", game.t("ui.auth_request_failed"))), game.MUTED)
		if on_done.is_valid():
			on_done.call(false)

static var simulate_mode: bool = false
static var _apple_signin_in_flight: bool = false
static var _google_signin_in_flight: bool = false

static func is_apple_signin_in_flight() -> bool:
	return _apple_signin_in_flight

static func _reset_apple_signin_in_flight() -> void:
	_apple_signin_in_flight = false

static func is_google_signin_in_flight() -> bool:
	return _google_signin_in_flight

static func _reset_google_signin_in_flight() -> void:
	_google_signin_in_flight = false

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
		# Clear any stale result
		if FileAccess.file_exists("user://auth_apple_result.json"):
			DirAccess.remove_absolute("user://auth_apple_result.json")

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
				_apple_signin_in_flight = false
				return
			if FileAccess.file_exists("user://auth_apple_result.json"):
				var file := FileAccess.open("user://auth_apple_result.json", FileAccess.READ)
				var text := file.get_as_text() if file != null else ""
				file = null
				DirAccess.remove_absolute("user://auth_apple_result.json")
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
				_apple_signin_in_flight = false
				return
			await tree.create_timer(0.2).timeout
			waited += 0.2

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
		if not id_token.is_empty():
			var s_res = await SupabaseClient.sign_in_with_id_token("apple", id_token, "", spirit_game)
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
		SpiritSave.link_account(spirit_game.profile, "apple", user_id, email, display_name)

		var sync_res = await SupabaseClient.sync_save_two_way(spirit_game.profile, spirit_game)
		if not is_instance_valid(spirit_game):
			_apple_signin_in_flight = false
			if on_done.is_valid(): on_done.call(false, "apple_cancelled")
			return
		if sync_res.get("ok", false) and sync_res.get("action") == "downloaded":
			var remote: Dictionary = sync_res.get("profile", {})
			for k in remote:
				spirit_game.profile[k] = remote[k]
			SpiritSave.write(spirit_game.profile)
		else:
			await SupabaseClient.upload_player_save(spirit_game.profile, spirit_game)
			if not is_instance_valid(spirit_game):
				_apple_signin_in_flight = false
				if on_done.is_valid(): on_done.call(false, "apple_cancelled")
				return

		_apple_signin_in_flight = false
		spirit_game._toast(spirit_game.t("ui.auth_link_success"), spirit_game.JADE)
		if on_done.is_valid(): on_done.call(true, "apple")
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

	# OAuth 2.0 Web Authorization flow with deep link redirect
	_google_signin_in_flight = true
	if FileAccess.file_exists("user://oauth_callback_result.json"):
		DirAccess.remove_absolute("user://oauth_callback_result.json")

	var auth_url := SupabaseClient.get_oauth_authorize_url("google", "spiritbound://auth-callback")
	game._toast(game.t("ui.auth_syncing"), game.MUTED)
	OS.shell_open(auth_url)

	# Poll for oauth_callback_result.json written upon Safari redirect back to app
	var waited := 0.0
	while waited < 90.0:
		if not is_instance_valid(game) or not game.is_inside_tree():
			_google_signin_in_flight = false
			return
		if FileAccess.file_exists("user://oauth_callback_result.json"):
			var file := FileAccess.open("user://oauth_callback_result.json", FileAccess.READ)
			var text := file.get_as_text() if file != null else ""
			file = null
			DirAccess.remove_absolute("user://oauth_callback_result.json")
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
				SpiritSave.link_account(game.profile, "google", uid, uemail, uname)

				var sync_res = await SupabaseClient.sync_save_two_way(game.profile, game)
				if not is_instance_valid(game):
					_google_signin_in_flight = false
					if on_done.is_valid(): on_done.call(false, "google_cancelled")
					return
				if sync_res.get("ok", false) and sync_res.get("action") == "downloaded":
					var remote: Dictionary = sync_res.get("profile", {})
					for k in remote:
						game.profile[k] = remote[k]
					SpiritSave.write(game.profile)
				else:
					await SupabaseClient.upload_player_save(game.profile, game)
					if not is_instance_valid(game):
						_google_signin_in_flight = false
						if on_done.is_valid(): on_done.call(false, "google_cancelled")
						return

				_google_signin_in_flight = false
				game._toast(game.t("ui.auth_link_success"), game.JADE)
				if on_done.is_valid(): on_done.call(true, "google")
				return
			else:
				var err_msg: String = str(parse_res.get("error", game.t("ui.auth_google_parse_failed")))
				_google_signin_in_flight = false
				game._toast(err_msg, game.MUTED)
				if on_done.is_valid(): on_done.call(false, err_msg)
				return
		var tree := game.get_tree()
		if tree == null:
			_google_signin_in_flight = false
			return
		await tree.create_timer(0.3).timeout
		waited += 0.3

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
		SpiritSave.link_account(spirit_game.profile, "google", user_id, email, display_name)

		var sync_res = await SupabaseClient.sync_save_two_way(spirit_game.profile, spirit_game)
		if not is_instance_valid(spirit_game):
			_google_signin_in_flight = false
			if on_done.is_valid(): on_done.call(false, "google_cancelled")
			return
		if sync_res.get("ok", false) and sync_res.get("action") == "downloaded":
			var remote: Dictionary = sync_res.get("profile", {})
			for k in remote:
				spirit_game.profile[k] = remote[k]
			SpiritSave.write(spirit_game.profile)
		else:
			await SupabaseClient.upload_player_save(spirit_game.profile, spirit_game)
			if not is_instance_valid(spirit_game):
				_google_signin_in_flight = false
				if on_done.is_valid(): on_done.call(false, "google_cancelled")
				return

		_google_signin_in_flight = false
		spirit_game._toast(spirit_game.t("ui.auth_link_success"), spirit_game.JADE)
		if on_done.is_valid(): on_done.call(true, "google")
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
	if SupabaseClient.is_authenticated():
		game._toast(game.t("ui.auth_syncing"), game.MUTED)
		var sync_res = await SupabaseClient.sync_save_two_way(game.profile, game)
		if sync_res.get("ok", false):
			if sync_res.get("action") == "downloaded":
				var remote: Dictionary = sync_res.get("profile", {})
				for k in remote:
					game.profile[k] = remote[k]
			if game.profile.get("account") is Dictionary:
				game.profile.account.cloud_synced_at = int(Time.get_unix_time_from_system())
			SpiritSave.write(game.profile)
			game._toast(game.t("ui.auth_cloud_success"), game.GOLD)
			if on_done.is_valid():
				on_done.call(true)
			return
		else:
			var err: String = str(sync_res.get("error", game.t("ui.auth_sync_failed")))
			game._toast(err, game.MUTED)
			if on_done.is_valid():
				on_done.call(false)
			return

	# Offline / unauthenticated session: fail honestly instead of faking a cloud sync.
	game._toast(game.t("ui.auth_sync_offline_error"), Color("ff9868"))
	if on_done.is_valid():
		on_done.call(false)

static func sign_out(game: SpiritGame, on_done: Callable = Callable()) -> void:
	var was_linked := SpiritSave.is_cloud_linked(game.profile)
	SupabaseClient.sign_out_client(game)
	SpiritSave.unlink_account(game.profile)
	if was_linked:
		var tut_seen: bool = bool(game.profile.get("tutorial_seen", true))
		var intro_seen: bool = bool(game.profile.get("intro_seen", true))
		game.profile = SpiritSave.defaults(game.content)
		game.profile.language = game.lang
		game.profile.tutorial_seen = tut_seen
		game.profile.intro_seen = intro_seen
		SpiritSave.write(game.profile)
	game._toast(game.t("ui.auth_sign_out_confirm"), game.MUTED)
	if on_done.is_valid():
		on_done.call(true)

# Account deletion (Docs/LAUNCH_READINESS.md Section 1). Order matters: the cloud deletes below
# must happen while the account is still authenticated, since sign_out_client() immediately
# clears the access token they need — mirrors fetch_player_save()/upload_player_save()'s own
# "delete my own row" scoping via the user's own bearer token, not any elevated key. On a
# request failure, deliberately does NOT sign out or touch the local profile: a player whose
# deletion failed halfway through must still be able to retry, not be left in a half-deleted,
# logged-out state with no way back. Does NOT delete the underlying Supabase auth.users record
# itself — that needs a privileged service-role call from a trusted server context (a Supabase
# Edge Function, or a backend endpoint), which must never receive that key from this client. If
# that server-side piece exists separately, call it before this (it needs the account to still
# exist to identify which one to remove); this function only ever needs its own bearer token.
static func delete_account(game: SpiritGame, on_done: Callable = Callable()) -> void:
	if not SpiritSave.is_cloud_linked(game.profile):
		# Nothing cloud-side to remove for a guest — just clear local progress the same way a
		# linked account's deletion would, so both paths end at the same fresh state.
		game.profile = SpiritSave.defaults(game.content)
		game.profile.language = game.lang
		SpiritSave.write(game.profile)
		game._toast(game.t("ui.account_delete_success_toast"), game.GOLD)
		if on_done.is_valid(): on_done.call(true)
		return

	# Server-side half first (Docs/LAUNCH_READINESS.md Section 1): the delete-account Edge
	# Function removes the auth.users record and this user's cloud rows using the service-role
	# key, which never leaves the server. It needs the account to still exist to identify it, so
	# it must run before sign-out below. Best-effort: if it isn't deployed yet, fall through to
	# the client-scoped deletion, which is what Apple 5.1.1(v) practically requires.
	var auth_res: Dictionary = await SupabaseClient.delete_auth_user(game)
	if not auth_res.get("ok", false):
		var save_res: Dictionary = await SupabaseClient.delete_player_save(game)
		var lb_res: Dictionary = await SupabaseClient.delete_leaderboard_entries(game)
		if not save_res.get("ok", false) or not lb_res.get("ok", false):
			game._toast(game.t("ui.account_delete_failed_toast"), game.EMBER)
			if on_done.is_valid(): on_done.call(false)
			return

	SupabaseClient.sign_out_client(game)
	game.profile = SpiritSave.defaults(game.content)
	game.profile.language = game.lang
	SpiritSave.write(game.profile)
	game._toast(game.t("ui.account_delete_success_toast"), game.GOLD)
	if on_done.is_valid(): on_done.call(true)

