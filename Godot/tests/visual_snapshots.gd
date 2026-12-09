extends SceneTree

const SNAPSHOT_DIR := "res://tests/snapshots"
const SNAPSHOT_DIR_EN := "res://tests/snapshots/en"
const AUDIT_DIR_ZH := "res://tests/snapshots/audit/zh-Hans"
const AUDIT_DIR_EN := "res://tests/snapshots/audit/en"

func _initialize() -> void:
	_run()

func _freeze_for_snapshot(game: Control) -> void:
	# 1. Disable ambient particle emitters so motes don't cause random noise
	for p in game.find_children("", "CPUParticles2D", true, false):
		var cpu := p as CPUParticles2D
		cpu.emitting = false
		cpu.speed_scale = 0.0
	for p in game.find_children("", "GPUParticles2D", true, false):
		var gpu := p as GPUParticles2D
		gpu.emitting = false
		gpu.speed_scale = 0.0

	# 2. Settle entrance fade-in tweens, then pause remaining (looping) tweens deterministically
	for _step in 2:
		for t in game.get_tree().get_processed_tweens():
			if t and t.is_valid():
				t.custom_step(0.35)
	for t in game.get_tree().get_processed_tweens():
		if t and t.is_valid():
			t.pause()

	# 3. Disable caret blinking on text inputs
	for le in game.find_children("", "LineEdit", true, false):
		(le as LineEdit).caret_blink = false

func _capture_screen(game: Control, out_dir: String, filename: String) -> void:
	# Yield frames to ensure UI elements are positioned
	for _i in 3:
		await process_frame

	# Deterministic freeze
	_freeze_for_snapshot(game)
	RenderingServer.force_draw(true)
	await process_frame

	var img: Image = root.get_texture().get_image()
	if img != null:
		var full_path := "%s/%s" % [out_dir, filename]
		var err := img.save_png(full_path)
		if err == OK:
			print("  📸 Captured [%s] -> %s (%dx%d)" % [filename, full_path, img.get_width(), img.get_height()])
		else:
			printerr("  ❌ Failed saving snapshot %s: error %d" % [full_path, err])
	else:
		printerr("  ❌ Viewport image was null for %s" % filename)

func _capture_all_screens(game: Control, lang_code: String, out_dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	print("\n--- Capturing locale [%s] -> %s ---" % [lang_code, out_dir])

	# Full deterministic profile reset before each locale pass
	game.profile = SpiritSave.defaults(game.content)
	game.profile.gold = 420
	game.profile.spirit_jade = 85
	game.profile.currencies = {
		"gold": 420,
		"spirit_jade": 85,
		"trial_token": 60,
		"abyss_shard": 15
	}
	# Freeze timestamps so countdown labels never vary
	game.profile.stamina = {
		"current": 85,
		"max": 100,
		"last_regen_time": 1700000000
	}
	game.profile.daily_reset_at = 1700086400
	game.profile.weekly_reset_at = 1700600000
	game.profile.tutorial_seen = true
	game.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true}
	game.lang = lang_code
	game.profile.language = lang_code
	game.camp_tab = "character"
	game.shop_tab = "curated"
	game.deck_tools_expanded = false
	game.deck_filter_kind = "all"
	game.deck_filter_element = "all"
	game.deck_search_query = ""
	# Pin shop calendar day so rotating daily stock never drifts across calendar days.
	game.test_day_override = 20000
	await process_frame

	# 1. Map Screen
	print("1/9 Rendering Map Screen (%s)..." % lang_code)
	game.show_map()
	await _capture_screen(game, out_dir, "01_map_screen.png")

	# 2. Battle Screen
	print("2/9 Rendering Battle Screen (%s)..." % lang_code)
	game.begin_battle(0)
	await process_frame
	if game.combat.state.enemies.size() > 1:
		game.combat.state.enemies.resize(1)
	game.combat.state.hand = [
		{"uid": 90001, "card_id": "strike"},
		{"uid": 90002, "card_id": "ward"},
		{"uid": 90003, "card_id": "strike"},
		{"uid": 90004, "card_id": "ward"},
		{"uid": 90005, "card_id": "strike"},
	]
	game.show_battle()
	await process_frame
	for _i in 10:
		await process_frame
	await _capture_screen(game, out_dir, "02_battle_screen.png")

	# 3. Rewards & Loot Screen
	print("3/9 Rendering Rewards Screen (%s)..." % lang_code)
	if game.combat and game.combat.state and game.combat.state.has("stats"):
		game.combat.state.stats.turns_taken = 3
		game.combat.state.stats.damage_dealt = 54
		game.combat.state.stats.direct_damage = 48
		game.combat.state.stats.dot_damage = 6
		game.combat.state.stats.shield_blocked = 12
		game.combat.state.stats.shield_gained = 14
		game.combat.state.stats.cards_played = 6
		game.combat.state.stats.cards_tally = {"strike": 4, "ward": 2}
	game._grant_stage_rewards()
	game.show_reward_details()
	await _capture_screen(game, out_dir, "03_rewards_screen.png")

	# 4. Shop Screen
	print("4/9 Rendering Shop Screen (%s)..." % lang_code)
	game.show_shop()
	await _capture_screen(game, out_dir, "04_shop_screen.png")

	# 5. Deck Screen
	print("5/9 Rendering Deck Screen (%s)..." % lang_code)
	game.show_deck()
	await _capture_screen(game, out_dir, "05_deck_screen.png")

	# 6. Camp Hub Screen
	print("6/9 Rendering Camp Hub Screen (%s)..." % lang_code)
	game.camp_tab = "character"
	game.show_camp()
	await _capture_screen(game, out_dir, "06_camp_screen.png")

	# 7. Treasury Inspector Modal
	print("7/9 Rendering Treasury Inspector (%s)..." % lang_code)
	game.show_map()
	await process_frame
	game.show_treasury_inspector()
	await _capture_screen(game, out_dir, "07_treasury_inspector.png")

	# 8. Career Codex Screen
	print("8/9 Rendering Career Codex Screen (%s)..." % lang_code)
	game.compendium_tab = "codex"
	game.show_compendium()
	await _capture_screen(game, out_dir, "08_codex_screen.png")

	# 9. Trial Challenges Screen
	print("9/9 Rendering Trial Challenges Screen (%s)..." % lang_code)
	game.profile.unlocked = 20
	game.profile.difficulty = 1
	game.camp_tab = "challenges"
	game.show_challenges()
	await _capture_screen(game, out_dir, "09_challenges_screen.png")

func _capture_extended_screens(game: Control, lang_code: String, out_dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	print("\n--- Capturing extended audit screens [%s] -> %s ---" % [lang_code, out_dir])

	game.profile = SpiritSave.defaults(game.content)
	game.profile.gold = 420
	game.profile.spirit_jade = 85
	game.profile.currencies = {"gold": 420, "spirit_jade": 85, "trial_token": 60, "abyss_shard": 15}
	game.profile.stamina = {"current": 85, "max": 100, "last_regen_time": 1700000000}
	game.profile.daily_reset_at = 1700086400
	game.profile.weekly_reset_at = 1700600000
	game.profile.tutorial_seen = true
	game.profile.tutorials_seen = {"shop_overview": true, "deck_synergies": true, "card_exchange": true}
	game.lang = lang_code
	game.profile.language = lang_code
	game.deck_tools_expanded = false
	game.test_day_override = 20000
	await process_frame

	print("10/14 Rendering Title Screen (%s)..." % lang_code)
	game.show_title_screen()
	await _capture_screen(game, out_dir, "10_title_screen.png")

	print("11/14 Rendering Account Setup (%s)..." % lang_code)
	game.show_account_setup()
	await _capture_screen(game, out_dir, "11_account_setup.png")

	print("12/14 Rendering Settings Modal (%s)..." % lang_code)
	game.show_map()
	await process_frame
	game._close_settings()
	game.show_settings()
	await _capture_screen(game, out_dir, "12_settings_modal.png")

	print("13/14 Rendering Season Pass (%s)..." % lang_code)
	game.show_season_pass()
	await _capture_screen(game, out_dir, "13_season_pass.png")

	print("14/14 Rendering Deck Expanded (%s)..." % lang_code)
	game.show_map()
	await process_frame
	game.show_deck()
	game.deck_tools_expanded = true
	game.show_deck()
	await _capture_screen(game, out_dir, "14_deck_expanded.png")

func _run() -> void:
	print("\n========================================================")
	print("  SPIRITBOUND MOBILE VISUAL SNAPSHOTTER (390x844, ZH+EN)")
	print("========================================================\n")

	var extended := true
	var cli_args: PackedStringArray = OS.get_cmdline_user_args()
	for a: String in cli_args:
		if a == "--core-only":
			extended = false
	if extended:
		for a: String in OS.get_cmdline_args():
			if a == "--core-only":
				extended = false

	var scene: PackedScene = load("res://Main.tscn")
	var game: Control = scene.instantiate()
	root.add_child(game)
	await process_frame

	await _capture_all_screens(game, "zh-Hans", SNAPSHOT_DIR)
	await _capture_all_screens(game, "en", SNAPSHOT_DIR_EN)
	if extended:
		await _capture_extended_screens(game, "zh-Hans", AUDIT_DIR_ZH)
		await _capture_extended_screens(game, "en", AUDIT_DIR_EN)

	game.shutdown_for_exit()
	game.queue_free()
	await process_frame
	await create_timer(0.1).timeout
	await process_frame

	print("\n========================================================")
	print("  🎉 ALL %d BILINGUAL SCREENSHOTS CAPTURED (ZH + EN)" % (28 if extended else 18))
	print("========================================================\n")
	quit(0)
