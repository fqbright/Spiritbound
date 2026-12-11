extends RefCounted
class_name BattleScreen

# Composition, not inheritance — see MapScreen's header comment (game_map_screen.gd) for
# why. `g` is the live SpiritGame instance; every reference to shared state or another
# screen's function goes through it.
var g: SpiritGame
var auto_stepping: bool = false
var _hitstop_tween: Tween = null
var _last_banner_combat_id: int = 0
var _last_banner_turn: int = -1
const TargetingArcScript := preload("res://scripts/targeting_arc.gd")
const TargetLockReticleScript := preload("res://scripts/target_lock_reticle.gd")
const RealmAuraScript := preload("res://scripts/realm_aura.gd")
const SpringSecondaryMotionScript := preload("res://scripts/spring_secondary_motion.gd")

func _init(game: SpiritGame) -> void:
	g = game

func _modifier(seed: int, stage: int) -> Dictionary:
	var options := [
		{"id":"reinforced","name":"重甲军势","name_en":"Reinforced Army","detail":"敌人生命 +30%，金币 +35%","detail_en":"Enemy HP +30%, Gold +35%","health_scale":1.3,"reward_scale":1.35},
		{"id":"frenzy","name":"血月狂怒","name_en":"Blood Frenzy","detail":"敌人攻击 +3，金币 +30%","detail_en":"Enemy ATK +3, Gold +30%","damage_bonus":3,"reward_scale":1.3},
		{"id":"swarm","name":"狩猎群落","name_en":"Hunting Swarm","detail":"增加一名敌人，金币 +40%","detail_en":"+1 Enemy, Gold +40%","extra_enemy":1,"health_scale":1.08,"reward_scale":1.4},
		{"id":"rebirth","name":"不灭余烬","name_en":"Undying Embers","detail":"敌人可能复活，金币 +50%","detail_en":"Enemies may revive, Gold +50%","revive":.45,"health_scale":1.1,"damage_bonus":1,"reward_scale":1.5},
		{"id":"eclipse","name":"灵蚀天象","name_en":"Spirit Eclipse","detail":"生命与攻击提升，金币 +45%","detail_en":"Enemy HP & ATK boosted, Gold +45%","health_scale":1.18,"damage_bonus":2,"reward_scale":1.45},
	]
	var value: int = absi(seed ^ ((stage + 1) * 2654435761))
	return {} if value % 100 < 48 else options[(value / 100) % options.size()]

# Composes the per-stage random flavor modifier above with content.difficulty_modifier()'s
# player-selected tier scaling — both can independently carry health_scale/damage_bonus/
# reward_scale, so this multiplies (health_scale, reward_scale) and adds (damage_bonus)
# rather than one silently overwriting the other. Also combines display text (name/name_en/
# detail/detail_en) rather than dropping it: _build_player_stage()'s modifier badge reads
# those four fields unconditionally whenever active_modifier isn't empty — the exact same
# invariant content.daily_trial_modifier()'s own comment documents crashing on once already
# (an early version returned only raw combat.gd keys with no display text). A tier-only
# modifier (the common case — the flavor modifier above is empty 52% of the time) would hit
# that same crash if it came back non-empty with no name/detail, so difficulty_modifier()
# always carries its own.
func _apply_difficulty(base: Dictionary, tier_mod: Dictionary) -> Dictionary:
	if tier_mod.is_empty(): return base
	var merged: Dictionary = base.duplicate()
	merged["health_scale"] = float(base.get("health_scale", 1.0)) * float(tier_mod.get("health_scale", 1.0))
	merged["damage_bonus"] = int(base.get("damage_bonus", 0)) + int(tier_mod.get("damage_bonus", 0))
	merged["reward_scale"] = float(base.get("reward_scale", 1.0)) * float(tier_mod.get("reward_scale", 1.0))
	if base.has("name"):
		merged["name"] = "%s · %s" % [str(base.name), str(tier_mod.name)]
		merged["name_en"] = "%s · %s" % [str(base.name_en), str(tier_mod.name_en)]
		merged["detail"] = "%s；%s" % [str(base.detail), str(tier_mod.detail)]
		merged["detail_en"] = "%s; %s" % [str(base.detail_en), str(tier_mod.detail_en)]
	else:
		merged["name"] = tier_mod.name
		merged["name_en"] = tier_mod.name_en
		merged["detail"] = tier_mod.detail
		merged["detail_en"] = tier_mod.detail_en
	return merged

func _clear_all_mode_flags() -> void:
	g.in_abyss = false
	g.in_daily_trial = false
	g.in_daily_challenge = false
	g.in_weekly_challenge = false
	g.in_draft_battle = false
	g.in_boss_rush = false
	g.in_curse_run = false
	g.in_sandbox = false
	g.in_phantom_arena = false
	g.in_world_event = false
	g.in_ghost_arena = false

func is_special_battle_mode() -> bool:
	return g.in_abyss or g.in_daily_trial or g.in_daily_challenge or g.in_weekly_challenge or g.in_boss_rush or g.in_curse_run or g.in_world_event or g.in_phantom_arena or g.in_ghost_arena or g.in_draft_battle or g.in_sandbox

func _is_zero_stakes_battle() -> bool:
	return g.in_sandbox and not bool(g.active_modifier.get("is_tribulation", false)) and not bool(g.active_modifier.get("is_pagoda", false))

func _pills_allowed_in_current_battle() -> bool:
	if _is_zero_stakes_battle():
		return false
	if g.active_modifier is Dictionary and bool(g.active_modifier.get("is_puzzle", false)):
		return false
	return true

func _battle_return_destination() -> String:
	if g.in_sandbox and bool(g.active_modifier.get("is_tribulation", false)):
		return "camp"
	if is_special_battle_mode():
		return "challenges"
	return "map"

func prepare_battle_session(active_mode: String = "") -> void:
	_reset_hitstop()
	if g.has_method("_set_low_hp_tension_audio"):
		g._set_low_hp_tension_audio(false)
	if g.has_method("_set_boss_phase_music"):
		g._set_boss_phase_music(false)
	# New battle invalidates any previous one's in-flight coroutines (_resolve_play,
	# _advance_to_reward, _animate_finishing_blow, _enemy_turn) before they can act on stale state.
	g.battle_session += 1
	g.resolving = false
	auto_stepping = false
	g.advancing_to_reward = false
	g.selected_card = -1
	g._last_hand_size = 0
	g.last_played_card_id = ""
	g.battle_telemetry = {"turns": 1, "dmg_dealt": 0, "dmg_blocked": 0, "card_impact": {}}
	g.active_modifier = {}
	_last_banner_combat_id = 0
	_last_banner_turn = -1
	_clear_all_mode_flags()
	match active_mode:
		"abyss": g.in_abyss = true
		"daily_trial": g.in_daily_trial = true
		"daily_challenge": g.in_daily_challenge = true
		"weekly_challenge": g.in_weekly_challenge = true
		"draft_battle": g.in_draft_battle = true
		"boss_rush": g.in_boss_rush = true
		"curse_run": g.in_curse_run = true
		"sandbox": g.in_sandbox = true
		"phantom_arena": g.in_phantom_arena = true
		"world_event": g.in_world_event = true
		"ghost_arena": g.in_ghost_arena = true

func begin_battle(index: int) -> void:
	prepare_battle_session("draft_battle" if g.in_draft_battle else "")

	# Keep the map's browsed chapter in sync with whatever stage is actually being fought, so
	# a map shown before this call (the header hides during battle, but the state persists)
	# or after _leave_battle() returns to it (see its final else-branch) already lands on the
	# right chapter instead of wherever the player last happened to be browsing.
	if not g.in_draft_battle:
		g.current_map_chapter = index / 5
	g.current_stage = index
	var seed := g._battle_seed()
	g.active_modifier = _apply_difficulty(_modifier(seed, index), g.content.difficulty_modifier(int(g.profile.difficulty)))
	if index % 3 == 1 or g.get_node_kind(index) == "elite":
		var aff_types := ["solar", "frost", "thunder", "leyline"]
		g.active_modifier["weather_affix"] = aff_types[index % aff_types.size()]
	g.active_modifier["ascension_level"] = int(g.profile.get("ascension_level", 0))
	g.combat = SpiritCombat.new(g.content)
	var equipped: Array = g.profile.equipment_slots.values()
	var battle_deck: Array = g.profile.deck
	if g.in_draft_battle and g.profile.get("draft_arena", {}).get("deck", []).size() >= 15:
		battle_deck = g.profile.draft_arena.deck
	g.combat.create(seed,g.content.encounters[index],battle_deck,60,g.profile.upgrades,equipped,g.profile.card_runes,g.active_modifier,g.profile.relics,g._current_hero_mastery_bonuses(),g.profile.equipment_tiers,g.profile.equipment_inscriptions,g.profile.get("card_branches", {}))
	g.battle_log = BattleLog.new()
	g.combat.event.connect(_combat_event)
	if g._mark_discovered("bestiary", str(g.content.encounters[index].name)):
		g._grant_bestiary_discovery_bonus(g.content.encounters[index])
	g.pre_battle_health = 60
	show_battle()
	if index == 0 and not bool(g.profile.get("tutorial_seen", false)):
		_show_battle_tutorial()
	elif index == 0 and not bool(g.profile.get("first_card_dragged", false)):
		_show_first_card_drag_hint()
	elif not g.in_sandbox and (index % 5 == 4 or int(g.content.encounters[index].get("tier", 1)) >= 2 or bool(g.content.encounters[index].get("is_boss", false)) or bool(g.content.encounters[index].get("is_elite", false))):
		_show_boss_intro_banner(g.content.encounters[index])
	_maybe_end_turn()
	if g.auto_battle_active: _maybe_step_auto_battle()

func _setup_battle_background(encounter: Dictionary, stage_lvl: int) -> void:
	var raw_ch: int = int(encounter.get("chapter", 1)) - 1
	var ch: int = raw_ch
	if g.in_abyss:
		ch = 49
	elif ch < 0:
		ch = int(g.profile.position) / 5
	ch = posmod(ch, 50)

	var bg_index: int = clampi(stage_lvl, 0, g.BATTLE_BACKGROUNDS.size() - 1)
	var tint: Color = g.CHAPTER_TINTS[ch % g.CHAPTER_TINTS.size()]
	var is_boss: bool = stage_lvl >= 4 or int(encounter.get("tier", 1)) >= 3
	var is_world_boss: bool = int(encounter.get("tier", 1)) == 4

	# Root background holder node
	var bg_root := Control.new()
	bg_root.name = "BattleBackgroundHolder"
	bg_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_root.clip_contents = true
	bg_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.root.add_child(bg_root)
	g.root.move_child(bg_root, 0)

	# 1. Base dark foundation
	var base_rect := ColorRect.new()
	base_rect.name = "BattleBaseRect"
	var dt := Time.get_datetime_dict_from_system()
	var hour: int = int(dt.get("hour", 12))
	var celestial_tint := Color(1.0, 1.0, 1.0)
	if hour >= 5 and hour < 11: celestial_tint = Color(1.04, 0.98, 0.90)
	elif hour >= 11 and hour < 17: celestial_tint = Color(0.98, 1.01, 1.04)
	elif hour >= 17 and hour < 21: celestial_tint = Color(1.05, 0.92, 0.88)
	else: celestial_tint = Color(0.90, 0.92, 1.04)
	base_rect.color = g.BG * celestial_tint
	base_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_root.add_child(base_rect)

	# 2. Primary Horizon-Grounded Xianxia Battle Arena Backdrop
	# Crop the lower 780x1344 region (y=344..1688) onto (0, 0, 390, 672) at exact 0.5x uniform
	# scale so the painted stone terrace/bridge/altar lifts directly beneath enemies and hero
	# while preserving all 5 source battle_arena_0..4.jpg files untouched on disk.
	var arena_alpha: float = 0.78 if not is_boss else 0.72
	var raw_arena_tex: Texture2D = g._texture("backgrounds/%s" % g.BATTLE_BACKGROUNDS[bg_index])
	var stage_bg := TextureRect.new()
	stage_bg.name = "BattleStageBackground"
	if raw_arena_tex != null and raw_arena_tex.get_width() >= 780 and raw_arena_tex.get_height() >= 1688:
		var arena_atlas := AtlasTexture.new()
		arena_atlas.atlas = raw_arena_tex
		arena_atlas.region = Rect2(0.0, 344.0, 780.0, 1344.0)
		stage_bg.texture = arena_atlas
	else:
		stage_bg.texture = raw_arena_tex
	stage_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stage_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	stage_bg.anchor_left = 0.0
	stage_bg.anchor_right = 1.0
	stage_bg.anchor_top = 0.0
	stage_bg.anchor_bottom = 0.0
	stage_bg.offset_left = 0.0
	stage_bg.offset_right = 0.0
	stage_bg.offset_top = 0.0
	stage_bg.offset_bottom = 672.0
	stage_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stage_modulate: Color = Color.WHITE.lerp(tint, 0.14)
	stage_modulate.a = arena_alpha
	stage_bg.modulate = stage_modulate
	bg_root.add_child(stage_bg)

	# Soft bottom feather dissolves the y=672 arena crop cleanly into BattleBaseRect beneath BattleBottomHandScrim.
	var feather_grad := Gradient.new()
	feather_grad.offsets = PackedFloat32Array([0.0, 1.0])
	feather_grad.colors = PackedColorArray([Color(g.BG.r, g.BG.g, g.BG.b, 0.0), Color(g.BG.r, g.BG.g, g.BG.b, 1.0)])
	var feather_gtex := GradientTexture2D.new()
	feather_gtex.gradient = feather_grad
	feather_gtex.fill = GradientTexture2D.FILL_LINEAR
	feather_gtex.fill_from = Vector2(0.5, 0.0)
	feather_gtex.fill_to = Vector2(0.5, 1.0)
	feather_gtex.width = 4
	feather_gtex.height = 116
	var bottom_feather := TextureRect.new()
	bottom_feather.name = "BattleArenaBottomFeather"
	bottom_feather.texture = feather_gtex
	bottom_feather.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bottom_feather.stretch_mode = TextureRect.STRETCH_SCALE
	bottom_feather.anchor_left = 0.0
	bottom_feather.anchor_right = 1.0
	bottom_feather.anchor_top = 0.0
	bottom_feather.anchor_bottom = 0.0
	bottom_feather.offset_left = 0.0
	bottom_feather.offset_right = 0.0
	bottom_feather.offset_top = 556.0
	bottom_feather.offset_bottom = 672.0
	bottom_feather.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_root.add_child(bottom_feather)

	# 3. Subtle Chapter Atmospheric Terrain Wash
	var wash_tex := g._get_terrain_wash_texture(ch % g.CHAPTER_TINTS.size())
	if wash_tex != null:
		var wash := TextureRect.new()
		wash.name = "BattleTerrainWash"
		wash.texture = wash_tex
		wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		wash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wash.stretch_mode = TextureRect.STRETCH_SCALE
		wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		wash.modulate.a = 0.12
		bg_root.add_child(wash)

	# 4. Grounded Arena Horizon Mist & Elliptical Stage Floor Shading
	var arena_floor := Control.new()
	arena_floor.name = "BattleArenaStageFloor"
	arena_floor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	arena_floor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_root.add_child(arena_floor)

	var horizon_mist := TextureRect.new()
	horizon_mist.name = "ArenaHorizonMist"
	horizon_mist.texture = g._get_radial_glow_texture(
		"arena_horizon_mist",
		Color(0.32, 0.68, 0.60, 0.20),
		Color(0.14, 0.34, 0.34, 0.11),
		Color(0.03, 0.08, 0.11, 0.0),
		128
	)
	horizon_mist.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	horizon_mist.stretch_mode = TextureRect.STRETCH_SCALE
	horizon_mist.position = Vector2(-40.0, 175.0)
	horizon_mist.size = Vector2(g.MAP_WIDTH + 80.0, 160.0)
	horizon_mist.modulate = Color.WHITE.lerp(tint, 0.4)
	horizon_mist.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_floor.add_child(horizon_mist)

	var enemy_floor := TextureRect.new()
	enemy_floor.name = "EnemyArenaFloorShade"
	enemy_floor.texture = g._get_radial_glow_texture(
		"arena_floor_shade",
		Color(0.02, 0.06, 0.08, 0.56),
		Color(0.02, 0.06, 0.08, 0.24),
		Color(0.02, 0.06, 0.08, 0.0),
		96
	)
	enemy_floor.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	enemy_floor.stretch_mode = TextureRect.STRETCH_SCALE
	enemy_floor.position = Vector2(30.0, 268.0)
	enemy_floor.size = Vector2(330.0, 82.0)
	enemy_floor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_floor.add_child(enemy_floor)

	var hero_floor := TextureRect.new()
	hero_floor.name = "HeroArenaFloorShade"
	hero_floor.texture = g._get_radial_glow_texture(
		"arena_floor_shade",
		Color(0.02, 0.06, 0.08, 0.56),
		Color(0.02, 0.06, 0.08, 0.24),
		Color(0.02, 0.06, 0.08, 0.0),
		96
	)
	hero_floor.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hero_floor.stretch_mode = TextureRect.STRETCH_SCALE
	hero_floor.position = Vector2(12.0, 474.0)
	hero_floor.size = Vector2(210.0, 56.0)
	hero_floor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	arena_floor.add_child(hero_floor)

	# 5. Contrast & Readability Scrims (Protects Top HUD & 5-Card Battle Fan clarity >= 4.5:1)
	var top_grad := Gradient.new()
	top_grad.offsets = PackedFloat32Array([0.0, 1.0])
	top_grad.colors = PackedColorArray([Color(0.03, 0.07, 0.09, 0.64), Color(0.03, 0.07, 0.09, 0.0)])
	var top_gtex := GradientTexture2D.new()
	top_gtex.gradient = top_grad
	top_gtex.fill = GradientTexture2D.FILL_LINEAR
	top_gtex.fill_from = Vector2(0.5, 0.0)
	top_gtex.fill_to = Vector2(0.5, 1.0)
	top_gtex.width = 4
	top_gtex.height = 88
	var top_scrim := TextureRect.new()
	top_scrim.name = "BattleTopHudScrim"
	top_scrim.texture = top_gtex
	top_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	top_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	top_scrim.position = Vector2(0.0, 0.0)
	top_scrim.size = Vector2(g.MAP_WIDTH, 88.0)
	top_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_root.add_child(top_scrim)

	var bot_grad := Gradient.new()
	bot_grad.offsets = PackedFloat32Array([0.0, 1.0])
	bot_grad.colors = PackedColorArray([Color(0.03, 0.07, 0.09, 0.0), Color(0.03, 0.07, 0.09, 0.74)])
	var bot_gtex := GradientTexture2D.new()
	bot_gtex.gradient = bot_grad
	bot_gtex.fill = GradientTexture2D.FILL_LINEAR
	bot_gtex.fill_from = Vector2(0.5, 0.0)
	bot_gtex.fill_to = Vector2(0.5, 1.0)
	bot_gtex.width = 4
	bot_gtex.height = 128
	var bot_scrim := TextureRect.new()
	bot_scrim.name = "BattleBottomHandScrim"
	bot_scrim.texture = bot_gtex
	bot_scrim.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bot_scrim.stretch_mode = TextureRect.STRETCH_SCALE
	bot_scrim.position = Vector2(0.0, 556.0)
	bot_scrim.size = Vector2(g.MAP_WIDTH, g.BAND_HEIGHT - 556.0)
	bot_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_root.add_child(bot_scrim)

	# 6. Biome Weather Particles (Atmospheric floating motes matching map ambience)
	_add_battle_ambience(bg_root, ch, is_boss, is_world_boss)

func _add_battle_ambience(parent: Node, chapter: int, is_boss: bool, is_world_boss: bool) -> void:
	var biome_idx: int = chapter % 6
	var motes := CPUParticles2D.new()
	motes.name = "BattleAmbienceParticles"
	motes.texture = g._get_mote_texture()
	motes.position = Vector2(g.MAP_WIDTH / 2.0, 844.0 / 2.0)
	motes.amount = 30 if is_world_boss else (22 if is_boss else 16)
	motes.lifetime = 6.0
	motes.preprocess = 5.0
	motes.emitting = not bool(g.profile.get("reduce_motion", false))
	motes.z_index = 0
	motes.local_coords = true
	motes.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	motes.emission_rect_extents = Vector2(g.MAP_WIDTH / 2.0, 844.0 / 2.0)

	match biome_idx:
		0: # Mistwood: gentle green drifting spores
			motes.direction = Vector2(0.2, -1.0)
			motes.spread = 30.0
			motes.gravity = Vector2.ZERO
			motes.initial_velocity_min = 6.0
			motes.initial_velocity_max = 14.0
			motes.color = Color(0.70, 0.95, 0.80, 0.50)
		1: # Ashlands / Ember Canyon: warm rising fire sparks
			motes.direction = Vector2(0.1, -1.0)
			motes.spread = 20.0
			motes.gravity = Vector2(0, -10.0)
			motes.initial_velocity_min = 15.0
			motes.initial_velocity_max = 35.0
			motes.color = Color(1.0, 0.55, 0.22, 0.65)
		2: # Glacial Pass / Frost Peaks: falling snow crystals
			motes.direction = Vector2(0.15, 1.0)
			motes.spread = 40.0
			motes.gravity = Vector2(0, 14.0)
			motes.initial_velocity_min = 10.0
			motes.initial_velocity_max = 24.0
			motes.color = Color(0.85, 0.95, 1.0, 0.60)
		3: # Starfall Sanctuary / Celestial: sparkling stardust
			motes.direction = Vector2(0.0, -0.5)
			motes.spread = 180.0
			motes.gravity = Vector2.ZERO
			motes.initial_velocity_min = 4.0
			motes.initial_velocity_max = 10.0
			motes.color = Color(0.95, 0.85, 1.0, 0.55)
		4: # Sunken Marsh: floating algae bubbles / wisps
			motes.direction = Vector2(-0.2, -1.0)
			motes.spread = 25.0
			motes.gravity = Vector2(0, -4.0)
			motes.initial_velocity_min = 5.0
			motes.initial_velocity_max = 12.0
			motes.color = Color(0.45, 0.92, 0.75, 0.50)
		5: # Abyssal Rift: void motes
			motes.direction = Vector2(0.0, -1.0)
			motes.spread = 60.0
			motes.gravity = Vector2(0, -5.0)
			motes.initial_velocity_min = 8.0
			motes.initial_velocity_max = 20.0
			motes.color = Color(0.75, 0.50, 0.95, 0.55)
	if is_world_boss:
		motes.color = motes.color.lerp(Color(1.0, 0.35, 0.35), 0.35)

	# Celestial Time Cycle Ambient Particle Tint
	var dt := Time.get_datetime_dict_from_system()
	var hour: int = int(dt.get("hour", 12))
	if hour >= 5 and hour < 11:
		motes.color = motes.color.lerp(Color("fef08a"), 0.22) # Golden Dawn
	elif hour >= 11 and hour < 17:
		motes.color = motes.color.lerp(Color("e0f2fe"), 0.15) # Radiant Noon
	elif hour >= 17 and hour < 21:
		motes.color = motes.color.lerp(Color("fca5a5"), 0.28) # Crimson Dusk
	else:
		motes.color = motes.color.lerp(Color("c4b5fd"), 0.32) # Midnight Starlight

	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.0))
	ramp.add_point(0.2, Color(1, 1, 1, 1.0))
	ramp.add_point(0.8, Color(1, 1, 1, 1.0))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0.0))
	motes.color_ramp = ramp
	parent.add_child(motes)

func _show_boss_intro_ceremony(encounter: Dictionary, b_tier: int) -> void:
	if not g.is_inside_tree() or g.overlay == null: return
	var b_name: String = str(encounter.get("name_en", encounter.name)) if g.lang == "en" else str(encounter.get("name", ""))
	var banner_text: String = g.t("ui.boss_warning_banner") % b_name

	var banner := Panel.new()
	banner.name = "BossWarningBanner"
	banner.custom_minimum_size = Vector2(366, 44)
	banner.size = banner.custom_minimum_size
	banner.position = Vector2((g.MAP_WIDTH - 366.0) / 2.0, 160.0)
	var b_style := g._panel(Color("220c0e", 0.95), 8, Color("f87171"))
	b_style.border_width_left = 2; b_style.border_width_right = 2
	b_style.border_width_top = 2; b_style.border_width_bottom = 2
	banner.add_theme_stylebox_override("panel", b_style)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.modulate.a = 0.0

	var lbl := g._display_label(banner_text, 14, Color("ffd246"), HORIZONTAL_ALIGNMENT_CENTER)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(lbl)
	g.overlay.add_child(banner)

	var tw := banner.create_tween()
	tw.tween_property(banner, "modulate:a", 1.0, 0.35)
	tw.tween_interval(1.2)
	tw.tween_property(banner, "modulate:a", 0.0, 0.4)
	tw.chain().tween_callback(banner.queue_free)

func show_battle() -> void:
	g.current_screen_name = "battle"
	var encounter: Dictionary = g._current_encounter()
	var stage_lvl: int = int(encounter.get("level", 1)) - 1
	var b_tier: int = int(encounter.get("tier", 1))
	if b_tier == 4:
		_shake_screen(8.0, 0.35)
	elif b_tier == 3:
		_shake_screen(4.0, 0.2)
	if b_tier >= 2 and g.combat != null and not bool(g.combat.state.get("boss_intro_played", false)):
		g.combat.state["boss_intro_played"] = true
		_show_boss_intro_ceremony(encounter, b_tier)
	g._clear(); g._play_music(true, stage_lvl); g.enemy_boxes.clear()
	_setup_battle_background(encounter, stage_lvl)
	_sync_combat_audio_dynamics()
	if g.combat != null and g.combat.state != null and g.combat.state.phase == "player":
		var c_id: int = g.combat.get_instance_id()
		var c_turn: int = int(g.combat.state.get("turn", 1))
		if c_id != _last_banner_combat_id or c_turn != _last_banner_turn:
			_last_banner_combat_id = c_id
			_last_banner_turn = c_turn
			_show_turn_banner(true)
	var page := g._create_page(4)

	var top_panel := PanelContainer.new()
	top_panel.name = "BattleTopBarPanel"
	var top_style := g._panel(Color("09171d", 0.84), 10, Color("1f3b44", 0.7))
	top_style.content_margin_left = 8
	top_style.content_margin_right = 8
	top_style.content_margin_top = 4
	top_style.content_margin_bottom = 4
	top_panel.add_theme_stylebox_override("panel", top_style)
	top_panel.mouse_filter = Control.MOUSE_FILTER_PASS

	var top := HBoxContainer.new(); top.custom_minimum_size.y = 44
	top.add_theme_constant_override("separation", 4)
	top_panel.add_child(top)

	var stage_text: String = g._current_stage_label()
	if not is_special_battle_mode() and int(encounter.get("chapter", 1)) <= 50:
		stage_text = "%d-%d %s" % [int(encounter.get("chapter", 1)), int(encounter.get("level", 1)), stage_text]
	var stage_fs: int = 12
	if g.font_cjk:
		while stage_fs > 10 and g.font_cjk.get_string_size(stage_text, HORIZONTAL_ALIGNMENT_LEFT, -1, stage_fs).x > 134.0:
			stage_fs -= 1
	var stage_lbl := g._label(stage_text, stage_fs, Color("b6f7dc"))
	stage_lbl.name = "BattleStageLabel"
	stage_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stage_lbl.clip_text = true
	stage_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	stage_lbl.custom_minimum_size = Vector2(76, 0)
	stage_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	stage_lbl.add_theme_constant_override("outline_size", 2)
	top.add_child(stage_lbl)

	var turn_lbl := g._label("· " + g.tf("ui.turn_n", g.combat.state.turn), 11, g.GOLD)
	turn_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	turn_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	turn_lbl.add_theme_constant_override("outline_size", 2)
	top.add_child(turn_lbl)

	var max_speed: float = g.get_max_allowed_speed()
	var speed_unlocked: bool = max_speed >= 2.0 or g.battle_speed > 1.0
	var speed_label: String = ""
	if speed_unlocked:
		if g.battle_speed >= 4.0:
			speed_label = "✦4x"
		else:
			speed_label = ((str(int(g.battle_speed)) if g.battle_speed == float(int(g.battle_speed)) else str(g.battle_speed)) + "x")

	var on_cycle_speed = func():
		if not speed_unlocked:
			g._toast(g.t("ui.speed_locked_ch1"), g.GOLD)
			g.play_sfx("error", 0.04, -4.0)
			return
		g._cycle_speed(max_speed)

	var speed_bg := Color("142226") if not speed_unlocked else Color("1a3a42")
	var speed_btn := g._button(speed_label, on_cycle_speed, speed_bg, Vector2(44, 44), "" if not speed_unlocked else "button")
	speed_btn.name = "SpeedToggle"
	speed_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed_btn.add_theme_font_size_override("font_size", 11)
	for st_name in ["normal", "hover", "pressed"]:
		var sp_st := g._button_style(speed_bg, 10, g.BTN_BORDER_SLATE, st_name)
		sp_st.content_margin_left = 4
		sp_st.content_margin_right = 4
		speed_btn.add_theme_stylebox_override(st_name, sp_st)
	var speed_color: Color = g.JADE
	if not speed_unlocked:
		speed_color = g.MUTED
		g._apply_locked_button_content(speed_btn, "1x", 10, g.MUTED, 11.0)
	else:
		speed_btn.set_meta("locked", false)
		if g.battle_speed >= 4.0:
			speed_color = Color("a855f7")
		elif g.battle_speed >= 3.0:
			speed_color = g.EMBER
		elif g.battle_speed >= 2.0:
			speed_color = g.GOLD
	speed_btn.add_theme_color_override("font_color", speed_color)
	top.add_child(speed_btn)

	var auto_unlocked: bool = int(g.profile.get("unlocked", 0)) >= 10 or g.auto_battle_active
	var auto_label: String = ""
	if auto_unlocked:
		auto_label = g.t("ui.auto_battle_active") if g.auto_battle_active else g.t("ui.auto_battle")

	var auto_btn_ref: Array = [null]
	var _apply_auto_btn_style := func(btn: Button, active: bool) -> void:
		var btn_color: Color = g.BTN_ACTIVE_JADE if active else Color("1a3a42")
		var border_col: Color = g.GOLD if active else g.BTN_BORDER_SLATE
		var a_norm := g._panel(btn_color, 10, border_col)
		a_norm.set_border_width_all(2 if active else 1)
		a_norm.content_margin_left = 4; a_norm.content_margin_right = 4
		var a_hov := g._panel(btn_color.lightened(0.1), 10, g.JADE)
		a_hov.set_border_width_all(2 if active else 1)
		a_hov.content_margin_left = 4; a_hov.content_margin_right = 4
		var a_prs := g._panel(btn_color.darkened(0.12), 10, g.EMBER)
		a_prs.set_border_width_all(2 if active else 1)
		a_prs.content_margin_left = 4; a_prs.content_margin_right = 4
		btn.add_theme_stylebox_override("normal", a_norm)
		btn.add_theme_stylebox_override("hover", a_hov)
		btn.add_theme_stylebox_override("pressed", a_prs)
		btn.add_theme_color_override("font_color", Color("fff5dc") if active else g._ink_for(btn_color))

	var on_toggle_auto = func():
		if not auto_unlocked:
			g._toast(g.t("ui.auto_locked_ch3"), g.GOLD)
			g.play_sfx("error", 0.04, -4.0)
			return
		g.toggle_auto_battle()
		var live_auto_btn: Button = auto_btn_ref[0] as Button
		if live_auto_btn != null and is_instance_valid(live_auto_btn):
			live_auto_btn.text = g.t("ui.auto_battle_active") if g.auto_battle_active else g.t("ui.auto_battle")
			_apply_auto_btn_style.call(live_auto_btn, g.auto_battle_active)
		if g.auto_battle_active and not g.resolving and g.combat != null and g.combat.state.phase == "player":
			_maybe_step_auto_battle()

	var auto_bg := Color("142226") if not auto_unlocked else (g.BTN_ACTIVE_JADE if g.auto_battle_active else Color("1a3a42"))
	var auto_btn: Button = g._button(auto_label, on_toggle_auto, auto_bg, Vector2(58, 44), "" if not auto_unlocked else "button")
	auto_btn_ref[0] = auto_btn
	auto_btn.name = "AutoBattleToggle"
	auto_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	auto_btn.add_theme_font_size_override("font_size", 11)
	if not auto_unlocked:
		auto_btn.add_theme_color_override("font_color", g.MUTED)
		for st_name in ["normal", "hover", "pressed"]:
			var au_st := g._button_style(auto_bg, 10, g.BTN_BORDER_SLATE, st_name)
			au_st.content_margin_left = 4
			au_st.content_margin_right = 4
			auto_btn.add_theme_stylebox_override(st_name, au_st)
		g._apply_locked_button_content(auto_btn, g.t("ui.auto_battle"), 10, g.MUTED, 11.0)
	else:
		auto_btn.set_meta("locked", false)
		_apply_auto_btn_style.call(auto_btn, g.auto_battle_active)
	top.add_child(auto_btn)

	var leave_size := Vector2(44, 44)
	var leave_btn := g._button("", _prompt_leave_battle, Color("17363e"), leave_size)
	leave_btn.name = "LeaveBattleBtn"
	leave_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var leave_icon := TextureRect.new()
	leave_icon.texture = load("res://assets/icons/icon_retreat_home.png")
	leave_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	leave_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	leave_icon.custom_minimum_size = Vector2(20, 20)
	leave_icon.size = leave_icon.custom_minimum_size
	leave_icon.position = (leave_size - leave_icon.size) / 2.0
	leave_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	leave_btn.add_child(leave_icon)
	top.add_child(leave_btn)
	page.add_child(top_panel)

	var top_sub := HBoxContainer.new()
	top_sub.custom_minimum_size.y = 22
	top_sub.add_theme_constant_override("separation", 6)
	var streak: int = int(g.profile.get("win_streak", 0))
	if streak >= 2:
		var streak_pill := HBoxContainer.new()
		streak_pill.name = "BattleWinStreakBadge"
		streak_pill.add_theme_constant_override("separation", 3)
		streak_pill.alignment = BoxContainer.ALIGNMENT_CENTER
		streak_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		streak_pill.add_child(g._vector_icon("flame", 12.0, Color("ffa94d"), "StreakFlameIcon"))
		var streak_lbl := g._label(g.tf("ui.win_streak_badge", streak), 11, Color("ffa94d"))
		streak_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		streak_pill.add_child(streak_lbl)
		top_sub.add_child(streak_pill)
	var w_affix: String = str(g.combat.state.get("weather_affix", "")) if g.combat and g.combat.state else ""
	if w_affix != "":
		var w_info: Dictionary = _weather_badge_info(w_affix)
		var w_name: String = str(w_info.name)
		var w_icon: String = str(w_info.get("icon", "flame"))
		var w_col: Color = w_info.color
		var w_badge := PanelContainer.new()
		w_badge.name = "BattleWeatherBadge"
		w_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var w_style := g._panel(Color("101d22"), 8, w_col)
		w_style.content_margin_left = 6; w_style.content_margin_right = 6
		w_style.content_margin_top = 2; w_style.content_margin_bottom = 2
		w_badge.add_theme_stylebox_override("panel", w_style)
		var w_row := HBoxContainer.new()
		w_row.add_theme_constant_override("separation", 4)
		w_row.alignment = BoxContainer.ALIGNMENT_CENTER
		w_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		w_row.add_child(g._vector_icon(w_icon, 11.0, w_col, "WeatherIcon"))
		var w_lbl := g._label(w_name, 10, w_col, HORIZONTAL_ALIGNMENT_CENTER)
		w_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		w_row.add_child(w_lbl)
		w_badge.add_child(w_row)
		top_sub.add_child(w_badge)
	var combo_cnt: int = int(g.combat.state.get("turn_combo_count", 0)) if g.combat and g.combat.state else 0
	if combo_cnt >= 2:
		var combo_badge := PanelContainer.new()
		combo_badge.name = "ComboMeterBadge"
		var c_style := g._panel(Color("261a0d"), 8, Color("f59e0b"))
		c_style.content_margin_left = 6; c_style.content_margin_right = 6
		c_style.content_margin_top = 2; c_style.content_margin_bottom = 2
		combo_badge.add_theme_stylebox_override("panel", c_style)
		var c_lbl := g._label(g.tf("ui.combo_meter", combo_cnt), 10, Color("fbbf24"), HORIZONTAL_ALIGNMENT_CENTER)
		combo_badge.add_child(c_lbl)
		top_sub.add_child(combo_badge)
	var arc_id: String = str(g.combat.state.get("deck_archetype", "")) if g.combat and g.combat.state else ""
	if arc_id != "":
		var arc_badge := PanelContainer.new()
		arc_badge.name = "ArchetypeBadge"
		var arc_name: String = ""
		var arc_col: Color = g.GOLD
		match arc_id:
			"archetype_fire":
				arc_name = g.t("ui.battle_arch_fire")
				arc_col = Color("f97316")
			"archetype_stone":
				arc_name = g.t("ui.battle_arch_stone")
				arc_col = Color("eab308")
			"archetype_poison":
				arc_name = g.t("ui.battle_arch_poison")
				arc_col = Color("4ade80")
			"archetype_wind":
				arc_name = g.t("ui.battle_arch_wind")
				arc_col = Color("38bdf8")
		var a_style := g._panel(Color("162426"), 8, arc_col)
		a_style.content_margin_left = 6; a_style.content_margin_right = 6
		a_style.content_margin_top = 2; a_style.content_margin_bottom = 2
		arc_badge.add_theme_stylebox_override("panel", a_style)
		var a_lbl := g._label(arc_name, 10, arc_col, HORIZONTAL_ALIGNMENT_CENTER)
		arc_badge.add_child(a_lbl)
		top_sub.add_child(arc_badge)
	var season_id: String = str(g.combat.state.get("season", "")) if (g.combat and g.combat.state) else ""
	if season_id != "":
		var season_badge := PanelContainer.new()
		season_badge.name = "SeasonBadge"
		var s_name := g.t("ui.battle_season_spring")
		var s_col := Color("38bdf8")
		if season_id == "season_summer_blaze":
			s_name = g.t("ui.battle_season_summer")
			s_col = Color("f97316")
		elif season_id == "season_autumn_wind":
			s_name = g.t("ui.battle_season_autumn")
			s_col = Color("facc15")
		elif season_id == "season_winter_frost":
			s_name = g.t("ui.battle_season_winter")
			s_col = Color("93c5fd")
		var s_style := g._panel(Color("162426"), 8, s_col)
		s_style.content_margin_left = 6; s_style.content_margin_right = 6
		s_style.content_margin_top = 2; s_style.content_margin_bottom = 2
		season_badge.add_theme_stylebox_override("panel", s_style)
		season_badge.add_child(g._label(s_name, 10, s_col, HORIZONTAL_ALIGNMENT_CENTER))
		top_sub.add_child(season_badge)
	if g.combat and g.combat.state and bool(g.combat.state.get("is_tribulation", false)):
		var trib_badge := PanelContainer.new()
		trib_badge.name = "TribulationBadge"
		var t_style := g._panel(Color("2d153b"), 8, Color("c084fc"))
		t_style.content_margin_left = 6; t_style.content_margin_right = 6
		t_style.content_margin_top = 2; t_style.content_margin_bottom = 2
		trib_badge.add_theme_stylebox_override("panel", t_style)
		trib_badge.add_child(g._label(g.t("ui.battle_tribulation_badge"), 10, Color("e879f9"), HORIZONTAL_ALIGNMENT_CENTER))
		top_sub.add_child(trib_badge)
	if top_sub.get_child_count() > 0:
		page.add_child(top_sub)
	else:
		top_sub.free()
	if g.combat != null and g.combat.state.turn == 1 and not g.combat.state.get("relic_resonances", []).is_empty() and not bool(g.combat.state.get("resonance_toast_shown", false)):
		g.combat.state["resonance_toast_shown"] = true
		var first_res_id: String = str(g.combat.state.relic_resonances[0])
		var first_res: Dictionary = g.content.relic_resonance(first_res_id)
		if not first_res.is_empty():
			g._toast(g.tf("ui.relic_resonance_activated_toast", g._relic_resonance_name(first_res)))
	if g.combat != null and g.combat.state.turn == 1 and not bool(g.combat.state.get("intro_bark_shown", false)):
		g.combat.state["intro_bark_shown"] = true
		_trigger_boss_bark("intro", 0)

	var enemy_area := Control.new()
	enemy_area.custom_minimum_size = Vector2(366.0, 236.0)
	enemy_area.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	enemy_area.mouse_filter = Control.MOUSE_FILTER_PASS
	page.add_child(enemy_area)

	# A flat row reads fine for one or two enemies, but three or more in a straight line
	# looks like a spreadsheet. Fan them out around the centre instead: the middle slot is
	# "front" (full size, lowest), and slots further from centre step back and up, like a
	# loose wedge formation instead of a queue.
	# Asymmetric RPG battle diagonal: shift formation slightly right (top-right combat orientation).
	var living_indices: Array = []
	for index in g.combat.state.enemies.size():
		if g.combat.state.enemies[index].health > 0: living_indices.append(index)
	var slot_count: int = maxi(1, living_indices.size())
	var max_w_by_count := 180.0
	if slot_count == 2:
		max_w_by_count = 140.0
	elif slot_count >= 3:
		max_w_by_count = 112.0
	var u_width: float = minf(max_w_by_count, (366.0 - 10.0 * float(slot_count - 1)) / float(slot_count))
	var gap := 10.0
	var living_n := living_indices.size()
	var total_w: float = float(living_n) * u_width + float(maxi(0, living_n - 1)) * gap
	var center_slot: float = float(living_n - 1) / 2.0
	var right_bias := 20.0 if living_n == 1 else (10.0 if living_n == 2 else 0.0)
	var start_x: float = clampf((366.0 - total_w) / 2.0 + right_bias, 0.0, 366.0 - total_w - 6.0)
	for order in living_n:
		var enemy_index: int = living_indices[order]
		var dist: float = absf(float(order) - center_slot)
		var depth_t: float = 0.0 if center_slot <= 0.0 else dist / center_slot
		var box := _enemy_view(enemy_index, depth_t)
		box.position = Vector2(start_x + float(order) * (u_width + gap), 20.0 - depth_t * 26.0)
		box.z_index = 20 - int(round(depth_t * 8.0))
		enemy_area.add_child(box)
		g.enemy_boxes.append(box)

	var push_down := Control.new()
	push_down.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(push_down)

	page.add_child(_build_player_stage())

	if g.combat.state.phase == "player":
		_add_hand(page)
		if g.auto_battle_active:
			_maybe_step_auto_battle()
	else:
		var won: bool = g.combat.state.phase == "won"
		if not won and g.auto_battle_active:
			g.stop_auto_battle("defeat")
		var outcome := g._display_label(g.t("ui.battle_won") if won else g.t("ui.battle_lost"), 26, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		outcome.size_flags_vertical = Control.SIZE_EXPAND_FILL
		outcome.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		page.add_child(outcome)
		if won:
			# Straight through to the chest. This used to be a button labelled "open chest"
			# that led to a screen with another button labelled "open chest".
			_advance_to_reward()
		else:
			g.play_sfx("battle_defeat")
			if not _is_zero_stakes_battle() and g.battle_result_recorded_session != g.battle_session:
				g.battle_result_recorded_session = g.battle_session
				g._record_battle_result(false)
			var diag: Dictionary = g.diagnose_battle_defeat()
			var diag_card := PanelContainer.new()
			diag_card.name = "DefeatDiagnosisCard"
			diag_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			diag_card.add_theme_stylebox_override("panel", g._panel(Color("101d22"), 14, g.GOLD))
			var diag_pad := MarginContainer.new()
			for s in ["left", "right", "top", "bottom"]: diag_pad.add_theme_constant_override("margin_%s" % s, 12)
			diag_card.add_child(diag_pad)

			var diag_vbox := VBoxContainer.new()
			diag_vbox.add_theme_constant_override("separation", 8)
			diag_pad.add_child(diag_vbox)

			var diag_title := g._label(g.t("ui.defeat_diag_title"), 14, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
			diag_vbox.add_child(diag_title)

			var diag_tip := g._label(str(diag.get("tip", "")), 11, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER, true)
			diag_vbox.add_child(diag_tip)

			# diagnose_battle_defeat()'s "action" field used to be computed and never read —
			# both buttons rendered identically regardless of which one it actually
			# recommended. Now the recommended one is visually emphasized (gold vs. muted),
			# so the diagnosis actually shows through instead of just picking a tip string.
			var recommended_action: String = str(diag.get("action", "cultivate"))
			var diag_btns := HBoxContainer.new()
			diag_btns.add_theme_constant_override("separation", 8)
			var tune_btn := g._button(g.t("ui.defeat_btn_tune_deck"), func(): _leave_battle(); g.show_deck(), g.GOLD if recommended_action == "deck" else Color("1c333a"), Vector2(0, 44))
			tune_btn.name = "DefeatTuneDeckBtn"
			tune_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			diag_btns.add_child(tune_btn)

			var cult_btn := g._button(g.t("ui.defeat_btn_cultivate"), func(): _leave_battle(); g.show_idle_harvest_modal(), g.GOLD if recommended_action == "cultivate" else Color("1c333a"), Vector2(0, 44))
			cult_btn.name = "DefeatCultivateBtn"
			cult_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			diag_btns.add_child(cult_btn)
			diag_vbox.add_child(diag_btns)

			page.add_child(diag_card)

			var ret_key: String = "ui.return_map"
			match _battle_return_destination():
				"camp": ret_key = "ui.return_camp"
				"challenges": ret_key = "ui.return_challenges"
			var ret_btn := g._button(g.t(ret_key), _leave_battle, g.EMBER, Vector2(0, 46))
			ret_btn.name = "DefeatReturnBtn"
			page.add_child(ret_btn)

func _intent_style(intent: Dictionary, enemy: Dictionary = {}) -> Dictionary:
	var kind := str(intent.get("kind", "attack"))
	var amount := int(intent.get("amount", 0))
	if not enemy.is_empty() and g.combat != null:
		var bd: Dictionary = g.combat.effective_enemy_intent_breakdown(enemy)
		if bool(bd.get("stunned", false)):
			return {
				"text": "0",
				"amount_text": "0",
				"bg": Color(0.14, 0.17, 0.21, 0.80),
				"border": Color(0.55, 0.62, 0.70, 0.85),
				"text_color": Color("cbd5e1"),
				"high_threat": false,
			}
		if kind in ["attack", "critical", "attack_defend"]:
			var per_hit: int = int(bd.get("per_hit", amount))
			var hits: int = int(bd.get("hits", 1))
			var eff_total: int = int(bd.get("total", amount))
			var is_threat_eff := (eff_total >= 15 or (kind == "critical" and eff_total > 0))
			var hit_txt: String = "%d×2" % per_hit if hits > 1 else str(per_hit)
			match kind:
				"critical":
					return {"text": g.tf("ui.intent_critical", eff_total), "amount_text": hit_txt, "bg": Color(0.42, 0.10, 0.08, 0.72), "border": Color(1.0, 0.60, 0.36, 0.9), "text_color": Color("ffe1c9"), "high_threat": is_threat_eff}
				"attack_defend":
					var sh_amt: int = int(intent.get("shield", 0))
					var ad_txt: String = "%d×2/%d" % [per_hit, sh_amt] if hits > 1 else "%d/%d" % [per_hit, sh_amt]
					return {"text": g.tf("ui.intent_attack_defend", [eff_total, sh_amt]), "amount_text": ad_txt, "bg": Color(0.28, 0.15, 0.10, 0.72), "border": Color(0.96, 0.70, 0.46, 0.9), "text_color": Color("ffe7d2"), "high_threat": is_threat_eff}
				_:
					return {"text": g.tf("ui.intent_attack", eff_total), "amount_text": hit_txt, "bg": Color(0.32, 0.10, 0.07, 0.72), "border": Color(0.96, 0.60, 0.38, 0.9), "text_color": Color("ffe1c9"), "high_threat": is_threat_eff}
	# "text" (with its symbol) still goes into toasts, which have no room for a drawn icon;
	# "amount_text" is the plain number the banner shows next to the icon instead.
	var is_threat := (amount >= 15 or kind == "critical") if kind in ["attack", "critical", "attack_defend"] else false
	match kind:
		"critical":
			return {"text": g.tf("ui.intent_critical", amount), "amount_text": str(amount), "bg": Color(0.42, 0.10, 0.08, 0.72), "border": Color(1.0, 0.60, 0.36, 0.9), "text_color": Color("ffe1c9"), "high_threat": is_threat}
		"defend":
			return {"text": g.tf("ui.intent_defend", amount), "amount_text": str(amount), "bg": Color(0.06, 0.18, 0.28, 0.72), "border": Color(0.48, 0.80, 1.0, 0.9), "text_color": Color("d6ecff"), "high_threat": false}
		"empower":
			return {"text": g.tf("ui.intent_empower", amount), "amount_text": "+%d" % amount, "bg": Color(0.22, 0.10, 0.32, 0.72), "border": Color(0.82, 0.58, 1.0, 0.9), "text_color": Color("ecdcff"), "high_threat": false}
		"curse":
			return {"text": g.tf("ui.intent_curse", amount), "amount_text": str(amount), "bg": Color(0.14, 0.24, 0.10, 0.72), "border": Color(0.68, 0.92, 0.44, 0.9), "text_color": Color("e2f7c6"), "high_threat": false}
		"attack_defend":
			return {"text": g.tf("ui.intent_attack_defend", [amount, int(intent.get("shield", 0))]), "amount_text": "%d/%d" % [amount, int(intent.get("shield", 0))], "bg": Color(0.28, 0.15, 0.10, 0.72), "border": Color(0.96, 0.70, 0.46, 0.9), "text_color": Color("ffe7d2"), "high_threat": is_threat}
		_:
			return {"text": g.tf("ui.intent_attack", amount), "amount_text": str(amount), "bg": Color(0.32, 0.10, 0.07, 0.72), "border": Color(0.96, 0.60, 0.38, 0.9), "text_color": Color("ffe1c9"), "high_threat": is_threat}

func _show_enemy_intent_popup(enemy: Dictionary) -> void:
	if g.overlay == null: return
	var intent: Dictionary = enemy.get("intent", {})
	var kind: String = str(intent.get("kind", "attack"))
	var amt: int = int(intent.get("amount", 0))
	var e_name: String = g._enemy_name(enemy)
	if e_name.is_empty():
		e_name = g.t("ui.enemy_default_name")
	var title_key: String = "ui.intent_title_" + kind
	var intent_name := g.t(title_key)
	if intent_name == title_key:
		intent_name = kind.capitalize()
	var title: String = "%s · %s" % [e_name, intent_name]
	var lines: Array = []
	var bd: Dictionary = g.combat.effective_enemy_intent_breakdown(enemy) if g.combat != null else {
		"kind": kind,
		"raw": amt,
		"per_hit": amt if kind in ["attack", "critical", "attack_defend"] else 0,
		"hits": 1 if kind in ["attack", "critical", "attack_defend"] else 0,
		"total": amt if kind in ["attack", "critical", "attack_defend"] else 0,
		"stunned": int(enemy.get("stun", 0)) > 0,
		"weak_applied": false,
		"vuln_applied": false,
	}
	if bool(bd.get("stunned", false)):
		lines.append(g.t("ui.intent_calc_stunned"))
	elif kind in ["attack", "critical", "attack_defend"]:
		var eff_total: int = int(bd.get("total", amt))
		var per_hit: int = int(bd.get("per_hit", amt))
		var hits: int = int(bd.get("hits", 1))
		var p_shield: int = int(g.combat.state.player.shield) if g.combat and g.combat.state and g.combat.state.player else 0
		var p_hp: int = int(g.combat.state.player.health) if g.combat and g.combat.state and g.combat.state.player else 60
		var absorbed: int = mini(eff_total, p_shield)
		var pen_dmg: int = maxi(0, eff_total - p_shield)
		if hits > 1:
			lines.append(g.tf("ui.intent_calc_double_hit", [per_hit, eff_total]))
		else:
			lines.append(g.tf("ui.intent_calc_dmg", eff_total))
		if bool(bd.get("weak_applied", false)):
			lines.append(g.t("ui.intent_calc_weak_mod"))
		if bool(bd.get("vuln_applied", false)):
			lines.append(g.t("ui.intent_calc_vuln_mod"))
		if kind == "attack_defend":
			var sh_gain: int = int(intent.get("shield", 0))
			if sh_gain > 0:
				lines.append(g.tf("ui.intent_calc_shield_gain", sh_gain))
		if p_shield > 0:
			lines.append(g.tf("ui.intent_calc_shield_absorb", absorbed))
		lines.append(g.tf("ui.intent_calc_hp_loss", pen_dmg))
		if pen_dmg >= p_hp and eff_total > 0:
			lines.append(g.t("ui.intent_calc_lethal"))
	elif kind == "defend":
		lines.append(g.tf("ui.intent_calc_shield_gain", amt))
	elif kind == "empower":
		lines.append(g.tf("ui.intent_calc_buff", amt))
	else:
		lines.append(g.tf("ui.intent_calc_curse", amt))
	var det: String = "\n".join(lines)
	_show_info_popup(g._vector_icon_badge("eye", Color("67e8f9"), 50, 24.0, "IntentEyeIcon"), title, det, Color("67e8f9"))

func _get_hit_flash_shader() -> Shader:
	if g._hit_flash_shader == null: g._hit_flash_shader = load("res://assets/shaders/hit_flash.gdshader")
	return g._hit_flash_shader

func _get_card_foil_shader() -> Shader:
	if g._card_foil_shader == null and ResourceLoader.exists("res://assets/shaders/card_foil.gdshader"):
		g._card_foil_shader = load("res://assets/shaders/card_foil.gdshader")
	return g._card_foil_shader

func _apply_card_foil(node: CanvasItem, rarity: String, upgraded: bool, is_capstone := false, card_id := "") -> void:
	var is_foil_reforge: bool = false
	if not card_id.is_empty() and g.profile and g.profile.get("foil_cards") is Array:
		is_foil_reforge = g.profile.foil_cards.has(card_id)
	if rarity in ["Rare", "Epic"] or upgraded or is_capstone or is_foil_reforge:
		var s := _get_card_foil_shader()
		if s:
			var mat := ShaderMaterial.new()
			mat.shader = s
			var accel: Vector3 = Input.get_accelerometer()
			var tilt: float = clampf(accel.x * 0.25, -1.0, 1.0) if accel.length() > 0.01 else 0.0
			mat.set_shader_parameter("tilt_shift", tilt)
			if is_capstone or is_foil_reforge:
				mat.set_shader_parameter("is_gold_foil", true)
				mat.set_shader_parameter("foil_intensity", 0.65)
			elif upgraded:
				mat.set_shader_parameter("foil_intensity", 0.50)
			node.material = mat

func _get_hero_volumetric_shader() -> Shader:
	if g._hero_volumetric_shader == null and ResourceLoader.exists("res://assets/shaders/hero_volumetric_lighting.gdshader"):
		g._hero_volumetric_shader = load("res://assets/shaders/hero_volumetric_lighting.gdshader")
	return g._hero_volumetric_shader

func _install_hero_volumetric_shader(sprite: CanvasItem, hero_key: String = "fox") -> ShaderMaterial:
	var s := _get_hero_volumetric_shader()
	if s == null:
		return _install_hit_flash(sprite)
	var mat := ShaderMaterial.new()
	mat.shader = s
	match hero_key:
		"stone_sentinel", "hero_stone_sentinel":
			mat.set_shader_parameter("light_color", Vector4(1.0, 0.75, 0.35, 1.0))
			mat.set_shader_parameter("rim_color", Vector4(0.95, 0.70, 0.30, 1.0))
			mat.set_shader_parameter("ambient_intensity", 0.90)
			mat.set_shader_parameter("specular_power", 24.0)
		"shadow_stalker", "hero_shadow_stalker":
			mat.set_shader_parameter("light_color", Vector4(0.75, 0.35, 1.0, 1.0))
			mat.set_shader_parameter("rim_color", Vector4(0.70, 0.30, 0.95, 1.0))
			mat.set_shader_parameter("ambient_intensity", 0.82)
			mat.set_shader_parameter("specular_power", 32.0)
		"miasma_witch", "hero_miasma_witch":
			mat.set_shader_parameter("light_color", Vector4(0.40, 1.0, 0.55, 1.0))
			mat.set_shader_parameter("rim_color", Vector4(0.35, 0.95, 0.50, 1.0))
			mat.set_shader_parameter("ambient_intensity", 0.86)
			mat.set_shader_parameter("specular_power", 20.0)
		_: # fox_spirit / default
			mat.set_shader_parameter("light_color", Vector4(0.35, 0.88, 1.0, 1.0))
			mat.set_shader_parameter("rim_color", Vector4(0.35, 0.88, 1.0, 1.0))
			mat.set_shader_parameter("ambient_intensity", 0.85)
			mat.set_shader_parameter("specular_power", 16.0)
	sprite.material = mat
	return mat

func _install_enemy_volumetric_shader(sprite: CanvasItem, enemy: Dictionary) -> ShaderMaterial:
	var s := _get_hero_volumetric_shader()
	if s == null:
		return _install_hit_flash(sprite)
	var mat := ShaderMaterial.new()
	mat.shader = s
	var tier: int = int(enemy.get("tier", 1))
	match tier:
		4: # Great World Boss
			mat.set_shader_parameter("light_pos", Vector2(-0.45, 0.25))
			mat.set_shader_parameter("light_color", Vector4(1.0, 0.25, 0.20, 1.0))
			mat.set_shader_parameter("rim_color", Vector4(1.0, 0.35, 0.45, 1.0))
			mat.set_shader_parameter("rim_intensity", 0.65)
			mat.set_shader_parameter("ambient_intensity", 0.88)
			mat.set_shader_parameter("specular_power", 32.0)
			mat.set_shader_parameter("normal_depth", 2.6)
		3: # Chapter Boss
			mat.set_shader_parameter("light_pos", Vector2(-0.35, 0.30))
			mat.set_shader_parameter("light_color", Vector4(0.85, 0.35, 1.0, 1.0))
			mat.set_shader_parameter("rim_color", Vector4(0.85, 0.30, 0.95, 1.0))
			mat.set_shader_parameter("rim_intensity", 0.55)
			mat.set_shader_parameter("ambient_intensity", 0.85)
			mat.set_shader_parameter("specular_power", 24.0)
			mat.set_shader_parameter("normal_depth", 2.4)
		2: # Elite
			mat.set_shader_parameter("light_pos", Vector2(-0.30, 0.35))
			mat.set_shader_parameter("light_color", Vector4(1.0, 0.55, 0.20, 1.0))
			mat.set_shader_parameter("rim_color", Vector4(1.0, 0.50, 0.25, 1.0))
			mat.set_shader_parameter("rim_intensity", 0.40)
			mat.set_shader_parameter("ambient_intensity", 0.85)
			mat.set_shader_parameter("specular_power", 18.0)
		_: # Normal Minion
			mat.set_shader_parameter("light_pos", Vector2(-0.25, 0.40))
			mat.set_shader_parameter("light_color", Vector4(0.80, 0.85, 0.95, 1.0))
			mat.set_shader_parameter("rim_color", Vector4(0.75, 0.82, 0.90, 0.8))
			mat.set_shader_parameter("rim_intensity", 0.25)
			mat.set_shader_parameter("ambient_intensity", 0.90)
			mat.set_shader_parameter("specular_power", 14.0)
	sprite.material = mat
	return mat

# One shader material per sprite so a mid-flash overlap on one enemy never disturbs another.
func _install_hit_flash(sprite: CanvasItem) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = _get_hit_flash_shader()
	sprite.material = mat
	return mat

func _flash_hit(sprite: CanvasItem, color := Color.WHITE, duration := 0.22) -> void:
	if sprite.material == null or not (sprite.material is ShaderMaterial): _install_hit_flash(sprite)
	var mat: ShaderMaterial = sprite.material
	mat.set_shader_parameter("flash_color", Vector3(color.r, color.g, color.b))
	mat.set_shader_parameter("flash_amount", 1.0)
	var tween := sprite.create_tween()
	tween.tween_method(func(v): mat.set_shader_parameter("flash_amount", v), 1.0, 0.0, duration).set_trans(Tween.TRANS_QUAD)

# Squash-and-stretch impact: a fast non-uniform scale punch (wide+short) rather than a
# uniform scale bump — this is the single technique animation references cite most often
# for making a static sprite read as reacting to a hit instead of just wobbling.
func _squash_impact(sprite: Node2D, base_scale: float, strength := 0.22, duration := 0.22) -> void:
	var tween := sprite.create_tween()
	tween.tween_property(sprite, "scale", Vector2(base_scale * (1.0 + strength), base_scale * (1.0 - strength)), duration * 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(sprite, "scale", Vector2(base_scale * (1.0 - strength * 0.4), base_scale * (1.0 + strength * 0.4)), duration * 0.32).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(sprite, "scale", Vector2.ONE * base_scale, duration * 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	if sprite.has_meta("tail_spring"):
		var t_spring = sprite.get_meta("tail_spring")
		if t_spring and is_instance_valid(t_spring) and t_spring.has_method("apply_impulse"):
			t_spring.apply_impulse(Vector2(-28.0, 14.0))
			t_spring.apply_angular_impulse(36.0)
	elif sprite.has_meta("rig_tail"):
		var tail: Node2D = sprite.get_meta("rig_tail") as Node2D
		if tail and is_instance_valid(tail):
			var t_tween := tail.create_tween()
			var base_t_scale: Vector2 = tail.get_meta("base_scale", tail.scale)
			t_tween.tween_property(tail, "rotation_degrees", tail.rotation_degrees + 12.0, duration * 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			t_tween.parallel().tween_property(tail, "scale", base_t_scale * 1.18, duration * 0.25).set_trans(Tween.TRANS_QUAD)
			t_tween.tween_property(tail, "rotation_degrees", tail.rotation_degrees - 6.0, duration * 0.35).set_trans(Tween.TRANS_QUAD)
			t_tween.parallel().tween_property(tail, "scale", base_t_scale, duration * 0.35).set_trans(Tween.TRANS_QUAD)
			t_tween.tween_property(tail, "rotation_degrees", 0.0, duration * 0.4).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	if sprite.has_meta("rig_orb"):
		var orb: Node2D = sprite.get_meta("rig_orb") as Node2D
		if orb and is_instance_valid(orb):
			var o_tween := orb.create_tween()
			var base_o_pos: Vector2 = orb.get_meta("base_pos", orb.position)
			o_tween.tween_property(orb, "position", base_o_pos + Vector2(10.0, -8.0), duration * 0.25).set_trans(Tween.TRANS_QUAD)
			o_tween.tween_property(orb, "position", base_o_pos, duration * 0.45).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

# A soft halo behind a sprite for a status that has no natural "shape" of its own — shield
# and vulnerable both read as an aura, just in different colours and animation.
func _status_halo(size: Vector2, color: Color, pulsing: bool) -> Panel:
	var halo := Panel.new()
	halo.custom_minimum_size = size
	halo.size = size
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := g._panel(Color(color.r, color.g, color.b, 0.16), int(size.y / 2.0), Color(color, 0.75))
	style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
	halo.add_theme_stylebox_override("panel", style)
	if pulsing:
		var pulse := halo.create_tween().set_loops()
		pulse.tween_property(halo, "modulate:a", 0.45, 0.6).set_trans(Tween.TRANS_SINE)
		pulse.tween_property(halo, "modulate:a", 1.0, 0.6).set_trans(Tween.TRANS_SINE)
	return halo

func _get_ember_texture() -> GradientTexture2D:
	if g._ember_texture != null: return g._ember_texture
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 0.85, 0.4, 0.95))
	gradient.set_color(1, Color(1, 0.3, 0.1, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 16
	tex.height = 16
	g._ember_texture = tex
	return tex

func _burn_embers(size: Vector2) -> CPUParticles2D:
	var embers := CPUParticles2D.new()
	embers.name = "BurnFx"
	embers.texture = _get_ember_texture()
	embers.position = size / 2.0
	embers.amount = 8
	embers.lifetime = 1.1
	embers.emitting = true
	embers.local_coords = true
	embers.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	embers.emission_rect_extents = Vector2(size.x * 0.35, size.y * 0.15)
	embers.direction = Vector2(0, -1)
	embers.spread = 20.0
	embers.gravity = Vector2(0, -18)
	embers.initial_velocity_min = 14.0
	embers.initial_velocity_max = 26.0
	embers.scale_amount_min = 0.5
	embers.scale_amount_max = 1.0
	return embers

# Reads the current status values straight off the enemy/player dict and attaches whichever
# visual effects apply — called once per rebuild, so no state to track between frames.
func _apply_status_fx(unit: Control, sprite: Node2D, sprite_center: Vector2, sprite_radius: float, state: Dictionary) -> void:
	var back_z: int = maxi(0, sprite.z_index - 1)
	var front_z: int = sprite.z_index + 1
	if int(state.get("shield", 0)) > 0:
		var halo := _status_halo(Vector2.ONE * sprite_radius * 2.3, Color("6fc7ff"), false)
		halo.position = sprite_center - Vector2.ONE * sprite_radius * 1.15
		halo.z_index = back_z
		unit.add_child(halo)
		unit.move_child(halo, 0)
		if ResourceLoader.exists("res://assets/vfx/spirit_barrier_ring.png"):
			var barrier := Sprite2D.new()
			barrier.name = "SpiritBarrierRing"
			barrier.texture = load("res://assets/vfx/spirit_barrier_ring.png")
			var b_diameter := sprite_radius * 2.6
			var b_scale := b_diameter / 512.0
			barrier.scale = Vector2(b_scale, b_scale)
			barrier.position = sprite_center
			barrier.z_index = front_z
			unit.add_child(barrier)
			var b_pulse := barrier.create_tween().set_loops()
			b_pulse.tween_property(barrier, "scale", Vector2(b_scale * 1.05, b_scale * 1.05), 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			b_pulse.parallel().tween_property(barrier, "modulate:a", 0.95, 1.4).set_trans(Tween.TRANS_SINE)
			b_pulse.tween_property(barrier, "scale", Vector2(b_scale * 0.96, b_scale * 0.96), 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			b_pulse.parallel().tween_property(barrier, "modulate:a", 0.70, 1.4).set_trans(Tween.TRANS_SINE)
			var b_rot := barrier.create_tween().set_loops()
			b_rot.tween_property(barrier, "rotation_degrees", 360.0, 20.0).as_relative()
	if int(state.get("vulnerable", 0)) > 0:
		var halo := _status_halo(Vector2.ONE * sprite_radius * 2.2, Color("ff6a5c"), true)
		halo.position = sprite_center - Vector2.ONE * sprite_radius * 1.1
		halo.z_index = back_z
		unit.add_child(halo)
		unit.move_child(halo, 0)
	if int(state.get("burn", 0)) > 0:
		var embers := _burn_embers(Vector2.ONE * sprite_radius * 2.0)
		embers.name = "BurnFx"
		embers.position = sprite_center
		embers.z_index = front_z
		unit.add_child(embers)
	if int(state.get("weak", 0)) > 0:
		sprite.modulate = Color(0.72, 0.72, 0.78, 1.0)
	if int(state.get("stun", 0)) > 0:
		var stars := DizzyStars.new()
		stars.name = "DizzyStars"
		stars.custom_minimum_size = Vector2.ONE * sprite_radius * 1.6
		stars.size = stars.custom_minimum_size
		stars.position = sprite_center - Vector2(stars.size.x / 2.0, sprite_radius * 1.9)
		stars.z_index = front_z
		unit.add_child(stars)

func _enemy_view(index: int, depth_t := 0.0) -> Control:
	var enemy: Dictionary = g.combat.state.enemies[index]
	var unit := Control.new()
	unit.name = "Enemy_%d" % index
	var living_count := 0
	for e in g.combat.state.enemies:
		if int(e.get("health", 0)) > 0:
			living_count += 1
	var enemy_count := maxi(1, living_count)
	var max_w_by_count := 180.0
	if enemy_count == 2:
		max_w_by_count = 140.0
	elif enemy_count >= 3:
		max_w_by_count = 112.0
	var u_width: float = minf(max_w_by_count, (366.0 - 10.0 * float(enemy_count - 1)) / float(enemy_count))
	unit.custom_minimum_size = Vector2(u_width, 235.0)
	unit.size = unit.custom_minimum_size
	unit.set_meta("enemy_index", index)
	unit.mouse_filter = Control.MOUSE_FILTER_PASS

	var center_x := u_width / 2.0

	# A ring around the whole unit reads as "selectable" far better than scaling the sprite.
	# It is shown whenever a card that needs an enemy is in hand-play, not only on hover.
	var glow := Panel.new()
	glow.name = "TargetGlow"
	glow.custom_minimum_size = Vector2(u_width - 4.0, 180.0)
	glow.size = glow.custom_minimum_size
	glow.position = Vector2(2.0, 16.0)
	glow.z_index = 0
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.add_theme_stylebox_override("panel", _target_ring(false))
	glow.visible = g.selected_card >= 0 and enemy.health > 0
	unit.add_child(glow)

	var execute_seal := PanelContainer.new()
	execute_seal.name = "LethalExecuteSeal"
	var seal_style := g._panel(Color("7f1d1d", 0.95), 14, Color("ef4444"))
	seal_style.border_width_left = 2; seal_style.border_width_right = 2
	seal_style.border_width_top = 2; seal_style.border_width_bottom = 2
	execute_seal.add_theme_stylebox_override("panel", seal_style)
	execute_seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var seal_lbl := g._label(g.t("ui.lethal_execute"), 14, Color("fef08a"), HORIZONTAL_ALIGNMENT_CENTER)
	seal_lbl.add_theme_color_override("font_outline_color", Color("450a0a"))
	seal_lbl.add_theme_constant_override("outline_size", 3)
	execute_seal.add_child(seal_lbl)
	execute_seal.position = Vector2(center_x - 16, 50)
	execute_seal.z_index = 4
	execute_seal.visible = false
	unit.add_child(execute_seal)

	var art_key := g._art_key_for_enemy(enemy)
	var sprite := Sprite2D.new()
	sprite.name = "MonsterSprite"
	sprite.texture = g._get_character_texture(art_key)
	# Depth reads through scale and tone, not through the hit box: the unit's own size/position
	# (used for taps and drag-targeting) stays exactly what _enemy_view always computed, only
	# the sprite drawn inside it shrinks and dims a touch for the "further back" slots.
	var sprite_side := clampf(u_width - 12.0, 80.0, 155.0) * lerpf(1.0, 0.84, depth_t)
	var spr_size := Vector2(sprite_side, sprite_side)
	var feet_y: float = 26.0 + spr_size.y * 0.84
	var tier: int = int(enemy.get("tier", 1))
	var element_key: String = str(enemy.get("element", ""))

	# Outer Ground Pedestal Elemental/Tier Aura (z=0, beneath contact shadow so shadow never washes out)
	var aura_col := Color("5eead4")
	if tier >= 4:
		aura_col = Color("f43f5e")
	elif tier == 3:
		aura_col = Color("facc15")
	elif element_key == "fire":
		aura_col = Color("ff8c42")
	elif element_key == "water":
		aura_col = Color("38bdf8")
	var ped_w: float = spr_size.x * 0.94
	var ped_h: float = clampf(spr_size.y * 0.24, 20.0, 34.0)
	var ped_aura := TextureRect.new()
	ped_aura.name = "EnemyPedestalAura"
	ped_aura.texture = g._get_radial_glow_texture(
		"enemy_ped_%s_%d" % [element_key, tier],
		Color(aura_col.r, aura_col.g, aura_col.b, 0.36 if tier >= 3 else 0.24),
		Color(aura_col.r, aura_col.g, aura_col.b, 0.14 if tier >= 3 else 0.08),
		Color(aura_col.r, aura_col.g, aura_col.b, 0.0),
		64
	)
	ped_aura.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	ped_aura.stretch_mode = TextureRect.STRETCH_SCALE
	ped_aura.size = Vector2(ped_w, ped_h)
	ped_aura.position = Vector2(center_x - ped_w * 0.5, feet_y - ped_h * 0.5)
	ped_aura.z_index = 0
	ped_aura.mouse_filter = Control.MOUSE_FILTER_IGNORE
	unit.add_child(ped_aura)

	# Crisp Grounded Contact Shadow directly beneath feet (z=1, above pedestal aura and below sprite z=2)
	var shadow_w: float = spr_size.x * 0.78
	var shadow_h: float = clampf(spr_size.y * 0.18, 16.0, 28.0)
	var contact_shadow := TextureRect.new()
	contact_shadow.name = "EnemyContactShadow"
	contact_shadow.texture = g._get_radial_glow_texture(
		"enemy_contact_shadow_crisp",
		Color(0.01, 0.03, 0.05, 0.82),
		Color(0.01, 0.03, 0.05, 0.42),
		Color(0.01, 0.03, 0.05, 0.0),
		64
	)
	contact_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	contact_shadow.stretch_mode = TextureRect.STRETCH_SCALE
	contact_shadow.size = Vector2(shadow_w, shadow_h)
	contact_shadow.position = Vector2(center_x - shadow_w * 0.5, feet_y - shadow_h * 0.5)
	contact_shadow.z_index = 1
	contact_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	unit.add_child(contact_shadow)

	var cell_w: float = float(sprite.texture.get_width()) if sprite.texture else 341.0
	var cell_h: float = float(sprite.texture.get_height()) if sprite.texture else 341.0
	var base_scale: float = minf(spr_size.x / cell_w, spr_size.y / cell_h)
	var tier_scale_mult := 1.0
	match tier:
		1: tier_scale_mult = 1.08 # Minion
		2: tier_scale_mult = 1.22 # Elite
		3: tier_scale_mult = 1.40 # Chapter Boss
		4: tier_scale_mult = 1.58 # Great World Boss
	var scale_factor: float = base_scale * tier_scale_mult
	sprite.scale = Vector2(scale_factor, scale_factor)
	# Animations restore scale from this meta. Without it they fell back to 1.0 and left the
	# enemy roughly three times its intended size after any action.
	sprite.set_meta("base_scale", scale_factor)
	sprite.position = Vector2(center_x, 26.0 + spr_size.y / 2.0)
	sprite.z_index = 2
	_install_enemy_volumetric_shader(sprite, enemy)

	# Tier visual hierarchy: Floating boss crests (vector GameIcon crowns, z=4)
	if tier == 3:
		var crown := g._vector_icon("crown", 18.0, Color("ffd700"), "BossCrownHalo")
		crown.position = Vector2(center_x - 9.0, 9.0)
		crown.z_index = 4
		unit.add_child(crown)
		var c_tween := crown.create_tween().set_loops()
		crown.tree_exited.connect(c_tween.kill)
		c_tween.tween_property(crown, "position:y", 5.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		c_tween.tween_property(crown, "position:y", 9.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	elif tier == 4:
		var crown := g._vector_icon("grand_crown", 22.0, Color("ffe066"), "BossCrownHalo")
		crown.position = Vector2(center_x - 11.0, 6.0)
		crown.z_index = 4
		unit.add_child(crown)
		var c_tween := crown.create_tween().set_loops()
		crown.tree_exited.connect(c_tween.kill)
		c_tween.tween_property(crown, "position:y", 2.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		c_tween.tween_property(crown, "position:y", 6.0, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

	unit.add_child(sprite)

	var weakened: bool = int(enemy.get("weak", 0)) > 0
	var idle := sprite.create_tween().set_loops()
	# Organic breathing: Y bobbing + thoracic squash & stretch with per-enemy phase shift
	var breath_dur: float = 1.1 + float(index) * 0.15
	if weakened:
		idle.tween_property(sprite, "position:y", sprite.position.y - 2.0, breath_dur * 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.parallel().tween_property(sprite, "scale", Vector2(scale_factor * 0.99, scale_factor * 1.015), breath_dur * 1.4).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.tween_property(sprite, "position:y", sprite.position.y + 1.0, breath_dur * 1.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.parallel().tween_property(sprite, "scale", Vector2(scale_factor * 1.01, scale_factor * 0.985), breath_dur * 1.5).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	else:
		idle.tween_property(sprite, "position:y", sprite.position.y - 4.0, breath_dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.parallel().tween_property(sprite, "scale", Vector2(scale_factor * 0.985, scale_factor * 1.025), breath_dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.tween_property(sprite, "position:y", sprite.position.y + 2.0, breath_dur + 0.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.parallel().tween_property(sprite, "scale", Vector2(scale_factor * 1.015, scale_factor * 0.98), breath_dur + 0.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_apply_status_fx(unit, sprite, sprite.position, spr_size.x / 2.0, enemy)

	# Intent banner: just the drawn icon (already distinct per intent kind — shield for
	# defend, crossed blades for attack, etc.) plus the number it promises. It used to also
	# spell the intent out in a caption line ("Attack"), which was redundant once the icon
	# actually reads on its own, and the extra line pushed the banner tall enough to crowd
	# whatever sits above the enemy row (the equipment/relic badges).
	var intent: Dictionary = enemy.get("intent", {})
	var intent_style := _intent_style(intent, enemy)
	var eff_intent_dmg: int = g.combat.effective_enemy_intent_damage(enemy) if g.combat != null else (int(intent.get("amount", 0)) if str(intent.get("kind", "")) in ["attack", "critical", "attack_defend"] else 0)
	var player_total_guard: int = int(g.combat.state.player.get("health", 0)) + int(g.combat.state.player.get("shield", 0)) if (g.combat and g.combat.state and g.combat.state.player) else 60
	var is_lethal: bool = eff_intent_dmg >= player_total_guard and eff_intent_dmg > 0
	var is_threat: bool = bool(intent_style.get("high_threat", false)) or is_lethal
	var intent_w: float = minf(u_width - 8.0, 88.0 if (is_lethal or "×2" in str(intent_style.get("amount_text", ""))) else 72.0)
	var intent_bg := Panel.new()
	intent_bg.name = "IntentBanner"
	intent_bg.z_index = 4
	intent_bg.custom_minimum_size = Vector2(intent_w, 22.0)
	intent_bg.size = intent_bg.custom_minimum_size
	# Depth-staggered (flanking) enemies have their whole unit shifted up by depth_t*26 for
	# the wedge formation; add that back here so every enemy's banner lands at the same
	# screen height regardless of which row it is in, instead of a back-row banner drifting
	# higher and overlapping the row above the whole enemy area.
	var base_intent_y: float = depth_t * 26.0 + 2.0
	intent_bg.position = Vector2(center_x - intent_w / 2.0, base_intent_y)
	intent_bg.mouse_filter = Control.MOUSE_FILTER_PASS
	intent_bg.gui_input.connect(func(event: InputEvent):
		if (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT) or (event is InputEventScreenTouch and event.pressed):
			_show_enemy_intent_popup(enemy)
	)
	# Floating oriental runic seal: sleek translucent spirit pill with glowing border & soft shadow

	_apply_threat_warning_ring(unit, enemy)

	var intent_box := StyleBoxFlat.new()
	intent_box.bg_color = intent_style.bg
	intent_box.border_color = Color("ff4d4d") if is_threat else intent_style.border
	intent_box.set_border_width_all(2 if is_threat else 1)
	intent_box.set_corner_radius_all(11)
	intent_box.shadow_color = Color(0.6, 0.05, 0.05, 0.6) if is_threat else Color(0, 0, 0, 0.45)
	intent_box.shadow_size = 4 if is_threat else 2
	intent_box.content_margin_left = 6; intent_box.content_margin_right = 6
	intent_bg.add_theme_stylebox_override("panel", intent_box)
	intent_bg.pivot_offset = intent_bg.custom_minimum_size / 2.0
	unit.add_child(intent_bg)

	var intent_row := HBoxContainer.new()
	intent_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	intent_row.alignment = BoxContainer.ALIGNMENT_CENTER
	intent_row.add_theme_constant_override("separation", 3)
	intent_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	intent_bg.add_child(intent_row)
	var icon := IntentIcon.new()
	icon.kind = str(intent.get("kind", "attack"))
	icon.icon_color = intent_style.text_color
	icon.custom_minimum_size = Vector2(16, 16)
	icon.size = icon.custom_minimum_size
	intent_row.add_child(icon)
	var intent_amt_lbl := g._label(intent_style.amount_text, 13, intent_style.text_color, HORIZONTAL_ALIGNMENT_CENTER)
	intent_amt_lbl.name = "IntentAmountLabel"
	intent_row.add_child(intent_amt_lbl)
	if is_lethal:
		var lethal_tag := g._label(g.t("ui.lethal_warning"), 10, Color("ff3333"), HORIZONTAL_ALIGNMENT_CENTER)
		lethal_tag.name = "LethalTag"
		intent_row.add_child(lethal_tag)

	var telegraph := intent_bg.create_tween().set_loops()
	telegraph.tween_property(intent_bg, "position:y", base_intent_y - 3.0, 0.8 if is_threat else 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	telegraph.parallel().tween_property(intent_bg, "modulate", Color(1.35, 1.15, 1.15) if is_threat else Color(1.22, 1.22, 1.22), 0.8 if is_threat else 1.0).set_trans(Tween.TRANS_SINE)
	if is_threat:
		telegraph.parallel().tween_property(intent_bg, "scale", Vector2(1.08, 1.08), 0.4).set_trans(Tween.TRANS_SINE)
	telegraph.tween_property(intent_bg, "position:y", base_intent_y + 1.0, 0.8 if is_threat else 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	telegraph.parallel().tween_property(intent_bg, "modulate", Color.WHITE, 0.8 if is_threat else 1.0).set_trans(Tween.TRANS_SINE)
	if is_threat:
		telegraph.parallel().tween_property(intent_bg, "scale", Vector2.ONE, 0.4).set_trans(Tween.TRANS_SINE)

	var element: String = enemy.get("element", "")
	if not element.is_empty():
		var el_lbl := g._label(g.t("element.%s" % element), 10, Color("8de7e0") if element == "water" else Color("ff9a6d"), HORIZONTAL_ALIGNMENT_CENTER)
		el_lbl.name = "EnemyElementLabel"
		el_lbl.position = Vector2(4, 4)
		el_lbl.z_index = 4
		unit.add_child(el_lbl)

	var name_prefix := ""
	var name_color: Color = g.TEXT
	if tier == 2:
		name_prefix = "◆ "
		name_color = Color("ffcc55")
	elif tier == 3:
		name_prefix = "★ "
		name_color = Color("ffd700")
	elif tier == 4:
		name_prefix = "✦ "
		name_color = Color("ff5577")
	var content_y: float = 26.0 + spr_size.y + 4.0
	var name_plate := PanelContainer.new()
	name_plate.name = "EnemyNameplate"
	name_plate.z_index = 4
	var np_style := g._panel(Color("09171d", 0.86), 6, Color("1f3b44", 0.65))
	np_style.content_margin_left = 6
	np_style.content_margin_right = 6
	np_style.content_margin_top = 1
	np_style.content_margin_bottom = 1
	name_plate.add_theme_stylebox_override("panel", np_style)
	name_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var enemy_display_name: String = name_prefix + g._enemy_name(enemy)
	var name_fs: int = 10
	if g.font_cjk:
		while name_fs > 10 and g.font_cjk.get_string_size(enemy_display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fs).x > u_width - 14.0:
			name_fs -= 1
	var name_lbl := g._label(enemy_display_name, name_fs, name_color, HORIZONTAL_ALIGNMENT_CENTER)
	name_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	name_lbl.add_theme_constant_override("outline_size", 2)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_plate.add_child(name_lbl)
	var np_min: Vector2 = name_plate.get_combined_minimum_size()
	var np_w: float = clampf(np_min.x, 56.0, u_width)
	name_plate.size = Vector2(np_w, maxf(np_min.y, 17.0))
	name_plate.position = Vector2((u_width - np_w) / 2.0, content_y)
	unit.add_child(name_plate)

	var hp_bar_w := u_width - 12.0
	var hp_bar := g._stat_bar(hp_bar_w, 20.0, int(enemy.health), int(enemy.max_health), Color("c93838"), "%d/%d" % [enemy.health, enemy.max_health], 11, 2)
	hp_bar.name = "HealthBar"
	hp_bar.position = Vector2(6.0, content_y + 18.0)
	hp_bar.z_index = 4
	unit.add_child(hp_bar)

	var next_y: float = content_y + 40.0
	if tier >= 2:
		var rage_cur: int = int(enemy.get("rage", 0))
		var is_enraged: bool = bool(enemy.get("is_enraged", false))
		var rage_color: Color = Color("ef4444") if is_enraged else Color("f97316")
		var rage_text: String = g.t("ui.boss_rage_max") if is_enraged else g.tf("ui.boss_rage_fmt", rage_cur)
		var rage_bar := g._stat_bar(hp_bar_w, 14.0, rage_cur, 100, rage_color, rage_text, 10)
		rage_bar.name = "BossRageBar"
		rage_bar.position = Vector2(6.0, next_y)
		rage_bar.z_index = 4
		unit.add_child(rage_bar)
		next_y += 14.0

	var badges := HFlowContainer.new()
	badges.name = "EnemyBadges"
	badges.position = Vector2(0.0, next_y)
	badges.z_index = 4
	badges.custom_minimum_size = Vector2(u_width, 18.0)
	badges.size = badges.custom_minimum_size
	badges.alignment = FlowContainer.ALIGNMENT_CENTER
	badges.add_theme_constant_override("h_separation", 3)
	badges.add_theme_constant_override("v_separation", 2)
	badges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	unit.add_child(badges)
	if int(enemy.shield) > 0: badges.add_child(g._status_chip("⬢", int(enemy.shield), Color("9fd8ff"), 16.0, 30.0))
	if int(enemy.burn) > 0: badges.add_child(g._status_chip("▲", int(enemy.burn), Color("ff9868"), 16.0, 30.0))
	if int(enemy.get("poison", 0)) > 0: badges.add_child(g._status_chip("◆", int(enemy.poison), Color("a75bd6"), 16.0, 30.0))
	if int(enemy.stun) > 0: badges.add_child(g._status_chip("✸", int(enemy.stun), Color("ffe08a"), 16.0, 30.0))
	if int(enemy.get("vulnerable", 0)) > 0: badges.add_child(g._status_chip("▼", int(enemy.vulnerable), Color("ff6b6b"), 16.0, 30.0))
	if int(enemy.get("weak", 0)) > 0: badges.add_child(g._status_chip("●", int(enemy.weak), Color("b8c4c8"), 16.0, 30.0))

	unit.custom_minimum_size = Vector2(u_width, next_y + 36.0)
	unit.size = unit.custom_minimum_size
	glow.custom_minimum_size = Vector2(u_width - 4.0, next_y + 32.0 - 16.0)
	glow.size = glow.custom_minimum_size

	return unit

func _build_player_stage() -> Control:
	var stage := Control.new()
	stage.custom_minimum_size = Vector2(366.0, 142.0)
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var player_x := 98.0

	# Mirror of the enemy ring, lit when a card that acts on you is in play. (z=0)
	var glow := Panel.new()
	glow.name = "PlayerTargetGlow"
	glow.custom_minimum_size = Vector2(170.0, 138.0)
	glow.size = glow.custom_minimum_size
	glow.position = Vector2(player_x - 85.0, 2.0)
	glow.z_index = 0
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.add_theme_stylebox_override("panel", _target_ring(false))
	glow.visible = false
	stage.add_child(glow)

	# Grounded Contact Shadow for all 4 heroes (z=0)
	var contact_shadow := TextureRect.new()
	contact_shadow.name = "PlayerContactShadow"
	contact_shadow.texture = g._get_radial_glow_texture(
		"unit_contact_shadow",
		Color(0.01, 0.03, 0.05, 0.72),
		Color(0.01, 0.03, 0.05, 0.34),
		Color(0.01, 0.03, 0.05, 0.0),
		64
	)
	contact_shadow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	contact_shadow.stretch_mode = TextureRect.STRETCH_SCALE
	contact_shadow.size = Vector2(96.0, 26.0)
	contact_shadow.position = Vector2(player_x - 48.0, 102.0 - 13.0)
	contact_shadow.z_index = 0
	contact_shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(contact_shadow)

	# Cultivation Realm Formation Aura (Phase 2, z=1)
	var r_tier: int = clampi(int(g.profile.get("unlocked", 0)) / 50, 0, 5)
	if int(g.profile.get("samsara_count", 0)) > 0:
		r_tier = mini(5, r_tier + int(g.profile.get("samsara_count", 0)))
	var realm_aura: Control = RealmAuraScript.new()
	realm_aura.name = "PlayerRealmAura"
	realm_aura.set("realm_tier", r_tier)
	realm_aura.position = Vector2(player_x - 60.0, 84.0)
	realm_aura.z_index = 1
	stage.add_child(realm_aura)

	# Familiar Companion Battlefield Presence & Awakening Skill (z=5)
	var fam_btn := Button.new()
	fam_btn.name = "FamiliarCompanion"
	var fam_qi: int = int(g.combat.state.get("familiar_qi", 0)) if (g.combat and g.combat.state) else 0
	var can_fam_ult: bool = (fam_qi >= 100)
	fam_btn.text = ""
	fam_btn.tooltip_text = g.t("ui.familiar_ultimate_ready") if can_fam_ult else g.tf("ui.familiar_ult_charge_tooltip", fam_qi)
	fam_btn.custom_minimum_size = Vector2(44.0, 44.0)
	fam_btn.size = fam_btn.custom_minimum_size
	fam_btn.position = Vector2(156.0, 56.0)
	fam_btn.z_index = 5
	var fam_style := g._panel(Color("1e3a40") if can_fam_ult else Color("141e24"), 22, Color("5ffbe2") if can_fam_ult else Color("2a4450"))
	fam_btn.add_theme_stylebox_override("normal", fam_style)
	fam_btn.add_theme_stylebox_override("hover", fam_style)
	fam_btn.add_theme_stylebox_override("pressed", fam_style)
	var fam_icon := TextureRect.new()
	fam_icon.name = "FamiliarIcon"
	fam_icon.texture = load("res://assets/icons/relic_foxCharm.png")
	fam_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fam_icon.offset_left = 7.0; fam_icon.offset_top = 3.0
	fam_icon.offset_right = -7.0; fam_icon.offset_bottom = -16.0
	fam_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fam_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	fam_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fam_btn.add_child(fam_icon)
	var fam_pill := Panel.new()
	fam_pill.name = "FamiliarChargePill"
	fam_pill.position = Vector2(4.0, 27.0)
	fam_pill.custom_minimum_size = Vector2(36.0, 15.0)
	fam_pill.size = fam_pill.custom_minimum_size
	fam_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pill_style := g._panel(Color("091418", 0.92), 7, Color("5ffbe2", 0.55))
	fam_pill.add_theme_stylebox_override("panel", pill_style)
	fam_pill.visible = not can_fam_ult
	fam_btn.add_child(fam_pill)
	var fam_charge := g._label("%d%%" % mini(100, fam_qi), 10, Color("fff8eb"), HORIZONTAL_ALIGNMENT_CENTER)
	fam_charge.name = "FamiliarChargeLabel"
	fam_charge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fam_charge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	fam_charge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	fam_charge.add_theme_constant_override("outline_size", 1)
	fam_charge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fam_charge.visible = not can_fam_ult
	fam_pill.add_child(fam_charge)
	if can_fam_ult:
		var fam_ready := g._label("✦", 11, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
		fam_ready.name = "FamiliarReadyBadge"
		fam_ready.position = Vector2(26.0, -2.0)
		fam_ready.size = Vector2(18.0, 16.0)
		fam_ready.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		fam_ready.add_theme_constant_override("outline_size", 2)
		fam_ready.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fam_btn.add_child(fam_ready)
	fam_btn.pressed.connect(func():
		if g.resolving or g.combat == null or g.combat.state.phase != "player":
			return
		if can_fam_ult:
			var res: Dictionary = g.combat.activate_familiar_ultimate()
			if res.get("ok", false):
				g.play_sfx("ultimate", 0.03, 1.0)
				g._toast(g.t("ui.familiar_ultimate_ready"), g.GOLD)
				g._haptic("heavy")
				g.show_battle()
		else:
			g._toast(g.tf("ui.familiar_ult_charge_tooltip", fam_qi), g.JADE)
			g.play_sfx("button", 0.05, -7.0)
			g._haptic("tap")
	)
	stage.add_child(fam_btn)

	# Battle Consumable Pouch (战局丹药灵囊 - Balatro & 月圆之夜对标)
	var pills_inv: Dictionary = g.profile.get("alchemy_pills", {})
	var available_pill_types: Array = []
	var total_pills: int = 0
	for pk in SpiritContent.ALCHEMY_RECIPES:
		var pk_cnt: int = int(pills_inv.get(pk, 0))
		if pk_cnt > 0:
			available_pill_types.append(pk)
			total_pills += pk_cnt

	var pouch_holder := VBoxContainer.new()
	pouch_holder.name = "CombatPouchHolder"
	pouch_holder.add_theme_constant_override("separation", 6)
	pouch_holder.position = Vector2(0.0, 10.0)
	pouch_holder.z_index = 5
	stage.add_child(pouch_holder)

	var pill_used: bool = bool(g.combat.state.get("pill_used_this_combat", false)) if g.combat else false
	var pills_allowed: bool = _pills_allowed_in_current_battle()
	var pill_locked: bool = pill_used or not pills_allowed
	# Slot 1: Primary Pill or Quick Open
	var pill_btn := Button.new()
	pill_btn.name = "CombatPillBtn"
	pill_btn.text = ""
	pill_btn.tooltip_text = g.t("ui.pill_quick_use") if pills_allowed else g.t("ui.pill_disabled_practice")
	pill_btn.custom_minimum_size = Vector2(44.0, 44.0)
	pill_btn.size = pill_btn.custom_minimum_size
	var p_style := g._panel(Color("1e3a2f") if not pill_locked else Color("141a18"), 22, Color("34d399") if not pill_locked else Color("243e34"))
	pill_btn.add_theme_stylebox_override("normal", p_style)
	pill_btn.add_theme_stylebox_override("hover", p_style)
	pill_btn.add_theme_stylebox_override("pressed", p_style)
	pill_btn.add_theme_stylebox_override("disabled", p_style)
	pill_btn.disabled = pill_locked or available_pill_types.is_empty()
	pill_btn.pressed.connect(func():
		g.play_sfx("button", 0.05, -7.0)
		_show_combat_pill_modal()
	)
	var pill_icon := TextureRect.new()
	pill_icon.name = "PillPouchIcon"
	pill_icon.texture = load("res://assets/icons/pouch.png")
	pill_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pill_icon.offset_left = 6.0; pill_icon.offset_top = 6.0
	pill_icon.offset_right = -6.0; pill_icon.offset_bottom = -6.0
	pill_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pill_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pill_icon.modulate = Color(0.5, 0.5, 0.5, 0.55) if pill_locked else Color.WHITE
	pill_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill_btn.add_child(pill_icon)
	if pill_used:
		var used_lbl := g._label("✕", 14, Color("fca5a5"), HORIZONTAL_ALIGNMENT_CENTER)
		used_lbl.name = "PillUsedOverlay"
		used_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		used_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		used_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		used_lbl.add_theme_constant_override("outline_size", 2)
		used_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pill_btn.add_child(used_lbl)
	if total_pills > 0:
		var badge_bg := PanelContainer.new()
		badge_bg.name = "PillCountBadgeBg"
		badge_bg.custom_minimum_size = Vector2(20.0, 18.0)
		badge_bg.size = badge_bg.custom_minimum_size
		badge_bg.position = Vector2(24.0, 26.0)
		badge_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var badge_style := g._panel(Color(0.04, 0.09, 0.11, 0.94), 9, Color("5eead4"))
		badge_style.border_width_left = 1
		badge_style.border_width_right = 1
		badge_style.border_width_top = 1
		badge_style.border_width_bottom = 1
		badge_style.content_margin_left = 2
		badge_style.content_margin_right = 2
		badge_style.content_margin_top = 0
		badge_style.content_margin_bottom = 0
		badge_bg.add_theme_stylebox_override("panel", badge_style)
		var cnt_badge := g._label(str(total_pills), 10, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		cnt_badge.name = "PillCountBadge"
		cnt_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cnt_badge.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		cnt_badge.add_theme_constant_override("outline_size", 2)
		cnt_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_bg.add_child(cnt_badge)
		pill_btn.add_child(badge_bg)
	pouch_holder.add_child(pill_btn)

	# Slot 2: Pouch Talisman / Quick Recovery Slot (快捷服用首选丹药，附确认弹窗)
	if not available_pill_types.is_empty():
		var quick_pk: String = str(available_pill_types[0])
		var quick_cnt: int = int(pills_inv.get(quick_pk, 0))
		var quick_recipe: Dictionary = SpiritContent.ALCHEMY_RECIPES.get(quick_pk, {})
		var quick_btn := Button.new()
		quick_btn.name = "CombatQuickPouchBtn"
		quick_btn.text = ""
		quick_btn.set_meta("locked", pill_locked)
		var quick_name: String = str(quick_recipe.get("name_en" if g.lang == "en" else "name_zh", quick_pk))
		quick_btn.tooltip_text = g.tf("ui.pill_quick_tooltip_fmt", [quick_name, quick_cnt]) if pills_allowed else g.t("ui.pill_disabled_practice")
		quick_btn.custom_minimum_size = Vector2(44.0, 44.0)
		quick_btn.size = quick_btn.custom_minimum_size
		if g.font_cjk: quick_btn.add_theme_font_override("font", g.font_cjk)
		quick_btn.add_theme_font_size_override("font_size", 10)
		quick_btn.add_theme_color_override("font_color", g.TEXT)
		var q_style := g._panel(Color("132d2a"), 22, Color("5eead4") if not pill_locked else Color("1e3b37"))
		q_style.content_margin_left = 2; q_style.content_margin_right = 2
		quick_btn.add_theme_stylebox_override("normal", q_style)
		quick_btn.add_theme_stylebox_override("hover", q_style)
		quick_btn.add_theme_stylebox_override("pressed", q_style)
		quick_btn.add_theme_stylebox_override("disabled", q_style)
		quick_btn.disabled = pill_locked
		var q_center := CenterContainer.new()
		q_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		q_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if not pill_locked:
			var q_box := VBoxContainer.new()
			q_box.alignment = BoxContainer.ALIGNMENT_CENTER
			q_box.add_theme_constant_override("separation", 0)
			q_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var q_icon := g._vector_icon("elixir", 16.0, Color("5eead4"), "QuickPouchIcon")
			q_box.add_child(q_icon)
			var q_lbl := g._label("x%d" % quick_cnt, 10, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
			q_lbl.name = "QuickPouchCountLabel"
			q_lbl.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			q_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			q_box.add_child(q_lbl)
			q_center.add_child(q_box)
		else:
			q_center.add_child(g._lock_icon(15.0, Color("8aa2a6")))
		quick_btn.add_child(q_center)
		quick_btn.pressed.connect(func():
			if _pills_allowed_in_current_battle() and not pill_used and not g.resolving and g.combat != null and g.combat.state.phase == "player":
				g.play_sfx("button", 0.05, -7.0)
				_show_combat_quick_pill_confirm_modal(quick_pk)
		)
		pouch_holder.add_child(quick_btn)

	# Hero Qi-Gauge Awakening Aura (Phase 16, z=1)
	if g.combat and g.combat.can_cast_ultimate():
		var ult_aura := Panel.new()
		ult_aura.name = "PlayerAwakeningAura"
		ult_aura.custom_minimum_size = Vector2(110.0, 110.0)
		ult_aura.size = ult_aura.custom_minimum_size
		ult_aura.pivot_offset = ult_aura.size * 0.5
		ult_aura.position = Vector2(player_x - 55.0, 16.0)
		ult_aura.z_index = 1
		ult_aura.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var aura_style := g._panel(Color(1.0, 0.85, 0.2, 0.15), 55, Color(1.0, 0.9, 0.35, 0.85))
		aura_style.border_width_left = 3; aura_style.border_width_right = 3
		aura_style.border_width_top = 3; aura_style.border_width_bottom = 3
		ult_aura.add_theme_stylebox_override("panel", aura_style)
		stage.add_child(ult_aura)
		var atw := ult_aura.create_tween().set_loops()
		atw.tween_property(ult_aura, "scale", Vector2(1.12, 1.12), 0.7).set_trans(Tween.TRANS_SINE)
		atw.parallel().tween_property(ult_aura, "modulate:a", 0.45, 0.7).set_trans(Tween.TRANS_SINE)
		atw.tween_property(ult_aura, "scale", Vector2(0.96, 0.96), 0.7).set_trans(Tween.TRANS_SINE)
		atw.parallel().tween_property(ult_aura, "modulate:a", 0.95, 0.7).set_trans(Tween.TRANS_SINE)

	var hero: Dictionary = g.content.hero_class(str(g.profile.hero_class))
	var hero_sprite_key: String = str(hero.get("sprite", "fox"))
	var rig_body_path := "res://assets/characters/fox_rig/fox_body.png"
	var use_fox_rig: bool = (hero_sprite_key == "fox" or hero_sprite_key == "hero_fox_spirit") and ResourceLoader.exists(rig_body_path)

	# Ground Aura (breathing jade/elemental formation under feet for ALL 4 heroes, z=1)
	var ground_aura_path := "res://assets/characters/fox_rig/ground_aura.png"
	if ResourceLoader.exists(ground_aura_path):
		var aura := Sprite2D.new()
		aura.name = "PlayerGroundAura"
		aura.texture = load(ground_aura_path)
		aura.position = Vector2(player_x, 102.0)
		var aura_base_scale := Vector2(0.25, 0.16)
		aura.scale = aura_base_scale
		aura.z_index = 1
		var hero_cls_id: String = str(g.profile.get("hero_class", "fox_spirit"))
		if hero_cls_id == "stone_sentinel":
			aura.modulate = Color("f5d08a")
		elif hero_cls_id == "shadow_stalker":
			aura.modulate = Color("a78bfa")
		elif hero_cls_id == "miasma_witch":
			aura.modulate = Color("6ee7b7")
		stage.add_child(aura)
		var aura_tween := aura.create_tween().set_loops()
		aura_tween.tween_property(aura, "scale", aura_base_scale * 1.08, 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		aura_tween.parallel().tween_property(aura, "modulate:a", 0.9, 1.2).set_trans(Tween.TRANS_SINE)
		aura_tween.tween_property(aura, "scale", aura_base_scale * 0.94, 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		aura_tween.parallel().tween_property(aura, "modulate:a", 0.55, 1.2).set_trans(Tween.TRANS_SINE)

	var sprite := Sprite2D.new()
	sprite.name = "PlayerSprite"
	sprite.z_index = 3
	var spr_size := Vector2(108.0, 108.0)
	var skin_tint: Color = g._active_hero_skin_tint()

	if use_fox_rig:
		# 2. Majestic Spirit Fox Tails (Behind body, in front of ground aura, z=2)
		var tail := Sprite2D.new()
		tail.name = "PlayerTail"
		tail.texture = load("res://assets/characters/fox_rig/fox_tail.png")
		# Target on-screen size (~102px) computed from the texture's own current width
		var tail_scale_val: float = 102.0 / float(tail.texture.get_width())
		var tail_scale := Vector2(tail_scale_val, tail_scale_val)
		tail.scale = tail_scale
		tail.position = Vector2(player_x, 44.0)
		tail.z_index = 2
		tail.modulate = skin_tint
		tail.set_meta("base_scale", tail_scale)
		stage.add_child(tail)
		sprite.set_meta("rig_tail", tail)

		# Spring-Damper physical secondary motion controller for tail
		var tail_spring: Node = SpringSecondaryMotionScript.new()
		tail_spring.name = "TailSpringMotion"
		tail_spring.stiffness = 95.0
		tail_spring.damping = 8.5
		tail_spring.rot_stiffness = 65.0
		tail_spring.rot_damping = 7.0
		stage.add_child(tail_spring)
		tail_spring.init_from_target(tail)
		tail.set_meta("spring_motion", tail_spring)
		sprite.set_meta("tail_spring", tail_spring)

		# Gentle organic sway driving spring target offset
		var tail_sway := stage.create_tween().set_loops()
		tail_sway.tween_method(func(rot: float): if is_instance_valid(tail_spring): tail_spring.target_rot_offset = rot, -4.5, 4.5, 1.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tail_sway.tween_method(func(rot: float): if is_instance_valid(tail_spring): tail_spring.target_rot_offset = rot, 4.5, -4.5, 1.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

		# 3. Main Body Sprite (z=3)
		sprite.texture = load(rig_body_path)
		# Target on-screen size (~102px) from the texture's own current width
		var scale_factor: float = 102.0 / float(sprite.texture.get_width())
		sprite.scale = Vector2(scale_factor, scale_factor)
		sprite.set_meta("base_scale", scale_factor)
		sprite.position = Vector2(player_x, 52.0)
		sprite.set_meta("base_pos_y", 52.0)
		sprite.modulate = skin_tint
		_install_hero_volumetric_shader(sprite, hero_sprite_key)
		stage.add_child(sprite)

		# Primary breathing cycle (vertical bobbing + thoracic squash & stretch)
		var body_tween := sprite.create_tween().set_loops()
		body_tween.tween_property(sprite, "position:y", 48.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		body_tween.parallel().tween_property(sprite, "scale", Vector2(scale_factor * 0.985, scale_factor * 1.025), 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		body_tween.tween_property(sprite, "position:y", 54.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		body_tween.parallel().tween_property(sprite, "scale", Vector2(scale_factor * 1.015, scale_factor * 0.98), 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

		# 4. Floating Foxfire Spirit Flame Orb (38px diameter, cleanly above FamiliarCompanion, z=4)
		var orb := Sprite2D.new()
		orb.name = "PlayerSpiritOrb"
		orb.texture = load("res://assets/characters/fox_rig/fox_orb.png")
		var orb_scale_val: float = 38.0 / float(orb.texture.get_width())
		var orb_scale := Vector2(orb_scale_val, orb_scale_val)
		orb.scale = orb_scale
		var base_orb_pos := Vector2(player_x + 28.0, 16.0)
		orb.position = base_orb_pos
		orb.z_index = 4
		orb.set_meta("base_pos", base_orb_pos)
		stage.add_child(orb)
		sprite.set_meta("rig_orb", orb)

		var orb_x := orb.create_tween().set_loops()
		orb_x.tween_property(orb, "position:x", base_orb_pos.x + 4.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		orb_x.tween_property(orb, "position:x", base_orb_pos.x - 4.0, 1.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

		var orb_y := orb.create_tween().set_loops()
		orb_y.tween_property(orb, "position:y", base_orb_pos.y - 4.0, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		orb_y.tween_property(orb, "position:y", base_orb_pos.y + 4.0, 1.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

		var orb_rot := orb.create_tween().set_loops()
		orb_rot.tween_property(orb, "rotation_degrees", 360.0, 7.0).as_relative()

		var orb_glow := orb.create_tween().set_loops()
		orb_glow.tween_property(orb, "modulate:a", 1.0, 0.85).set_trans(Tween.TRANS_SINE)
		orb_glow.tween_property(orb, "modulate:a", 0.72, 0.85).set_trans(Tween.TRANS_SINE)

		var light_ctrl := HeroShaderLightingController.new()
		light_ctrl.name = "HeroShaderLightingController"
		light_ctrl.sprite = sprite
		light_ctrl.orb = orb
		stage.add_child(light_ctrl)
	else:
		sprite.texture = g._get_character_texture(hero_sprite_key)
		var tex_w: float = float(sprite.texture.get_width()) if sprite.texture else 341.33
		var tex_h: float = float(sprite.texture.get_height()) if sprite.texture else 341.33
		var scale_factor: float = minf(spr_size.x / tex_w, spr_size.y / tex_h) * 1.08
		sprite.scale = Vector2(scale_factor, scale_factor)
		sprite.set_meta("base_scale", scale_factor)
		sprite.position = Vector2(player_x, 52.0)
		sprite.set_meta("base_pos_y", 52.0)
		sprite.modulate = skin_tint
		_install_hero_volumetric_shader(sprite, hero_sprite_key)
		stage.add_child(sprite)

		var idle := sprite.create_tween().set_loops()
		idle.tween_property(sprite, "position:y", sprite.position.y - 4.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.parallel().tween_property(sprite, "scale", Vector2(scale_factor * 0.985, scale_factor * 1.025), 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.tween_property(sprite, "position:y", sprite.position.y + 2.0, 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		idle.parallel().tween_property(sprite, "scale", Vector2(scale_factor * 1.015, scale_factor * 0.98), 1.1).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

		var light_ctrl := HeroShaderLightingController.new()
		light_ctrl.name = "HeroShaderLightingController"
		light_ctrl.sprite = sprite
		stage.add_child(light_ctrl)

	_apply_status_fx(stage, sprite, sprite.position, spr_size.x / 2.0, g.combat.state.player)

	var max_hp: int = int(g.combat.state.player.get("max_health", 60))
	var hp_bar_w := 162.0
	var hp_bar := g._stat_bar(hp_bar_w, 21.0, int(g.combat.state.player.health), max_hp, Color("1e7e57"), "%s ♥ %d/%d" % [g.content.hero_name(hero, g.lang), g.combat.state.player.health, max_hp], 11, 2)
	hp_bar.name = "PlayerHealthBar"
	hp_bar.position = Vector2(14.0, 107.0)
	hp_bar.z_index = 5
	stage.add_child(hp_bar)

	var incoming: int = g.combat.total_incoming_damage()
	var effective_hp: int = int(g.combat.state.player.health) + int(g.combat.state.player.shield)
	if incoming >= effective_hp and incoming > 0:
		var danger_badge := Panel.new()
		danger_badge.name = "DangerWarningBadge"
		danger_badge.custom_minimum_size = Vector2(104.0, 20.0)
		danger_badge.size = danger_badge.custom_minimum_size
		danger_badge.position = Vector2(32.0, 82.0)
		danger_badge.z_index = 5
		danger_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var d_style := g._panel(Color(0.85, 0.15, 0.15, 0.95), 9, Color("ffc2c2"))
		d_style.border_width_left = 1; d_style.border_width_right = 1
		d_style.border_width_top = 1; d_style.border_width_bottom = 1
		danger_badge.add_theme_stylebox_override("panel", d_style)
		var d_row := HBoxContainer.new()
		d_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		d_row.alignment = BoxContainer.ALIGNMENT_CENTER
		d_row.add_theme_constant_override("separation", 3)
		d_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		d_row.add_child(g._vector_icon("warning", 11.0, Color("fef08a"), "DangerWarnIcon"))
		var d_label := g._label("%s: %d" % [g.t("ui.danger"), incoming], 10, Color("ffffff"), HORIZONTAL_ALIGNMENT_CENTER)
		d_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		d_row.add_child(d_label)
		danger_badge.add_child(d_row)
		stage.add_child(danger_badge)
		var d_tw := danger_badge.create_tween().set_loops()
		d_tw.tween_property(danger_badge, "modulate:a", 0.55, 0.4).set_trans(Tween.TRANS_SINE)
		d_tw.tween_property(danger_badge, "modulate:a", 1.0, 0.4).set_trans(Tween.TRANS_SINE)

	# Player side panel for Equipment, Relics & Combat Statuses (arranged vertically in at most 4 columns, z=5)
	var side_panel := HBoxContainer.new()
	side_panel.name = "PlayerSidePanel"
	side_panel.position = Vector2(204.0, 10.0)
	side_panel.z_index = 5
	side_panel.custom_minimum_size = Vector2(160.0, 122.0)
	side_panel.size = side_panel.custom_minimum_size
	side_panel.add_theme_constant_override("separation", 4)
	side_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(side_panel)

	var all_items: Array = []
	if int(g.combat.state.player.shield) > 0:
		var has_retain: bool = bool(g.combat.state.get("bastion_form_active", false)) or (g.combat.state.player and bool(g.combat.state.player.get("bastion_form_active", false)))
		var shield_color: Color = Color("72f0c0") if has_retain else Color("9fd8ff")
		var shield_chip := g._status_chip("⬢", int(g.combat.state.player.shield), shield_color, 20.0)
		_update_player_shield_retain_indicator(shield_chip)
		all_items.append(shield_chip)
	if int(g.combat.state.player.focus) > 0:
		all_items.append(g._status_chip("◉", int(g.combat.state.player.focus), Color("ffe08a"), 20.0))
	if int(g.combat.state.player.get("strength", 0)) > 0:
		all_items.append(g._status_chip("★", int(g.combat.state.player.strength), Color("ffd700"), 20.0))
	if int(g.combat.state.player.burn) > 0:
		all_items.append(g._status_chip("▲", int(g.combat.state.player.burn), Color("ff9868"), 20.0))
	if int(g.combat.state.player.get("poison", 0)) > 0:
		all_items.append(g._status_chip("◆", int(g.combat.state.player.poison), Color("a75bd6"), 20.0))
	if int(g.combat.state.player.get("vulnerable", 0)) > 0:
		all_items.append(g._status_chip("▼", int(g.combat.state.player.vulnerable), Color("ff6b6b"), 20.0))
	if int(g.combat.state.player.get("weak", 0)) > 0:
		all_items.append(g._status_chip("●", int(g.combat.state.player.weak), Color("b8c4c8"), 20.0))

	# 2. Stage Modifier, Equipment & Relic Badges (non-interactive; single 176x122 inspector button overlays panel)
	if not str(g.active_modifier.get("name", "")).is_empty():
		var mod_badge := g._icon_badge("✥", Color("ffe2b0"), 26, 13)
		mod_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		all_items.append(mod_badge)

	for id in g.combat.state.equipment:
		var item := g.content.equipment(id)
		if item.is_empty(): continue
		var e_badge := g._equip_icon_badge(item, g.GOLD, 26)
		e_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		all_items.append(e_badge)

	for id in g.combat.state.get("relics", g.profile.relics):
		var relic := g.content.relic(id)
		if relic.is_empty(): continue
		var r_color := Color(relic.color)
		var r_badge := g._relic_icon_badge(relic, r_color, 26)
		r_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		all_items.append(r_badge)

	for res_id in g.combat.state.get("relic_resonances", []):
		var res := g.content.relic_resonance(str(res_id))
		if res.is_empty(): continue
		var res_color := Color(res.color)
		var res_badge := g._relic_resonance_badge(res, res_color, 26)
		res_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		all_items.append(res_badge)

	# Lay out items vertically in columns of up to 4 columns max
	var items_per_col: int = maxi(4, int(ceil(float(all_items.size()) / 4.0)))
	var cur_col: VBoxContainer = null
	var col_widths: Array[float] = []
	for idx in all_items.size():
		if idx % items_per_col == 0:
			cur_col = VBoxContainer.new()
			cur_col.alignment = BoxContainer.ALIGNMENT_BEGIN
			cur_col.add_theme_constant_override("separation", 4)
			cur_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
			side_panel.add_child(cur_col)
			col_widths.append(0.0)
		var item_ctrl: Control = all_items[idx] as Control
		cur_col.add_child(item_ctrl)
		if item_ctrl != null and not col_widths.is_empty():
			var item_w: float = maxf(item_ctrl.custom_minimum_size.x, item_ctrl.size.x)
			if item_w <= 0.0:
				item_w = 26.0
			var last_col_idx: int = col_widths.size() - 1
			col_widths[last_col_idx] = maxf(col_widths[last_col_idx], item_w)

	var has_inspectable_effects: bool = not all_items.is_empty() or not str(g.combat.state.get("weather_affix", "")).is_empty()
	if not has_inspectable_effects:
		for enemy_d: Dictionary in g.combat.state.enemies:
			if int(enemy_d.get("health", 0)) > 0 and (
				int(enemy_d.get("shield", 0)) > 0 or int(enemy_d.get("burn", 0)) > 0
				or int(enemy_d.get("poison", 0)) > 0 or int(enemy_d.get("stun", 0)) > 0
				or int(enemy_d.get("vulnerable", 0)) > 0 or int(enemy_d.get("weak", 0)) > 0
			):
				has_inspectable_effects = true
				break

	var inspect_btn := Button.new()
	inspect_btn.name = "CombatEffectsInspectBtn"
	inspect_btn.flat = true
	inspect_btn.focus_mode = Control.FOCUS_NONE
	inspect_btn.position = Vector2(204.0, 10.0)
	inspect_btn.z_index = 5
	inspect_btn.custom_minimum_size = Vector2(160.0, 122.0)
	inspect_btn.size = Vector2(160.0, 122.0)
	var empty_inspect_sb := StyleBoxEmpty.new()
	inspect_btn.add_theme_stylebox_override("normal", empty_inspect_sb)
	inspect_btn.add_theme_stylebox_override("hover", empty_inspect_sb)
	inspect_btn.add_theme_stylebox_override("pressed", empty_inspect_sb)
	inspect_btn.add_theme_stylebox_override("focus", empty_inspect_sb)
	inspect_btn.pressed.connect(func():
		if not has_inspectable_effects:
			return
		g.play_sfx("button", 0.05, -7.0)
		_show_combat_effects_modal()
	)
	if not has_inspectable_effects:
		inspect_btn.visible = false
		inspect_btn.disabled = true
		inspect_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	else:
		var occupied_w: float = 0.0
		for col_idx in col_widths.size():
			if col_idx > 0:
				occupied_w += 4.0
			occupied_w += col_widths[col_idx]
		var badge_x: float = 0.0 if col_widths.is_empty() else clampf(occupied_w + 4.0, 0.0, 138.0)
		var hint_badge := PanelContainer.new()
		hint_badge.name = "CombatEffectsHintBadge"
		hint_badge.position = Vector2(badge_x, 0.0)
		hint_badge.custom_minimum_size = Vector2(20.0, 20.0)
		hint_badge.size = Vector2(20.0, 20.0)
		var hint_sb := g._panel(Color("0c1a1f", 0.90), 10, Color("67e8f9", 0.80))
		hint_sb.set_border_width_all(1)
		hint_sb.content_margin_left = 2
		hint_sb.content_margin_right = 2
		hint_sb.content_margin_top = 0
		hint_sb.content_margin_bottom = 0
		hint_badge.add_theme_stylebox_override("panel", hint_sb)
		hint_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var hint_lbl := g._label("ⓘ", 11, Color("e0f7fa"), HORIZONTAL_ALIGNMENT_CENTER)
		hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hint_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hint_badge.add_child(hint_lbl)
		inspect_btn.add_child(hint_badge)
	stage.add_child(inspect_btn)

	return stage

func _pile_chip(count: int, caption: String, number_color: Color, on_tap: Callable = Callable(), chip_size := Vector2(44.0, 46.0)) -> Panel:
	var chip := Panel.new()
	chip.custom_minimum_size = chip_size
	chip.size = chip.custom_minimum_size
	chip.mouse_filter = Control.MOUSE_FILTER_PASS if on_tap.is_valid() else Control.MOUSE_FILTER_IGNORE
	var chip_style := g._panel(Color("0a171c", 0.94) if count == 0 else Color("0c1a1f"), 10, Color("2b5362") if count == 0 else Color("1f404d"))
	chip_style.shadow_color = Color(0, 0, 0, 0.35)
	chip_style.shadow_size = 2
	chip_style.shadow_offset = Vector2(0, 1)
	chip.add_theme_stylebox_override("panel", chip_style)

	if count == 0:
		chip.modulate = Color(1.0, 1.0, 1.0, 0.80)
	else:
		if count >= 20:
			var layer2 := Panel.new()
			layer2.size = chip_size - Vector2(4.0, 4.0)
			layer2.position = Vector2(2.0, -4.0)
			layer2.mouse_filter = Control.MOUSE_FILTER_IGNORE
			layer2.add_theme_stylebox_override("panel", g._panel(Color("081216", 0.6), 8, Color("16313b", 0.7)))
			chip.add_child(layer2)
		if count >= 10:
			var layer1 := Panel.new()
			layer1.size = chip_size - Vector2(2.0, 2.0)
			layer1.position = Vector2(1.0, -2.0)
			layer1.mouse_filter = Control.MOUSE_FILTER_IGNORE
			layer1.add_theme_stylebox_override("panel", g._panel(Color("091519", 0.75), 9, Color("1a3844", 0.85)))
			chip.add_child(layer1)

	var stack := VBoxContainer.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override("separation", -2)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(stack)
	stack.add_child(g._label(str(count), 15, number_color, HORIZONTAL_ALIGNMENT_CENTER))
	stack.add_child(g._label(caption, 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	if on_tap.is_valid():
		var btn := Button.new()
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.custom_minimum_size = chip_size
		btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var empty := StyleBoxEmpty.new()
		btn.add_theme_stylebox_override("normal", empty)
		btn.add_theme_stylebox_override("hover", empty)
		btn.add_theme_stylebox_override("pressed", empty)
		btn.add_theme_stylebox_override("focus", empty)
		g._bind_touch_guard(btn, on_tap)
		chip.add_child(btn)
	return chip

func _add_hand(page: VBoxContainer) -> void:
	if g.selected_card >= 0:
		var hint := g._label("%s · %s" % [g.t("ui.target_pick"), g.t("ui.target_cancel")], 11, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
		page.add_child(hint)

	# Resource row sits on its own line; previously these floated over the fanned cards.
	var status := HBoxContainer.new()
	status.custom_minimum_size.y = 54
	status.alignment = BoxContainer.ALIGNMENT_CENTER
	status.add_theme_constant_override("separation", 2)
	page.add_child(status)

	var draw_chip := _pile_chip(g.combat.state.draw.size(), g.t("ui.draw_pile"), Color("f3e8cf"), func(): show_pile_inspector("ui.pile_draw_title", g.combat.state.draw))
	draw_chip.name = "DrawPileChip"
	status.add_child(draw_chip)

	# Energy is the only thing that gates a play now — there is no play-count limit, so this
	# orb (not a row of used-up pips) is the one number that actually matters each turn.
	var orb := Panel.new()
	orb.name = "EnergyOrb"
	orb.custom_minimum_size = Vector2(54, 54)
	orb.pivot_offset = Vector2(27, 27)
	orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var orb_style := g._panel(Color("0d3a4a"), 27, Color("6fd8ff"))
	orb_style.border_width_left = 2; orb_style.border_width_right = 2; orb_style.border_width_top = 2; orb_style.border_width_bottom = 2
	orb_style.shadow_color = Color(0, 0, 0, 0.45)
	orb_style.shadow_size = 4
	orb_style.shadow_offset = Vector2(0, 2)
	orb.add_theme_stylebox_override("panel", orb_style)
	if g.combat and g.combat.state and g.combat.state.phase == "player" and not g.resolving and g.is_inside_tree():
		var cur_turn: int = int(g.combat.state.get("turn", 1))
		if int(g.get_meta("last_energy_pulse_turn", -1)) != cur_turn:
			g.set_meta("last_energy_pulse_turn", cur_turn)
			orb.scale = Vector2(1.2, 1.2)
			var orb_tw := orb.create_tween()
			orb_tw.tween_property(orb, "scale", Vector2(1.0, 1.0), 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			var ripple := Panel.new()
			ripple.mouse_filter = Control.MOUSE_FILTER_IGNORE
			ripple.custom_minimum_size = Vector2(54, 54)
			ripple.pivot_offset = Vector2(27, 27)
			var rip_style := g._panel(Color(0.2, 0.7, 1.0, 0.4), 27, Color("6fd8ff", 0.7))
			rip_style.border_width_left = 2; rip_style.border_width_right = 2; rip_style.border_width_top = 2; rip_style.border_width_bottom = 2
			ripple.add_theme_stylebox_override("panel", rip_style)
			orb.add_child(ripple)
			var rip_tw := ripple.create_tween()
			rip_tw.set_parallel(true)
			rip_tw.tween_property(ripple, "scale", Vector2(1.4, 1.4), 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			rip_tw.tween_property(ripple, "modulate:a", 0.0, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			rip_tw.chain().tween_callback(ripple.queue_free)
	var orb_stack := VBoxContainer.new()
	orb_stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	orb_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	orb_stack.add_theme_constant_override("separation", -3)
	orb_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	orb.add_child(orb_stack)
	var energy_lbl := g._label(str(int(g.combat.state.energy)), 17, Color("cdf1ff"), HORIZONTAL_ALIGNMENT_CENTER)
	energy_lbl.name = "EnergyValueLabel"
	orb_stack.add_child(energy_lbl)
	orb_stack.add_child(g._label(g.t("ui.energy_label"), 10, Color("8fd9f2"), HORIZONTAL_ALIGNMENT_CENTER))
	status.add_child(orb)

	# Phase 13: Hero Ultimate Qi Meter Button
	var qi_val: int = int(g.combat.state.get("qi_gauge", 0)) if g.combat else 0
	var can_ult: bool = g.combat.can_cast_ultimate() if g.combat else false
	var ult_bg := Color("7a3e08") if can_ult else Color("16242c")
	var ult_border := Color("ffd700") if can_ult else g.GOLD
	var ult_btn := g._button("", func():
		if g.resolving or g.combat == null or g.combat.state == null or g.combat.state.phase != "player":
			return
		if g.combat.can_cast_ultimate():
			_cast_hero_ultimate(0)
		else:
			var cur_qi: int = int(g.combat.state.get("qi_gauge", 0))
			var hero_class: String = str(g.combat.state.get("hero_class", "fox_spirit"))
			var ult_info: Dictionary = g.content.HERO_ULTIMATES.get(hero_class, {})
			var ult_name: String = str(ult_info.get("name_en" if g.lang == "en" else "name_zh", g.t("ui.cast_ultimate")))
			var ult_desc: String = str(ult_info.get("desc_en" if g.lang == "en" else "desc_zh", ""))
			var popup_title: String = g.tf("ui.ultimate_info_title_fmt", [ult_name, cur_qi])
			var popup_detail: String = g.t("ui.ultimate_charge_hint")
			if not ult_desc.is_empty():
				popup_detail += "\n\n" + ult_desc
			_show_info_popup(g._vector_icon_badge("bolt", Color("7dd3fc"), 50, 24.0, "UltimateInfoBoltIcon"), popup_title, popup_detail, g.GOLD)
	, ult_bg, Vector2(48, 46))
	ult_btn.name = "UltimateQiMeter"
	ult_btn.tooltip_text = g.t("ui.ultimate_ready") if can_ult else g.t("ui.ultimate_tooltip")
	for st in ["normal", "hover", "pressed", "disabled"]:
		var u_st := g._button_style(ult_bg, 8, ult_border if st == "normal" else Color.TRANSPARENT, st)
		u_st.content_margin_left = 3
		u_st.content_margin_right = 3
		u_st.content_margin_top = 2
		u_st.content_margin_bottom = 2
		ult_btn.add_theme_stylebox_override(st, u_st)
	var ult_center := CenterContainer.new()
	ult_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ult_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ult_vbox := VBoxContainer.new()
	ult_vbox.add_theme_constant_override("separation", 0)
	ult_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	ult_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if can_ult:
		ult_vbox.add_child(g._vector_icon("bolt", 13.0, Color("fff5a0"), "QiBoltIcon"))
	else:
		var ult_top_row := HBoxContainer.new()
		ult_top_row.alignment = BoxContainer.ALIGNMENT_CENTER
		ult_top_row.add_theme_constant_override("separation", 1)
		ult_top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ult_top_row.add_child(g._vector_icon("bolt", 13.0, Color("7dd3fc"), "QiBoltIcon"))
		var ult_tag := g._label(g.t("ui.cast_ultimate"), 10, Color("9bdcf5"), HORIZONTAL_ALIGNMENT_CENTER)
		ult_tag.name = "UltimateQiTag"
		ult_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ult_top_row.add_child(ult_tag)
		ult_vbox.add_child(ult_top_row)
	var ult_lbl := g._label(g.t("ui.cast_ultimate") if can_ult else "%d%%" % qi_val, 10, Color("fff5a0") if can_ult else Color("d8ecf2"), HORIZONTAL_ALIGNMENT_CENTER)
	ult_lbl.name = "UltimateQiLabel"
	ult_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ult_vbox.add_child(ult_lbl)
	ult_center.add_child(ult_vbox)
	ult_btn.add_child(ult_center)
	if can_ult:
		var u_tw := ult_btn.create_tween().set_loops()
		u_tw.tween_property(ult_btn, "modulate", Color(1.22, 1.18, 1.05, 1.0), 0.75).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		u_tw.tween_property(ult_btn, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.75).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		ult_btn.tree_exited.connect(u_tw.kill)
	status.add_child(ult_btn)

	var discard_chip := _pile_chip(g.combat.state.discard.size(), g.t("ui.discard_pile"), Color("a8b2b5"), func(): show_pile_inspector("ui.pile_discard_title", g.combat.state.discard), Vector2(56.0, 46.0))
	discard_chip.name = "DiscardPileChip"
	status.add_child(discard_chip)

	if g.combat.state.get("exhaust", []).size() > 0:
		var exhaust_chip := _pile_chip(g.combat.state.exhaust.size(), g.t("ui.exhaust_pile"), Color("b578c7"), func(): show_pile_inspector("ui.pile_exhaust_title", g.combat.state.exhaust), Vector2(50.0, 46.0))
		exhaust_chip.name = "ExhaustPileChip"
		status.add_child(exhaust_chip)

	var pass_btn_ref: Array = [null]
	var pass_confirm_active: Array = [false]
	var on_pass_click := func():
		var unspent := int(g.combat.state.energy) if g.combat and g.combat.state else 0
		var has_playable := false
		if g.combat and g.combat.state:
			for h in g.combat.state.hand:
				var c_obj: Dictionary = g.content.card(str(h.get("card_id", "")))
				if not c_obj.is_empty() and g.combat.effective_card_cost(c_obj) <= unspent:
					has_playable = true
					break
		if has_playable and unspent > 0 and not pass_confirm_active[0]:
			pass_confirm_active[0] = true
			g._toast(g.t("ui.pass_turn_confirm_toast"), g.GOLD)
			var btn_live: Button = pass_btn_ref[0] as Button
			if btn_live != null and is_instance_valid(btn_live):
				btn_live.text = g.t("ui.pass_turn_confirm_btn")
				var reset_tw := btn_live.create_tween()
				btn_live.tree_exited.connect(reset_tw.kill)
				reset_tw.tween_interval(3.0)
				reset_tw.tween_callback(func():
					pass_confirm_active[0] = false
					var btn_reset: Button = pass_btn_ref[0] as Button
					if btn_reset != null and is_instance_valid(btn_reset):
						btn_reset.text = g.t("ui.pass_turn")
				)
			return
		pass_confirm_active[0] = false
		g._pass_turn()

	var pass_btn: Button = g._button(g.t("ui.pass_turn"), on_pass_click, Color("1c2a30"), Vector2(44, 44))
	pass_btn_ref[0] = pass_btn
	pass_btn.name = "PassTurnBtn"
	for st in ["normal", "hover", "pressed", "disabled"]:
		var p_st := g._button_style(Color("1c2a30"), 8, Color.TRANSPARENT, st)
		p_st.content_margin_left = 5
		p_st.content_margin_right = 5
		pass_btn.add_theme_stylebox_override(st, p_st)
	var total_enemy_incoming: int = g.combat.total_incoming_damage() if g.combat else 0
	var player_shield: int = int(g.combat.state.player.shield) if (g.combat and g.combat.state and g.combat.state.player) else 0
	var player_hp: int = int(g.combat.state.player.health) if (g.combat and g.combat.state and g.combat.state.player) else 1
	var leak_dmg: int = maxi(0, total_enemy_incoming - player_shield)
	if leak_dmg > 0:
		var is_lethal: bool = leak_dmg >= player_hp
		var warn_color := Color("ef4444") if is_lethal else Color("f59e0b")
		var pass_style := g._panel(Color("2a1414" if is_lethal else "221b14"), 8, warn_color)
		pass_style.border_width_left = 2; pass_style.border_width_right = 2
		pass_style.border_width_top = 2; pass_style.border_width_bottom = 2
		pass_style.content_margin_left = 5; pass_style.content_margin_right = 5
		pass_btn.add_theme_stylebox_override("normal", pass_style)
		pass_btn.tooltip_text = g.t("ui.end_turn_lethal") if is_lethal else g.tf("ui.end_turn_leak", leak_dmg)

		var leak_badge := PanelContainer.new()
		leak_badge.name = "PassTurnLeakBadge"
		var b_style := g._panel(Color("450a0a" if is_lethal else "451a03", 0.95), 4, warn_color)
		b_style.content_margin_left = 3; b_style.content_margin_right = 3
		b_style.content_margin_top = 1; b_style.content_margin_bottom = 1
		leak_badge.add_theme_stylebox_override("panel", b_style)
		leak_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if is_lethal:
			leak_badge.add_child(g._vector_icon("skull", 12.0, Color("fca5a5"), "LethalSkullIcon"))
		else:
			var leak_row := HBoxContainer.new()
			leak_row.alignment = BoxContainer.ALIGNMENT_CENTER
			leak_row.add_theme_constant_override("separation", 2)
			leak_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var leak_icon := g._vector_icon("sword", 10.0, Color("fbbf24"), "LeakDamageIcon")
			leak_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			leak_row.add_child(leak_icon)
			var b_lbl := g._label("-%d" % leak_dmg, 10, Color("fef08a"), HORIZONTAL_ALIGNMENT_CENTER)
			b_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			leak_row.add_child(b_lbl)
			leak_badge.add_child(leak_row)
		leak_badge.anchor_left = 1.0
		leak_badge.anchor_right = 1.0
		leak_badge.anchor_top = 0.0
		leak_badge.anchor_bottom = 0.0
		leak_badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		leak_badge.offset_left = 4.0
		leak_badge.offset_right = 4.0
		leak_badge.offset_top = -7.0
		pass_btn.add_child(leak_badge)
	elif g.combat != null and g.combat.state != null and int(g.combat.state.energy) == 0:
		var ready_style := g._button_style(Color("223b32"), 8, Color("68d391"), "normal")
		ready_style.content_margin_left = 5
		ready_style.content_margin_right = 5
		pass_btn.add_theme_stylebox_override("normal", ready_style)
		var p_tw := pass_btn.create_tween().set_loops()
		p_tw.tween_property(pass_btn, "modulate", Color(1.15, 1.15, 1.05, 1.0), 0.75).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		p_tw.tween_property(pass_btn, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.75).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		pass_btn.tree_exited.connect(p_tw.kill)
	status.add_child(pass_btn)

	if g.combat and g.combat.can_undo():
		var undo_btn := g._button("", func():
			if not g.resolving and g.combat != null and g.combat.state.phase == "player" and g.combat.undo_last_card():
				_sync_combat_audio_dynamics()
				g._toast(g.t("ui.combat_undo_toast"), g.GOLD)
				show_battle()
		, Color("2d2218"), Vector2(44, 44))
		undo_btn.name = "CombatUndoBtn"
		undo_btn.tooltip_text = g.t("ui.combat_undo")
		for st in ["normal", "hover", "pressed", "disabled"]:
			var un_st := g._button_style(Color("2d2218"), 8, Color.TRANSPARENT, st)
			un_st.content_margin_left = 3
			un_st.content_margin_right = 3
			un_st.content_margin_top = 2
			un_st.content_margin_bottom = 2
			undo_btn.add_theme_stylebox_override(st, un_st)
		var undo_center := CenterContainer.new()
		undo_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		undo_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var undo_vbox := VBoxContainer.new()
		undo_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		undo_vbox.add_theme_constant_override("separation", -2)
		undo_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var undo_glyph := g._label("↺", 13, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
		undo_glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
		undo_vbox.add_child(undo_glyph)
		var undo_word: String = g.t("ui.combat_undo").replace("↺", "").strip_edges()
		var undo_lbl := g._label(undo_word, 10, Color("f3e8cf"), HORIZONTAL_ALIGNMENT_CENTER)
		undo_lbl.name = "CombatUndoLabel"
		undo_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		undo_vbox.add_child(undo_lbl)
		undo_center.add_child(undo_vbox)
		undo_btn.add_child(undo_center)
		status.add_child(undo_btn)

	var hand_zone := Control.new()
	hand_zone.custom_minimum_size = Vector2(366.0, 186.0)
	hand_zone.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hand_zone.mouse_filter = Control.MOUSE_FILTER_PASS
	page.add_child(hand_zone)
	page.add_child(g._spacer(20.0))
	g.hand_zone = hand_zone

	# show_battle() fully rebuilds the hand from scratch every time (fresh HandCard tiles,
	# not reused ones), so a card that was already in hand looks identical to one just
	# drawn — the only way to tell them apart is by comparing sizes across rebuilds, since
	# _draw_one() (combat.gd) always appends, so the newest cards are always the LAST
	# `new_count` entries. begin_battle() resets _last_hand_size to 0 so the opening deal
	# animates in the same way a mid-battle draw does.
	var count: int = g.combat.state.hand.size()
	var new_count: int = maxi(0, count - g._last_hand_size)
	g._last_hand_size = count
	for index in count:
		var card_tile := _card_view(g.combat.state.hand[index], index, count)
		# _card_view() can come back null if the hand holds an instance whose card_id no
		# longer resolves to real content (e.g. a deck too small to deal a full opening
		# hand) — pre-existing, unrelated to drawing, but the draw-in animation below is a
		# new reason something would actually dereference this result, so it needs the guard.
		if card_tile == null: continue
		hand_zone.add_child(card_tile)
		if index >= count - new_count:
			_animate_card_draw_in(card_tile, index - (count - new_count))

func _card_is_attack(card: Dictionary) -> bool:
	for effect in card.effects:
		if effect.operation == "damage" and effect.target == "opponent": return true
	return false

# A card either acts on an enemy or on you — never both, and never a choice between them.
# Anything with an opponent-facing effect aims at enemies; everything else aims at you.
func _card_target_mode(card: Dictionary) -> String:
	for effect in card.effects:
		if effect.get("target", "") == "opponent": return "enemy"
	return "self"

func _living_enemies() -> Array:
	var living: Array = []
	if g.combat == null: return living
	for i in g.combat.state.enemies.size():
		if g.combat.state.enemies[i].health > 0: living.append(i)
	return living

# Tapping an attack card with more than one enemy alive arms a target choice rather than
# guessing; everything else still plays on the first tap.
func _tap_card(hand_index: int) -> void:
	if g.combat == null or g.combat.state.phase != "player" or g.resolving: return
	if hand_index < 0 or hand_index >= g.combat.state.hand.size(): return
	if g.selected_card == hand_index:
		g.selected_card = -1
		show_battle()
		return
	var card := g.content.card(g.combat.state.hand[hand_index].card_id)
	if _card_is_attack(card) and _living_enemies().size() > 1:
		g.selected_card = hand_index
		show_battle()
		return
	g.selected_card = -1
	_attempt_play_card(hand_index, -1)

# Shared dim, tap-outside-to-dismiss backdrop for any full-screen modal (card preview,
# equipment/relic/modifier info) — one node name per caller so only that caller's _clear_*
# needs to know about it, and two modals can never stack on top of each other by accident.
func _modal_backdrop(node_name: String, on_dismiss: Callable) -> Button:
	# See the matching comment on game.gd's _modal_dialog(): z_index never affects GUI input
	# dispatch order, only render order — overlay has to be root's LAST child to actually win
	# taps over whatever's in the screen underneath, regardless of its z_index.
	g.root.move_child(g.overlay, g.root.get_child_count() - 1)
	var dim := Color("040a0c"); dim.a = 0.72
	var backdrop := Button.new()
	backdrop.name = node_name
	backdrop.flat = false
	backdrop.focus_mode = Control.FOCUS_NONE
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.z_index = 300
	backdrop.add_theme_stylebox_override("normal", g._panel(dim, 0))
	backdrop.add_theme_stylebox_override("hover", g._panel(dim, 0))
	backdrop.add_theme_stylebox_override("pressed", g._panel(dim, 0))
	backdrop.add_theme_stylebox_override("focus", g._panel(dim, 0))
	if on_dismiss.is_valid(): backdrop.pressed.connect(on_dismiss)
	g.overlay.add_child(backdrop)
	return backdrop

func _update_player_shield_retain_indicator(shield_box: Control) -> Control:
	if shield_box == null or not is_instance_valid(shield_box): return null
	var has_retain: bool = false
	if g.combat and g.combat.state:
		has_retain = bool(g.combat.state.get("bastion_form_active", false)) or (g.combat.state.player and bool(g.combat.state.player.get("bastion_form_active", false)))
	var badge = shield_box.get_node_or_null("ShieldRetainBadge")
	if has_retain:
		if badge == null:
			badge = Label.new()
			badge.name = "ShieldRetainBadge"
			badge.text = "∞"
			badge.add_theme_font_size_override("font_size", 10)
			badge.add_theme_color_override("font_color", Color("72f0c0"))
			badge.position = Vector2(14, -5)
			badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
			shield_box.add_child(badge)
		badge.visible = true
	else:
		if badge != null:
			badge.visible = false
	return badge

func _apply_threat_warning_ring(unit: Control, enemy: Dictionary) -> Panel:
	if unit == null or not is_instance_valid(unit): return null
	var existing := unit.get_node_or_null("ThreatWarningRing") as Panel
	var intent: Dictionary = enemy.get("intent", {})
	var intent_style := _intent_style(intent, enemy)
	var eff_intent_dmg: int = g.combat.effective_enemy_intent_damage(enemy) if g.combat != null else (int(intent.get("amount", 0)) if str(intent.get("kind", "")) in ["attack", "critical", "attack_defend"] else 0)
	var player_total_guard: int = int(g.combat.state.player.get("health", 0)) + int(g.combat.state.player.get("shield", 0)) if (g.combat and g.combat.state and g.combat.state.player) else 60
	var is_lethal: bool = eff_intent_dmg >= player_total_guard and eff_intent_dmg > 0
	var is_threat: bool = bool(intent_style.get("high_threat", false)) or is_lethal

	if not is_threat:
		if existing: existing.visible = false
		return null

	var threat_ring: Panel = existing
	if threat_ring == null:
		threat_ring = Panel.new()
		threat_ring.name = "ThreatWarningRing"
		threat_ring.z_index = 1
		var ring_w: float = unit.size.x + 8.0
		var ring_h: float = (unit.size.y if unit.size.y > 0 else 235.0) + 8.0
		threat_ring.custom_minimum_size = Vector2(ring_w, ring_h)
		threat_ring.size = threat_ring.custom_minimum_size
		threat_ring.position = Vector2((unit.size.x - ring_w) / 2.0, -4.0)
		threat_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var r_box := StyleBoxFlat.new()
		r_box.bg_color = Color.TRANSPARENT
		r_box.border_color = Color("ff2e2e", 0.85) if is_lethal else Color("f59e0b", 0.7)
		r_box.set_border_width_all(2)
		r_box.set_corner_radius_all(14)
		threat_ring.add_theme_stylebox_override("panel", r_box)
		threat_ring.pivot_offset = threat_ring.size / 2.0
		unit.add_child(threat_ring)
		unit.move_child(threat_ring, 0)
		var r_tw := threat_ring.create_tween().set_loops()
		r_tw.tween_property(threat_ring, "scale", Vector2(1.04, 1.04), 0.5).set_trans(Tween.TRANS_SINE)
		r_tw.parallel().tween_property(threat_ring, "modulate:a", 0.4, 0.5)
		r_tw.tween_property(threat_ring, "scale", Vector2(0.98, 0.98), 0.5).set_trans(Tween.TRANS_SINE)
		r_tw.parallel().tween_property(threat_ring, "modulate:a", 1.0, 0.5)
	else:
		threat_ring.visible = true
	return threat_ring

func _weather_badge_info(w_affix: String) -> Dictionary:
	match w_affix:
		"solar": return {"name": g.t("ui.weather_badge_solar"), "icon": "flame", "color": Color("f97316")}
		"frost": return {"name": g.t("ui.weather_badge_frost"), "icon": "snowflake", "color": Color("38bdf8")}
		"thunder": return {"name": g.t("ui.weather_badge_thunder"), "icon": "bolt", "color": Color("facc15")}
		"leyline": return {"name": g.t("ui.weather_badge_leyline"), "icon": "leaf", "color": Color("4ade80")}
		"thunderstorm": return {"name": g.t("ui.weather_thunderstorm"), "icon": "bolt", "color": Color("facc15")}
		"blizzard": return {"name": g.t("ui.weather_blizzard"), "icon": "snowflake", "color": Color("67e8f9")}
		"rain": return {"name": g.t("ui.weather_rain"), "icon": "drop", "color": Color("34d399")}
		"fog": return {"name": g.t("ui.weather_fog"), "icon": "mist", "color": Color("a78bfa")}
	return {"name": w_affix, "icon": "flame", "color": Color("f97316")}

func _status_detail_text(status_key: String, amount: int) -> String:
	var desc: String = g.t("status.%s.desc" % status_key)
	var formula_txt := ""
	match status_key:
		"shield":
			formula_txt = "\n\n" + g.tf("ui.status_formula_shield", amount)
		"burn":
			formula_txt = "\n\n" + g.tf("ui.status_formula_burn", amount)
		"poison":
			formula_txt = "\n\n" + g.tf("ui.status_formula_poison", amount)
		"vulnerable":
			formula_txt = "\n\n" + g.tf("ui.status_formula_vulnerable", amount)
		"weak":
			formula_txt = "\n\n" + g.tf("ui.status_formula_weak", amount)
		"focus":
			formula_txt = "\n\n" + g.tf("ui.status_formula_focus", amount * 3)
		"strength":
			formula_txt = "\n\n" + g.tf("ui.status_formula_strength", amount)
		"stun":
			formula_txt = "\n\n" + g.tf("ui.status_formula_stun", amount)
	if not formula_txt.is_empty():
		desc += formula_txt
	return desc

func _status_chip_clickable(status_key: String, glyph: String, amount: int, color: Color, height := 19.0, width := 38.0) -> Control:
	var chip := g._status_chip(glyph, amount, color, height, width)
	var title: String = g.t("status.%s.name" % status_key)
	var desc: String = _status_detail_text(status_key, amount)
	return _tap_wrap(chip, func():
		_show_info_popup(g._icon_badge(glyph, color, 60, 26), "%s × %d" % [title, amount], desc, color)
	)

# Wraps a non-interactive badge/icon Control (built with MOUSE_FILTER_IGNORE) in an
# invisible 44x44+ button so a badge can be tapped for detail without violating HIG touch targets.
func _tap_wrap(control: Control, on_tap: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(maxf(44.0, control.custom_minimum_size.x), maxf(44.0, control.custom_minimum_size.y))
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	var empty := StyleBoxEmpty.new()
	btn.add_theme_stylebox_override("normal", empty)
	btn.add_theme_stylebox_override("hover", empty)
	btn.add_theme_stylebox_override("pressed", empty)
	btn.add_theme_stylebox_override("focus", empty)
	var holder := CenterContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(control)
	btn.add_child(holder)
	if on_tap.is_valid(): g._bind_touch_guard(btn, on_tap)
	return btn

func _close_combat_effects_modal() -> void:
	if g.overlay == null: return
	var existing := g.overlay.get_node_or_null("CombatEffectsModal")
	if existing:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

func _show_combat_effects_modal() -> void:
	if g.overlay == null or g.combat == null or g.combat.state == null: return
	_close_combat_effects_modal()
	var modal_root := g._modal_dialog("CombatEffectsModal", _close_combat_effects_modal)

	var center := VBoxContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal_root.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(342, 0)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var card_style := g._panel(Color("112026"), 16, g.GOLD)
	card_style.content_margin_left = 14; card_style.content_margin_right = 14
	card_style.content_margin_top = 14; card_style.content_margin_bottom = 14
	card.add_theme_stylebox_override("panel", card_style)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	card.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	var title_lbl := g._label(g.t("ui.combat_effects_title"), 16, g.GOLD)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(title_lbl)
	var close_btn := g._button("✕", _close_combat_effects_modal, Color("1a363e"), Vector2(44, 44))
	close_btn.name = "CombatEffectsCloseBtn"
	header.add_child(close_btn)
	vbox.add_child(header)

	var scroll := TouchScrollContainer.new()
	scroll.allow_horizontal = false
	scroll.allow_vertical = true
	scroll.custom_minimum_size = Vector2(314, 380)
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var entry_count: Array[int] = [0]
	var add_section := func(sec_title: String, col: Color) -> void:
		var sec_lbl := g._label(sec_title, 12, col)
		list.add_child(sec_lbl)
	var add_entry := func(name_str: String, desc_str: String, accent: Color) -> void:
		entry_count[0] += 1
		var row_card := PanelContainer.new()
		row_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var rs := g._panel(Color("0b171b"), 10, Color(accent.r, accent.g, accent.b, 0.55))
		rs.content_margin_left = 10; rs.content_margin_right = 10
		rs.content_margin_top = 8; rs.content_margin_bottom = 8
		row_card.add_theme_stylebox_override("panel", rs)
		var rv := VBoxContainer.new()
		rv.add_theme_constant_override("separation", 3)
		rv.add_child(g._label(name_str, 12, accent, HORIZONTAL_ALIGNMENT_LEFT, true))
		if not desc_str.is_empty():
			rv.add_child(g._label(desc_str, 11, g.TEXT, HORIZONTAL_ALIGNMENT_LEFT, true))
		row_card.add_child(rv)
		list.add_child(row_card)

	# 1. Active Weather affix & synergy description
	var w_affix: String = str(g.combat.state.get("weather_affix", ""))
	if not w_affix.is_empty():
		var w_info: Dictionary = _weather_badge_info(w_affix)
		var w_syn: Dictionary = SpiritContent.WEATHER_SYNERGIES.get(w_affix, {})
		var w_desc: String = str(w_syn.get("desc_en" if g.lang == "en" else "desc_zh", ""))
		if w_desc.is_empty():
			w_desc = g.t("ui.weather_" + w_affix)
		add_section.call(g.t("ui.combat_effects_weather"), w_info.color)
		add_entry.call(str(w_info.name), w_desc, w_info.color)

	# 2. Active Stage Modifier
	if not str(g.active_modifier.get("name", "")).is_empty():
		var m_name: String = str(g.active_modifier.get("name_en", "")) if g.lang == "en" else str(g.active_modifier.get("name", ""))
		var m_det: String = str(g.active_modifier.get("detail_en", "")) if g.lang == "en" else str(g.active_modifier.get("detail", ""))
		add_section.call(g.t("ui.combat_effects_modifier"), g.EMBER)
		add_entry.call("✥ " + m_name, m_det, Color("ffe2b0"))

	# 3. Player Active Statuses
	var p_state: Dictionary = g.combat.state.player
	var p_status_defs: Array = [
		["shield", "⬢", int(p_state.get("shield", 0)), Color("9fd8ff")],
		["focus", "◉", int(p_state.get("focus", 0)), Color("ffe08a")],
		["strength", "★", int(p_state.get("strength", 0)), Color("ffd700")],
		["burn", "▲", int(p_state.get("burn", 0)), Color("ff9868")],
		["poison", "◆", int(p_state.get("poison", 0)), Color("a75bd6")],
		["vulnerable", "▼", int(p_state.get("vulnerable", 0)), Color("ff6b6b")],
		["weak", "●", int(p_state.get("weak", 0)), Color("b8c4c8")],
	]
	var has_p_status := false
	for sd: Array in p_status_defs:
		if int(sd[2]) > 0:
			if not has_p_status:
				has_p_status = true
				add_section.call(g.t("ui.combat_effects_player"), g.JADE)
			var skey: String = str(sd[0])
			var sglyph: String = str(sd[1])
			var samt: int = int(sd[2])
			var scol: Color = sd[3]
			add_entry.call("%s %s × %d" % [sglyph, g.t("status.%s.name" % skey), samt], _status_detail_text(skey, samt), scol)

	# 4. Equipped Gear, Relics & Relic Resonances
	var gear_entries: Array = []
	for id in g.combat.state.equipment:
		var item: Dictionary = g.content.equipment(str(id))
		if not item.is_empty():
			gear_entries.append([g._equip_name(item), g._equip_detail(item), g.GOLD])
	for id in g.combat.state.get("relics", g.profile.relics):
		var relic: Dictionary = g.content.relic(str(id))
		if not relic.is_empty():
			gear_entries.append([g._relic_name(relic), g._relic_detail(relic), Color(str(relic.get("color", "ffd700")))])
	for res_id in g.combat.state.get("relic_resonances", []):
		var res: Dictionary = g.content.relic_resonance(str(res_id))
		if not res.is_empty():
			gear_entries.append([g._relic_resonance_name(res), g._relic_resonance_detail(res), Color(str(res.get("color", "ffd700")))])
	if not gear_entries.is_empty():
		add_section.call(g.t("ui.combat_effects_gear"), g.GOLD)
		for ge: Array in gear_entries:
			add_entry.call(str(ge[0]), str(ge[1]), ge[2])

	# 5. Living Enemy Statuses
	var enemy_status_added := false
	for enemy: Dictionary in g.combat.state.enemies:
		if int(enemy.get("health", 0)) <= 0:
			continue
		var e_status_defs: Array = [
			["shield", "⬢", int(enemy.get("shield", 0)), Color("9fd8ff")],
			["burn", "▲", int(enemy.get("burn", 0)), Color("ff9868")],
			["poison", "◆", int(enemy.get("poison", 0)), Color("a75bd6")],
			["stun", "✸", int(enemy.get("stun", 0)), Color("ffe08a")],
			["vulnerable", "▼", int(enemy.get("vulnerable", 0)), Color("ff6b6b")],
			["weak", "●", int(enemy.get("weak", 0)), Color("b8c4c8")],
		]
		var e_name: String = g._enemy_name(enemy)
		for sd: Array in e_status_defs:
			if int(sd[2]) > 0:
				if not enemy_status_added:
					enemy_status_added = true
					add_section.call(g.t("ui.combat_effects_enemies"), Color("f87171"))
				var skey: String = str(sd[0])
				var sglyph: String = str(sd[1])
				var samt: int = int(sd[2])
				var scol: Color = sd[3]
				add_entry.call("%s · %s %s × %d" % [e_name, sglyph, g.t("status.%s.name" % skey), samt], _status_detail_text(skey, samt), scol)

	# 6. Empty-state fallback
	if entry_count[0] == 0:
		var empty_lbl := g._label(g.t("ui.combat_effects_empty"), 12, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
		empty_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_child(empty_lbl)

# A small centered card (icon + name + full detail text) for anything that used to be an
# inline text label — the modifier banner and the equipment/relic row both used to spell
# their full description out on screen; now they're a badge you tap for the same information.
func _show_info_popup(icon: Control, title: String, detail: String, accent: Color) -> void:
	if g.overlay == null: return
	_clear_info_popup()
	var backdrop := _modal_backdrop("InfoPopup", _clear_info_popup)

	var center := VBoxContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 10)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(220, 0)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var card_style := g._panel(Color("15262b"), 14, accent)
	card_style.content_margin_left = 18; card_style.content_margin_right = 18
	card_style.content_margin_top = 18; card_style.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", card_style)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 8)
	card.add_child(inner)

	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	inner.add_child(icon)
	inner.add_child(g._label(title, 15, Color("f3e8cf"), HORIZONTAL_ALIGNMENT_CENTER))
	var det_lbl := g._label(detail, 12, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
	det_lbl.custom_minimum_size.x = 200
	inner.add_child(det_lbl)

	center.add_child(g._label(g.t("ui.tap_to_dismiss"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

func _clear_info_popup() -> void:
	if g.overlay == null: return
	var existing := g.overlay.get_node_or_null("InfoPopup")
	if existing:
		g.overlay.remove_child(existing)
		existing.queue_free()

# First-battle tutorial: a short dismissible slide carousel shown once per g.profile, right
# before the very first fight. Deliberately NOT gated on the player actually performing each
# action (dragging a card, letting a turn auto-end) — hooking every one of those reliably
# across drag/tap/target code paths is real engine surface for marginal gain over just
# explaining them up front. Tapping the backdrop, "跳过教程", or reaching the last step's
# "开始战斗" all do the same thing: mark tutorial_seen and get out of the way.
const TUTORIAL_STEPS: Array[String] = ["tutorial.1", "tutorial.2", "tutorial.3", "tutorial.4"]
var tutorial_step := 0

func _show_battle_tutorial() -> void:
	if g.overlay == null: return
	tutorial_step = 0
	LogService.event(LogService.EV_TUTORIAL_STARTED, {}, g)
	_modal_backdrop("BattleTutorial", _finish_tutorial)
	_render_tutorial_step()

func _render_tutorial_step() -> void:
	var backdrop := g.overlay.get_node_or_null("BattleTutorial") as Control
	if backdrop == null: return
	for child in backdrop.get_children(): child.queue_free()

	var center := VBoxContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 12)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(center)

	var card := PanelContainer.new()
	card.name = "TutorialCard"
	card.custom_minimum_size = Vector2(290, 0)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var card_style := g._panel(Color("15262b"), 16, g.GOLD)
	card_style.content_margin_left = 20; card_style.content_margin_right = 20
	card_style.content_margin_top = 20; card_style.content_margin_bottom = 18
	card.add_theme_stylebox_override("panel", card_style)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 10)
	card.add_child(inner)

	var key: String = TUTORIAL_STEPS[tutorial_step]
	inner.add_child(g._label(g.tf("ui.tutorial_step_fmt", [tutorial_step + 1, TUTORIAL_STEPS.size()]), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	inner.add_child(g._label(g.content.ui("%s.title" % key, g.lang), 17, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var desc_lbl := g._label(g.content.ui("%s.desc" % key, g.lang), 12, Color("cfe3e0"), HORIZONTAL_ALIGNMENT_CENTER, true)
	desc_lbl.custom_minimum_size.x = 250
	inner.add_child(desc_lbl)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_child(actions)
	if tutorial_step > 0:
		var back_btn := g._button(g.t("ui.tutorial_prev"), _tutorial_prev_step, Color("1a3d44"), Vector2(84, 44))
		actions.add_child(back_btn)
	var is_last: bool = tutorial_step >= TUTORIAL_STEPS.size() - 1
	var next_callback: Callable = _finish_tutorial if is_last else _tutorial_next_step
	var next_btn := g._button(g.t("ui.tutorial_start") if is_last else g.t("ui.tutorial_next"), next_callback, g.EMBER, Vector2(120, 44))
	next_btn.name = "TutorialNextBtn"
	actions.add_child(next_btn)

	var skip_btn := g._button(g.t("ui.tutorial_skip"), _finish_tutorial, Color.TRANSPARENT, Vector2(88, 44))
	skip_btn.name = "TutorialSkipBtn"
	skip_btn.add_theme_color_override("font_color", g.MUTED)
	center.add_child(skip_btn)

func _tutorial_next_step() -> void:
	tutorial_step += 1
	_render_tutorial_step()

func _tutorial_prev_step() -> void:
	tutorial_step -= 1
	_render_tutorial_step()

func _finish_tutorial() -> void:
	g.profile.tutorial_seen = true
	SpiritSave.write(g.profile)
	# Fired on both the "start" and "skip" exits on purpose — the funnel question is "did the
	# player get past the tutorial", not "how did they dismiss it".
	LogService.event(LogService.EV_TUTORIAL_COMPLETED, {}, g)
	if g.overlay != null:
		var existing := g.overlay.get_node_or_null("BattleTutorial")
		if existing:
			if existing.get_parent(): existing.get_parent().remove_child(existing)
			existing.queue_free()
	if not bool(g.profile.get("first_card_dragged", false)):
		_show_first_card_drag_hint()

# MTG Arena's hold-to-peek: press and hold a card in hand and an enlarged copy floats up so
# you can actually read it; the moment you drag (HandCard._on_drag) or lift your finger
# (HandCard._on_touch_up), it drops away again — never a modal, never a button, never a
# stop that has to be dismissed on its own. See HandCard.PREVIEW_HOLD_DELAY for the hold time.
func _show_hold_preview(card: Dictionary) -> void:
	if g.overlay == null: return
	_clear_hold_preview()

	# A held touch's own release is not reliably delivered after a long-enough hold — iOS's
	# own long-press/haptic-touch gesture recognition can swallow it before Godot ever sees a
	# touch-up, no matter how quickly Godot itself reacts to the press. HandCard still tries
	# the direct route (its own touch-up, a raw _input() watcher, dragging away, a flat
	# timeout), but this dimmed tap-anywhere backdrop — Godot's own proven Button.pressed,
	# not raw touch-sequence tracking — is what actually guarantees the peek can be closed.
	var backdrop := _modal_backdrop("HoldPreview", _clear_hold_preview)
	backdrop.z_index = 400

	var holder := CenterContainer.new()
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.add_child(holder)

	var rune_id: String = g.profile.card_runes.get(card.id, "")
	var face := _big_card_face(card, rune_id)
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(face)

	face.pivot_offset = face.custom_minimum_size / 2.0
	face.scale = Vector2(0.7, 0.7)
	face.modulate.a = 0.0
	var tw := g.create_tween().set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(face, "scale", Vector2(1.2, 1.2), 0.16)
	tw.tween_property(face, "modulate:a", 1.0, 0.12)

func _clear_hold_preview() -> void:
	if g.overlay == null: return
	var existing := g.overlay.get_node_or_null("HoldPreview")
	if existing: existing.queue_free()

# A bigger, static twin of the HandCard face in _card_view: same frame/art/cost/rune
# language, scaled up with room for the full effect text instead of a 7pt sliver of it.
func _big_card_face(card: Dictionary, rune_id: String) -> Panel:
	var accent: Color = g._card_color(card)
	var border_col: Color = g._rune_color(rune_id, accent)
	var card_rarity: String = str(card.get("rarity", "Common"))
	var up_lvl: int = int(g.profile.upgrades.get(card.id, 0))
	if up_lvl > 0:
		border_col = border_col.lerp(g.GOLD, 0.55)
	var size := Vector2(230.0, 320.0)

	# Same full-bleed-art-plus-rules-box language as _card_view's hand cards, just at a size
	# where the description reads comfortably — this is what a held-down peek shows enlarged,
	# so it should look like a bigger version of the same card, not a different template.
	# Plain Panel, not PanelContainer: a Container force-fits EVERY direct child to its own
	# rect, which is exactly what turned this into a solid block showing only the last child
	# added (the cost badge) — art, the info box, and the badges all need to keep their own
	# size and position instead of being fought over by auto-layout.
	var frame := Panel.new()
	frame.clip_contents = true
	frame.custom_minimum_size = size
	frame.size = size
	var frame_style := g._panel(Color("0a171b"), 16, border_col)
	frame_style.border_width_left = 4; frame_style.border_width_right = 4
	frame_style.border_width_top = 4; frame_style.border_width_bottom = 4
	frame.add_theme_stylebox_override("panel", frame_style)

	var art := TextureRect.new()
	art.texture = g._get_card_texture(card.id)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_card_foil(art, card_rarity, up_lvl > 0, false, card.id)
	frame.add_child(art)

	var art_vignette := ColorRect.new()
	art_vignette.name = "ArtBottomVignette"
	art_vignette.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	art_vignette.anchor_top = 0.46
	art_vignette.anchor_bottom = 1.0
	art_vignette.color = Color(0.02, 0.05, 0.07, 0.58)
	art_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(art_vignette)

	var info_box := PanelContainer.new()
	info_box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	info_box.anchor_left = 0.0; info_box.anchor_right = 1.0
	info_box.anchor_top = 0.52; info_box.anchor_bottom = 1.0
	info_box.offset_left = 0; info_box.offset_right = 0
	info_box.offset_top = 0; info_box.offset_bottom = 0
	info_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var info_style := g._panel(Color(0.04, 0.08, 0.11, 0.82), 0)
	info_style.corner_radius_top_left = 8; info_style.corner_radius_top_right = 8
	info_style.border_width_top = 3; info_style.border_color = border_col
	# ~8% of the card width, clearing the slender border g.overlay added below
	info_style.content_margin_left = 20; info_style.content_margin_right = 20
	info_style.content_margin_top = 6; info_style.content_margin_bottom = 48
	info_box.add_theme_stylebox_override("panel", info_style)
	frame.add_child(info_box)

	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_theme_constant_override("separation", 4)
	info_box.add_child(stack)

	var name_text: String = g.content.text(card.nameKey, g.lang) + (" +%d" % up_lvl if up_lvl > 0 else "")
	var name_lbl := g._label(name_text, 16, Color("fff8eb"), HORIZONTAL_ALIGNMENT_CENTER)
	name_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	name_lbl.add_theme_constant_override("outline_size", 3)
	stack.add_child(name_lbl)

	var kind_lbl := g._label(g._kind_element_line(card), 11, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	kind_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	kind_lbl.add_theme_constant_override("outline_size", 2)
	stack.add_child(kind_lbl)

	var desc_lbl := g._label(g._card_description(card), 13, Color("e4ede8"), HORIZONTAL_ALIGNMENT_CENTER, true)
	desc_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	desc_lbl.add_theme_constant_override("outline_size", 2)
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(desc_lbl)

	# Ornate slim card frame selected according to card rarity (Starter, Common, Uncommon, Rare)
	var border_overlay := TextureRect.new()
	border_overlay.texture = g._get_card_frame_texture(card_rarity)
	border_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	border_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	border_overlay.stretch_mode = TextureRect.STRETCH_SCALE
	border_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(border_overlay)

	var eff_cost: int = g.combat.effective_card_cost(card) if (g.combat != null and g.combat.state != null and not g.combat.state.is_empty() and str(g.combat.state.get("phase", "")) == "player") else int(card.cost)
	var cost_badge := g._create_card_cost_badge(eff_cost, accent, true, 38.0)
	cost_badge.position = Vector2(-10, -10)
	frame.add_child(cost_badge)

	var rarity_row := g._rarity_star_row(card_rarity, g.GOLD, BoxContainer.ALIGNMENT_END)
	rarity_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rarity_row.position = Vector2(size.x - 70.0, 10.0)
	rarity_row.size = Vector2(56, 16)
	frame.add_child(rarity_row)

	var rune_info: Dictionary = g.content.rune(rune_id)
	if not rune_info.is_empty():
		rarity_row.position = Vector2(size.x - 100.0, 10.0)
		var rune_icon_path := "res://assets/icons/rune_%s.png" % rune_id
		if ResourceLoader.exists(rune_icon_path):
			var r_tr := TextureRect.new()
			r_tr.texture = load(rune_icon_path)
			r_tr.position = Vector2(size.x - 36.0, -8.0)
			r_tr.custom_minimum_size = Vector2(34, 34)
			r_tr.size = r_tr.custom_minimum_size
			r_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			r_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			r_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			frame.add_child(r_tr)
		else:
			var r_lbl := g._label(rune_info.icon, 22, Color(rune_info.color), HORIZONTAL_ALIGNMENT_CENTER)
			r_lbl.position = Vector2(size.x - 34.0, -8.0)
			frame.add_child(r_lbl)

	# Keyword tooltip badges — small tappable pills at the bottom of the enlarged card peek,
	# so a player can tap any mechanic name to see what it does without leaving the card.
	var kw_set: Dictionary = {}
	for effect in card.effects:
		var op: String = str(effect.get("operation", ""))
		if op in g.KEYWORD_KEYS: kw_set[op] = true
		var status_key: String = str(effect.get("status", ""))
		if status_key in g.KEYWORD_KEYS: kw_set[status_key] = true
		for special in effect.get("special", []):
			var sp: String = str(special)
			if sp in g.KEYWORD_KEYS: kw_set[sp] = true
	var card_special: String = str(card.get("special", ""))
	if card_special in g.KEYWORD_KEYS: kw_set[card_special] = true
	if not rune_id.is_empty() and rune_id in g.KEYWORD_KEYS: kw_set[rune_id] = true
	if card.get("boomerang", false): kw_set["boomerang"] = true
	if card.get("reverb", false): kw_set["reverb"] = true
	if int(card.get("overload", 0)) > 0: kw_set["overload"] = true
	if not kw_set.is_empty():
		var kw_flow := HBoxContainer.new()
		kw_flow.position = Vector2(8.0, size.y - 46.0)
		kw_flow.size = Vector2(size.x - 16.0, 44.0)
		kw_flow.alignment = BoxContainer.ALIGNMENT_CENTER
		kw_flow.add_theme_constant_override("separation", 4)
		kw_flow.mouse_filter = Control.MOUSE_FILTER_PASS
		frame.add_child(kw_flow)
		for kw_key in kw_set:
			var kw_label_key: String = "kw_label." + str(kw_key)
			var kw_name: String = g.t(kw_label_key)
			if kw_name == kw_label_key:
				kw_name = str(kw_key).capitalize()
			var pill := Button.new()
			pill.text = kw_name
			pill.custom_minimum_size = Vector2(44, 44)
			if g.font_cjk: pill.add_theme_font_override("font", g.font_cjk)
			pill.add_theme_font_size_override("font_size", 10)
			pill.add_theme_color_override("font_color", Color("cce8e0"))
			var pill_style := g._panel(Color("1a3d44"), 8, g.JADE)
			pill_style.content_margin_left = 6; pill_style.content_margin_right = 6
			pill_style.content_margin_top = 2; pill_style.content_margin_bottom = 2
			pill.add_theme_stylebox_override("normal", pill_style)
			pill.add_theme_stylebox_override("hover", pill_style)
			pill.add_theme_stylebox_override("pressed", pill_style)
			var kw_text: String = g.t("kw." + str(kw_key))
			g._bind_touch_guard(pill, func(): _show_info_popup(g._label(kw_name, 18, g.JADE, HORIZONTAL_ALIGNMENT_CENTER), kw_name, kw_text, g.JADE))
			kw_flow.add_child(pill)

	return frame

func _handle_targeting(event: InputEvent) -> bool:
	if g.selected_card < 0 or g.combat == null or g.combat.state.phase != "player" or g.resolving: return false
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and not event.pressed: pos = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed: pos = event.position
	else: return false

	for box in g.enemy_boxes:
		if box == null or not is_instance_valid(box): continue
		if not box.get_global_rect().has_point(pos): continue
		var enemy_index := int(box.get_meta("enemy_index"))
		if g.combat.state.enemies[enemy_index].health <= 0: continue
		var card_index := g.selected_card
		g.selected_card = -1
		g.get_viewport().set_input_as_handled()
		_attempt_play_card(card_index, enemy_index)
		return true
	return false

func _has_playable_card() -> bool:
	if g.combat == null: return false
	for instance in g.combat.state.hand:
		var card := g.content.card(instance.card_id)
		if not card.is_empty() and g.combat.effective_card_cost(card) <= int(g.combat.state.energy): return true
	return false

func _has_combat_synergy(card: Dictionary, primary_enemy: Dictionary) -> bool:
	if card.is_empty(): return false
	var c_elem: String = str(card.get("element", "")).to_lower()
	var c_spec: String = str(card.get("special", ""))
	var c_id: String = str(card.get("id", ""))

	# 1. State-based Elemental Resonance & Five Elements Generative Cycle
	if g.combat != null and g.combat.state != null:
		var prev_elem: String = str(g.combat.state.get("last_element", "")).to_lower()
		if not prev_elem.is_empty() and not c_elem.is_empty():
			# Five Elements Generative Cycle: Wood -> Fire -> Earth -> Metal -> Water -> Wood
			var p_norm := g.combat._canonical_element(prev_elem) if g.combat.has_method("_canonical_element") else prev_elem
			var c_norm := g.combat._canonical_element(c_elem) if g.combat.has_method("_canonical_element") else c_elem
			if p_norm == "wood" and c_norm == "fire": return true
			if p_norm == "fire" and c_norm == "earth": return true
			if p_norm == "earth" and c_norm == "metal": return true
			if p_norm == "metal" and c_norm == "water": return true
			if p_norm == "water" and c_norm == "wood": return true

			if (prev_elem == "fire" and c_elem in ["spirit", "gale"]) or (prev_elem in ["spirit", "gale"] and c_elem == "fire"):
				return true
			if (prev_elem == "water" and c_elem in ["stone", "poison"]) or (prev_elem in ["stone", "poison"] and c_elem == "water"):
				return true
			if (prev_elem == "stone" and c_elem in ["spirit", "stone"]) or (prev_elem in ["spirit"] and c_elem == "stone"):
				return true

	# 2. Synergy against primary living enemy
	if not primary_enemy.is_empty():
		var e_elem: String = ""
		if primary_enemy.has("element") and not str(primary_enemy.element).is_empty():
			e_elem = str(primary_enemy.element).to_lower()
		elif g.combat != null and g.combat.state != null and g.combat.state.has("encounter"):
			e_elem = str(g.combat.state.encounter.get("element", "")).to_lower()

		# Elemental counters
		if not e_elem.is_empty() and not c_elem.is_empty():
			if e_elem == "fire" and c_elem in ["water", "ice"]: return true
			if e_elem in ["wood", "earth"] and c_elem in ["fire", "poison"]: return true
			if e_elem == "water" and c_elem in ["thunder", "gale", "wind"]: return true
			if e_elem in ["thunder", "gale", "wind"] and c_elem in ["stone", "earth"]: return true
			if e_elem == "void" and c_elem in ["spirit", "light"]: return true

		# Status interactions
		var e_burn: int = int(primary_enemy.get("burn", 0))
		var e_poison: int = int(primary_enemy.get("poison", 0))
		var e_shield: int = int(primary_enemy.get("shield", 0))
		var e_vuln: int = int(primary_enemy.get("vulnerable", 0))

		if e_burn > 0 and (c_elem == "fire" or c_spec == "samadhi_burst" or c_id in ["foxfire", "wildSpark", "samadhiFire"]):
			return true
		if e_poison > 0 and (c_elem == "poison" or c_spec == "catalyst_poison" or c_id in ["catalyst", "venomFang", "decayWave"]):
			return true
		if e_vuln > 0 and _card_is_attack(card):
			return true
		if e_shield >= 6 and (c_spec in ["pierce", "shield_slam"] or c_id in ["stoneBreaker", "shieldSlam"]):
			return true

	# 3. Player status synergy (e.g. Shield Slam with high shield)
	if g.combat != null and g.combat.state != null and g.combat.state.has("player"):
		var p_shield: int = int(g.combat.state.player.get("shield", 0))
		if p_shield >= 10 and (c_spec in ["shield_slam", "shield_rebound"] or c_id in ["shieldSlam", "stoneRebound", "bastionForm"]):
			return true

	return false

func _card_view(instance: Dictionary, index: int, count: int) -> HandCard:
	var c_id: String = str(instance.get("card_id", ""))
	var card := g.content.card(c_id)
	if card.is_empty(): return null
	var tile := HandCard.new()
	tile.hand_index = index
	tile.card_data = card
	tile.game = g
	tile.custom_minimum_size = Vector2(116.0, 168.0)
	tile.size = tile.custom_minimum_size

	var accent: Color = g._card_color(card)
	var rune_id: String = g.profile.card_runes.get(card.id, "")
	var border_col: Color = g._rune_color(rune_id, accent)
	var up_lvl: int = int(g.profile.upgrades.get(card.id, 0))
	if up_lvl > 0:
		border_col = border_col.lerp(g.GOLD, 0.55)
	var is_foil: bool = g.profile.get("foil_cards", []).has(card.id)
	if is_foil:
		border_col = Color("ffd700")

	var primary_enemy: Dictionary = {}
	var living := _living_enemies()
	if not living.is_empty() and g.combat != null and g.combat.state != null:
		primary_enemy = g.combat.state.enemies[living[0]]
	var has_synergy: bool = _has_combat_synergy(card, primary_enemy)
	if has_synergy:
		border_col = border_col.lerp(Color("5ffbe2"), 0.6)

	var eff_cost: int = g.combat.effective_card_cost(card) if (g.combat != null and g.combat.state != null) else int(card.cost)
	var can_afford: bool = true
	if g.combat != null and g.combat.state != null:
		can_afford = eff_cost <= int(g.combat.state.energy)
	if not can_afford:
		tile.modulate = Color(0.70, 0.72, 0.78, 0.88)

	# 1. Base card container with clipping. Plain Panel, not PanelContainer — a Container
	# force-fits every direct child (art, the bottom info box, badges) to its own full rect,
	# which is what silently turned the whole card into a solid block showing only whichever
	# child got laid out last. A Panel just paints its stylebox and leaves children alone.
	# Note: the FULL ornate filigree texture (card_frame_golden.png) turns to a translucent
	# gold haze over the art when shrunk ~7.7x onto this 116x168 tile (fine scrollwork + lots
	# of transparent gaps average out under minification) — card_frame_golden_border.png (the
	# thin outer-ring derivative added below) keeps enough of that detail concentrated in a
	# narrower band to stay legible even at this size.
	var card_clip := Panel.new()
	card_clip.name = "CardFrame"
	card_clip.clip_contents = true
	card_clip.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var clip_style := g._panel(Color("0a171b"), 10, border_col)
	clip_style.border_width_left = 3; clip_style.border_width_right = 3
	clip_style.border_width_top = 3; clip_style.border_width_bottom = 3
	card_clip.add_theme_stylebox_override("panel", clip_style)
	card_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(card_clip)

	# 2. Illustration covers the ENTIRE card, full colour, nothing drawn over it.
	var art := TextureRect.new()
	art.texture = g._get_card_texture(card.id)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var card_rarity: String = str(card.get("rarity", "Common"))
	var is_capstone: bool = bool(card.get("is_capstone", false)) or SpiritContent.CAPSTONE_CARD_IDS.has(str(card.id))
	_apply_card_foil(art, card_rarity, up_lvl > 0, is_capstone or is_foil)
	card_clip.add_child(art)

	if is_foil:
		var foil_badge := Panel.new()
		foil_badge.name = "FoilBadge"
		foil_badge.custom_minimum_size = Vector2(38, 16)
		foil_badge.size = foil_badge.custom_minimum_size
		foil_badge.position = Vector2(116.0 - 42.0, 2.0)
		var f_style := g._panel(Color("2d2206", 0.95), 4, Color("ffd700"))
		f_style.border_width_left = 1; f_style.border_width_right = 1
		f_style.border_width_top = 1; f_style.border_width_bottom = 1
		foil_badge.add_theme_stylebox_override("panel", f_style)
		var f_lbl := g._label(g.t("ui.foil_inscribed_tag"), 10, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER)
		f_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		foil_badge.add_child(f_lbl)
		card_clip.add_child(foil_badge)

	if is_capstone:
		var cap_badge := Panel.new()
		cap_badge.name = "CapstoneBadge"
		cap_badge.custom_minimum_size = Vector2(56, 16)
		cap_badge.size = cap_badge.custom_minimum_size
		cap_badge.position = Vector2((116.0 - 56.0) / 2.0, 2.0)
		var b_style := g._panel(Color("261a06", 0.95), 4, g.GOLD)
		b_style.border_width_left = 1; b_style.border_width_right = 1
		b_style.border_width_top = 1; b_style.border_width_bottom = 1
		cap_badge.add_theme_stylebox_override("panel", b_style)
		cap_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var b_lbl := g._label(g.t("ui.card_capstone_badge"), 10, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
		b_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		b_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		b_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cap_badge.add_child(b_lbl)
		card_clip.add_child(cap_badge)

	if has_synergy:
		var combo_badge := Panel.new()
		combo_badge.name = "ComboBadge"
		combo_badge.custom_minimum_size = Vector2(58, 16)
		combo_badge.size = combo_badge.custom_minimum_size
		var y_pos: float = 20.0 if is_capstone else 2.0
		combo_badge.position = Vector2((116.0 - 58.0) / 2.0, y_pos)
		var combo_style := g._panel(Color("082422", 0.95), 4, Color("5ffbe2"))
		combo_style.border_width_left = 1; combo_style.border_width_right = 1
		combo_style.border_width_top = 1; combo_style.border_width_bottom = 1
		combo_badge.add_theme_stylebox_override("panel", combo_style)
		combo_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE

		var badge_txt: String = g.t("ui.card_combo_badge")
		if g.combat and g.combat.state:
			var prev_el: String = str(g.combat.state.get("last_element", ""))
			var card_el: String = str(card.get("element", ""))
			var p_n: String = g.combat._canonical_element(prev_el) if g.combat.has_method("_canonical_element") else ""
			var c_n: String = g.combat._canonical_element(card_el) if g.combat.has_method("_canonical_element") else ""
			if (p_n == "wood" and c_n == "fire") or (p_n == "fire" and c_n == "earth") or (p_n == "earth" and c_n == "metal") or (p_n == "metal" and c_n == "water") or (p_n == "water" and c_n == "wood"):
				badge_txt = g.t("ui.card_resonance_badge")

		var c_lbl := g._label(badge_txt, 10, Color("5ffbe2"), HORIZONTAL_ALIGNMENT_CENTER)
		c_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		c_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		c_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		combo_badge.add_child(c_lbl)
		card_clip.add_child(combo_badge)

	var mastery_plays: int = int(g.profile.get("card_mastery", {}).get(card.id, 0)) if (g.profile.get("card_mastery") is Dictionary) else 0
	if mastery_plays >= 20:
		var m_badge := Panel.new()
		m_badge.name = "MasteryBadge"
		m_badge.custom_minimum_size = Vector2(60, 16)
		m_badge.size = m_badge.custom_minimum_size
		var y_pos: float = 2.0
		if is_capstone and has_synergy: y_pos = 38.0
		elif is_capstone or has_synergy: y_pos = 20.0
		m_badge.position = Vector2((116.0 - 60.0) / 2.0, y_pos)
		var m_style := g._panel(Color("23122c", 0.95), 4, Color("e879f9"))
		m_style.border_width_left = 1; m_style.border_width_right = 1
		m_style.border_width_top = 1; m_style.border_width_bottom = 1
		m_badge.add_theme_stylebox_override("panel", m_style)
		m_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var m_lbl := g._label(g.t("ui.card_mastery_badge"), 10, Color("f5d0fe"), HORIZONTAL_ALIGNMENT_CENTER)
		m_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		m_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		m_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		m_badge.add_child(m_lbl)
		card_clip.add_child(m_badge)

	# 3. A solid text box from the middle down, like a normal trading card's rules box —
	# a name/type bar over a dark, near-opaque description panel, not a floating translucent
	# island in the middle of the art.
	var art_vignette := ColorRect.new()
	art_vignette.name = "ArtBottomVignette"
	art_vignette.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	art_vignette.anchor_top = 0.46
	art_vignette.anchor_bottom = 1.0
	art_vignette.color = Color(0.02, 0.05, 0.07, 0.52)
	art_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_clip.add_child(art_vignette)

	var info_box := PanelContainer.new()
	info_box.name = "CardInfoBox"
	info_box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	info_box.anchor_left = 0.0
	info_box.anchor_right = 1.0
	info_box.anchor_top = 0.48
	info_box.anchor_bottom = 1.0
	info_box.offset_left = 0
	info_box.offset_right = 0
	info_box.offset_top = 0
	info_box.offset_bottom = 0
	info_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var info_style := StyleBoxFlat.new()
	info_style.bg_color = Color(0.04, 0.08, 0.11, 0.78)
	info_style.corner_radius_top_left = 6; info_style.corner_radius_top_right = 6
	info_style.border_width_top = 2; info_style.border_color = border_col
	# Clear the ornate card_frame_*.png border (~11.4 px on each side at 116 px card width)
	# so left-aligned 5-card hand titles/kind labels never clip underneath the gold filigree.
	info_style.content_margin_left = 13; info_style.content_margin_right = 13
	info_style.content_margin_top = 2; info_style.content_margin_bottom = 2
	info_box.add_theme_stylebox_override("panel", info_style)
	card_clip.add_child(info_box)

	var hand_border := TextureRect.new()
	hand_border.texture = g._get_card_frame_texture(card_rarity)
	hand_border.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hand_border.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hand_border.stretch_mode = TextureRect.STRETCH_SCALE
	hand_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_clip.add_child(hand_border)

	var info_stack := VBoxContainer.new()
	info_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_stack.add_theme_constant_override("separation", 0)
	info_box.add_child(info_stack)

	# In a 5+ card fan, every card except the rightmost has its right half covered by the next
	# card; left-aligning the title/kind/description and using compact stat lead-ins keeps card
	# names and values clearly legible in the exposed left strip without mid-word slicing.
	var is_covered_fan: bool = (count >= 5 and index < count - 1)
	var title_align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT if is_covered_fan else HORIZONTAL_ALIGNMENT_CENTER
	var use_compact_fan: bool = is_covered_fan and index != g.selected_card

	var name_text: String = g.content.text(card.nameKey, g.lang) + (" +%d" % up_lvl if up_lvl > 0 else "")
	var name_fs: int = 10
	if use_compact_fan and g.lang == "en" and " " in name_text:
		if g.font_cjk == null or g.font_cjk.get_string_size(name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fs).x > 43.0:
			var words: PackedStringArray = name_text.split(" ", false)
			if words.size() == 2:
				name_text = "%s\n%s" % [words[0], words[1]]
			elif words.size() >= 3:
				var best_split := 1
				var best_max_w := 999999.0
				for split_at in range(1, words.size()):
					var line_a := " ".join(words.slice(0, split_at))
					var line_b := " ".join(words.slice(split_at))
					var wa: float = g.font_cjk.get_string_size(line_a, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fs).x if g.font_cjk else float(line_a.length() * 5)
					var wb: float = g.font_cjk.get_string_size(line_b, HORIZONTAL_ALIGNMENT_LEFT, -1, name_fs).x if g.font_cjk else float(line_b.length() * 5)
					var max_w := maxf(wa, wb)
					if max_w < best_max_w:
						best_max_w = max_w
						best_split = split_at
				name_text = "%s\n%s" % [" ".join(words.slice(0, best_split)), " ".join(words.slice(best_split))]
	var name_lbl := g._label(name_text, name_fs, Color("fff8eb"), title_align)
	name_lbl.name = "CardNameLabel"
	name_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	name_lbl.add_theme_constant_override("outline_size", 2)
	name_lbl.add_theme_constant_override("line_spacing", -2)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_stack.add_child(name_lbl)

	var kind_text: String = g._kind_element_compact_line(card) if use_compact_fan else g._kind_element_line(card)
	var kind_lbl := g._label(kind_text, 10, g.GOLD, title_align)
	kind_lbl.name = "CardKindLabel"
	kind_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	kind_lbl.add_theme_constant_override("outline_size", 2)
	kind_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_stack.add_child(kind_lbl)

	var desc_text: String = g._card_compact_description(card) if use_compact_fan else g._card_description(card)
	var desc_lbl := g._label(desc_text, 10, Color("e4ede8"), title_align, true)
	desc_lbl.name = "CardDescLabel"
	desc_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	desc_lbl.add_theme_constant_override("outline_size", 2)
	desc_lbl.add_theme_constant_override("line_spacing", -1)
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	desc_lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc_lbl.clip_text = true
	info_stack.add_child(desc_lbl)

	# 5. Top badges (cost crystal gem & rune)
	var cost_badge := g._create_card_cost_badge(eff_cost, accent, can_afford, 26.0)
	cost_badge.position = Vector2(-3, -4)
	tile.add_child(cost_badge)

	var rune_info: Dictionary = g.content.rune(rune_id)
	if not rune_info.is_empty():
		var rune_icon_path := "res://assets/icons/rune_%s.png" % rune_id
		if ResourceLoader.exists(rune_icon_path):
			var r_tr := TextureRect.new()
			r_tr.texture = load(rune_icon_path)
			r_tr.position = Vector2(116.0 - 26.0, -6.0)
			r_tr.custom_minimum_size = Vector2(24, 24)
			r_tr.size = r_tr.custom_minimum_size
			r_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			r_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			r_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.add_child(r_tr)
		else:
			var r_lbl := g._label(rune_info.icon, 16, Color(rune_info.color), HORIZONTAL_ALIGNMENT_CENTER)
			r_lbl.position = Vector2(116.0 - 24.0, -6.0)
			tile.add_child(r_lbl)

	var center_idx: float = (count - 1) / 2.0
	var distance: float = float(index) - center_idx
	var one_handed: String = str(g.profile.get("one_handed_mode", "off"))
	var home_x: float
	if count >= 5:
		# Uniform distribution across the safe horizontal span [min_x, max_x] so Card 0 keeps its
		# cost badge (offset x=-3) well clear of the left viewport bezel even under -5.6 deg rotation.
		var span_min: float = 14.0
		var span_max: float = 366.0 - 116.0 - 10.0 # 240.0 -> 56.5px uniform step for 5 cards
		if one_handed == "left":
			span_max -= 16.0
		elif one_handed == "right":
			span_min += 16.0
		var step: float = (span_max - span_min) / float(count - 1)
		home_x = span_min + float(index) * step
	else:
		var spacing: float = minf(64.0, 250.0 / maxf(1.0, float(count - 1)))
		var center_x: float = 366.0 / 2.0
		if one_handed == "left": center_x -= 22.0
		elif one_handed == "right": center_x += 22.0
		var first_x: float = center_x - center_idx * spacing - 58.0
		var shift: float = maxf(0.0, 10.0 - first_x)
		home_x = center_x + distance * spacing - 58.0 + shift
	tile.home_rot = deg_to_rad(distance * 2.8)
	tile.home_pos = Vector2(home_x, 4.0 + absf(distance) * 3.5)
	tile.position = tile.home_pos
	tile.rotation = tile.home_rot
	tile.z_index = index

	# The armed card lifts clear of the fan so it is obvious which one is waiting on a target.
	if index == g.selected_card:
		card_clip.add_theme_stylebox_override("panel", g._panel(Color("1d3a35"), 12, g.GOLD))
		tile.position = tile.home_pos - Vector2(0, 30)
		tile.rotation = 0.0
		tile.z_index = 80

	return tile

# Plays as soon as a freshly-drawn tile is added to the hand (see _add_hand()'s new_count
# bookkeeping) — arrives from the draw pile's side of the status row, above and to the left
# of the fan, growing and fading into its resting spot. stagger_index is this card's position
# among just the newly-drawn ones (0-based), so a 2-card turn draw deals them one after another
# instead of both popping in at once.
func _animate_card_draw_in(tile: HandCard, stagger_index: int) -> void:
	var is_cap := false
	if tile.card_data:
		is_cap = bool(tile.card_data.get("is_capstone", false)) or SpiritContent.CAPSTONE_CARD_IDS.has(str(tile.card_data.id))
	if is_cap:
		g.play_sfx("card_draw", 0.02, -0.5)
		g._haptic("tap")
	else:
		g.play_sfx("card_draw", 0.08, -3.0)
	var final_pos: Vector2 = tile.position
	var final_rot: float = tile.rotation
	tile.position = final_pos + Vector2(-26.0, -92.0)
	tile.rotation = 0.0
	tile.scale = Vector2(0.42, 0.42)
	tile.modulate.a = 0.0
	var tw := tile.create_tween()
	tile.current_tween = tw
	tw.tween_interval(g._battle_delay(0.07) * float(stagger_index))
	tw.tween_property(tile, "position", final_pos, g._battle_delay(0.32)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(tile, "rotation", final_rot, g._battle_delay(0.32))
	tw.parallel().tween_property(tile, "scale", Vector2.ONE, g._battle_delay(0.28))
	tw.parallel().tween_property(tile, "modulate:a", 1.0, g._battle_delay(0.2))
	if is_cap:
		tw.parallel().tween_property(tile, "modulate", Color(1.28, 1.22, 0.92, 1.0), g._battle_delay(0.18)).set_trans(Tween.TRANS_SINE)
		tw.chain().tween_property(tile, "modulate", Color.WHITE, g._battle_delay(0.22)).set_trans(Tween.TRANS_SINE)

# Fired the instant a card is played (see _resolve_play()), while its tile is still the one
# left over from the hand's last render — show_battle() at the end of that same resolve
# sequence is what actually removes it, so without this it would otherwise just sit there
# unchanged until it vanishes. Flies up toward the discard chip's side of the status row,
# shrinking and spinning away, so "played" reads as "gone to the discard pile" rather than a
# card simply blinking out of existence.
func _animate_card_to_discard(hand_index: int) -> void:
	if g.hand_zone == null or not is_instance_valid(g.hand_zone): return
	var tile: HandCard = null
	for child in g.hand_zone.get_children():
		if child is HandCard and int((child as HandCard).hand_index) == hand_index:
			tile = child as HandCard
			break
	if tile == null or not is_instance_valid(tile): return
	if tile.current_tween: tile.current_tween.kill()
	tile.z_index = 90
	var tw := tile.create_tween()
	tile.current_tween = tw
	tw.tween_property(tile, "position", tile.position + Vector2(96.0, -140.0), g._battle_delay(0.34)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(tile, "rotation", tile.rotation + deg_to_rad(30.0), g._battle_delay(0.34))
	tw.parallel().tween_property(tile, "scale", Vector2(0.3, 0.3), g._battle_delay(0.34))
	tw.parallel().tween_property(tile, "modulate:a", 0.0, g._battle_delay(0.26))

# Delegates to the canonical SpiritCombat breakdown so HUD preview and lethal markers
# always match exact combat resolution.
func _predict_damage(card: Dictionary, enemy_index: int) -> Dictionary:
	if g.combat == null:
		return {"damage": 0, "blocked": 0, "lethal": false, "is_attack": false}
	return g.combat.preview_card_damage_breakdown(card, enemy_index)

func _show_damage_preview(card: Dictionary, enemy_index: int) -> void:
	_clear_damage_preview()
	if g.overlay == null: return
	var prediction := _predict_damage(card, enemy_index)
	if not prediction.is_attack: return
	var box: Control = null
	for candidate in g.enemy_boxes:
		if candidate and is_instance_valid(candidate) and int(candidate.get_meta("enemy_index")) == enemy_index:
			box = candidate
			break
	if box == null: return

	var holder := VBoxContainer.new()
	holder.name = "DamagePreview"
	holder.alignment = BoxContainer.ALIGNMENT_CENTER
	holder.add_theme_constant_override("separation", 0)
	holder.position = box.global_position + Vector2(box.size.x / 2.0 - 40.0, -34.0)
	holder.size = Vector2(80, 42)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.overlay.add_child(holder)

	var tone: Color = Color("ff6f5e") if prediction.lethal else Color("ffe6b8")
	holder.add_child(g._label("−%d" % prediction.damage, 26, tone, HORIZONTAL_ALIGNMENT_CENTER))
	if prediction.lethal:
		var lethal_badge := HBoxContainer.new()
		lethal_badge.name = "LethalBadge"
		lethal_badge.alignment = BoxContainer.ALIGNMENT_CENTER
		lethal_badge.add_theme_constant_override("separation", 3)
		lethal_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lethal_badge.add_child(g._vector_icon("skull", 12.0, Color("ff4444"), "LethalPreviewSkullIcon"))
		var lethal_lbl := g._label(g.t("ui.lethal"), 11, Color("ff4444"), HORIZONTAL_ALIGNMENT_CENTER)
		lethal_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lethal_badge.add_child(lethal_lbl)
		holder.add_child(lethal_badge)
		var tw := holder.create_tween().set_loops()
		holder.tree_exited.connect(tw.kill)
		tw.tween_property(lethal_badge, "modulate:a", 0.45, 0.3).set_trans(Tween.TRANS_SINE)
		tw.tween_property(lethal_badge, "modulate:a", 1.0, 0.3).set_trans(Tween.TRANS_SINE)

		var execute_seal := PanelContainer.new()
		execute_seal.name = "ExecuteSealStamp"
		execute_seal.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var seal_style := g._panel(Color(0.75, 0.08, 0.08, 0.95), 6, Color("ffd700"))
		seal_style.border_width_left = 2; seal_style.border_width_right = 2
		seal_style.border_width_top = 2; seal_style.border_width_bottom = 2
		seal_style.content_margin_left = 8; seal_style.content_margin_right = 8
		seal_style.content_margin_top = 2; seal_style.content_margin_bottom = 2
		execute_seal.add_theme_stylebox_override("panel", seal_style)
		var seal_lbl := g._label(g.t("ui.execute_seal"), 14, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER)
		execute_seal.add_child(seal_lbl)
		execute_seal.pivot_offset = Vector2(40.0, 12.0)
		holder.add_child(execute_seal)
		var s_tw := execute_seal.create_tween().set_loops()
		execute_seal.tree_exited.connect(s_tw.kill)
		s_tw.tween_property(execute_seal, "scale", Vector2(1.15, 1.15), 0.22).set_trans(Tween.TRANS_SINE)
		s_tw.tween_property(execute_seal, "scale", Vector2(1.0, 1.0), 0.22).set_trans(Tween.TRANS_SINE)
	elif prediction.blocked > 0:
		holder.add_child(g._label(g.tf("ui.preview_blocked", prediction.blocked), 10, Color("9fd8ff"), HORIZONTAL_ALIGNMENT_CENTER))

func _clear_damage_preview() -> void:
	if g.overlay == null: return
	var existing := g.overlay.get_node_or_null("DamagePreview")
	if existing: existing.queue_free()

func _show_cancel_zone(active: bool) -> void:
	if g.overlay == null: return
	var zone: Control = g.overlay.get_node_or_null("CancelDropZone") as Control
	if not active:
		if zone: zone.queue_free()
		return
	if zone != null: return
	zone = Panel.new()
	zone.name = "CancelDropZone"
	zone.custom_minimum_size = Vector2(366.0, 140.0)
	zone.size = zone.custom_minimum_size
	zone.position = Vector2(12.0, 660.0)
	zone.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := g._panel(Color(0.55, 0.12, 0.12, 0.45), 14, Color(1.0, 0.45, 0.45, 0.8))
	style.border_width_left = 2; style.border_width_right = 2
	style.border_width_top = 2; style.border_width_bottom = 2
	zone.add_theme_stylebox_override("panel", style)
	var lbl := g._label("✕ " + g.t("ui.cancel_drop"), 12, Color("ffd5d5"), HORIZONTAL_ALIGNMENT_CENTER)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	zone.add_child(lbl)
	g.overlay.add_child(zone)

func _update_targeting_arc(start_pos: Vector2, target_pos: Vector2, is_locked: bool) -> void:
	if g.overlay == null: return
	var arc: Control = g.overlay.get_node_or_null("TargetingArcOverlay") as Control
	if arc == null:
		arc = TargetingArcScript.new()
		arc.name = "TargetingArcOverlay"
		g.overlay.add_child(arc)
	arc.call("set_points", start_pos, target_pos, is_locked)
	_update_hero_drag_tracking(target_pos)

func _clear_targeting_arc() -> void:
	if g.overlay == null: return
	var arc := g.overlay.get_node_or_null("TargetingArcOverlay")
	if arc: arc.queue_free()
	_clear_hero_drag_tracking()

func _update_hero_drag_tracking(drag_pos: Vector2) -> void:
	if g == null: return
	var player_sprite: Sprite2D = null
	if g.root and is_instance_valid(g.root):
		player_sprite = g.root.find_child("PlayerSprite", true, false) as Sprite2D
	if player_sprite == null and is_instance_valid(g):
		player_sprite = g.find_child("PlayerSprite", true, false) as Sprite2D
	if player_sprite == null or not is_instance_valid(player_sprite): return
	var p_pos: Vector2 = player_sprite.global_position
	var delta_x: float = drag_pos.x - p_pos.x
	var norm_x: float = clampf(delta_x / 240.0, -1.0, 1.0)
	var target_tilt: float = norm_x * 0.12
	player_sprite.rotation = lerpf(player_sprite.rotation, target_tilt, 0.20)
	var base_y: float = float(player_sprite.get_meta("base_pos_y", 52.0))
	var delta_y: float = drag_pos.y - p_pos.y
	var norm_y: float = clampf(delta_y / 360.0, -0.6, 0.6)
	player_sprite.position.y = lerpf(player_sprite.position.y, base_y + norm_y * 3.5, 0.20)

	if player_sprite.has_meta("tail_spring"):
		var t_spring = player_sprite.get_meta("tail_spring")
		if t_spring and is_instance_valid(t_spring) and t_spring.has_method("set_target_pose"):
			t_spring.set_target_pose(Vector2(-norm_x * 6.0, 0.0), -norm_x * 9.0)

func _clear_hero_drag_tracking() -> void:
	if g == null: return
	var player_sprite: Sprite2D = null
	if g.root and is_instance_valid(g.root):
		player_sprite = g.root.find_child("PlayerSprite", true, false) as Sprite2D
	if player_sprite == null and is_instance_valid(g):
		player_sprite = g.find_child("PlayerSprite", true, false) as Sprite2D
	if player_sprite == null or not is_instance_valid(player_sprite): return
	var tw := player_sprite.create_tween()
	tw.tween_property(player_sprite, "rotation", 0.0, 0.32).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	var base_y: float = float(player_sprite.get_meta("base_pos_y", 52.0))
	tw.parallel().tween_property(player_sprite, "position:y", base_y, 0.32).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	if player_sprite.has_meta("tail_spring"):
		var t_spring = player_sprite.get_meta("tail_spring")
		if t_spring and is_instance_valid(t_spring) and t_spring.has_method("set_target_pose"):
			t_spring.set_target_pose(Vector2.ZERO, 0.0)

func _build_pile_element_summary(pile: Array, is_draw_pile: bool = false) -> Control:
	var box := HBoxContainer.new()
	box.custom_minimum_size = Vector2(340, 22)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 8)

	var fire_c := 0
	var water_c := 0
	var storm_c := 0
	var earth_c := 0
	var toxin_c := 0
	var total_cost := 0
	var counted := 0
	var atk_c := 0
	var skl_c := 0
	var pwr_c := 0

	for item in pile:
		var c_id: String = ""
		if item is Dictionary:
			c_id = str(item.get("id", item.get("card_id", "")))
		elif item is String:
			c_id = item
		if c_id.is_empty(): continue
		var c_data := g.content.card(c_id)
		if c_data.is_empty(): continue
		var cost: int = int(c_data.get("cost", 1))
		total_cost += cost
		counted += 1
		var el: String = str(c_data.get("element", "")).to_lower()
		if el in ["fire", "flame"]: fire_c += 1
		elif el in ["water", "frost", "ice"]: water_c += 1
		elif el in ["storm", "lightning", "thunder"]: storm_c += 1
		elif el in ["earth", "stone"]: earth_c += 1
		elif el in ["toxic", "poison", "miasma"]: toxin_c += 1

		var kind: String = str(c_data.get("kind", "Skill"))
		if kind == "Attack": atk_c += 1
		elif kind in ["Skill", "Defense"]: skl_c += 1
		else: pwr_c += 1

	var elem_items := [
		["flame", fire_c, Color("ff8a8a"), "PileElemFire"],
		["snowflake", water_c, Color("67e8f9"), "PileElemWater"],
		["bolt", storm_c, Color("facc15"), "PileElemStorm"],
		["boulder", earth_c, Color("d97706"), "PileElemEarth"],
		["skull", toxin_c, Color("a3e635"), "PileElemToxin"],
	]
	for item_def in elem_items:
		var cnt: int = int(item_def[1])
		if cnt <= 0: continue
		var e_row := HBoxContainer.new()
		e_row.name = str(item_def[3])
		e_row.add_theme_constant_override("separation", 2)
		e_row.alignment = BoxContainer.ALIGNMENT_CENTER
		e_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		e_row.add_child(g._vector_icon(str(item_def[0]), 11.0, item_def[2], str(item_def[3]) + "Icon"))
		var e_lbl := g._label(str(cnt), 10, item_def[2])
		e_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		e_row.add_child(e_lbl)
		box.add_child(e_row)

	var avg_cost: float = float(total_cost) / float(maxi(1, counted))
	var avg_lbl := g._label("%s: %.1f" % [g.t("ui.avg_cost"), avg_cost], 10, g.GOLD)
	box.add_child(avg_lbl)

	if is_draw_pile and counted > 0:
		var root_col := VBoxContainer.new()
		root_col.add_theme_constant_override("separation", 4)
		root_col.add_child(box)

		var p_atk: int = int(round(float(atk_c) / float(counted) * 100.0))
		var p_skl: int = int(round(float(skl_c) / float(counted) * 100.0))
		var p_pwr: int = maxi(0, 100 - p_atk - p_skl)
		var forecast_lbl := g._label(g.tf("ui.draw_forecast_fmt", [p_atk, p_skl, p_pwr]), 10, Color("a5f3fc"), HORIZONTAL_ALIGNMENT_CENTER)
		forecast_lbl.name = "DrawPileForecastLabel"
		root_col.add_child(forecast_lbl)

		var d_draw: int = mini(5, counted)
		var p_atk_draw: int = int(round(_hypergeom_at_least_one(counted, atk_c, d_draw) * 100.0))
		var p_def_draw: int = int(round(_hypergeom_at_least_one(counted, skl_c, d_draw) * 100.0))
		var oracle_panel := PanelContainer.new()
		oracle_panel.name = "LiveDeckOraclePanel"
		var ost := g._panel(Color("09181c", 0.92), 6, Color("38bdf8"))
		ost.content_margin_left = 6; ost.content_margin_right = 6
		ost.content_margin_top = 3; ost.content_margin_bottom = 3
		oracle_panel.add_theme_stylebox_override("panel", ost)
		var orc_vbox := VBoxContainer.new()
		orc_vbox.add_theme_constant_override("separation", 2)
		oracle_panel.add_child(orc_vbox)

		var orc_title_row := HBoxContainer.new()
		orc_title_row.alignment = BoxContainer.ALIGNMENT_CENTER
		orc_title_row.add_theme_constant_override("separation", 4)
		orc_title_row.add_child(g._vector_icon("orb", 12.0, Color("38bdf8"), "OracleOrbIcon"))
		orc_title_row.add_child(g._label(g.t("ui.deck_oracle_title"), 10, Color("38bdf8"), HORIZONTAL_ALIGNMENT_CENTER))
		orc_vbox.add_child(orc_title_row)

		var orc_row := HBoxContainer.new()
		orc_row.alignment = BoxContainer.ALIGNMENT_CENTER
		orc_row.add_theme_constant_override("separation", 12)
		var atk_row := HBoxContainer.new()
		atk_row.alignment = BoxContainer.ALIGNMENT_CENTER
		atk_row.add_theme_constant_override("separation", 3)
		atk_row.add_child(g._vector_icon("crossed_swords", 12.0, Color("f87171"), "OracleAtkIcon"))
		atk_row.add_child(g._label("%s: %d%%" % [g.t("ui.deck_oracle_odds_atk"), p_atk_draw], 10, Color("f87171")))
		orc_row.add_child(atk_row)
		var def_row := HBoxContainer.new()
		def_row.alignment = BoxContainer.ALIGNMENT_CENTER
		def_row.add_theme_constant_override("separation", 3)
		def_row.add_child(g._vector_icon("shield", 12.0, Color("60a5fa"), "OracleDefIcon"))
		def_row.add_child(g._label("%s: %d%%" % [g.t("ui.deck_oracle_odds_def"), p_def_draw], 10, Color("60a5fa")))
		orc_row.add_child(def_row)
		orc_vbox.add_child(orc_row)
		root_col.add_child(oracle_panel)

		return root_col

	return box

func show_pile_inspector(title_key: String, pile: Array) -> void:
	if g.overlay == null: return
	_clear_pile_inspector()
	var backdrop := _modal_backdrop("PileInspector", _clear_pile_inspector)

	var panel := Panel.new()
	panel.custom_minimum_size = Vector2(366, 560)
	panel.size = panel.custom_minimum_size
	panel.position = Vector2(12, 140)
	panel.add_theme_stylebox_override("panel", g._panel(Color("091316"), 16, Color("2d4a52")))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.custom_minimum_size = Vector2(350, 44)
	header.alignment = BoxContainer.ALIGNMENT_BEGIN
	vbox.add_child(header)

	var spacer_l := Control.new()
	spacer_l.custom_minimum_size = Vector2(12, 0)
	header.add_child(spacer_l)

	var title_lbl := g._label(g.t(title_key), 17, g.TEXT)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_lbl)

	var count_lbl := g._label(g.tf("ui.pile_count_desc", pile.size()), 11, g.MUTED)
	header.add_child(count_lbl)

	var close_btn := g._button("✕", _clear_pile_inspector, Color("2a3f45"), Vector2(44, 44))
	close_btn.name = "PileCloseBtn"
	header.add_child(close_btn)

	var spacer_r := Control.new()
	spacer_r.custom_minimum_size = Vector2(8, 0)
	header.add_child(spacer_r)

	if not pile.is_empty():
		vbox.add_child(_build_pile_element_summary(pile, title_key == "ui.pile_draw_title"))

	var scroll := TouchScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.allow_vertical = true
	vbox.add_child(scroll)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 4)
	pad.add_theme_constant_override("margin_bottom", 12)
	scroll.add_child(pad)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	pad.add_child(grid)

	for item in pile:
		var c_id: String = item.card_id if (item is Dictionary and item.has("card_id")) else str(item)
		var c_data: Dictionary = g.content.card(c_id)
		if not c_data.is_empty():
			grid.add_child(_pile_card_tile(c_data))

func _clear_pile_inspector() -> void:
	if g.overlay == null: return
	var existing := g.overlay.get_node_or_null("PileInspector")
	if existing: existing.queue_free()

func _pile_card_tile(card: Dictionary) -> Control:
	var accent := g._card_color(card)
	var rune_id: String = ""
	if g.combat and g.combat.state: rune_id = g.combat.state.runes.get(card.id, "")
	elif g.profile: rune_id = g.profile.card_runes.get(card.id, "")

	var tile := Panel.new()
	tile.custom_minimum_size = Vector2(170, 225)
	tile.size = tile.custom_minimum_size
	tile.add_theme_stylebox_override("panel", g._panel(Color("11242a"), 12, accent))
	tile.clip_contents = true

	var art := TextureRect.new()
	art.texture = g._get_card_texture(card.id)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var up_lvl: int = int(g.combat.state.upgrades.get(card.id, 0)) if (g.combat and g.combat.state) else int(g.profile.upgrades.get(card.id, 0))
	_apply_card_foil(art, str(card.get("rarity", "Common")), up_lvl > 0, false, card.id)
	tile.add_child(art)

	g._add_ornate_frame(tile, tile.custom_minimum_size, accent, str(card.get("rarity", "Common")))

	var badge := g._cost_badge(int(card.cost), accent)
	badge.position = Vector2(8, 8)
	tile.add_child(badge)

	if not rune_id.is_empty():
		var rune_info := g.content.rune(rune_id)
		var rune_path := "res://assets/icons/rune_%s.png" % rune_id
		if ResourceLoader.exists(rune_path):
			var r_tr := TextureRect.new()
			r_tr.texture = load(rune_path)
			r_tr.position = Vector2(38, 8)
			r_tr.custom_minimum_size = Vector2(20, 20)
			r_tr.size = r_tr.custom_minimum_size
			r_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			r_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			r_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.add_child(r_tr)
		else:
			var rune_lbl := g._label(rune_info.icon, 14, Color(rune_info.color), HORIZONTAL_ALIGNMENT_CENTER)
			rune_lbl.position = Vector2(38, 8)
			rune_lbl.size = Vector2(20, 20)
			tile.add_child(rune_lbl)

	var rarity_row := g._rarity_star_row(str(card.rarity), g.GOLD, BoxContainer.ALIGNMENT_END)
	rarity_row.position = Vector2(84, 10)
	rarity_row.size = Vector2(76, 16)
	tile.add_child(rarity_row)

	var info_box := PanelContainer.new()
	info_box.position = Vector2(8, 90)
	info_box.custom_minimum_size = Vector2(154, 126)
	info_box.size = info_box.custom_minimum_size
	var box_style := g._panel(Color(0.06, 0.12, 0.16, 0.92), 8, accent)
	box_style.content_margin_left = 10; box_style.content_margin_right = 10
	box_style.content_margin_top = 4; box_style.content_margin_bottom = 4
	info_box.add_theme_stylebox_override("panel", box_style)
	info_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(info_box)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 2)
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_box.add_child(stack)

	stack.add_child(g._label(g.content.text(card.nameKey, g.lang) + (" +%d" % up_lvl if up_lvl > 0 else ""), 12, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	stack.add_child(g._label(g._kind_element_line(card), 10, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	var desc := g._label(g._card_description(card), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
	desc.custom_minimum_size.y = 48
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(desc)
	return tile

func _preview_energy_drain(cost: int) -> void:
	if not is_instance_valid(g) or g.combat == null:
		return
	var root: Control = g.get_node_or_null("BattleRoot")
	if not root:
		return
	var lbl: Label = root.find_child("EnergyValueLabel", true, false) as Label
	if not lbl:
		return
	var cur: int = int(g.combat.state.get("energy", 0))
	var remaining: int = cur - cost
	if remaining < 0:
		lbl.text = "%d" % remaining
		lbl.modulate = Color("ff6363")
	else:
		lbl.text = "%d->%d" % [cur, remaining]
		lbl.modulate = Color("ffd24d")

func _clear_energy_drain_preview() -> void:
	if not is_instance_valid(g) or g.combat == null:
		return
	var root: Control = g.get_node_or_null("BattleRoot")
	if not root:
		return
	var lbl: Label = root.find_child("EnergyValueLabel", true, false) as Label
	if not lbl:
		return
	lbl.text = str(int(g.combat.state.get("energy", 0)))
	lbl.modulate = Color.WHITE

func _spawn_radial_shockwave(center_pos: Vector2, wave_color: Color = Color("ffd700")) -> void:
	if g.overlay == null: return
	var wave := Control.new()
	wave.position = center_pos
	wave.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wave.z_index = 400
	var current_radius: Array[float] = [10.0]
	var current_alpha: Array[float] = [1.0]
	wave.draw.connect(func():
		var col := wave_color
		col.a = current_alpha[0]
		wave.draw_arc(Vector2.ZERO, current_radius[0], 0.0, TAU, 48, col, 6.0, true)
	)
	g.overlay.add_child(wave)
	var tw := wave.create_tween().set_parallel(true)
	tw.tween_method(func(r: float):
		current_radius[0] = r
		wave.queue_redraw()
	, 10.0, 360.0, g._battle_delay(0.4)).set_trans(Tween.TRANS_CIRC).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(a: float):
		current_alpha[0] = a
		wave.queue_redraw()
	, 1.0, 0.0, g._battle_delay(0.4)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(wave.queue_free)
	_shake_screen(6.0, 0.2)

func _flash_screen_bloom() -> void:
	if g.overlay == null: return
	var flash := ColorRect.new()
	flash.name = "FinisherScreenBloom"
	flash.color = Color(1.0, 0.96, 0.90, 0.45)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	flash.z_index = 460
	g.overlay.add_child(flash)
	var tw := flash.create_tween()
	tw.tween_property(flash, "modulate:a", 0.0, g._battle_delay(0.18)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_callback(flash.queue_free)

func _update_battle_parallax(delta_drag: Vector2) -> void:
	var bg_root := g.root.get_node_or_null("BattleBackgroundHolder") if (g.root and is_instance_valid(g.root)) else null
	if bg_root == null: return
	var stage_floor := bg_root.get_node_or_null("BattleArenaStageFloor") as Control
	if stage_floor:
		stage_floor.position.x = clampf(delta_drag.x * 0.02, -5.0, 5.0)
	var wash := bg_root.get_node_or_null("BattleTerrainWash") as Control
	if wash:
		wash.position.x = clampf(delta_drag.x * 0.015, -4.0, 4.0)

func _reset_battle_parallax() -> void:
	var bg_root := g.root.get_node_or_null("BattleBackgroundHolder") if (g.root and is_instance_valid(g.root)) else null
	if bg_root == null: return
	var stage_floor := bg_root.get_node_or_null("BattleArenaStageFloor") as Control
	if stage_floor:
		var tw := stage_floor.create_tween()
		tw.tween_property(stage_floor, "position:x", 0.0, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var wash := bg_root.get_node_or_null("BattleTerrainWash") as Control
	if wash:
		var tw := wash.create_tween()
		tw.tween_property(wash, "position:x", 0.0, 0.25).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _spawn_touch_ripple(pos: Vector2) -> void:
	if g.overlay == null: return
	var rip := Control.new()
	rip.position = pos
	rip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rip.z_index = 100
	var radius: Array[float] = [4.0]
	var alpha: Array[float] = [0.8]
	rip.draw.connect(func():
		rip.draw_arc(Vector2.ZERO, radius[0], 0.0, TAU, 32, Color(0.4, 0.8, 1.0, alpha[0]), 2.5, true)
	)
	g.overlay.add_child(rip)
	var tw := rip.create_tween().set_parallel(true)
	tw.tween_method(func(r: float): radius[0] = r; rip.queue_redraw(), 4.0, 32.0, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(a: float): alpha[0] = a; rip.queue_redraw(), 0.8, 0.0, 0.35)
	tw.chain().tween_callback(rip.queue_free)

func _show_boss_enrage_cinematic(enemy_idx: int = 0, quote_text: String = "") -> void:
	if g.overlay == null: return
	var cutin := Control.new()
	cutin.name = "BossEnrageCutin"
	cutin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cutin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cutin.z_index = 460
	g.overlay.add_child(cutin)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.01, 0.05, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cutin.add_child(dim)

	var slash_bar := Panel.new()
	slash_bar.custom_minimum_size = Vector2(g.MAP_WIDTH, 96)
	slash_bar.size = slash_bar.custom_minimum_size
	slash_bar.position = Vector2(0, 356)
	var s_style := g._panel(Color(0.25, 0.04, 0.04, 0.95), 0, Color("ff2222"))
	s_style.border_width_top = 3; s_style.border_width_bottom = 3
	slash_bar.add_theme_stylebox_override("panel", s_style)
	cutin.add_child(slash_bar)

	var title_lbl := g._label(g.t("ui.boss_phase_2_banner"), 22, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER)
	title_lbl.position = Vector2(16, 366)
	title_lbl.size = Vector2(g.MAP_WIDTH - 32, 34)
	cutin.add_child(title_lbl)

	var sub_text: String = quote_text if not quote_text.is_empty() else g.t("ui.boss_phase2_enrage_quote")
	var sub_lbl := g._label(sub_text, 11, Color("ff8a8a"), HORIZONTAL_ALIGNMENT_CENTER, true)
	sub_lbl.name = "BossEnrageQuoteLabel"
	sub_lbl.position = Vector2(16, 402)
	sub_lbl.size = Vector2(g.MAP_WIDTH - 32, 42)
	sub_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cutin.add_child(sub_lbl)

	var box: Control = null
	for b in g.enemy_boxes:
		if b and is_instance_valid(b) and int(b.get_meta("enemy_index")) == enemy_idx:
			box = b; break
	if box:
		var p := CPUParticles2D.new()
		p.name = "BossEnrageAura"
		p.position = box.global_position + box.size * 0.5
		p.amount = 32
		p.lifetime = 0.8
		p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
		p.emission_rect_extents = box.size * 0.4
		p.gravity = Vector2(0, -90)
		p.color = Color(0.95, 0.15, 0.35, 0.85)
		p.scale_amount_min = 3.0
		p.scale_amount_max = 6.0
		g.overlay.add_child(p)
		var p_tw := p.create_tween()
		p_tw.tween_interval(1.8)
		p_tw.tween_property(p, "modulate:a", 0.0, 0.5)
		p_tw.tween_callback(p.queue_free)

	var tw := cutin.create_tween()
	tw.tween_property(cutin, "modulate:a", 1.0, 0.12)
	tw.tween_interval(0.40)
	tw.tween_property(cutin, "modulate:a", 0.0, 0.22)
	tw.tween_callback(cutin.queue_free)

func _spawn_ultimate_cinematic(hero_class: String, ult_name: String) -> void:
	if g.overlay == null: return
	var cinem := Panel.new()
	cinem.name = "UltimateCinematic"
	cinem.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cinem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cinem.z_index = 500
	var cinem_style := StyleBoxFlat.new()
	cinem_style.bg_color = Color(0.0, 0.0, 0.0, 0.65)
	cinem.add_theme_stylebox_override("panel", cinem_style)

	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 8)
	cinem.add_child(vbox)

	var title_lbl := g._label(g.t("ui.ultimate_cinematic_banner"), 20, Color("facc15"), HORIZONTAL_ALIGNMENT_CENTER)
	vbox.add_child(title_lbl)
	var ult_lbl := g._label(ult_name, 32, Color("fff1b8"), HORIZONTAL_ALIGNMENT_CENTER)
	vbox.add_child(ult_lbl)

	g.overlay.add_child(cinem)
	_shake_screen(12.0, 0.4)
	_camera_punch(1.04, 0.25)
	_spawn_radial_shockwave(Vector2(g.MAP_WIDTH * 0.5, 422.0), Color("facc15"))
	g.play_sfx("ultimate", 0.03, 1.0)
	g._haptic("heavy")

	var tw := cinem.create_tween()
	cinem.tree_exited.connect(tw.kill)
	cinem.modulate.a = 0.0
	tw.tween_property(cinem, "modulate:a", 1.0, g._battle_delay(0.2))
	tw.tween_interval(g._battle_delay(0.5))
	tw.tween_property(cinem, "modulate:a", 0.0, g._battle_delay(0.25))
	tw.tween_callback(cinem.queue_free)

func _cast_hero_ultimate(target_index: int = 0) -> void:
	if g.resolving or g.combat == null or g.combat.state.phase != "player" or not g.combat.can_cast_ultimate():
		return
	var hero_class: String = str(g.combat.state.get("hero_class", "fox_spirit"))
	var ult_info: Dictionary = g.content.HERO_ULTIMATES.get(hero_class, {})
	var ult_name: String = str(ult_info.get("name_en" if g.lang == "en" else "name_zh", g.t("ui.cast_ultimate")))
	g.combat.cast_ultimate(target_index)
	show_battle()
	_spawn_ultimate_cinematic(hero_class, ult_name)

func _shake_screen(intensity: float, duration := 0.24) -> void:
	if g.root == null: return
	var origin := g.root.position
	var shake := g.root.create_tween()
	var steps := 5
	for i in steps:
		var falloff: float = intensity * (1.0 - float(i) / float(steps))
		var offset := Vector2(randf_range(-falloff, falloff), randf_range(-falloff, falloff))
		shake.tween_property(g.root, "position", origin + offset, duration / float(steps))
	shake.tween_property(g.root, "position", origin, duration / float(steps))

func _camera_punch(intensity: float = 1.035, duration := 0.14) -> void:
	if g.root == null: return
	if bool(g.profile.get("reduce_motion", false)): return
	g.root.pivot_offset = g.root.size / 2.0 if g.root.size != Vector2.ZERO else Vector2(240, 427)
	var punch := g.root.create_tween()
	punch.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	punch.tween_property(g.root, "scale", Vector2(intensity, intensity), duration * 0.35)
	punch.tween_property(g.root, "scale", Vector2.ONE, duration * 0.65)

func _micro_hit_stop(freeze_time: float = 0.07) -> void:
	if bool(g.profile.get("reduce_motion", false)): return
	if Engine.time_scale != 1.0: return
	if g.get_tree() == null: return
	Engine.time_scale = 0.15
	g.get_tree().create_timer(freeze_time, true, false, true).timeout.connect(func():
		Engine.time_scale = 1.0
	)

func _target_ring(hot: bool) -> StyleBoxFlat:
	var ring := g._panel(Color(1.0, 0.86, 0.42, 0.22 if hot else 0.08), 14, Color(1.0, 0.92, 0.55, 1.0) if hot else Color(1.0, 0.86, 0.42, 0.7))
	var width := 3 if hot else 2
	ring.border_width_left = width; ring.border_width_right = width
	ring.border_width_top = width; ring.border_width_bottom = width
	return ring

# Shows every legal target for the card currently in play, so you can see what you may aim
# at before you get there rather than discovering it by dragging over each enemy.
func _show_valid_targets(mode: String) -> void:
	for box in g.enemy_boxes:
		if box == null or not is_instance_valid(box): continue
		var glow: Control = box.get_node_or_null("TargetGlow")
		if glow == null: continue
		var alive: bool = g.combat != null and g.combat.state.enemies[int(box.get_meta("enemy_index"))].health > 0
		glow.visible = mode == "enemy" and alive
		glow.add_theme_stylebox_override("panel", _target_ring(false))
	var player_glow: Control = g.root.find_child("PlayerTargetGlow", true, false) as Control
	if player_glow: player_glow.visible = mode == "self"

func _clear_valid_targets() -> void:
	_show_valid_targets("")
	for box in g.enemy_boxes:
		if box and is_instance_valid(box):
			var sprite: Node2D = box.get_node_or_null("MonsterSprite") as Node2D
			if sprite: sprite.modulate = Color.WHITE
			var seal: Control = box.get_node_or_null("LethalExecuteSeal")
			if seal: seal.visible = false
			var reticle: Node = box.get_node_or_null("TargetLockReticle")
			if reticle: reticle.queue_free()

func _set_enemy_targeted(enemy_index: int, targeted: bool) -> void:
	for box in g.enemy_boxes:
		if box and is_instance_valid(box) and int(box.get_meta("enemy_index")) == enemy_index:
			var glow: Control = box.get_node_or_null("TargetGlow")
			if glow and glow.visible: glow.add_theme_stylebox_override("panel", _target_ring(targeted))
			# Brighten rather than enlarge: the old 1.08x jump read as the model popping.
			var sprite: Node2D = box.get_node_or_null("MonsterSprite") as Node2D
			if sprite: sprite.modulate = Color(1.35, 1.3, 1.15) if targeted else Color.WHITE
			var is_lethal := false
			if targeted and g.combat and g.combat.state and g.selected_card >= 0 and g.selected_card < g.combat.state.hand.size():
				var card_dict: Dictionary = g.content.card(str(g.combat.state.hand[g.selected_card].card_id))
				var pred := _predict_damage(card_dict, enemy_index)
				is_lethal = bool(pred.lethal)
			var seal: Control = box.get_node_or_null("LethalExecuteSeal")
			if seal:
				seal.visible = is_lethal
			var reticle: Control = box.get_node_or_null("TargetLockReticle") as Control
			if targeted:
				if reticle == null:
					reticle = TargetLockReticleScript.new()
					reticle.name = "TargetLockReticle"
					box.add_child(reticle)
				reticle.set("is_lethal", is_lethal)
				reticle.visible = true
			else:
				if reticle: reticle.queue_free()

# Stays synchronous so callers get a real bool back; the animation runs in _resolve_play.
func _attempt_play_card(hand_index: int, target: int) -> bool:
	if g.combat == null or g.combat.state.phase != "player" or g.resolving: return false
	var card_id: String = str(g.combat.state.hand[hand_index].card_id) if hand_index < g.combat.state.hand.size() else ""
	var card: Dictionary = g.content.card(card_id)
	var before: Array = []
	for enemy in g.combat.state.enemies: before.append(int(enemy.health))
	var player_shield_before: int = int(g.combat.state.player.shield)
	var player_health_before: int = int(g.combat.state.player.health)
	var player_focus_before: int = int(g.combat.state.player.get("focus", 0))
	var player_strength_before: int = int(g.combat.state.player.get("strength", 0))
	if not g.combat.play(hand_index, target):
		g._toast(g.t("ui.target_invalid"))
		return false
	g.play_sfx("card_play")
	g.selected_card = -1
	g.resolving = true
	_resolve_play(hand_index, before, player_shield_before, player_health_before, player_focus_before, player_strength_before, card)
	return true

func _resolve_play(hand_index: int, before: Array, player_shield_before: int = 0, player_health_before: int = 0, player_focus_before: int = 0, player_strength_before: int = 0, card: Dictionary = {}) -> void:
	# Captured before any await below, so a battle_session bump from _leave_battle() (a loss or
	# a manual retreat reached while this coroutine is still mid-animation) or begin_battle() (a
	# new battle already started) can be told apart from "still the same battle" once this
	# resumes — see the guard right before show_battle() and battle_session's own comment in
	# game.gd for what this prevents.
	var session: int = g.battle_session
	_dismiss_first_card_drag_hint()
	g.last_played_card_id = str(card.get("id", ""))

	# Shockwave on high-cost / capstone cards (Phase 13)
	var rarity_lc: String = str(card.get("rarity", "")).to_lower()
	if int(card.get("cost", 0)) >= 3 or rarity_lc in ["rare", "capstone", "legendary"]:
		var p_node: Node2D = g.get_tree().root.find_child("PlayerSprite", true, false) as Node2D
		var p_pos: Vector2 = p_node.global_position if p_node and is_instance_valid(p_node) else Vector2(200, 360)
		_spawn_radial_shockwave(p_pos, Color("f59e0b") if rarity_lc in ["capstone", "legendary"] else Color("38bdf8"))

	# 0. The just-played card flies off to the discard pile — fire-and-forget, so it plays
	# out alongside everything below rather than delaying it.
	_animate_card_to_discard(hand_index)

	# 0.5. Hero Signature Action Animation (lunge charge / weapon swing / shadow dash / staff wave)
	if not card.is_empty():
		await _animate_player_action(card)
		if g.battle_session != session or g.combat == null or g.combat.state == null: return

	# 1. Shield Gain Animation (Spirit Aegis Crest -> Character -> Barrier Ring)
	if g.combat == null or g.combat.state == null: return
	var player_shield_after: int = int(g.combat.state.player.shield)
	var shield_gained: int = player_shield_after - player_shield_before
	if shield_gained > 0:
		if not g.last_played_card_id.is_empty():
			g.battle_telemetry.card_impact[g.last_played_card_id] = int(g.battle_telemetry.card_impact.get(g.last_played_card_id, 0)) + shield_gained
		await _animate_player_shield_gain(shield_gained)
		if g.battle_session != session or g.combat == null or g.combat.state == null: return

	# 2. Heal Animation (Jade Celestial Lotus)
	var player_health_after: int = int(g.combat.state.player.health)
	var health_gained: int = player_health_after - player_health_before
	if health_gained > 0:
		await _animate_player_heal(health_gained)
		if g.battle_session != session or g.combat == null or g.combat.state == null: return

	# 3. Focus / Strength Buff Animation (Ascending Golden Qi Pillar)
	var focus_gained: int = int(g.combat.state.player.get("focus", 0)) - player_focus_before
	var strength_gained: int = int(g.combat.state.player.get("strength", 0)) - player_strength_before
	if focus_gained > 0:
		var focus_text: String = "+%d %s" % [focus_gained, g.t("status.focus.name")]
		await _animate_player_buff(focus_text)
		if g.battle_session != session or g.combat == null or g.combat.state == null: return
	elif strength_gained > 0:
		var str_text: String = "+%d %s" % [strength_gained, g.t("status.strength.name")]
		await _animate_player_buff(str_text)
		if g.battle_session != session or g.combat == null or g.combat.state == null: return

	# 4. Attack Slashes & Hits on Enemies (Curved Blade Arc / Beast Claws)
	var card_id: String = str(card.get("id", ""))
	for i in g.combat.state.enemies.size():
		if g.battle_session != session or g.combat == null or g.combat.state == null: return
		if i < before.size() and i < g.combat.state.enemies.size() and before[i] > g.combat.state.enemies[i].health:
			_spawn_card_cast_beam(Vector2(195, 620), i, card)
			_animate_attack_slash(i, card_id)
			await g.get_tree().create_timer(g._battle_delay(0.14)).timeout
			if g.battle_session != session or g.combat == null or g.combat.state == null: return
			# The condition above ran before the two awaits between it and here, and the live enemy
			# list can shrink in the meantime: the loop bound was evaluated once on entry, so an
			# enemy that died and was removed while this iteration was animating leaves `i` past
			# the end of g.combat.state.enemies. Indexing it then raises "Invalid access of index
			# 'N' on a base object of type: 'Array'". Observed intermittently in ui_smoke's
			# auto-battle run (2026-09-21), where every check still passed but the SCRIPT ERROR
			# aborted ./run_tests.sh and so blocked a release. `before` is a snapshot built by the
			# caller and cannot shrink, but it is re-checked alongside for the same reason.
			if i >= before.size() or i >= g.combat.state.enemies.size():
				continue
			await _animate_enemy_hit(i, before[i] - g.combat.state.enemies[i].health, g.combat.state.enemies[i].health <= 0)
			if g.battle_session != session or g.combat == null or g.combat.state == null: return
			await g.get_tree().create_timer(g._battle_delay(0.20)).timeout
			if g.battle_session != session or g.combat == null or g.combat.state == null: return

	await g.get_tree().create_timer(g._battle_delay(0.25)).timeout
	# The battle this coroutine was resolving a card for is gone (a loss, a manual retreat, or
	# a new battle already started while we were mid-animation) — show_battle() unconditionally
	# wipes whatever screen is current, so calling it here would redraw this abandoned battle
	# over the player's new location. _leave_battle()/begin_battle() already reset g.resolving
	# themselves, so there is nothing left for this stale call to finish.
	if g.battle_session != session or g.combat == null or g.combat.state == null: return
	show_battle()
	await _maybe_end_turn()
	if g.battle_session != session or g.combat == null or g.combat.state == null: return
	g.resolving = false
	# Auto-Battle's real re-trigger point. show_battle()'s own internal check (its
	# "if g.auto_battle_active: _maybe_step_auto_battle()" branch) fires from *inside* this
	# same _resolve_play() call (via the show_battle() call two lines up, and again from
	# within _maybe_end_turn()'s _enemy_turn() when a turn ends) — at both of those points
	# g.resolving is still true, so _maybe_step_auto_battle()'s own guard clause always bails
	# immediately. Nothing else ever called it again afterward, so auto-battle only ever
	# played the one card kicked off from begin_battle()'s initial call (made before resolving
	# is ever set true). This line is the fix: only once resolving is actually false again —
	# meaning the previous card's animation and any resulting turn-end/enemy-turn have fully
	# settled — do we check whether to play the next card. The combat/phase checks are
	# redundant with _maybe_step_auto_battle()'s own guard clause but cheap and explicit about
	# why this call site in particular needs them: this fires after a battle-ending animation,
	# so combat may already be null or past the player's turn by the time this line runs.
	if g.auto_battle_active and g.combat != null and g.combat.state.phase == "player":
		_maybe_step_auto_battle()

func _animate_player_action(card: Dictionary) -> void:
	if g.overlay == null or g.get_tree() == null: return
	var player_sprite: Node2D = g.root.find_child("PlayerSprite", true, false) as Node2D
	if player_sprite == null or not is_instance_valid(player_sprite): return

	var hero_id: String = str(g.profile.hero_class)
	var kind: String = str(card.get("kind", "Skill"))
	var origin: Vector2 = player_sprite.position
	var base_scale: float = float(player_sprite.get_meta("base_scale", 1.0))
	var dur: float = g._battle_delay(0.68)
	var tween := player_sprite.create_tween()

	if kind == "Attack":
		match hero_id:
			"fox_spirit":
				# Step forward, tail fan-out, and spirit orb missile strike!
				tween.tween_property(player_sprite, "position:x", origin.x + 38.0, dur * 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 8.0, dur * 0.35)
				var t_spring = player_sprite.get_meta("tail_spring", null)
				if t_spring and is_instance_valid(t_spring) and t_spring.has_method("apply_impulse"):
					t_spring.apply_impulse(Vector2(-42.0, -12.0))
					t_spring.apply_angular_impulse(-45.0)
				else:
					var tail: Node2D = player_sprite.get_meta("rig_tail", null) as Node2D
					if tail and is_instance_valid(tail):
						var tail_tween := tail.create_tween()
						tail_tween.tween_property(tail, "rotation_degrees", 26.0, dur * 0.35).set_trans(Tween.TRANS_QUAD)
						tail_tween.tween_interval(dur * 0.16)
						tail_tween.tween_property(tail, "rotation_degrees", 0.0, dur * 0.49).set_trans(Tween.TRANS_ELASTIC)
				var orb: Node2D = player_sprite.get_meta("rig_orb", null) as Node2D
				if orb and is_instance_valid(orb):
					var orb_base: Vector2 = orb.get_meta("base_pos", orb.position)
					var orb_tween := orb.create_tween()
					orb_tween.tween_property(orb, "position", Vector2(orb_base.x + 105.0, orb_base.y - 10.0), dur * 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
					orb_tween.parallel().tween_property(orb, "modulate", Color(2.4, 1.8, 1.0), dur * 0.35)
					orb_tween.parallel().tween_property(orb, "rotation_degrees", orb.rotation_degrees + 180.0, dur * 0.35)
					# Apex hold for visible impact
					orb_tween.tween_interval(dur * 0.16)
					orb_tween.tween_property(orb, "position", orb_base, dur * 0.49).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
					orb_tween.parallel().tween_property(orb, "modulate", Color.WHITE, dur * 0.49)
				# Hero strike apex hold
				tween.tween_interval(dur * 0.16)
				tween.tween_property(player_sprite, "position", origin, dur * 0.49).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 0.0, dur * 0.49)
			"stone_sentinel":
				# Heavy ancient shield/hammer charge & ground stomp
				tween.tween_property(player_sprite, "position:x", origin.x - 16.0, dur * 0.32).set_trans(Tween.TRANS_QUAD)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", -12.0, dur * 0.32)
				tween.parallel().tween_property(player_sprite, "scale", Vector2(base_scale * 1.10, base_scale * 0.90), dur * 0.32)
				tween.tween_property(player_sprite, "position:x", origin.x + 52.0, dur * 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 16.0, dur * 0.24)
				tween.parallel().tween_property(player_sprite, "scale", Vector2(base_scale * 0.90, base_scale * 1.18), dur * 0.24)
				tween.tween_callback(func():
					_shake_screen(3.8)
					g._haptic("heavy"))
				# Impact hold
				tween.tween_interval(dur * 0.16)
				tween.tween_property(player_sprite, "position", origin, dur * 0.44).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 0.0, dur * 0.44)
				tween.parallel().tween_property(player_sprite, "scale", Vector2.ONE * base_scale, dur * 0.44)
			"shadow_stalker":
				# Shadow Dash: phase forward, strike with twin shadow blades, shadow-step back!
				tween.tween_property(player_sprite, "modulate:a", 0.30, dur * 0.26)
				tween.parallel().tween_property(player_sprite, "position:x", origin.x + 65.0, dur * 0.26).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 14.0, dur * 0.26)
				tween.tween_callback(func(): g._haptic("tap"))
				# Apex strike hold
				tween.tween_interval(dur * 0.18)
				tween.tween_property(player_sprite, "modulate:a", 1.0, dur * 0.40)
				tween.parallel().tween_property(player_sprite, "position", origin, dur * 0.40).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 0.0, dur * 0.40)
			"miasma_witch":
				# Staff sweep & emerald poison surge!
				tween.tween_property(player_sprite, "rotation_degrees", -20.0, dur * 0.32).set_trans(Tween.TRANS_SINE)
				tween.parallel().tween_property(player_sprite, "modulate", Color(0.9, 1.8, 1.1), dur * 0.32)
				tween.tween_property(player_sprite, "position:x", origin.x + 38.0, dur * 0.26).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 22.0, dur * 0.26)
				tween.parallel().tween_property(player_sprite, "modulate", Color(1.3, 2.6, 1.5), dur * 0.26)
				# Mist dispersion hold
				tween.tween_interval(dur * 0.16)
				tween.tween_property(player_sprite, "position", origin, dur * 0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 0.0, dur * 0.42)
				tween.parallel().tween_property(player_sprite, "modulate", Color.WHITE, dur * 0.42)
			_:
				tween.tween_property(player_sprite, "position:x", origin.x + 38.0, dur * 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 8.0, dur * 0.35)
				tween.tween_interval(dur * 0.16)
				tween.tween_property(player_sprite, "position", origin, dur * 0.49).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
				tween.parallel().tween_property(player_sprite, "rotation_degrees", 0.0, dur * 0.49)
	else:
		# Non-attack cards (Defend / Skill / Power)
		var cid: String = str(card.get("id", ""))
		var is_defense := cid.contains("ward") or cid.contains("hide") or cid.contains("barrier") or cid.contains("guard")
		if is_defense:
			# Defensive turtle squash & barrier pulse
			if player_sprite.has_meta("tail_spring"):
				var t_spring = player_sprite.get_meta("tail_spring")
				if t_spring and is_instance_valid(t_spring) and t_spring.has_method("apply_impulse"):
					t_spring.apply_impulse(Vector2(-18.0, 10.0))
					t_spring.apply_angular_impulse(25.0)
			tween.tween_property(player_sprite, "position:x", origin.x - 12.0, dur * 0.35).set_trans(Tween.TRANS_QUAD)
			tween.parallel().tween_property(player_sprite, "scale", Vector2(base_scale * 1.18, base_scale * 0.86), dur * 0.35)
			tween.parallel().tween_property(player_sprite, "modulate", Color(1.2, 1.8, 2.4), dur * 0.35)
			tween.tween_interval(dur * 0.18)
			tween.tween_property(player_sprite, "position", origin, dur * 0.47).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
			tween.parallel().tween_property(player_sprite, "scale", Vector2.ONE * base_scale, dur * 0.47)
			tween.parallel().tween_property(player_sprite, "modulate", Color.WHITE, dur * 0.47)
		else:
			# Levitate & energy surge
			if player_sprite.has_meta("tail_spring"):
				var t_spring = player_sprite.get_meta("tail_spring")
				if t_spring and is_instance_valid(t_spring) and t_spring.has_method("apply_impulse"):
					t_spring.apply_impulse(Vector2(0.0, 22.0))
					t_spring.apply_angular_impulse(-18.0)
			tween.tween_property(player_sprite, "position:y", origin.y - 20.0, dur * 0.38).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			tween.parallel().tween_property(player_sprite, "scale", Vector2(base_scale * 0.92, base_scale * 1.18), dur * 0.38)
			tween.parallel().tween_property(player_sprite, "modulate", Color(1.8, 1.5, 2.2), dur * 0.38)
			tween.tween_interval(dur * 0.18)
			tween.tween_property(player_sprite, "position", origin, dur * 0.44).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			tween.parallel().tween_property(player_sprite, "scale", Vector2.ONE * base_scale, dur * 0.44)
			tween.parallel().tween_property(player_sprite, "modulate", Color.WHITE, dur * 0.44)

	await tween.finished
	player_sprite.position = origin
	player_sprite.scale = Vector2.ONE * base_scale
	player_sprite.rotation_degrees = 0.0
	player_sprite.modulate = Color.WHITE

func _animate_attack_slash(enemy_index: int, card_id: String) -> void:
	g.play_sfx("attack_slash")
	if g.overlay == null or g.get_tree() == null: return
	var box: Control = null
	for candidate in g.enemy_boxes:
		if candidate and is_instance_valid(candidate) and int(candidate.get_meta("enemy_index")) == enemy_index:
			box = candidate
			break
	if box == null: return

	var sprite: Node2D = box.get_node_or_null("MonsterSprite") as Node2D
	# Hit point: target MonsterSprite chest directly
	var enemy_pos: Vector2 = sprite.global_position if (sprite and is_instance_valid(sprite)) else (box.global_position + Vector2(box.size.x / 2.0, 66.0))
	var is_claw: bool = card_id.contains("claw") or card_id.contains("ember") or card_id.contains("wild")
	var vfx_path := "res://assets/vfx/spirit_claw_scratch.png" if is_claw else "res://assets/vfx/spirit_slash_arc.png"
	if not ResourceLoader.exists(vfx_path): return

	var slash := Sprite2D.new()
	slash.name = "AnimSlashVFX"
	slash.texture = load(vfx_path)
	var start_offset := Vector2(-28.0, -22.0)
	var end_offset := Vector2(22.0, 16.0)
	slash.position = enemy_pos + start_offset
	slash.z_index = 380
	slash.scale = Vector2(0.06, 0.06)
	slash.rotation_degrees = -32.0 if not is_claw else -15.0
	slash.modulate = Color(2.0, 1.7, 1.2, 1.0) if not is_claw else Color(2.2, 0.8, 0.3, 1.0)
	g.overlay.add_child(slash)

	var dur_slash: float = g._battle_delay(0.55)
	var tween := slash.create_tween().set_parallel(true)
	var target_scale := 0.36 if is_claw else 0.32
	tween.tween_property(slash, "position", enemy_pos + end_offset, dur_slash).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(slash, "scale", Vector2(target_scale, target_scale), dur_slash).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(slash, "rotation_degrees", slash.rotation_degrees + (24.0 if is_claw else 32.0), dur_slash)
	tween.tween_property(slash, "modulate:a", 0.0, dur_slash * 0.45).set_delay(dur_slash * 0.55)

	# Radial hit spark burst at chest impact
	if ResourceLoader.exists("res://assets/vfx/spirit_slash_arc.png"):
		var burst := Sprite2D.new()
		burst.name = "AnimHitBurst"
		burst.texture = load("res://assets/vfx/spirit_slash_arc.png")
		burst.position = enemy_pos
		burst.z_index = 385
		burst.scale = Vector2(0.04, 0.04)
		burst.rotation_degrees = 45.0
		burst.modulate = Color(2.5, 2.2, 1.5, 0.95)
		g.overlay.add_child(burst)
		var b_tween := burst.create_tween().set_parallel(true)
		b_tween.tween_property(burst, "scale", Vector2(0.22, 0.22), dur_slash * 0.55).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		b_tween.tween_property(burst, "modulate:a", 0.0, dur_slash * 0.45).set_delay(dur_slash * 0.35)
		b_tween.chain().tween_callback(burst.queue_free)

	await tween.finished
	slash.queue_free()

func _animate_player_heal(amount: int) -> void:
	g.play_sfx("heal")
	if g.overlay == null or g.get_tree() == null: return
	var player_node: Sprite2D = g.get_tree().root.find_child("PlayerSprite", true, false) as Sprite2D
	if player_node == null or not is_instance_valid(player_node): return

	var target_pos: Vector2 = player_node.global_position
	g._haptic("light")

	if ResourceLoader.exists("res://assets/vfx/spirit_heal_lotus.png"):
		var lotus := Sprite2D.new()
		lotus.name = "AnimHealLotus"
		lotus.texture = load("res://assets/vfx/spirit_heal_lotus.png")
		lotus.position = target_pos
		lotus.scale = Vector2(0.02, 0.02)
		lotus.z_index = 360
		lotus.modulate = Color(1.2, 1.6, 1.3, 0.9)
		g.overlay.add_child(lotus)

		var dur: float = g._battle_delay(0.60)
		var tween := lotus.create_tween().set_parallel(true)
		tween.tween_property(lotus, "scale", Vector2(0.18, 0.18), dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(lotus, "rotation_degrees", 75.0, dur)
		tween.tween_property(lotus, "modulate:a", 0.0, dur * 0.4).set_delay(dur * 0.6)
		tween.chain().tween_callback(lotus.queue_free)

	_flash_hit(player_node, Color("80ffc0"))
	var base_scale: float = float(player_node.get_meta("base_scale", 1.0))
	var swell := player_node.create_tween()
	swell.tween_property(player_node, "scale", Vector2(base_scale * 1.10, base_scale * 1.10), g._battle_delay(0.20)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	swell.tween_property(player_node, "scale", Vector2.ONE * base_scale, g._battle_delay(0.28)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	var popup := g._label("+%d ♥" % amount, 36, Color("80ffb0"), HORIZONTAL_ALIGNMENT_CENTER)
	popup.position = target_pos - Vector2(60, 40)
	popup.size = Vector2(120, 40)
	popup.z_index = 380
	popup.scale = Vector2(0.4, 0.4)
	popup.pivot_offset = Vector2(60, 20)
	popup.add_theme_color_override("font_outline_color", Color(0.02, 0.14, 0.05, 0.95))
	popup.add_theme_constant_override("outline_size", 6)
	g.overlay.add_child(popup)
	var pop_punch := popup.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop_punch.tween_property(popup, "scale", Vector2(1.30, 1.30), g._battle_delay(0.16))
	pop_punch.tween_property(popup, "scale", Vector2(1.10, 1.10), g._battle_delay(0.10))
	var pop_fade := popup.create_tween()
	pop_fade.tween_interval(g._battle_delay(0.50))
	pop_fade.tween_property(popup, "position:y", target_pos.y - 65.0, g._battle_delay(0.45)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	pop_fade.parallel().tween_property(popup, "modulate:a", 0.0, g._battle_delay(0.45))
	pop_fade.tween_callback(popup.queue_free)
	await g.get_tree().create_timer(g._battle_delay(0.50)).timeout

func _animate_player_buff(text: String) -> void:
	g.play_sfx("buff")
	if g.overlay == null or g.get_tree() == null: return
	var player_node: Sprite2D = g.get_tree().root.find_child("PlayerSprite", true, false) as Sprite2D
	if player_node == null or not is_instance_valid(player_node): return

	var target_pos: Vector2 = player_node.global_position
	g._haptic("light")

	if ResourceLoader.exists("res://assets/vfx/spirit_buff_pillar.png"):
		var pillar := Sprite2D.new()
		pillar.name = "AnimBuffPillar"
		pillar.texture = load("res://assets/vfx/spirit_buff_pillar.png")
		pillar.position = target_pos + Vector2(0, -10)
		pillar.scale = Vector2(0.04, 0.01)
		pillar.z_index = 360
		pillar.modulate = Color(1.5, 1.3, 0.8, 0.95)
		g.overlay.add_child(pillar)

		var dur: float = g._battle_delay(0.65)
		var tween := pillar.create_tween().set_parallel(true)
		tween.tween_property(pillar, "scale", Vector2(0.15, 0.24), dur * 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(pillar, "position:y", target_pos.y - 50.0, dur)
		tween.tween_property(pillar, "modulate:a", 0.0, dur * 0.4).set_delay(dur * 0.6)
		tween.chain().tween_callback(pillar.queue_free)

	_flash_hit(player_node, Color("ffe066"))
	var base_scale: float = float(player_node.get_meta("base_scale", 1.0))
	var swell := player_node.create_tween()
	swell.tween_property(player_node, "scale", Vector2(base_scale * 1.14, base_scale * 1.14), g._battle_delay(0.22)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	swell.tween_property(player_node, "scale", Vector2.ONE * base_scale, g._battle_delay(0.30)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	var popup := g._label(text, 32, Color("ffe066"), HORIZONTAL_ALIGNMENT_CENTER)
	popup.position = target_pos - Vector2(70, 40)
	popup.size = Vector2(140, 40)
	popup.z_index = 380
	popup.scale = Vector2(0.4, 0.4)
	popup.pivot_offset = Vector2(70, 20)
	popup.add_theme_color_override("font_outline_color", Color(0.16, 0.12, 0.02, 0.95))
	popup.add_theme_constant_override("outline_size", 6)
	g.overlay.add_child(popup)
	var pop_punch := popup.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop_punch.tween_property(popup, "scale", Vector2(1.25, 1.25), g._battle_delay(0.16))
	pop_punch.tween_property(popup, "scale", Vector2(1.05, 1.05), g._battle_delay(0.10))
	var pop_fade := popup.create_tween()
	pop_fade.tween_interval(g._battle_delay(0.50))
	pop_fade.tween_property(popup, "position:y", target_pos.y - 65.0, g._battle_delay(0.45)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	pop_fade.parallel().tween_property(popup, "modulate:a", 0.0, g._battle_delay(0.45))
	pop_fade.tween_callback(popup.queue_free)
	await g.get_tree().create_timer(g._battle_delay(0.50)).timeout

# Plays when an enemy's "curse" intent actually resolves (combat.gd's _execute_intent,
# reached via _enemy_turn()'s end_turn() call) — a sigil settling onto the player to mark the
# burn+discard-poisoning curse.gd just applied. spirit_curse_seal.png shipped with this
# session's VFX batch but was never wired to anything; the curse cards it depicts
# (decay_blight/void_curse) and the enemy curse intent that deals them out had no visual
# treatment before this.
func _animate_player_curse() -> void:
	if g.overlay == null or g.get_tree() == null: return
	var player_node: Sprite2D = g.get_tree().root.find_child("PlayerSprite", true, false) as Sprite2D
	if player_node == null or not is_instance_valid(player_node): return

	var target_pos: Vector2 = player_node.global_position
	g._haptic("light")

	if ResourceLoader.exists("res://assets/vfx/spirit_curse_seal.png"):
		var seal := Sprite2D.new()
		seal.name = "AnimCurseSeal"
		seal.texture = load("res://assets/vfx/spirit_curse_seal.png")
		seal.position = target_pos
		seal.rotation_degrees = -20.0
		seal.scale = Vector2(0.02, 0.02)
		seal.z_index = 360
		seal.modulate = Color(0.72, 1.0, 0.5, 0.0)
		g.overlay.add_child(seal)

		var dur: float = g._battle_delay(0.85)
		var tween := seal.create_tween().set_parallel(true)
		tween.tween_property(seal, "scale", Vector2(0.15, 0.15), dur * 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(seal, "modulate:a", 0.92, dur * 0.35)
		tween.tween_property(seal, "rotation_degrees", 25.0, dur).set_trans(Tween.TRANS_SINE)
		tween.tween_property(seal, "modulate:a", 0.0, dur * 0.35).set_delay(dur * 0.55)
		tween.chain().tween_callback(seal.queue_free)

	_flash_hit(player_node, Color("9fe066"))
	await g.get_tree().create_timer(g._battle_delay(0.40)).timeout

func _animate_player_shield_gain(amount: int) -> void:
	g.play_sfx("shield_gain")
	if g.overlay == null or g.get_tree() == null: return
	var player_node: Sprite2D = g.get_tree().root.find_child("PlayerSprite", true, false) as Sprite2D
	if player_node == null or not is_instance_valid(player_node): return

	var target_pos: Vector2 = player_node.global_position
	var origin_pos := Vector2(target_pos.x, target_pos.y + 220.0)

	g._haptic("light")

	# Step 1: 护甲展开 (Spirit Aegis Crest Manifests & Expands Open)
	var crest := Sprite2D.new()
	crest.name = "AnimShieldCrest"
	if ResourceLoader.exists("res://assets/vfx/spirit_shield_crest.png"):
		crest.texture = load("res://assets/vfx/spirit_shield_crest.png")
	crest.position = origin_pos
	var crest_tex_w: float = float(crest.texture.get_width()) if crest.texture else 1024.0
	var crest_scale_fix: float = 1024.0 / crest_tex_w
	crest.scale = Vector2(0.01, 0.01) * crest_scale_fix
	crest.modulate = Color(1.3, 1.3, 1.5, 0.0)
	crest.z_index = 350
	g.overlay.add_child(crest)

	var dur_open: float = g._battle_delay(0.42)
	var unfold := crest.create_tween().set_parallel(true)
	unfold.tween_property(crest, "scale", Vector2(0.09, 0.09) * crest_scale_fix, dur_open).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	unfold.tween_property(crest, "modulate:a", 1.0, dur_open * 0.7)
	unfold.tween_property(crest, "rotation_degrees", -6.0, dur_open)
	await unfold.finished

	await g.get_tree().create_timer(g._battle_delay(0.12)).timeout
	if not is_instance_valid(crest): return

	# Step 2: 护甲加到人物 (Streaks to Character and Snaps onto Chest)
	var dur_fly: float = g._battle_delay(0.42)
	var fly := crest.create_tween().set_parallel(true)
	fly.tween_property(crest, "position", target_pos, dur_fly).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	fly.tween_property(crest, "rotation_degrees", 0.0, dur_fly)
	fly.tween_property(crest, "scale", Vector2(0.068, 0.068) * crest_scale_fix, dur_fly)
	await fly.finished

	# Impact snap onto player
	if not is_instance_valid(player_node): return
	_flash_hit(player_node, Color("9fd8ff"))
	var base_scale: float = float(player_node.get_meta("base_scale", 1.0))
	var swell := player_node.create_tween()
	swell.tween_property(player_node, "scale", Vector2(base_scale * 1.10, base_scale * 1.10), g._battle_delay(0.20)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	swell.tween_property(player_node, "scale", Vector2.ONE * base_scale, g._battle_delay(0.28)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	g._haptic("impact")

	# Floating shield popup: vector GameIcon("shield") + "+X"
	var popup := HBoxContainer.new()
	popup.name = "ShieldGainPopup"
	popup.alignment = BoxContainer.ALIGNMENT_CENTER
	popup.add_theme_constant_override("separation", 4)
	popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popup.position = target_pos - Vector2(60, 40)
	popup.size = Vector2(120, 40)
	popup.z_index = 380
	popup.scale = Vector2(0.4, 0.4)
	popup.pivot_offset = Vector2(60, 20)
	var shield_icon := g._vector_icon("shield", 24.0, Color("9fd8ff"), "ShieldGainIcon")
	shield_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	popup.add_child(shield_icon)
	var popup_lbl := g._label("+%d" % amount, 32, Color("9fd8ff"), HORIZONTAL_ALIGNMENT_CENTER)
	popup_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popup_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.08, 0.18, 0.95))
	popup_lbl.add_theme_constant_override("outline_size", 6)
	popup.add_child(popup_lbl)
	g.overlay.add_child(popup)
	var pop_punch := popup.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop_punch.tween_property(popup, "scale", Vector2(1.30, 1.30), g._battle_delay(0.16))
	pop_punch.tween_property(popup, "scale", Vector2(1.10, 1.10), g._battle_delay(0.10))
	var pop_fade := popup.create_tween()
	pop_fade.tween_interval(g._battle_delay(0.50))
	pop_fade.tween_property(popup, "position:y", target_pos.y - 65.0, g._battle_delay(0.45)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	pop_fade.parallel().tween_property(popup, "modulate:a", 0.0, g._battle_delay(0.45))
	pop_fade.tween_callback(popup.queue_free)

	var fade_crest := crest.create_tween()
	fade_crest.tween_property(crest, "scale", Vector2(0.095, 0.095) * crest_scale_fix, g._battle_delay(0.15))
	fade_crest.parallel().tween_property(crest, "modulate:a", 0.0, g._battle_delay(0.15))
	fade_crest.tween_callback(crest.queue_free)

	# Step 3: 灵光结界圈展开保护住人物 (Protective Barrier Ring Bursts Outward Encircling Character)
	var ring := Sprite2D.new()
	ring.name = "AnimBarrierDeploy"
	if ResourceLoader.exists("res://assets/vfx/spirit_barrier_ring.png"):
		ring.texture = load("res://assets/vfx/spirit_barrier_ring.png")
	ring.position = target_pos
	ring.z_index = 360
	ring.scale = Vector2(0.02, 0.02)
	ring.modulate = Color(1.3, 1.3, 1.6, 0.95)
	g.overlay.add_child(ring)

	var dur_deploy: float = g._battle_delay(0.28)
	var final_scale: float = 90.0 / 512.0
	var ring_deploy := ring.create_tween().set_parallel(true)
	ring_deploy.tween_property(ring, "scale", Vector2(final_scale * 1.3, final_scale * 1.3), dur_deploy).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	ring_deploy.tween_property(ring, "rotation_degrees", 45.0, dur_deploy)
	await ring_deploy.finished

	var dur_settle: float = g._battle_delay(0.18)
	var ring_settle := ring.create_tween().set_parallel(true)
	ring_settle.tween_property(ring, "scale", Vector2(final_scale, final_scale), dur_settle).set_trans(Tween.TRANS_SINE)
	ring_settle.tween_property(ring, "modulate:a", 0.0, dur_settle)
	await ring_settle.finished
	ring.queue_free()

# Auto turn handoff: the turn ends itself once nothing in hand is affordable any more (either
# the hand is empty or every card costs more than remaining energy). A separate manual Pass
# button (`_pass_turn()`) also lets the player end a turn early with unspent cards.
func _maybe_end_turn() -> void:
	var session: int = g.battle_session
	var guard := 0
	while session == g.battle_session and g.combat != null and g.is_inside_tree() and g.combat.state.phase == "player" and guard < 12:
		guard += 1
		if _has_playable_card(): return
		if g.combat.state.hand.size() > 0: g._toast(g.t("ui.no_playable"))
		var prev_resolving: bool = g.resolving
		g.resolving = true
		await g.get_tree().create_timer(g._battle_delay(0.65)).timeout
		if session != g.battle_session: return
		if g.combat == null or not g.is_inside_tree() or g.combat.state.phase != "player":
			g.resolving = prev_resolving
			return
		await _enemy_turn()
		if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return

func _maybe_step_auto_battle() -> void:
	if not g.auto_battle_active or g.combat == null or g.combat.state.phase != "player" or g.resolving or auto_stepping:
		return
	auto_stepping = true
	await g.get_tree().create_timer(g._battle_delay(0.20)).timeout
	auto_stepping = false
	if not g.auto_battle_active or g.combat == null or g.combat.state.phase != "player" or g.resolving:
		return
	if g.combat.can_cast_ultimate():
		_cast_hero_ultimate(0)
		await g.get_tree().create_timer(g._battle_delay(0.20)).timeout
		if not g.auto_battle_active or g.combat == null or g.combat.state.phase != "player" or g.resolving:
			return
	var decision: Dictionary = g.combat.ai_best_play()
	var hand_idx: int = int(decision.get("hand_index", -1))
	var target_idx: int = int(decision.get("target_index", -1))
	if hand_idx >= 0:
		var played: bool = _attempt_play_card(hand_idx, target_idx)
		if not played:
			await _maybe_end_turn()
			if g.auto_battle_active and g.combat != null and g.combat.state.phase == "player" and not g.resolving:
				_maybe_step_auto_battle()
	else:
		await _maybe_end_turn()
		if g.auto_battle_active and g.combat != null and g.combat.state.phase == "player" and not g.resolving:
			_maybe_step_auto_battle()

func _animate_enemy_hit(enemy_index: int, amount: int, defeated: bool) -> void:
	if defeated:
		g.play_sfx("enemy_defeat")
	elif amount >= 15:
		g.play_sfx("attack_heavy")
	else:
		g.play_sfx("enemy_hit")
	var box: Control = null
	for candidate in g.enemy_boxes:
		if candidate and is_instance_valid(candidate) and int(candidate.get_meta("enemy_index")) == enemy_index:
			box = candidate
			break
	if box == null: return

	var text_color: Color = Color("ff4d3d") if defeated else (Color("ffd700") if amount >= 20 else Color("fff6cf"))
	var popup_text: String = g.tf("ui.crit_dmg_fmt", amount) if (amount >= 25 and not defeated) else ("−%d" % amount)
	var popup := g._label(popup_text, 44 if (defeated or amount >= 20) else 38, text_color, HORIZONTAL_ALIGNMENT_CENTER)
	popup.position = box.global_position + Vector2(box.size.x / 2.0 - 50.0, 26.0)
	popup.size = Vector2(100, 44)
	popup.z_index = 380
	popup.pivot_offset = Vector2(50, 22)
	popup.scale = Vector2(0.4, 0.4)
	popup.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.06, 0.95))
	popup.add_theme_constant_override("outline_size", 6)
	g.overlay.add_child(popup)

	var punch := popup.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	punch.tween_property(popup, "scale", Vector2(1.42, 1.42) if (defeated or amount >= 25) else Vector2(1.25, 1.25), g._battle_delay(0.14))
	punch.tween_property(popup, "scale", Vector2(1.10, 1.10), g._battle_delay(0.10))

	if defeated:
		_micro_hit_stop(0.08)
		_camera_punch(1.045, 0.18)
		_spawn_radial_shockwave(box.global_position + box.size * 0.5, Color("ff3b30"))
		_flash_screen_bloom()
		g._haptic("lethal")

	elif amount >= 25:
		_micro_hit_stop(0.06)
		_camera_punch(1.032, 0.15)
		g._haptic("crit")
	elif amount >= 15:
		_camera_punch(1.020, 0.12)
		g._haptic("heavy")
	else:
		g._haptic("hit")
	_shake_screen(10.0 if defeated else clampf(float(amount) * 0.55, 3.5, 8.5))

	var sprite: Node2D = box.get_node_or_null("MonsterSprite") as Node2D
	if sprite:
		# Initial white hit-stop flash on impact, then red damage tint
		_flash_hit(sprite, Color(2.5, 2.5, 2.5), g._battle_delay(0.12))
		# Powerful knockback recoil along attack diagonal (towards top-right)
		var orig_pos: Vector2 = sprite.position
		var base_scale: float = float(sprite.get_meta("base_scale", 1.0))
		var kb_offset := Vector2(18.0, -10.0) if not defeated else Vector2(28.0, -16.0)
		var kb_dur: float = g._battle_delay(0.42 if defeated else 0.34)

		var kb_tween := sprite.create_tween()
		kb_tween.tween_property(sprite, "position", orig_pos + kb_offset, kb_dur * 0.28).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		kb_tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 1.18, base_scale * 0.82), kb_dur * 0.28).set_trans(Tween.TRANS_QUAD)
		kb_tween.tween_interval(kb_dur * 0.12)
		kb_tween.tween_property(sprite, "position", orig_pos, kb_dur * 0.60).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
		kb_tween.parallel().tween_property(sprite, "scale", Vector2.ONE * base_scale, kb_dur * 0.60).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)

	# Bouncing parabolic trajectory
	var drift_x: float = randf_range(-22.0, 22.0)
	var float_tw := popup.create_tween()
	float_tw.tween_property(popup, "position:x", popup.position.x + drift_x, g._battle_delay(0.60)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	float_tw.parallel().tween_property(popup, "position:y", popup.position.y - 36.0, g._battle_delay(0.24)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	float_tw.chain().tween_property(popup, "position:y", popup.position.y - 18.0, g._battle_delay(0.28)).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	float_tw.parallel().tween_property(popup, "modulate:a", 0.0, g._battle_delay(0.28))

	if defeated:
		_spawn_dissolve_particles(box.global_position + box.size * 0.5)
		var def_tw := box.create_tween().set_parallel(true)
		def_tw.tween_interval(g._battle_delay(0.20))
		def_tw.chain().tween_property(box, "modulate:a", 0.0, g._battle_delay(0.45))
		def_tw.parallel().tween_property(box, "scale", Vector2(0.4, 0.4), g._battle_delay(0.45))

	await float_tw.finished
	popup.queue_free()
	if defeated and g.combat != null and g.combat.state.phase == "won":
		await _animate_finishing_blow(box, sprite)

func _spawn_dissolve_particles(center_pos: Vector2) -> void:
	if g.overlay == null: return
	var p := CPUParticles2D.new()
	p.position = center_pos
	p.emitting = true
	p.one_shot = true
	p.explosiveness = 0.85
	p.lifetime = 0.65
	p.amount = 28
	p.spread = 180.0
	p.initial_velocity_min = 60.0
	p.initial_velocity_max = 130.0
	p.gravity = Vector2(0, -50.0)
	p.scale_amount_min = 3.0
	p.scale_amount_max = 6.0
	p.color = Color(1.0, 0.82, 0.35, 0.9)
	g.overlay.add_child(p)
	var tw := p.create_tween()
	tw.tween_interval(0.7)
	tw.tween_callback(p.queue_free)

func _animate_finishing_blow(box: Control, sprite: Node2D) -> void:
	if g.overlay == null: return
	var session: int = g.battle_session
	var reduce_motion: bool = bool(g.profile.get("reduce_motion", false))
	g._haptic("lethal")
	_shake_screen(14.0, 0.45)

	var is_boss: bool = (g.current_stage % 5 == 0 and g.current_stage > 0)
	if not is_boss and g.combat != null and g.combat.state != null:
		for e in g.combat.state.enemies:
			if int(e.get("tier", 1)) >= 3 or bool(e.get("is_boss", false)):
				is_boss = true
				break

	if is_boss and not reduce_motion:
		Engine.time_scale = 0.35
		var flash := ColorRect.new()
		flash.name = "BossFinisherFlash"
		flash.color = Color(1.0, 0.96, 0.88, 0.65)
		flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flash.z_index = 475
		g.overlay.add_child(flash)
		var f_tw := flash.create_tween()
		f_tw.tween_property(flash, "modulate:a", 0.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		f_tw.tween_callback(flash.queue_free)
		if g.get_tree():
			await g.get_tree().create_timer(0.32, true, false, true).timeout
		Engine.time_scale = 1.0
		if g.battle_session != session or g.overlay == null or not is_instance_valid(g.overlay):
			return

	var top_bar := ColorRect.new()
	top_bar.color = Color("04090c")
	top_bar.custom_minimum_size = Vector2(390, 64)
	top_bar.size = top_bar.custom_minimum_size
	top_bar.position = Vector2(0, -64)
	top_bar.z_index = 450
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.overlay.add_child(top_bar)

	var btm_bar := ColorRect.new()
	btm_bar.color = Color("04090c")
	btm_bar.custom_minimum_size = Vector2(390, 64)
	btm_bar.size = btm_bar.custom_minimum_size
	btm_bar.position = Vector2(0, 844)
	btm_bar.z_index = 450
	btm_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.overlay.add_child(btm_bar)

	var banner := PanelContainer.new()
	banner.name = "FinishingBlowBanner"
	banner.z_index = 460
	var vp_w: float = float(g.get_viewport().get_visible_rect().size.x if g.get_viewport() else 390.0)
	var banner_w := 260.0
	banner.custom_minimum_size = Vector2(banner_w, 56)
	banner.position = Vector2((vp_w - banner_w) / 2.0, 340)
	banner.pivot_offset = Vector2(banner_w / 2.0, 28)
	banner.scale = Vector2(0.4, 0.4)
	banner.modulate.a = 0.0
	var b_style := g._panel(Color(0.1, 0.03, 0.02, 0.95), 12, Color("ffd700"))
	b_style.border_width_left = 2; b_style.border_width_right = 2
	b_style.border_width_top = 2; b_style.border_width_bottom = 2
	b_style.content_margin_left = 12; b_style.content_margin_right = 12
	b_style.content_margin_top = 6; b_style.content_margin_bottom = 6
	banner.add_theme_stylebox_override("panel", b_style)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var b_stack := VBoxContainer.new()
	b_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	b_stack.add_theme_constant_override("separation", -2)
	b_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(b_stack)

	var b_title := g._display_label("✦ " + g.t("ui.finishing_blow") + " ✦", 20, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER)
	var b_sub := g._label(g.t("ui.finishing_sub"), 10, Color("ffb09c"), HORIZONTAL_ALIGNMENT_CENTER)
	b_stack.add_child(b_title)
	b_stack.add_child(b_sub)
	g.overlay.add_child(banner)

	if sprite and is_instance_valid(sprite):
		_flash_hit(sprite, Color(2.5, 2.5, 2.5))

	var tw := g.create_tween().set_parallel(true)
	tw.tween_property(top_bar, "position:y", 0.0, g._battle_delay(0.2)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(btm_bar, "position:y", 780.0, g._battle_delay(0.2)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner, "scale", Vector2.ONE, g._battle_delay(0.22)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner, "modulate:a", 1.0, g._battle_delay(0.15))
	if sprite and is_instance_valid(sprite):
		var base_scale: float = float(sprite.get_meta("base_scale", 1.0))
		tw.tween_property(sprite, "scale", Vector2.ONE * (base_scale * 1.3), g._battle_delay(0.25))

	await tw.finished
	if g.battle_session != session:
		if is_instance_valid(top_bar): top_bar.queue_free()
		if is_instance_valid(btm_bar): btm_bar.queue_free()
		if is_instance_valid(banner): banner.queue_free()
		return
	if g.get_tree():
		await g.get_tree().create_timer(g._battle_delay(0.70)).timeout
	if g.battle_session != session:
		if is_instance_valid(top_bar): top_bar.queue_free()
		if is_instance_valid(btm_bar): btm_bar.queue_free()
		if is_instance_valid(banner): banner.queue_free()
		return
	if not is_instance_valid(top_bar) or not is_instance_valid(btm_bar) or not is_instance_valid(banner):
		return

	var out_tw := g.create_tween().set_parallel(true)
	out_tw.tween_property(banner, "modulate:a", 0.0, g._battle_delay(0.25))
	out_tw.tween_property(banner, "scale", Vector2(1.2, 1.2), g._battle_delay(0.25))
	out_tw.tween_property(top_bar, "position:y", -64.0, g._battle_delay(0.25))
	out_tw.tween_property(btm_bar, "position:y", 844.0, g._battle_delay(0.25))
	if sprite and is_instance_valid(sprite):
		out_tw.tween_property(sprite, "modulate:a", 0.0, g._battle_delay(0.25))

	await out_tw.finished
	if g.battle_session != session:
		if is_instance_valid(top_bar): top_bar.queue_free()
		if is_instance_valid(btm_bar): btm_bar.queue_free()
		if is_instance_valid(banner): banner.queue_free()
		return
	if not is_instance_valid(top_bar) or not is_instance_valid(btm_bar) or not is_instance_valid(banner):
		return
	top_bar.queue_free()
	btm_bar.queue_free()
	banner.queue_free()

func _animate_heavy_damage_vignette() -> void:
	if g.overlay == null: return
	var vig := Panel.new()
	vig.name = "HeavyDamageVignette"
	vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vig.z_index = 420
	var v_style := StyleBoxFlat.new()
	v_style.bg_color = Color(0.65, 0.05, 0.05, 0.22)
	v_style.border_color = Color(0.95, 0.12, 0.12, 0.8)
	v_style.border_width_left = 14; v_style.border_width_right = 14
	v_style.border_width_top = 14; v_style.border_width_bottom = 14
	vig.add_theme_stylebox_override("panel", v_style)
	g.overlay.add_child(vig)
	var tw := vig.create_tween()
	tw.tween_property(vig, "modulate:a", 0.0, g._battle_delay(0.40)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_callback(func():
		if is_instance_valid(vig):
			if vig.get_parent(): vig.get_parent().remove_child(vig)
			vig.queue_free()
	)

func _advance_to_reward() -> void:
	_reset_hitstop()
	# show_battle can run several times while the win is on screen; only one hand-off.
	if g.advancing_to_reward: return
	if g.combat == null or g.combat.state == null or g.combat.state.phase != "won": return
	var session: int = g.battle_session
	g.advancing_to_reward = true
	g.play_sfx("battle_victory", 0.0, 0.0)
	if not _is_zero_stakes_battle() and g.battle_result_recorded_session != session:
		g.battle_result_recorded_session = session
		g._record_battle_result(true)
	if g.is_inside_tree() and g.get_tree() != null:
		await g.get_tree().create_timer(g._battle_delay(0.8)).timeout
	if g.battle_session != session:
		return
	g.advancing_to_reward = false
	if g.combat == null or g.combat.state.phase != "won": return
	if g.in_sandbox:
		g.combat = null
		g.in_sandbox = false
		var mod: Dictionary = g.active_modifier.duplicate()
		g.active_modifier = {}
		if bool(mod.get("is_tribulation", false)):
			var realm_advanced: bool = SpiritSave.advance_cultivation_realm(g.profile, g.content)
			g.show_camp()
			g._toast(g.t("ui.tribulation_victory_toast"), g.GOLD)
			if realm_advanced:
				g._toast(g.tf("ui.spiritual_root_point_earned_toast", 2), g.JADE)
			if g._camp_screen and g._camp_screen.has_method("_show_realm_breakthrough_ceremony"):
				g._camp_screen._show_realm_breakthrough_ceremony(int(g.profile.get("cultivation_realm", 0)), not realm_advanced, false)
			return
		elif bool(mod.get("is_pagoda", false)):
			var cleared_floor: int = maxi(1, int(mod.get("pagoda_floor", int(g.profile.get("pagoda_highest_floor", 1)))))
			var next_floor: int = cleared_floor + 1
			var gold_gain: int = g._apply_hex_dui_spoils(20 + cleared_floor * 5)
			var dust_gain: int = g._apply_hex_dui_spoils(8 + cleared_floor * 2)
			g.profile.gold = int(g.profile.get("gold", 0)) + gold_gain
			g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + dust_gain
			g._advance_quest("win_battles", 1)
			g._advance_quest("earn_gold", gold_gain)
			g._rewards_screen._grant_mastery_xp(12 + mini(cleared_floor, 20))
			g._add_season_xp(30)
			if cleared_floor % 5 == 0:
				g.profile.astral_sparks = int(g.profile.get("astral_sparks", 0)) + 1
				g._toast(g.tf("ui.astral_spark_earned_toast", 1), Color("c084fc"))
			SpiritSave.record_pagoda_progress(g.profile, next_floor)
			g._toast(g.tf("ui.pagoda_victory_toast_fmt", [cleared_floor, gold_gain, dust_gain]), g.GOLD)
			g.show_challenges()
			return
		elif bool(mod.get("is_puzzle", false)):
			var pid: String = str(mod.get("puzzle_id", ""))
			if not (g.profile.get("lethal_puzzles_cleared") is Array):
				g.profile["lethal_puzzles_cleared"] = []
			if not g.profile.lethal_puzzles_cleared.has(pid):
				g.profile.lethal_puzzles_cleared.append(pid)
				SpiritSave.write(g.profile)
			g._toast(g.t("ui.puzzle_cleared_toast"), g.JADE)
			g.show_challenges()
			return
		else:
			g._toast(g.t("ui.sandbox_complete_toast"), g.JADE)
		g.show_challenges()
		return
	g.show_reward()

func _enemy_turn() -> void:
	if g.combat == null or not g.is_inside_tree() or g.combat.state.phase != "player": return
	var session: int = g.battle_session
	g.resolving = true
	g.selected_card = -1
	_show_turn_banner(false)
	# Snapshot the telegraphed intents before end_turn consumes them, so each enemy can play
	# the animation for what it actually promised.
	var planned: Array = []
	for enemy in g.combat.state.enemies:
		var can_act: bool = int(enemy.get("health", 0)) > 0 and int(enemy.get("stun", 0)) <= 0
		planned.append(str(enemy.get("intent", {}).get("kind", "attack")) if can_act else "")
	for box in g.enemy_boxes:
		if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return
		if box == null or not is_instance_valid(box): continue
		var index := int(box.get_meta("enemy_index"))
		if index >= planned.size() or str(planned[index]).is_empty(): continue
		if index >= g.combat.state.enemies.size(): continue
		await _animate_enemy_action(box, str(planned[index]), g.combat.state.enemies[index])
		if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return
		if str(planned[index]) == "curse":
			await _animate_player_curse()
			if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return
		# Add a deliberate pause between multiple enemies' actions!
		await g.get_tree().create_timer(g._battle_delay(0.35)).timeout
		if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return

	if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return
	if g.combat.state.phase != "player":
		g.resolving = false
		return
	var before_health: int = g.combat.state.player.health
	var before_shield: int = int(g.combat.state.player.shield)
	g.combat.end_turn()
	var after_health: int = g.combat.state.player.health
	var after_shield: int = int(g.combat.state.player.shield)
	if before_shield > 0 and after_shield == 0 and after_health < before_health:
		await _animate_shield_break()
		if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return
	if after_health < before_health:
		var dmg: int = before_health - after_health
		var max_hp: int = int(g.combat.state.player.get("max_health", 60))
		if dmg >= 15 or dmg >= int(max_hp * 0.20):
			_animate_heavy_damage_vignette()
		g._haptic("heavy")
		await _animate_player_hit(dmg)
		if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return
		if after_health <= 25 and after_health > 0:
			g._maybe_show_tutorial("combat_survival")

	# Give a brief pause after all enemy actions and damage resolve before player can act
	await g.get_tree().create_timer(g._battle_delay(0.30)).timeout
	if session != g.battle_session or g.combat == null or not g.is_inside_tree(): return
	show_battle()
	g.resolving = false
	if g.auto_battle_active and g.combat != null and g.combat.state.phase == "player":
		_maybe_step_auto_battle()


# The tint a sprite should rest at once its action animation finishes — plain white unless
# a persistent status (currently just Weak) is dulling it, in which case resetting to pure
# white would erase that status's own visual cue.
func _resting_modulate(state: Dictionary) -> Color:
	return Color(0.72, 0.72, 0.78, 1.0) if int(state.get("weak", 0)) > 0 else Color.WHITE

func _animate_enemy_action(box: Control, kind: String, enemy_state: Dictionary) -> void:
	var sprite: Node2D = box.get_node_or_null("MonsterSprite") as Node2D
	if sprite == null: return
	var origin: Vector2 = sprite.position
	var base_scale: float = float(sprite.get_meta("base_scale", 1.0))
	var rest_tint := _resting_modulate(enemy_state)
	var tween := sprite.create_tween()
	match kind:
		"defend":
			# Anticipation (crouch/squash) then small rise, shield aura
			tween.tween_property(sprite, "modulate", Color(0.75, 0.95, 1.6), g._battle_delay(0.18))
			tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 1.16, base_scale * 0.86), g._battle_delay(0.26)).set_trans(Tween.TRANS_QUAD)
			tween.tween_property(sprite, "position:y", origin.y - 12.0, g._battle_delay(0.22)).set_trans(Tween.TRANS_SINE)
			tween.parallel().tween_property(sprite, "scale", Vector2.ONE * base_scale, g._battle_delay(0.22)).set_trans(Tween.TRANS_BACK)
			tween.tween_interval(g._battle_delay(0.18))
			tween.tween_property(sprite, "position:y", origin.y, g._battle_delay(0.24))
			tween.parallel().tween_property(sprite, "modulate", rest_tint, g._battle_delay(0.24))
		"empower":
			# Power surge & roar stretch
			tween.tween_property(sprite, "modulate", Color(1.8, 0.9, 2.0), g._battle_delay(0.18))
			tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 0.88, base_scale * 1.25), g._battle_delay(0.30)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tween.tween_interval(g._battle_delay(0.20))
			tween.tween_property(sprite, "scale", Vector2.ONE * base_scale * 1.08, g._battle_delay(0.20)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tween.tween_property(sprite, "scale", Vector2.ONE * base_scale, g._battle_delay(0.24)).set_trans(Tween.TRANS_ELASTIC)
			tween.parallel().tween_property(sprite, "modulate", rest_tint, g._battle_delay(0.24))
		"curse":
			tween.tween_property(sprite, "modulate", Color(0.9, 1.8, 0.7), g._battle_delay(0.20))
			tween.tween_property(sprite, "position:x", origin.x + 10.0, g._battle_delay(0.12))
			tween.tween_property(sprite, "position:x", origin.x - 10.0, g._battle_delay(0.12))
			tween.tween_property(sprite, "position:x", origin.x + 6.0, g._battle_delay(0.10))
			tween.tween_property(sprite, "position:x", origin.x, g._battle_delay(0.10))
			tween.tween_interval(g._battle_delay(0.16))
			tween.tween_property(sprite, "modulate", rest_tint, g._battle_delay(0.22))
		_:
			var art_key: String = g._art_key_for_enemy(enemy_state)
			match art_key:
				"ashRaven", "forgeSpark":
					# Winged dive / forward rush (往前冲)
					# Anticipation: rears back with wings/body tilted
					tween.tween_property(sprite, "position", Vector2(origin.x + 24.0, origin.y - 18.0), g._battle_delay(0.30)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "rotation_degrees", 18.0, g._battle_delay(0.30))
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 0.88, base_scale * 1.15), g._battle_delay(0.30))
					# Fast swooping lunge forward-down towards the player
					tween.tween_property(sprite, "position", Vector2(origin.x - 58.0, origin.y + 38.0), g._battle_delay(0.20)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
					tween.parallel().tween_property(sprite, "rotation_degrees", -24.0, g._battle_delay(0.20))
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 1.25, base_scale * 0.82), g._battle_delay(0.20))
					tween.parallel().tween_property(sprite, "modulate", Color(2.2, 1.2, 0.8), g._battle_delay(0.20))
					tween.tween_callback(func():
						_flash_hit(sprite, Color(1.0, 0.8, 0.5), g._battle_delay(0.18))
						_shake_screen(4.5)
						g._haptic("tap"))
					# Pause at strike apex
					tween.tween_interval(g._battle_delay(0.15))
					# Elastic recovery
					tween.tween_property(sprite, "position", origin, g._battle_delay(0.38)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "rotation_degrees", 0.0, g._battle_delay(0.38))
					tween.parallel().tween_property(sprite, "scale", Vector2.ONE * base_scale, g._battle_delay(0.38))
					tween.parallel().tween_property(sprite, "modulate", rest_tint, g._battle_delay(0.38))
				"sentinel", "embercliff":
					# Heavy armed swing / arm slash (挥动武器/手臂)
					# Anticipation: raises arm/weapon high with reverse tilt
					tween.tween_property(sprite, "position", Vector2(origin.x + 16.0, origin.y - 28.0), g._battle_delay(0.34)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "rotation_degrees", 28.0, g._battle_delay(0.34))
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 0.90, base_scale * 1.20), g._battle_delay(0.34))
					# Fierce diagonal downward sweeping slash
					tween.tween_property(sprite, "position", Vector2(origin.x - 52.0, origin.y + 32.0), g._battle_delay(0.18)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
					tween.parallel().tween_property(sprite, "rotation_degrees", -34.0, g._battle_delay(0.18))
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 1.25, base_scale * 0.82), g._battle_delay(0.18))
					tween.parallel().tween_property(sprite, "modulate", Color(2.1, 1.3, 0.9), g._battle_delay(0.18))
					tween.tween_callback(func():
						_flash_hit(sprite, Color(1.0, 0.85, 0.6), g._battle_delay(0.18))
						_shake_screen(5.5)
						g._haptic("tap"))
					# Pause at strike apex
					tween.tween_interval(g._battle_delay(0.15))
					# Rotational recoil and settle
					tween.tween_property(sprite, "position", origin, g._battle_delay(0.40)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "rotation_degrees", 0.0, g._battle_delay(0.40))
					tween.parallel().tween_property(sprite, "scale", Vector2.ONE * base_scale, g._battle_delay(0.40))
					tween.parallel().tween_property(sprite, "modulate", rest_tint, g._battle_delay(0.40))
				"runebound", "mountainHeart":
					# Colossal Ground Tremor Slam / Stomp (巨灵践踏)
					# Slow, heavy rear-up build up
					tween.tween_property(sprite, "position:y", origin.y - 34.0, g._battle_delay(0.42)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 0.86, base_scale * 1.35), g._battle_delay(0.42))
					tween.parallel().tween_property(sprite, "modulate", Color(1.7, 1.4, 2.3), g._battle_delay(0.42))
					# Cataclysmic downward crash
					tween.tween_property(sprite, "position:y", origin.y + 46.0, g._battle_delay(0.16)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 1.40, base_scale * 0.68), g._battle_delay(0.16))
					tween.tween_callback(func():
						_flash_hit(sprite, Color(1.2, 0.9, 1.4), g._battle_delay(0.22))
						_shake_screen(8.5, 0.38)
						g._haptic("heavy"))
					# Impact hold at ground
					tween.tween_interval(g._battle_delay(0.18))
					# Solid rebound back to earth
					tween.tween_property(sprite, "position", origin, g._battle_delay(0.42)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "scale", Vector2.ONE * base_scale, g._battle_delay(0.42))
					tween.parallel().tween_property(sprite, "modulate", rest_tint, g._battle_delay(0.42))
				"lanternstone", "runeShard":
					# Magic Channeling & Shockwave Surge (聚气施法)
					# Floats up, runes flare
					tween.tween_property(sprite, "position:y", origin.y - 32.0, g._battle_delay(0.36)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "scale", Vector2.ONE * base_scale * 1.25, g._battle_delay(0.36))
					tween.parallel().tween_property(sprite, "modulate", Color(1.7, 2.3, 2.8), g._battle_delay(0.36))
					# Casts energy pulse towards player
					tween.tween_property(sprite, "position:x", origin.x - 40.0, g._battle_delay(0.18)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 1.18, base_scale * 0.92), g._battle_delay(0.18))
					tween.tween_callback(func():
						_flash_hit(sprite, Color(0.8, 1.5, 2.5), g._battle_delay(0.16))
						_shake_screen(4.0)
						g._haptic("tap"))
					# Hold beam/pulse apex
					tween.tween_interval(g._battle_delay(0.15))
					# Drifts back gracefully
					tween.tween_property(sprite, "position", origin, g._battle_delay(0.38)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
					tween.parallel().tween_property(sprite, "scale", Vector2.ONE * base_scale, g._battle_delay(0.38))
					tween.parallel().tween_property(sprite, "modulate", rest_tint, g._battle_delay(0.38))
				_:
					# Generic lunging attack
					tween.tween_property(sprite, "position", Vector2(origin.x + 14.0, origin.y - 16.0), g._battle_delay(0.28)).set_trans(Tween.TRANS_SINE)
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 1.12, base_scale * 0.88), g._battle_delay(0.28))
					tween.tween_property(sprite, "position", Vector2(origin.x - 46.0, origin.y + 28.0), g._battle_delay(0.16)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
					tween.parallel().tween_property(sprite, "rotation_degrees", -16.0, g._battle_delay(0.16))
					tween.parallel().tween_property(sprite, "scale", Vector2(base_scale * 0.85, base_scale * 1.25), g._battle_delay(0.16))
					tween.parallel().tween_property(sprite, "modulate", Color(2.0, 1.1, 0.9), g._battle_delay(0.16))
					tween.tween_callback(func():
						_flash_hit(sprite, Color(1.0, 0.75, 0.55), g._battle_delay(0.16))
						_shake_screen(4.5)
						g._haptic("tap"))
					tween.tween_interval(g._battle_delay(0.14))
					tween.tween_property(sprite, "position", origin, g._battle_delay(0.36)).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
					tween.parallel().tween_property(sprite, "rotation_degrees", 0.0, g._battle_delay(0.36))
					tween.parallel().tween_property(sprite, "scale", Vector2.ONE * base_scale, g._battle_delay(0.36))
					tween.parallel().tween_property(sprite, "modulate", rest_tint, g._battle_delay(0.36))
	await tween.finished
	sprite.position = origin
	sprite.scale = Vector2.ONE * base_scale
	sprite.rotation_degrees = 0.0
	sprite.modulate = rest_tint

func _animate_shield_break() -> void:
	g.play_sfx("resonance_sunder", 0.05, 2.0)
	g._haptic("heavy")
	_shake_screen(10.0, g._battle_delay(0.30))
	if g.overlay == null: return
	var lbl := g._label(g.t("ui.shield_break"), 22, Color("38bdf8"), HORIZONTAL_ALIGNMENT_CENTER, true)
	lbl.name = "ShieldBreakLabel"
	lbl.position = Vector2(80, 480)
	lbl.custom_minimum_size = Vector2(230, 32)
	lbl.z_index = 450
	g.overlay.add_child(lbl)
	var tw := lbl.create_tween()
	tw.tween_property(lbl, "position:y", 455.0, g._battle_delay(0.18)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(lbl, "modulate:a", 1.0, 0.05)
	tw.tween_property(lbl, "modulate:a", 0.0, g._battle_delay(0.28))
	tw.tween_callback(func():
		if is_instance_valid(lbl):
			if lbl.get_parent(): lbl.get_parent().remove_child(lbl)
			lbl.queue_free()
	)
	await g.get_tree().create_timer(g._battle_delay(0.15)).timeout

func _animate_player_hit(amount: int) -> void:
	g.play_sfx("attack_heavy", 0.08, 1.0)
	var popup := g._label("−%d" % amount, 42, Color("ff5242"), HORIZONTAL_ALIGNMENT_CENTER)
	popup.position = Vector2(145, 475)
	popup.size = Vector2(100, 48)
	popup.z_index = 380
	popup.pivot_offset = Vector2(50, 24)
	popup.scale = Vector2(0.4, 0.4)
	popup.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.06, 0.95))
	popup.add_theme_constant_override("outline_size", 6)
	g.overlay.add_child(popup)
	var punch := popup.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	punch.tween_property(popup, "scale", Vector2(1.35, 1.35), g._battle_delay(0.16))
	punch.tween_property(popup, "scale", Vector2(1.10, 1.10), g._battle_delay(0.10))
	_shake_screen(clampf(float(amount) * 0.7, 4.0, 12.0), g._battle_delay(0.35))

	# Red wash over the screen so a hit registers even if you were looking at your hand.
	var flash := ColorRect.new()
	flash.color = Color(0.85, 0.15, 0.12, 0.0)
	flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.overlay.add_child(flash)
	var wash := flash.create_tween()
	wash.tween_property(flash, "color:a", 0.32, g._battle_delay(0.10))
	wash.tween_property(flash, "color:a", 0.0, g._battle_delay(0.40))
	wash.tween_callback(flash.queue_free)

	var player_node: Sprite2D = g.get_tree().root.find_child("PlayerSprite", true, false) as Sprite2D
	if player_node:
		_flash_hit(player_node, Color("ff5c4a"), g._battle_delay(0.15))
		_squash_impact(player_node, float(player_node.get_meta("base_scale", 1.0)), g._battle_delay(0.32))
		if ResourceLoader.exists("res://assets/vfx/spirit_slash_arc.png"):
			var slash := Sprite2D.new()
			slash.name = "AnimPlayerHitSlash"
			slash.texture = load("res://assets/vfx/spirit_slash_arc.png")
			slash.position = player_node.global_position
			slash.rotation_degrees = -35.0
			slash.scale = Vector2(0.05, 0.05)
			slash.z_index = 350
			slash.modulate = Color(1.8, 0.35, 0.25, 0.95)
			g.overlay.add_child(slash)

			var slash_tw := slash.create_tween().set_parallel(true)
			slash_tw.tween_property(slash, "scale", Vector2(0.24, 0.24), g._battle_delay(0.24)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			slash_tw.tween_property(slash, "rotation_degrees", -10.0, g._battle_delay(0.24))
			slash_tw.tween_property(slash, "modulate:a", 0.0, g._battle_delay(0.18)).set_delay(g._battle_delay(0.12))
			slash_tw.chain().tween_callback(slash.queue_free)

	var float_tw := popup.create_tween()
	# Hold at full opacity for reading!
	float_tw.tween_interval(g._battle_delay(0.60))
	float_tw.tween_property(popup, "position:y", popup.position.y - 50.0, g._battle_delay(0.45)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	float_tw.parallel().tween_property(popup, "modulate:a", 0.0, g._battle_delay(0.45))

	await float_tw.finished
	popup.queue_free()

func _spawn_elemental_hit_particles(target_pos: Vector2, element: String) -> void:
	if g.overlay == null or not g.is_inside_tree() or g.get_tree() == null: return
	var p := CPUParticles2D.new()
	p.position = target_pos
	p.emitting = true
	p.one_shot = true
	p.explosiveness = 0.85
	p.lifetime = 0.4
	p.amount = 16
	p.direction = Vector2(0, -1)
	p.spread = 180.0
	p.initial_velocity_min = 60.0
	p.initial_velocity_max = 130.0
	p.scale_amount_min = 2.5
	p.scale_amount_max = 5.0
	match element.to_lower():
		"fire":
			p.color = Color(1.0, 0.4, 0.1, 0.95)
			p.gravity = Vector2(0, -60)
		"frost", "water":
			p.color = Color(0.4, 0.85, 1.0, 0.95)
			p.gravity = Vector2(0, 98)
		"thunder", "gale":
			p.color = Color(1.0, 0.9, 0.2, 0.95)
			p.gravity = Vector2(0, 50)
		"poison":
			p.color = Color(0.3, 0.9, 0.35, 0.95)
			p.gravity = Vector2(0, 30)
		"stone":
			p.color = Color(0.85, 0.72, 0.48, 0.95)
			p.gravity = Vector2(0, 140)
		_:
			p.color = Color(0.95, 0.9, 0.75, 0.95)
			p.gravity = Vector2(0, 80)
	g.overlay.add_child(p)
	var tw := g.get_tree().create_tween()
	tw.tween_interval(0.45)
	tw.tween_callback(p.queue_free)

func _spawn_enemy_floating_text(enemy_index: int, text: String, color: Color, font_size: int = 24, is_crit: bool = false) -> void:
	if g.overlay == null: return
	var box: Control = null
	for candidate in g.enemy_boxes:
		if candidate and is_instance_valid(candidate) and int(candidate.get_meta("enemy_index", -1)) == enemy_index:
			box = candidate
			break
	var target_pos := Vector2(195, 220)
	if box != null:
		target_pos = box.global_position + Vector2(box.size.x / 2.0, 20.0)
	_spawn_floating_text(target_pos, text, color, font_size, is_crit)
	var last_c: Dictionary = g.content.card(g.last_played_card_id) if not g.last_played_card_id.is_empty() else {}
	var el: String = str(last_c.get("element", ""))
	if el != "":
		_spawn_elemental_hit_particles(target_pos, el)

func _spawn_elemental_slash_arc(enemy_index: int, element: String) -> void:
	if g.overlay == null or not is_instance_valid(g.overlay) or not g.is_inside_tree(): return
	var box: Control = null
	for candidate in g.enemy_boxes:
		if candidate and is_instance_valid(candidate) and int(candidate.get_meta("enemy_index", -1)) == enemy_index:
			box = candidate
			break
	var center := Vector2(195, 220)
	if box != null:
		center = box.global_position + Vector2(box.size.x / 2.0, box.size.y / 2.0)
	var slash_color: Color
	match element.to_lower():
		"fire": slash_color = Color("f97316")
		"frost", "water": slash_color = Color("38bdf8")
		"thunder", "gale": slash_color = Color("facc15")
		"poison": slash_color = Color("4ade80")
		"stone": slash_color = Color("f59e0b")
		_: slash_color = Color("ffffff")

	var arc := Line2D.new()
	arc.width = 4.0
	arc.default_color = slash_color
	arc.begin_cap_mode = Line2D.LINE_CAP_ROUND
	arc.end_cap_mode = Line2D.LINE_CAP_ROUND
	var angle: float = randf_range(-0.4, 0.4) + (-0.6 if randf() < 0.5 else 0.6)
	var dir := Vector2(cos(angle), sin(angle))
	var p1 := center - dir * 42.0
	var p2 := center + dir * 42.0
	arc.add_point(p1)
	arc.add_point(p2)
	g.overlay.add_child(arc)

	var tw := arc.create_tween()
	arc.tree_exited.connect(tw.kill)
	tw.set_parallel(true)
	tw.tween_property(arc, "width", 0.5, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(arc, "modulate:a", 0.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.chain().tween_callback(arc.queue_free)

func _spawn_enemy_dissolve_fx(enemy_index: int) -> void:
	if g.overlay == null or not is_instance_valid(g.overlay) or not g.is_inside_tree(): return
	var box: Control = null
	for candidate in g.enemy_boxes:
		if candidate and is_instance_valid(candidate) and int(candidate.get_meta("enemy_index", -1)) == enemy_index:
			box = candidate
			break
	var center := Vector2(195, 220)
	if box != null:
		center = box.global_position + Vector2(box.size.x / 2.0, box.size.y / 2.0)
		var tw_box := box.create_tween()
		box.tree_exited.connect(tw_box.kill)
		tw_box.set_parallel(true)
		tw_box.tween_property(box, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw_box.tween_property(box, "scale", Vector2(0.85, 0.85), 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)

	var p := CPUParticles2D.new()
	p.position = center
	p.emitting = true
	p.one_shot = true
	p.explosiveness = 0.25
	p.lifetime = 0.65
	p.amount = 24
	p.direction = Vector2(0, -1)
	p.spread = 60.0
	p.initial_velocity_min = 40.0
	p.initial_velocity_max = 90.0
	p.gravity = Vector2(0, -50)
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.5
	p.color = Color("6ee7b7", 0.95)
	g.overlay.add_child(p)
	var tw_p := p.create_tween()
	p.tree_exited.connect(tw_p.kill)
	tw_p.tween_interval(0.7)
	tw_p.tween_callback(p.queue_free)

	var p_gold := CPUParticles2D.new()
	p_gold.position = center
	p_gold.emitting = true
	p_gold.one_shot = true
	p_gold.explosiveness = 0.4
	p_gold.lifetime = 0.55
	p_gold.amount = 16
	p_gold.direction = Vector2(0, -1)
	p_gold.spread = 120.0
	p_gold.initial_velocity_min = 30.0
	p_gold.initial_velocity_max = 70.0
	p_gold.gravity = Vector2(0, -35)
	p_gold.scale_amount_min = 1.5
	p_gold.scale_amount_max = 3.5
	p_gold.color = Color("fbbf24", 0.9)
	g.overlay.add_child(p_gold)
	var tw_gold := p_gold.create_tween()
	p_gold.tree_exited.connect(tw_gold.kill)
	tw_gold.tween_interval(0.7)
	tw_gold.tween_callback(p_gold.queue_free)

func _spawn_player_floating_text(text: String, color: Color, font_size: int = 24) -> void:
	if g.overlay == null: return
	var target_pos := Vector2(195, 480)
	_spawn_floating_text(target_pos, text, color, font_size)

func _spawn_combo_counter(enemy_index: int, combo_hits: int) -> void:
	if g.overlay == null or combo_hits < 2: return
	var box: Control = null
	for candidate in g.enemy_boxes:
		if candidate and is_instance_valid(candidate) and int(candidate.get_meta("enemy_index", -1)) == enemy_index:
			box = candidate
			break
	var target_pos := Vector2(240, 240)
	if box != null:
		target_pos = box.global_position + Vector2(box.size.x * 0.75, 40.0)
	var badge := PanelContainer.new()
	var style := g._panel(Color("1e1b4b", 0.92), 12, Color("fbbf24", 0.95))
	style.border_width_left = 2; style.border_width_right = 2
	style.border_width_top = 2; style.border_width_bottom = 2
	badge.add_theme_stylebox_override("panel", style)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := g._label(g.tf("ui.combo_count_fmt", combo_hits), 16, Color("fef08a"), HORIZONTAL_ALIGNMENT_CENTER)
	lbl.add_theme_color_override("font_outline_color", Color("0f172a"))
	lbl.add_theme_constant_override("outline_size", 4)
	badge.add_child(lbl)
	badge.position = target_pos - Vector2(40, 20)
	badge.scale = Vector2(0.6, 0.6)
	badge.pivot_offset = Vector2(40, 15)
	g.overlay.add_child(badge)
	var tw := g.overlay.create_tween()
	tw.set_parallel(true)
	tw.tween_property(badge, "scale", Vector2(1.15, 1.15), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(badge, "position:y", target_pos.y - 45.0, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(badge, "modulate:a", 0.0, 0.2).set_delay(0.28)
	tw.chain().tween_callback(badge.queue_free)

func _reset_hitstop() -> void:
	if _hitstop_tween != null and _hitstop_tween.is_valid():
		_hitstop_tween.kill()
	_hitstop_tween = null
	Engine.time_scale = 1.0

func _trigger_finisher_hitstop() -> void:
	_shake_screen(12.0, 0.35)
	if bool(g.profile.get("reduce_motion", false)): return
	if not g.is_inside_tree() or g.get_tree() == null: return
	if _hitstop_tween != null and _hitstop_tween.is_valid():
		_hitstop_tween.kill()
	_hitstop_tween = null
	Engine.time_scale = 0.2
	var tw := g.get_tree().create_tween()
	tw.set_ignore_time_scale(true)
	_hitstop_tween = tw
	tw.tween_interval(0.12)
	tw.tween_callback(func():
		_hitstop_tween = null
		Engine.time_scale = 1.0
	)

func _show_epiphany_dialog() -> void:
	if not g.is_inside_tree() or g.overlay == null or g.combat == null: return
	var existing: Node = g.overlay.get_node_or_null("EpiphanyModal")
	if existing != null: return

	var modal := g._modal_dialog("EpiphanyModal", func():
		var ex: Node = g.overlay.get_node_or_null("EpiphanyModal")
		if ex: ex.queue_free()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(330, 0)
	var pstyle := g._panel(Color("101d22"), 14, g.GOLD)
	pstyle.content_margin_left = 16
	pstyle.content_margin_right = 16
	pstyle.content_margin_top = 16
	pstyle.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	list.add_child(g._label(g.t("ui.epiphany_title"), 16, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(g._label(g.t("ui.epiphany_sub"), 10, Color("d0e8e4"), HORIZONTAL_ALIGNMENT_CENTER, true))

	var options := [
		{"id": "shield", "name": g.t("ui.epiphany_boon_shield"), "color": Color("5ec880")},
		{"id": "energy", "name": g.t("ui.epiphany_boon_energy"), "color": Color("58b8ff")},
		{"id": "drain", "name": g.t("ui.epiphany_boon_drain"), "color": Color("f0932b")}
	]

	for opt in options:
		var btn: Button = g._button(opt.name, func():
			if g.combat: g.combat.claim_epiphany(opt.id)
			modal.queue_free()
			g._toast(g.t("ui.epiphany_toast"), g.GOLD)
			show_battle()
		, opt.color, Vector2(0, 44))
		btn.name = "EpiphanyOpt_" + opt.id
		list.add_child(btn)

func _spawn_floating_text(pos: Vector2, text: String, color: Color, font_size: int = 24, is_crit: bool = false) -> void:
	if g.overlay == null: return
	var is_heavy: bool = is_crit or text.to_int() >= 25
	var display_text: String = text
	if is_heavy and text.is_valid_int():
		var clr_flairs := ["CRIT!", "SHATTER!", "BURST!", "SMITE!"] if g.lang == "en" else ["【破！】", "【绝！】", "【烈！】", "【震！】"]
		display_text = clr_flairs[abs(hash(text)) % clr_flairs.size()] + " " + text
	var label := g._label(display_text, font_size, color, HORIZONTAL_ALIGNMENT_CENTER)
	label.position = pos - Vector2(75, 18)
	label.size = Vector2(150, 36)
	label.z_index = 400
	label.pivot_offset = Vector2(75, 18)
	label.scale = Vector2(0.4, 0.4)
	label.add_theme_color_override("font_outline_color", Color(0.04, 0.04, 0.06, 0.95))
	label.add_theme_constant_override("outline_size", 6 if is_heavy else 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g.overlay.add_child(label)

	var target_scale: Vector2 = Vector2(1.8, 1.8) if is_heavy else (Vector2(1.5, 1.5) if is_crit else Vector2(1.2, 1.2))
	var x_offset: float = randf_range(-24.0, 24.0) if is_crit else 0.0
	var tw := label.create_tween()
	tw.set_parallel(true)
	tw.tween_property(label, "scale", target_scale, g._battle_delay(0.14)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if is_crit:
		tw.tween_property(label, "position:x", label.position.x + x_offset, g._battle_delay(0.4))
	tw.chain().tween_property(label, "scale", Vector2.ONE, g._battle_delay(0.08))
	tw.chain().tween_interval(g._battle_delay(0.35))
	tw.chain().tween_property(label, "position:y", label.position.y - 36.0, g._battle_delay(0.35)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(label, "modulate:a", 0.0, g._battle_delay(0.35))
	tw.chain().tween_callback(label.queue_free)

	if is_heavy and is_instance_valid(g.root):
		var zoom_tw := g.root.create_tween()
		zoom_tw.tween_property(g.root, "scale", Vector2(1.018, 1.018), 0.05).set_trans(Tween.TRANS_QUAD)
		zoom_tw.chain().tween_property(g.root, "scale", Vector2.ONE, 0.07)

func _combat_event(kind: String, payload: Dictionary) -> void:
	if g.battle_log: g.battle_log.record(kind, payload, int(g.combat.state.get("turn", 0)) if g.combat else 0)
	if kind == "turn":
		g.battle_telemetry.turns = maxi(int(g.battle_telemetry.get("turns", 1)), int(payload.get("turn", 1)))
		if g.combat and g.combat.state and g.combat.state.player:
			var p_hp: int = int(g.combat.state.player.health)
			var p_max: int = int(g.combat.state.player.max_health)
			if p_hp > 0 and p_hp <= int(p_max * 0.25) and not bool(g.combat.state.get("player_low_hp_bark_shown", false)):
				g.combat.state["player_low_hp_bark_shown"] = true
				_trigger_boss_bark("player_low_hp", 0)
	elif kind == "intent":
		var style := _intent_style({"kind": payload.kind, "amount": payload.amount})
		var tip: String = {"defend": "ui.intent_tip_defend", "empower": "ui.intent_tip_empower", "curse": "ui.intent_tip_curse"}.get(str(payload.kind), "")
		if not tip.is_empty(): g._toast("%s %s" % [g.t(tip), style.text], style.border)
	elif kind == "player_burn":
		var b_amt: int = int(payload.get("amount", 0))
		var b_txt: String = g.tf("ui.combat_player_burn_toast", b_amt)
		g._toast(b_txt, Color("ff9868"))
		_spawn_player_floating_text(b_txt, Color("ff9868"), 20)
	elif kind == "player_poison":
		var p_amt: int = int(payload.get("amount", 0))
		var p_txt: String = g.tf("ui.combat_player_poison_toast", p_amt)
		g._toast(p_txt, Color("a75bd6"))
		_spawn_player_floating_text(p_txt, Color("a75bd6"), 20)
	elif kind == "thorns": g._toast(g.tf("ui.thorns_toast", payload.amount), Color("ff8a8a"))
	elif kind == "revive": g._toast(g.tf("ui.revive_toast", payload.amount),Color("9bffd3"))
	elif kind == "ultimate_cast":
		var ult_name: String = str(payload.get("name_en", payload.get("name", "Ultimate"))) if g.lang == "en" else str(payload.get("name", "Ultimate"))
		g._toast("✦ %s ✦" % ult_name, Color("ffd700"))
	elif kind == "boss_phase_transition":
		g._set_boss_phase_music(true)
		_shake_screen(18.0, 0.6)
		g.play_sfx("boss_phase2")
		g._haptic("crit")
		var quote_key: String = str(payload.get("enrage_quote_key", "ui.boss_phase2_enrage_quote"))
		_show_boss_enrage_cinematic(0, g.t(quote_key))
		_spawn_enemy_floating_text(0, g.t("ui.combat_boss_phase_banner"), Color("ef4444"), 32, true)

	elif kind == "boss_weakpoint_broken":
		_shake_screen(14.0, 0.4)
		g.play_sfx("attack_heavy")
		_spawn_enemy_floating_text(int(payload.get("enemy", 0)), g.t("ui.boss_weakpoint_broken"), Color("ef4444"), 32, true)
		g._toast(g.t("ui.boss_weakpoint_broken"), Color("f97316"))
	elif kind == "boss_enraged":
		_shake_screen(10.0, 0.35)
		g.play_sfx("attack_heavy")
		_spawn_enemy_floating_text(int(payload.get("enemy", 0)), g.t("ui.combat_boss_enraged_float"), Color("ef4444"), 28, true)
		g._toast(g.t("ui.combat_boss_enraged_toast"), Color("ef4444"))
	elif kind == "boss_calmed":
		_spawn_enemy_floating_text(int(payload.get("enemy", 0)), g.t("ui.combat_boss_calmed"), Color("60a5fa"), 20)
	elif kind == "dual_vaporize":
		_spawn_enemy_floating_text(int(payload.get("target", 0)), g.tf("ui.combat_dual_vaporize", int(payload.get("damage", 8))), Color("38bdf8"), 24)
	elif kind == "dual_magma_molten":
		_spawn_enemy_floating_text(int(payload.get("target", 0)), g.tf("ui.combat_dual_magma", int(payload.get("bonus", 6))), Color("f97316"), 24)
	elif kind == "dual_thunder_earth":
		_spawn_enemy_floating_text(int(payload.get("target", 0)), g.tf("ui.combat_dual_thunder_earth", int(payload.get("stolen_shield", 0))), Color("fbbf24"), 22)
	elif kind == "familiar_assist":
		_spawn_player_floating_text(g.tf("ui.combat_familiar_assist", int(payload.get("shield", 3))), Color("6ee7b7"), 22)
	elif kind == "leyline_surge":
		_spawn_player_floating_text(g.tf("ui.combat_leyline_surge", int(payload.get("qi", 15))), Color("a78bfa"), 20)
	elif kind == "elemental_cycle_proc":
		var c_type: String = str(payload.get("type", ""))
		var c_name := g.t("ui.combat_cycle_default")
		var c_color := Color("5ffbe2")
		match c_type:
			"wood_fire":
				c_name = g.t("ui.combat_cycle_wood_fire")
				c_color = Color("f97316")
			"fire_earth":
				c_name = g.t("ui.combat_cycle_fire_earth")
				c_color = Color("fbbf24")
			"earth_metal":
				c_name = g.t("ui.combat_cycle_earth_metal")
				c_color = Color("facc15")
			"metal_water":
				c_name = g.t("ui.combat_cycle_metal_water")
				c_color = Color("38bdf8")
			"water_wood":
				c_name = g.t("ui.combat_cycle_water_wood")
				c_color = Color("4ade80")
		_spawn_player_floating_text(c_name, c_color, 24)
		g._toast(c_name, c_color)
		g.play_sfx("card_play")
		g._haptic("heavy")
	elif kind == "great_elemental_wheel":
		_shake_screen(16.0, 0.5)
		_flash_screen_bloom()
		g.play_sfx("attack_heavy")
		g._haptic("lethal")
		_spawn_player_floating_text(g.tf("ui.combat_great_wheel_float", int(payload.get("damage", 25))), Color("ffd700"), 30)
		g._toast(g.t("ui.combat_great_wheel_toast"), Color("ffd700"))
	elif kind == "destiny_boon_proc":
		var b_id: String = str(payload.get("id", ""))
		var b_title := g.t("ui.combat_boon_default")
		if b_id == "heavenly_roots": b_title = g.t("ui.combat_boon_roots")
		elif b_id == "avatar_of_thunder": b_title = g.tf("ui.combat_boon_thunder", int(payload.get("damage", 5)))
		elif b_id == "pure_mind": b_title = g.tf("ui.combat_boon_pure_mind", int(payload.get("heal", 2)))
		elif b_id == "phoenix_rebirth": b_title = g.tf("ui.combat_boon_phoenix", int(payload.get("heal", 15)))
		_spawn_player_floating_text(b_title, Color("ffd700"), 22)
		g._toast(b_title, Color("ffd700"))
	elif kind == "archetype_proc":
		var t_type := str(payload.get("type", ""))
		if t_type == "wind":
			_spawn_player_floating_text(g.t("ui.combat_arch_proc_wind"), Color("38bdf8"), 22)
		elif t_type == "stone":
			_spawn_player_floating_text(g.t("ui.combat_arch_proc_stone"), Color("eab308"), 22)
		elif t_type == "fire":
			_spawn_enemy_floating_text(int(payload.get("target", 0)), g.t("ui.combat_arch_proc_fire"), Color("f97316"), 22)
	elif kind == "equipment":
		var item := g.content.equipment(payload.id); if not item.is_empty(): g._toast("%s %s" % [item.icon, g._equip_name(item)],g.GOLD)
	elif kind == "card":
		if int(payload.get("damage", 0)) > 0: g._advance_quest("deal_damage", int(payload.damage))
		if not str(payload.rune).is_empty():
			g._advance_quest("play_runed_cards", 1)
			var rune := g.content.rune(payload.rune); g._toast("%s %s" % [rune.icon, g._rune_name(rune)],Color(rune.color))
	elif kind == "damage_dealt":
		var e_idx: int = int(payload.get("enemy", 0))
		var dmg: int = int(payload.get("damage", 0))
		var abs_amt: int = int(payload.get("absorbed", 0))
		var is_vuln: bool = bool(payload.get("vulnerable", false))
		var is_dot: bool = bool(payload.get("is_dot", false))
		g.battle_telemetry.dmg_dealt = int(g.battle_telemetry.get("dmg_dealt", 0)) + dmg
		if abs_amt > 0:
			g.battle_telemetry.dmg_blocked = int(g.battle_telemetry.get("dmg_blocked", 0)) + abs_amt
		if not is_dot and not g.last_played_card_id.is_empty():
			g.battle_telemetry.card_impact[g.last_played_card_id] = int(g.battle_telemetry.card_impact.get(g.last_played_card_id, 0)) + dmg
		if dmg == 0 and abs_amt > 0:
			_spawn_enemy_floating_text(e_idx, g.t("ui.combat_blocked"), Color("67e8f9"), 20)
		elif abs_amt > 0:
			_spawn_enemy_floating_text(e_idx, g.tf("ui.combat_float_shield_fmt", abs_amt), Color("67e8f9"), 20)
		if dmg > 0:
			var last_c: Dictionary = g.content.card(g.last_played_card_id) if not g.last_played_card_id.is_empty() else {}
			var el: String = str(last_c.get("element", ""))
			_spawn_elemental_slash_arc(e_idx, el)
			var combo_hits: int = int(g.combat.state.get("turn_combo_count", 0)) if g.combat and g.combat.state else 0
			if combo_hits >= 2:
				_spawn_combo_counter(e_idx, combo_hits)
			var is_lethal: bool = bool(payload.get("lethal", false))
			var is_heavy: bool = bool(payload.get("heavy", false)) or dmg >= 25
			var is_pierce: bool = bool(payload.get("pierce", false))
			var is_crit: bool = is_vuln or is_heavy or is_lethal
			var txt: String = "−%d" % dmg
			var col: Color = Color("f87171")
			var f_size: int = 24
			if is_lethal:
				txt = g.tf("ui.combat_dmg_lethal_fmt", dmg)
				col = Color("ef4444")
				f_size = 30
			elif is_heavy:
				txt = "✦ −%d" % dmg
				col = Color("fbbf24")
				f_size = 28
			elif is_pierce:
				txt = g.tf("ui.combat_dmg_pierce_fmt", dmg)
				col = Color("c084fc")
				f_size = 25
			elif is_vuln:
				txt = "❖ −%d" % dmg
				col = Color("f59e0b")
				f_size = 26
			_spawn_enemy_floating_text(e_idx, txt, col, f_size, is_crit)
			if is_heavy or is_lethal:
				_shake_screen(mini(14.0, float(dmg) * 0.35 + 4.0), 0.25)
				_camera_punch(1.04, 0.15)
				_trigger_finisher_hitstop()
				if is_lethal and e_idx == 0:
					_trigger_boss_bark("defeat", e_idx)
				elif is_heavy and not is_lethal and e_idx == 0:
					_trigger_boss_bark("heavy_hit", e_idx)
			if g.combat and g.combat.state and e_idx < g.combat.state.enemies.size():
				var en_dict: Dictionary = g.combat.state.enemies[e_idx]
				var max_hp: int = int(en_dict.get("max_health", 1))
				var cur_hp: int = int(en_dict.get("health", 0))
				if _is_boss_enemy(en_dict) and cur_hp > 0 and cur_hp <= max_hp / 2:
					g._set_boss_phase_music(true)
				if cur_hp > 0 and cur_hp <= max_hp / 2 and not bool(en_dict.get("shatter_50_triggered", false)):
					en_dict["shatter_50_triggered"] = true
					_spawn_enemy_floating_text(e_idx, g.t("ui.armor_shattered"), Color("f97316"), 30, true)
					_shake_screen(8.0, 0.2)
					g.play_sfx("attack_heavy")
					g._haptic("heavy")
				elif cur_hp > 0 and cur_hp <= max_hp / 4 and not bool(en_dict.get("shatter_25_triggered", false)):
					en_dict["shatter_25_triggered"] = true
					_spawn_enemy_floating_text(e_idx, g.t("ui.armor_shattered"), Color("ef4444"), 34, true)
					_shake_screen(12.0, 0.3)
					g.play_sfx("attack_heavy")
					g._haptic("heavy")
	elif kind == "thunder_strike":
		g.play_sfx("attack_heavy")
		g._haptic("heavy")
		g._toast(g.t("ui.thunder_strike_toast"), Color("facc15"))
	elif kind == "death":
		var e_idx: int = int(payload.get("enemy", 0))
		_spawn_enemy_dissolve_fx(e_idx)
		var any_alive := false
		if g.combat and g.combat.state.get("enemies"):
			for en in g.combat.state.enemies:
				if int(en.get("health", 0)) > 0:
					any_alive = true
					break
		if not any_alive:
			_trigger_finisher_hitstop()
	elif kind == "epiphany_ready":
		_show_epiphany_dialog()
	elif kind == "boss_phase":
		g._set_boss_phase_music(true)
		var p_num: int = int(payload.get("phase", 2))
		var p_name: String = payload.get("name_en", "") if g.lang == "en" else payload.get("name", "")
		var p_desc: String = payload.get("desc_en", "") if g.lang == "en" else payload.get("desc", "")
		g.play_sfx("boss_phase2")
		_show_boss_phase_banner(p_name, p_desc, p_num)
		_trigger_boss_bark("phase2", 0)
	elif kind == "resonance":
		var r_type: String = str(payload.get("type", ""))
		if r_type == "combustion": g.play_sfx("resonance_combustion")
		elif r_type == "sunder": g.play_sfx("resonance_sunder")
		elif r_type == "fortify": g.play_sfx("resonance_fortify")
	elif kind == "pill_used":
		var p_recipe: Dictionary = payload.get("recipe", {})
		var p_eff: Dictionary = p_recipe.get("effect", {})
		if p_eff.has("heal"):
			g.play_sfx("heal", 0.0, 0.0)
		elif p_eff.has("shield"):
			g.play_sfx("shield_gain", 0.0, 0.0)
		else:
			g.play_sfx("buff", 0.0, 0.0)
		g._haptic("heavy")
		var p_healed: int = int(payload.get("healed", 0))
		var p_shield: int = int(payload.get("gained_shield", 0))
		var p_energy: int = int(payload.get("gained_energy", 0))
		if p_healed > 0:
			_spawn_player_floating_text("+%d ♥" % p_healed, Color("9bffd3"))
		if p_shield > 0:
			_spawn_player_floating_text("+%d ⬢" % p_shield, Color("9fd8ff"))
		if p_energy > 0:
			_spawn_player_floating_text("+%d ⚡" % p_energy, Color("ffe08a"))
	elif kind == "shatter":
		var enemy_idx: int = int(payload.get("enemy", 0))
		var s_amt: int = int(payload.get("amount", 8))
		g.play_sfx("resonance_sunder", 0.0, 0.0)
		g._toast(g.tf("ui.combat_shatter_toast", s_amt), Color("80d8ff"))
		_spawn_enemy_floating_text(enemy_idx, "✦ −%d" % s_amt, Color("80d8ff"))
	elif kind == "dodge":
		var enemy_idx: int = int(payload.get("enemy", 0))
		g.play_sfx("tab_switch", 0.04, -1.0)
		g._toast(g.t("ui.combat_dodge_toast"), Color("ffe066"))
		_spawn_enemy_floating_text(enemy_idx, g.t("ui.combat_float_dodge"), Color("ffe066"))
	elif kind == "mirror_shield_blocked":
		g.play_sfx("shield_gain", 0.0, 0.0)
		g._toast(g.t("ui.combat_mirror_negated_toast"), Color("c084fc"))
		_spawn_player_floating_text(g.t("ui.combat_float_negated"), Color("c084fc"))
	elif kind == "boss_phase_change":
		g._set_boss_phase_music(true)
		var p_num: int = int(payload.get("phase", 2))
		_shake_screen(8.0, 0.4)
		g.play_sfx("boss_phase2")
		_show_boss_phase_banner(g.tf("ui.boss_phase_title_fmt", p_num), g.tf("ui.boss_phase_change_sub_fmt", p_num), p_num)
		_trigger_boss_bark("phase2", 0)
	elif kind == "boss_mechanic":
		var m_kind: String = str(payload.get("kind", ""))
		var e_idx: int = int(payload.get("enemy", 0))
		if m_kind == "undying":
			g.play_sfx("boss_phase2", 0.0, 0.0)
			_shake_screen(10.0, 0.5)
			g._toast(g.t("ui.combat_undying_toast"), Color("ff5959"))
			_spawn_enemy_floating_text(e_idx, g.t("ui.combat_float_revived"), Color("ff5959"))
		elif m_kind == "mark":
			g._toast(g.tf("ui.combat_mark_toast", int(payload.get("amount", 0))), Color("ff8a8a"))
		elif m_kind == "counterspell":
			g._toast(g.tf("ui.combat_counterspell_toast", int(payload.get("amount", 0))), Color("ff9868"))
		elif m_kind == "absorb_burn":
			g._toast(g.tf("ui.combat_absorb_burn_toast", int(payload.get("amount", 0))), Color("ffa94d"))
			_spawn_enemy_floating_text(e_idx, g.tf("ui.combat_float_shield_gain_fmt", int(payload.get("amount", 0))), Color("ffa94d"))
		elif m_kind == "enrage":
			g._toast(g.tf("ui.combat_enrage_toast", int(payload.get("amount", 0))), Color("ff4d4d"))
			_spawn_enemy_floating_text(e_idx, g.tf("ui.combat_float_enrage_fmt", int(payload.get("amount", 0))), Color("ff4d4d"))
		elif m_kind == "soul_tide":
			g._toast(g.t("ui.combat_soul_tide_toast"), Color("a78bfa"))
		elif m_kind == "mirror_shield":
			g._toast(g.t("ui.combat_mirror_built_toast"), Color("60a5fa"))
		elif m_kind == "heal_on_attack":
			_spawn_enemy_floating_text(e_idx, g.tf("ui.combat_float_hp_fmt", int(payload.get("amount", 0))), Color("9bffd3"))
		elif m_kind == "burn_on_hit":
			_spawn_player_floating_text(g.tf("ui.combat_float_burn_fmt", int(payload.get("amount", 0))), Color("ff9868"))
		elif m_kind == "poison_on_hit":
			var p_hit: int = int(payload.get("amount", 0))
			_spawn_player_floating_text(g.tf("ui.combat_float_poison_fmt", p_hit), Color("a75bd6"))
			g._toast(g.tf("ui.combat_poison_on_hit_toast", p_hit), Color("a75bd6"))

func _show_boss_phase_banner(title: String, subtitle: String, phase_num: int = 2) -> void:
	if g.overlay == null: return
	g._haptic("heavy")
	var banner := PanelContainer.new()
	banner.name = "BossPhaseBanner"
	banner.z_index = 460
	var vp_w: float = float(g.get_viewport().get_visible_rect().size.x if g.get_viewport() else 390.0)
	var banner_w := 300.0
	banner.custom_minimum_size = Vector2(banner_w, 64)
	banner.position = Vector2((vp_w - banner_w) / 2.0, 280)
	banner.pivot_offset = Vector2(banner_w / 2.0, 32)
	banner.scale = Vector2(0.6, 0.6)
	banner.modulate.a = 0.0
	var b_style := g._panel(Color(0.14, 0.03, 0.05, 0.95), 14, Color("ff5959"))
	b_style.border_width_left = 2; b_style.border_width_right = 2
	b_style.border_width_top = 2; b_style.border_width_bottom = 2
	banner.add_theme_stylebox_override("panel", b_style)
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var b_stack := VBoxContainer.new()
	b_stack.alignment = BoxContainer.ALIGNMENT_CENTER
	b_stack.add_theme_constant_override("separation", 2)
	b_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.add_child(b_stack)

	var phase_only: String = g.tf("ui.boss_phase_title_fmt", phase_num)
	var header_txt: String = phase_only if title.strip_edges().is_empty() or title == phase_only else g.tf("ui.boss_phase_banner_fmt", [phase_num, title])
	var title_row := HBoxContainer.new()
	title_row.name = "BossPhaseTitleRow"
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 6)
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(g._vector_icon("crossed_swords", 14.0, Color("ffd700"), "BossPhaseLeftIcon"))
	var b_title := g._label(header_txt, 15, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER)
	b_title.name = "BossPhaseTitleLabel"
	b_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(b_title)
	title_row.add_child(g._vector_icon("crossed_swords", 14.0, Color("ffd700"), "BossPhaseRightIcon"))
	var b_sub := g._label(subtitle, 10, Color("ffc9c9"), HORIZONTAL_ALIGNMENT_CENTER, true)
	b_stack.add_child(title_row)
	b_stack.add_child(b_sub)
	g.overlay.add_child(banner)

	var tw := banner.create_tween()
	tw.set_parallel(true)
	tw.tween_property(banner, "scale", Vector2.ONE, g._battle_delay(0.25)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner, "modulate:a", 1.0, g._battle_delay(0.2))
	var seq := banner.create_tween()
	seq.tween_interval(g._battle_delay(1.5))
	seq.tween_property(banner, "modulate:a", 0.0, g._battle_delay(0.3))
	seq.tween_callback(banner.queue_free)
	var ch: int = 10
	if g.combat != null and g.combat.state != null:
		ch = int(g.combat.state.get("chapter", 10))
	_show_boss_domain_expansion(ch)

func _show_boss_domain_expansion(chapter: int = 10) -> void:
	if g.overlay == null: return
	var vignette := Panel.new()
	vignette.name = "BossDomainVignette"
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.z_index = 450
	var style := StyleBoxFlat.new()
	var aura_col := Color(0.35, 0.05, 0.08, 0.55) if chapter != 20 else Color(0.05, 0.2, 0.35, 0.55)
	style.bg_color = aura_col
	style.border_color = Color(1.0, 0.2, 0.2, 0.8)
	style.set_border_width_all(4)
	vignette.add_theme_stylebox_override("panel", style)
	vignette.modulate.a = 0.0
	g.overlay.add_child(vignette)

	_shake_screen(12.0, 0.5)
	var tw := vignette.create_tween()
	tw.tween_property(vignette, "modulate:a", 1.0, g._battle_delay(0.15))
	tw.tween_property(vignette, "modulate:a", 0.6, g._battle_delay(0.3))
	tw.tween_interval(g._battle_delay(0.8))
	tw.tween_property(vignette, "modulate:a", 0.0, g._battle_delay(0.5))
	tw.tween_callback(vignette.queue_free)

func _show_boss_intro_banner(encounter: Dictionary) -> void:
	if g.overlay == null: return
	var existing := g.overlay.get_node_or_null("BossIntroBanner")
	if existing != null: return

	g._haptic("heavy")
	var root_modal := Control.new()
	root_modal.name = "BossIntroBanner"
	root_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_modal.mouse_filter = Control.MOUSE_FILTER_PASS
	root_modal.z_index = 490

	var bg_dim := Button.new()
	bg_dim.name = "BossIntroBackdropDim"
	bg_dim.flat = false
	bg_dim.focus_mode = Control.FOCUS_NONE
	bg_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim_style := g._panel(Color(0.04, 0.08, 0.1, 0.45), 0)
	bg_dim.add_theme_stylebox_override("normal", dim_style)
	bg_dim.add_theme_stylebox_override("hover", dim_style)
	bg_dim.add_theme_stylebox_override("pressed", dim_style)
	bg_dim.pressed.connect(func():
		if is_instance_valid(root_modal):
			if root_modal.get_parent(): root_modal.get_parent().remove_child(root_modal)
			root_modal.queue_free()
	)
	root_modal.add_child(bg_dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_modal.add_child(center)

	var banner := PanelContainer.new()
	banner.custom_minimum_size = Vector2(310, 80)
	var b_style := g._panel(Color(0.12, 0.04, 0.06, 0.95), 16, g.GOLD)
	b_style.border_width_left = 2; b_style.border_width_right = 2
	b_style.border_width_top = 2; b_style.border_width_bottom = 2
	banner.add_theme_stylebox_override("panel", b_style)
	center.add_child(banner)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 18)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	banner.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	pad.add_child(vbox)

	var boss_tier: int = int(encounter.get("tier", 1))
	var is_boss_tier: bool = (boss_tier >= 3 or int(g.profile.get("position", 0)) % 5 == 4 or bool(encounter.get("is_boss", false)))
	var title_prefix: String = g.t("ui.boss_intro_boss") if is_boss_tier else g.t("ui.boss_intro_elite")
	var ch_num: int = int(encounter.get("chapter", int(g.profile.get("position", 0)) / 5 + 1))
	var prefix_text: String = "%s · %s" % [title_prefix, g.tf("ui.boss_intro_prefix", ch_num)]
	var prefix_row := HBoxContainer.new()
	prefix_row.name = "BossIntroPrefixRow"
	prefix_row.alignment = BoxContainer.ALIGNMENT_CENTER
	prefix_row.add_theme_constant_override("separation", 5)
	prefix_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prefix_row.add_child(g._vector_icon("crossed_swords" if is_boss_tier else "star", 12.0, Color("ffb076"), "BossIntroIcon"))
	var prefix_lbl := g._label(prefix_text, 11, Color("ffb076"), HORIZONTAL_ALIGNMENT_CENTER)
	prefix_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prefix_row.add_child(prefix_lbl)
	vbox.add_child(prefix_row)

	var boss_name: String = g._enemy_name(encounter)
	var name_lbl := g._display_label(boss_name, 20, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER, true)
	vbox.add_child(name_lbl)

	var tags_row := HBoxContainer.new()
	tags_row.alignment = BoxContainer.ALIGNMENT_CENTER
	tags_row.add_theme_constant_override("separation", 6)
	if g.combat and g.combat.state and not g.combat.state.enemies.is_empty():
		var first_e: Dictionary = g.combat.state.enemies[0]
		var elem: String = str(first_e.get("element", encounter.get("element", "")))
		if not elem.is_empty():
			var elem_key := "ui.deck_filter_elem_" + elem.to_lower()
			var elem_label := g.t(elem_key)
			if elem_label == elem_key:
				var fallback_key := "element." + elem.to_lower()
				elem_label = g.t(fallback_key)
				if elem_label == fallback_key:
					elem_label = elem.capitalize()
			var elem_badge := g._label("【%s】" % elem_label, 10, Color("67e8f9"))
			tags_row.add_child(elem_badge)
		var mut: String = str(first_e.get("mutation", ""))
		if mut.is_empty() and first_e.get("affixes") is Array and not (first_e.affixes as Array).is_empty():
			mut = str(first_e.affixes[0])
		if not mut.is_empty():
			var mut_info: Dictionary = SpiritContent.MUTATION_AFFIXES.get(mut, {})
			var mut_name: String = str(mut_info.get("badge_en" if g.lang == "en" else "badge", mut))
			var mut_col: Color = Color(str(mut_info.get("color", "ff8a8a"))).lightened(0.22)
			var mut_badge := g._label("✦ %s ✦" % mut_name, 10, mut_col)
			tags_row.add_child(mut_badge)
	if tags_row.get_child_count() > 0:
		vbox.add_child(tags_row)
	else:
		tags_row.free()

	g.overlay.add_child(root_modal)

	banner.scale = Vector2(0.7, 0.7)
	banner.modulate.a = 0.0
	var tw := banner.create_tween()
	tw.set_parallel(true)
	tw.tween_property(banner, "scale", Vector2.ONE, g._battle_delay(0.25)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner, "modulate:a", 1.0, g._battle_delay(0.2))

	var seq := banner.create_tween()
	seq.tween_interval(g._battle_delay(1.2))
	seq.tween_property(root_modal, "modulate:a", 0.0, g._battle_delay(0.3))
	seq.tween_callback(func():
		if is_instance_valid(root_modal):
			if root_modal.get_parent(): root_modal.get_parent().remove_child(root_modal)
			root_modal.queue_free()
	)

func _show_first_card_drag_hint() -> void:
	if g.overlay == null or bool(g.profile.get("first_card_dragged", false)): return
	var existing := g.overlay.get_node_or_null("FirstCardDragHint")
	if existing != null: return

	var hint := Control.new()
	hint.name = "FirstCardDragHint"
	hint.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint.z_index = 480
	g.overlay.add_child(hint)

	var lbl := g._label(g.t("ui.drag_to_cast"), 12, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER, true)
	lbl.name = "DragHintLabel"
	lbl.position = Vector2(40, 500)
	lbl.custom_minimum_size = Vector2(310, 24)
	hint.add_child(lbl)

	var finger := Panel.new()
	finger.name = "DragHintFinger"
	finger.custom_minimum_size = Vector2(28, 28)
	finger.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var f_style := g._panel(Color(1.0, 0.85, 0.35, 0.9), 14, Color.WHITE)
	finger.add_theme_stylebox_override("panel", f_style)
	hint.add_child(finger)

	var p_start := Vector2(85, 545)
	var p_end := Vector2(195, 290)
	finger.position = p_start

	var tw := finger.create_tween().set_loops()
	tw.tween_property(finger, "position", p_start, 0.0)
	tw.tween_property(finger, "modulate:a", 1.0, 0.15)
	tw.tween_property(finger, "position", p_end, g._battle_delay(1.1)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(finger, "modulate:a", 0.0, g._battle_delay(0.25))
	tw.tween_interval(g._battle_delay(0.35))

func _dismiss_first_card_drag_hint() -> void:
	if g.overlay == null: return
	var hint := g.overlay.get_node_or_null("FirstCardDragHint")
	if hint != null:
		g.profile.first_card_dragged = true
		SpiritSave.write(g.profile)
		var tw := hint.create_tween()
		hint.tree_exited.connect(tw.kill)
		tw.tween_property(hint, "modulate:a", 0.0, 0.2)
		tw.tween_callback(hint.queue_free)

func _is_boss_enemy(en_dict: Dictionary) -> bool:
	if g.combat == null or g.combat.state == null:
		return false
	var is_boss_enc: bool = bool(g.combat.state.get("is_boss", false)) or bool(g.combat.state.get("is_great_boss", false))
	return is_boss_enc and str(en_dict.get("id", "")) == "boss"

func _sync_combat_audio_dynamics() -> void:
	if not g._is_in_active_combat():
		g._set_boss_phase_music(false)
		_update_danger_vignette()
		return
	var state: Dictionary = g.combat.state
	var boss_p2: bool = bool(state.get("boss_phase_2_triggered", false))
	var enemies: Array = state.get("enemies", [])
	for en in enemies:
		if not (en is Dictionary):
			continue
		if int(en.get("phase", 1)) >= 2 or bool(en.get("phase_triggered", false)) or bool(en.get("mech_phase2", false)) or bool(en.get("mech_phase3", false)):
			boss_p2 = true
			break
		var cur_hp: int = int(en.get("health", 0))
		var max_hp: int = int(en.get("max_health", 1))
		if _is_boss_enemy(en) and cur_hp > 0 and cur_hp <= max_hp / 2:
			boss_p2 = true
			break
	g._set_boss_phase_music(boss_p2)
	_update_danger_vignette()

func _update_danger_vignette() -> void:
	if g.overlay == null: return
	var cur_hp: int = int(g.combat.state.player.health) if g.combat and g.combat.state and g.combat.state.player else 60
	var max_hp: int = int(g.combat.state.player.get("max_health", 60)) if g.combat and g.combat.state and g.combat.state.player else 60
	var is_danger: bool = cur_hp > 0 and (cur_hp <= int(max_hp * 0.30) or cur_hp <= 18)
	var existing := g.overlay.get_node_or_null("DangerVignette")
	if is_danger:
		if existing == null:
			var vig := Panel.new()
			vig.name = "DangerVignette"
			vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
			vig.z_index = 250
			var v_style := StyleBoxFlat.new()
			v_style.bg_color = Color.TRANSPARENT
			v_style.border_color = Color(0.92, 0.08, 0.08, 0.65)
			v_style.border_width_left = 18; v_style.border_width_right = 18
			v_style.border_width_top = 18; v_style.border_width_bottom = 18
			v_style.corner_radius_top_left = 24; v_style.corner_radius_top_right = 24
			v_style.corner_radius_bottom_left = 24; v_style.corner_radius_bottom_right = 24
			v_style.shadow_color = Color(0.92, 0.05, 0.05, 0.55)
			v_style.shadow_size = 28
			vig.add_theme_stylebox_override("panel", v_style)
			g.overlay.add_child(vig)
			var tw := vig.create_tween().set_loops()
			vig.tree_exited.connect(tw.kill)
			tw.tween_property(vig, "modulate:a", 1.0, g._battle_delay(0.18)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_callback(func(): g._haptic("light"))
			tw.tween_property(vig, "modulate:a", 0.45, g._battle_delay(0.16)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
			tw.tween_property(vig, "modulate:a", 0.90, g._battle_delay(0.16)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tw.tween_callback(func(): g._haptic("light"))
			tw.tween_property(vig, "modulate:a", 0.25, g._battle_delay(0.40)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
			tw.tween_interval(g._battle_delay(0.40))
			g._haptic("heavy")
			if g.has_method("_set_low_hp_tension_audio"):
				g._set_low_hp_tension_audio(true)
			_spawn_guardian_wisp(vig)
		else:
			if g.has_method("_set_low_hp_tension_audio"):
				g._set_low_hp_tension_audio(true)
			_spawn_guardian_wisp(existing)
	else:
		_clear_danger_vignette()
		if g.has_method("_set_low_hp_tension_audio"):
			g._set_low_hp_tension_audio(false)

func _spawn_guardian_wisp(vig: Control) -> void:
	if vig == null or not is_instance_valid(vig): return
	if vig.get_node_or_null("GuardianWispParticles") != null: return
	var wisp := CPUParticles2D.new()
	wisp.name = "GuardianWispParticles"
	wisp.emitting = true
	wisp.amount = 20
	wisp.lifetime = 1.4
	wisp.speed_scale = 1.0
	wisp.direction = Vector2(0, -1)
	wisp.spread = 45.0
	wisp.initial_velocity_min = 30.0
	wisp.initial_velocity_max = 70.0
	wisp.gravity = Vector2(0, -35)
	wisp.scale_amount_min = 2.5
	wisp.scale_amount_max = 5.5
	wisp.color = Color(0.38, 0.88, 1.0, 0.85)
	var p_sprite: Node2D = g.root.find_child("PlayerSprite", true, false) as Node2D if (g.root and is_instance_valid(g.root)) else null
	if p_sprite != null and is_instance_valid(p_sprite):
		wisp.position = p_sprite.global_position + Vector2(0, 10)
	else:
		wisp.position = Vector2(110, 520)
	vig.add_child(wisp)

func _clear_danger_vignette(immediate: bool = false) -> void:
	if g.overlay == null: return
	var existing := g.overlay.get_node_or_null("DangerVignette")
	if existing != null:
		if immediate or not existing.is_inside_tree():
			existing.queue_free()
			return
		existing.name = "DangerVignette_Fading"
		var tw := existing.create_tween()
		existing.tree_exited.connect(tw.kill)
		tw.tween_property(existing, "modulate:a", 0.0, 0.25)
		tw.tween_callback(existing.queue_free)

func _show_turn_banner(is_player: bool) -> void:
	if g.overlay == null or not is_instance_valid(g.overlay): return
	var old_banner := g.overlay.get_node_or_null("TurnBanner")
	if old_banner != null and is_instance_valid(old_banner):
		old_banner.name = "TurnBanner_Old"
		old_banner.queue_free()

	var banner := PanelContainer.new()
	banner.name = "TurnBanner"
	banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner.z_index = 320

	var style := StyleBoxFlat.new()
	var bg_col: Color = Color("0d2d26") if is_player else Color("2c0c16")
	bg_col.a = 0.94
	style.bg_color = bg_col
	var border_col: Color = g.GOLD if is_player else Color("ef4444")
	style.border_color = border_col
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_width_left = 3
	style.border_width_right = 3
	style.corner_radius_top_left = 8
	style.corner_radius_top_right = 8
	style.corner_radius_bottom_left = 8
	style.corner_radius_bottom_right = 8
	style.shadow_color = Color(0, 0, 0, 0.65)
	style.shadow_size = 8
	style.shadow_offset = Vector2(0, 3)
	banner.add_theme_stylebox_override("panel", style)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_top", 7)
	pad.add_theme_constant_override("margin_bottom", 7)
	pad.add_theme_constant_override("margin_left", 22)
	pad.add_theme_constant_override("margin_right", 22)
	banner.add_child(pad)

	var text: String
	if is_player:
		text = "☯  %s  ☯" % g.t("ui.turn_banner_player")
	else:
		text = "✦  %s  ✦" % g.t("ui.turn_banner_enemy")

	var lbl := g._label(text, 15, g.GOLD if is_player else Color("fca5a5"), HORIZONTAL_ALIGNMENT_CENTER)
	lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lbl.add_theme_constant_override("outline_size", 4)
	pad.add_child(lbl)

	var vp_w: float = float(g.get_viewport().get_visible_rect().size.x if g.get_viewport() else 390.0)
	var banner_w := 280.0
	banner.custom_minimum_size = Vector2(banner_w, 42)
	banner.position = Vector2((vp_w - banner_w) / 2.0, 330)
	banner.scale = Vector2(0.85, 0.85)
	banner.pivot_offset = Vector2(banner_w / 2.0, 21)
	banner.modulate.a = 0.0

	g.overlay.add_child(banner)

	if is_player:
		g.play_sfx("turn_start", 0.03, -1.0)
		g._haptic("light")
	else:
		g.play_sfx("attack_slash", 0.06, -2.0)
		g._haptic("medium")

	var tw := banner.create_tween()
	banner.tree_exited.connect(tw.kill)
	tw.tween_property(banner, "modulate:a", 1.0, g._battle_delay(0.14)).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(banner, "scale", Vector2(1.04, 1.04), g._battle_delay(0.14)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner, "scale", Vector2(1.0, 1.0), g._battle_delay(0.10))
	tw.tween_interval(g._battle_delay(0.42))
	tw.tween_property(banner, "modulate:a", 0.0, g._battle_delay(0.18)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(banner, "position:y", 318.0, g._battle_delay(0.18))
	tw.tween_callback(banner.queue_free)

func _spawn_card_cast_beam(from_pos: Vector2, enemy_index: int, card: Dictionary) -> void:
	if g.overlay == null: return
	var target_box: Control = null
	for box in g.enemy_boxes:
		if box and is_instance_valid(box) and int(box.get_meta("enemy_index", -1)) == enemy_index:
			target_box = box
			break
	if target_box == null: return
	var to_pos: Vector2 = target_box.global_position + target_box.size * 0.5

	var elem: String = str(card.get("element", ""))
	var beam_col: Color
	match elem:
		"fire": beam_col = Color("f97316")
		"gale": beam_col = Color("10b981")
		"stone": beam_col = Color("f59e0b")
		"water": beam_col = Color("06b6d4")
		"poison": beam_col = Color("a855f7")
		_:
			var kind: String = str(card.get("kind", ""))
			beam_col = Color("ef4444") if kind == "Attack" else Color("38bdf8")

	var bolt := ColorRect.new()
	bolt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bolt.z_index = 280
	bolt.color = beam_col
	bolt.custom_minimum_size = Vector2(12, 12)
	bolt.size = bolt.custom_minimum_size
	bolt.pivot_offset = Vector2(6, 6)
	bolt.position = from_pos
	g.overlay.add_child(bolt)

	var glow := Panel.new()
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var glow_style := StyleBoxFlat.new()
	glow_style.bg_color = beam_col.lerp(Color.WHITE, 0.4)
	glow_style.corner_radius_top_left = 6; glow_style.corner_radius_top_right = 6
	glow_style.corner_radius_bottom_left = 6; glow_style.corner_radius_bottom_right = 6
	glow_style.shadow_color = beam_col
	glow_style.shadow_size = 14
	glow.add_theme_stylebox_override("panel", glow_style)
	bolt.add_child(glow)

	var dur: float = g._battle_delay(0.20)
	var tw := bolt.create_tween()
	bolt.tree_exited.connect(tw.kill)
	tw.tween_property(bolt, "position", to_pos - Vector2(6, 6), dur).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(bolt, "scale", Vector2(1.8, 1.8), dur * 0.5)
	tw.tween_property(bolt, "scale", Vector2(0.2, 0.2), dur * 0.5)
	tw.parallel().tween_property(bolt, "modulate:a", 0.0, dur * 0.5)
	tw.tween_callback(bolt.queue_free)


func _prompt_leave_battle() -> void:
	if g.combat == null or g.combat.state == null or g.combat.state.phase == "won" or g.combat.state.phase == "lost":
		_leave_battle()
		return
	_show_retreat_confirm_modal()

func _show_retreat_confirm_modal() -> void:
	if g.overlay == null:
		_leave_battle()
		return
	var modal_name := "RetreatConfirmModal"
	var existing: Node = g.overlay.get_node_or_null(modal_name)
	if existing:
		existing.queue_free()

	var close := func():
		var stale: Node = g.overlay.get_node_or_null(modal_name)
		g._free_node_safe(stale)

	var modal := g._modal_dialog(modal_name, close)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var vp_w: int = int(g.get_viewport_rect().size.x) if g.get_viewport() else 390
	var panel := PanelContainer.new()
	panel.name = "%sPanel" % modal_name
	panel.custom_minimum_size = Vector2(mini(310, vp_w - 32), 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0b171c", 0.96), 14, g.EMBER))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	var title_lbl := g._label(g.t("ui.retreat_confirm_title"), 16, g.EMBER, HORIZONTAL_ALIGNMENT_CENTER)
	title_lbl.name = "RetreatTitle"
	col.add_child(title_lbl)

	var desc_lbl := g._label(g.t("ui.retreat_confirm_desc"), 12, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER, true)
	desc_lbl.name = "RetreatDesc"
	col.add_child(desc_lbl)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER

	var cancel_btn := g._button(g.t("ui.retreat_cancel_btn"), close, Color("17363e"), Vector2(100, 44))
	cancel_btn.name = "RetreatCancelBtn"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(cancel_btn)

	var confirm_btn := g._button(g.t("ui.retreat_confirm_btn"), func():
		close.call()
		_leave_battle()
	, g.EMBER, Vector2(100, 44))
	confirm_btn.name = "RetreatConfirmBtn"
	confirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(confirm_btn)

	col.add_child(buttons)

func _leave_battle() -> void:
	_reset_hitstop()
	if g.has_method("_set_low_hp_tension_audio"):
		g._set_low_hp_tension_audio(false)
	if g.has_method("_set_boss_phase_music"):
		g._set_boss_phase_music(false)
	var return_dest: String = _battle_return_destination()
	var was_zero_stakes: bool = _is_zero_stakes_battle()
	if not was_zero_stakes and g.combat != null and g.combat.state != null and g.combat.state.phase != "won":
		g.profile.win_streak = 0
		if g.profile.get("career_stats") is Dictionary:
			g.profile.career_stats.current_win_streak = 0
		SpiritSave.write(g.profile)
	g.combat = null
	_dismiss_first_card_drag_hint()
	_clear_danger_vignette()
	if g.overlay != null:
		var bb := g.overlay.get_node_or_null("BossIntroBanner")
		if bb != null:
			if bb.get_parent(): bb.get_parent().remove_child(bb)
			bb.queue_free()
	# Invalidate any in-flight _resolve_play() coroutine still mid-animation from the battle
	# being left (see battle_session's own comment in game.gd) before it can resume later and
	# call show_battle(), which would wipe whatever screen we're about to navigate to and
	# redraw this now-abandoned battle over it. resolving is reset here too rather than left
	# for that coroutine's own tail to clear — the whole point is that tail may never reach its
	# own "g.resolving = false" line once battle_session no longer matches.
	g.battle_session += 1
	g.resolving = false
	auto_stepping = false
	g.advancing_to_reward = false
	g.selected_card = -1
	g.active_modifier = {}
	if g.auto_battle_active: g.stop_auto_battle("manual")

	var was_draft_battle: bool = g.in_draft_battle
	_clear_all_mode_flags()

	if was_zero_stakes:
		# Zero-stakes: profile.health was never touched on the way in, so there is nothing to
		# restore and nothing worth writing to disk on the way out either.
		match return_dest:
			"camp": g.show_camp()
			"challenges": g.show_challenges()
			_: g.show_map()
		return
	if was_draft_battle:
		# A loss counts against SpiritContent.DRAFT_LOSS_CAP rather than ending the run
		# outright — same "attempt vs. run" split as Abyss/Daily Trial above — except
		# reaching the cap does end the run, mirroring DRAFT_WIN_CAP's Grand Champion ending
		# in _grant_stage_rewards(). g._reset_draft_run() is the same helper _abandon_draft()
		# and that ending use, so every way a run can end leaves round/deck/current_pool/
		# wins/losses clean for the next one. Without this branch at all, in_draft_battle
		# stayed stuck true after any loss or retreat, silently swapping every later
		# battle's deck for the (by-then stale) draft deck — see begin_battle()'s
		# battle_deck check.
		g.profile.health = 60
		var draft: Dictionary = g.profile.get("draft_arena", {})
		var losses: int = int(draft.get("losses", 0)) + 1
		draft.losses = losses
		if losses >= SpiritContent.DRAFT_LOSS_CAP:
			var final_wins: int = int(draft.get("wins", 0))
			g._reset_draft_run()
			g._toast(g.tf("ui.draft_run_ended", final_wins))
		else:
			SpiritSave.write(g.profile)
		g.show_challenges()
		return
	g.profile.health = 60
	SpiritSave.write(g.profile)
	match return_dest:
		"camp": g.show_camp()
		"challenges": g.show_challenges()
		_: g.show_map()

static func _hypergeom_at_least_one(total_cards: int, target_cards: int, draw_count: int) -> float:
	if total_cards <= 0 or target_cards <= 0 or draw_count <= 0: return 0.0
	if target_cards >= total_cards: return 1.0
	var d: int = mini(draw_count, total_cards)
	var non_target: int = total_cards - target_cards
	if non_target < d: return 1.0
	var p_none: float = 1.0
	for i in range(d):
		p_none *= float(non_target - i) / float(total_cards - i)
	return clampf(1.0 - p_none, 0.0, 1.0)

func _trigger_boss_bark(kind: String, enemy_idx: int = 0) -> void:
	if g.combat == null or g.combat.state == null: return
	if enemy_idx < 0 or enemy_idx >= g.combat.state.enemies.size(): return
	var barks: Array = SpiritContent.BOSS_COMBAT_BARKS.get(kind, [])
	if barks.is_empty(): return
	var bark_idx: int = randi() % barks.size()
	var bark_data: Dictionary = barks[bark_idx]
	var text: String = str(bark_data.get("en" if g.lang == "en" else "zh", ""))
	_spawn_boss_bark(enemy_idx, text)

func _spawn_boss_bark(enemy_idx: int, text: String) -> void:
	if enemy_idx < 0 or enemy_idx >= g.enemy_boxes.size(): return
	var box: Control = g.enemy_boxes[enemy_idx]
	if box == null or not is_instance_valid(box): return

	var bubble := PanelContainer.new()
	bubble.name = "BossBarkBubble"
	var b_style := g._panel(Color("0f191d", 0.95), 10, Color("eab308"))
	b_style.content_margin_left = 10; b_style.content_margin_right = 10
	b_style.content_margin_top = 4; b_style.content_margin_bottom = 4
	bubble.add_theme_stylebox_override("panel", b_style)

	var lbl := g._label(text, 11, Color("fef08a"), HORIZONTAL_ALIGNMENT_CENTER)
	bubble.add_child(lbl)

	bubble.custom_minimum_size = Vector2(160, 28)
	bubble.pivot_offset = Vector2(80, 28)
	bubble.scale = Vector2(0.6, 0.6)
	bubble.modulate.a = 0.0
	bubble.position = Vector2(box.size.x * 0.5 - 80, -36)
	box.add_child(bubble)

	var tw := bubble.create_tween()
	bubble.tree_exited.connect(tw.kill)
	tw.set_parallel(true).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(bubble, "scale", Vector2.ONE, 0.2)
	tw.tween_property(bubble, "modulate:a", 1.0, 0.15)
	tw.chain().tween_interval(2.2)
	tw.chain().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(bubble, "modulate:a", 0.0, 0.3)
	tw.tween_property(bubble, "position:y", -48.0, 0.3)
	tw.chain().tween_callback(bubble.queue_free)

func _show_combat_pill_modal() -> void:
	if g.overlay == null or g.combat == null or g.resolving or g.combat.state.phase != "player": return
	if not _pills_allowed_in_current_battle(): return
	_clear_combat_pill_modal()
	var modal := g._modal_dialog("CombatPillModal", _clear_combat_pill_modal)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(300, 260)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0f241d"), 14, Color("10b981")))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	pad.add_child(vbox)

	vbox.add_child(g._label(g.t("ui.combat_pill_modal_title"), 14, Color("a7f3d0"), HORIZONTAL_ALIGNMENT_CENTER))

	var pills_inv: Dictionary = g.profile.get("alchemy_pills", {})
	for recipe_id in SpiritContent.ALCHEMY_RECIPES:
		var recipe: Dictionary = SpiritContent.ALCHEMY_RECIPES[recipe_id]
		var count: int = int(pills_inv.get(recipe_id, 0))
		var r_name: String = str(recipe.get("name_en" if g.lang == "en" else "name_zh", ""))
		var r_desc: String = str(recipe.get("desc_en" if g.lang == "en" else "desc_zh", ""))

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var info_col := VBoxContainer.new()
		info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.add_child(g._label("%s (%s)" % [r_name, g.tf("ui.alchemy_stock_fmt", count)], 11, Color("ffd700") if count > 0 else g.MUTED))
		var r_desc_lbl := g._label(r_desc, 11, Color("cbd5e1"), HORIZONTAL_ALIGNMENT_LEFT, true)
		r_desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info_col.add_child(r_desc_lbl)
		row.add_child(info_col)

		var target_id: String = str(recipe_id)
		var use_btn := g._button(g.t("ui.pill_quick_use"), func():
			var live_count: int = int(g.profile.get("alchemy_pills", {}).get(target_id, 0))
			if live_count <= 0:
				g.play_sfx("error", 0.04, -4.0)
				g._toast(g.t("ui.pill_out_of_stock"), Color("ff7070"))
				_clear_combat_pill_modal()
				show_battle()
				return
			if not _pills_allowed_in_current_battle():
				g.play_sfx("error", 0.04, -4.0)
				g._toast(g.t("ui.pill_disabled_practice"), Color("ff7070"))
				_clear_combat_pill_modal()
				return
			if g.combat != null and bool(g.combat.state.get("pill_used_this_combat", false)):
				g.play_sfx("error", 0.04, -4.0)
				g._toast(g.t("ui.pill_already_used"), Color("ff7070"))
				_clear_combat_pill_modal()
				return
			if not g.resolving and g.combat != null and g.combat.state.phase == "player" and g.combat.use_alchemy_pill(target_id):
				SpiritSave.consume_pill(g.profile, target_id)
				g._toast(g.tf("ui.pill_used_fmt", r_name), g.GOLD)
				_clear_combat_pill_modal()
				show_battle()
			else:
				g.play_sfx("error", 0.04, -4.0)
				_clear_combat_pill_modal()
		, Color("059669") if count > 0 else Color("1e293b"), Vector2(60, 44), "")
		use_btn.name = "CombatPillUseBtn_%s" % recipe_id
		use_btn.disabled = count <= 0
		row.add_child(use_btn)
		vbox.add_child(row)

	var cancel_btn := g._button(g.t("ui.cancel"), _clear_combat_pill_modal, Color("334155"), Vector2(0, 44))
	cancel_btn.name = "CombatPillCancelBtn"
	vbox.add_child(cancel_btn)

func _clear_combat_pill_modal() -> void:
	if g.overlay == null: return
	var old := g.overlay.get_node_or_null("CombatPillModal")
	if old and is_instance_valid(old):
		if old.get_parent(): old.get_parent().remove_child(old)
		old.queue_free()

func _show_combat_quick_pill_confirm_modal(pill_id: String) -> void:
	if g.overlay == null or g.combat == null or g.resolving or g.combat.state.phase != "player": return
	if not _pills_allowed_in_current_battle(): return
	_clear_combat_quick_pill_confirm_modal()
	var pills_inv: Dictionary = g.profile.get("alchemy_pills", {})
	var count: int = int(pills_inv.get(pill_id, 0))
	if count <= 0: return
	var recipe: Dictionary = SpiritContent.ALCHEMY_RECIPES.get(pill_id, {})
	var r_name: String = str(recipe.get("name_en" if g.lang == "en" else "name_zh", pill_id))
	var r_desc: String = str(recipe.get("desc_en" if g.lang == "en" else "desc_zh", ""))

	var modal := g._modal_dialog("CombatQuickPillConfirmModal", _clear_combat_quick_pill_confirm_modal)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(300, 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0f241d"), 14, Color("10b981")))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	pad.add_child(vbox)

	vbox.add_child(g._label(g.t("ui.pill_quick_confirm_title"), 15, Color("a7f3d0"), HORIZONTAL_ALIGNMENT_CENTER))
	vbox.add_child(g._label(r_name, 14, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var desc_lbl := g._label(r_desc, 11, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER, true)
	desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(desc_lbl)
	var stock_lbl := g._label(g.tf("ui.pill_quick_confirm_stock_fmt", count), 11, g.JADE, HORIZONTAL_ALIGNMENT_CENTER, true)
	stock_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(stock_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	var cancel_btn := g._button(g.t("ui.cancel"), _clear_combat_quick_pill_confirm_modal, Color("334155"), Vector2(0, 44))
	cancel_btn.name = "CombatQuickPillCancelBtn"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(cancel_btn)

	var target_id: String = pill_id
	var confirm_btn := g._button(g.t("ui.pill_quick_confirm_btn"), func():
		var live_count: int = int(g.profile.get("alchemy_pills", {}).get(target_id, 0))
		if live_count <= 0:
			g.play_sfx("error", 0.04, -4.0)
			g._toast(g.t("ui.pill_out_of_stock"), Color("ff7070"))
			_clear_combat_quick_pill_confirm_modal()
			show_battle()
			return
		if not _pills_allowed_in_current_battle():
			g.play_sfx("error", 0.04, -4.0)
			g._toast(g.t("ui.pill_disabled_practice"), Color("ff7070"))
			_clear_combat_quick_pill_confirm_modal()
			return
		if g.combat != null and bool(g.combat.state.get("pill_used_this_combat", false)):
			g.play_sfx("error", 0.04, -4.0)
			g._toast(g.t("ui.pill_already_used"), Color("ff7070"))
			_clear_combat_quick_pill_confirm_modal()
			return
		if not g.resolving and g.combat != null and g.combat.state.phase == "player" and g.combat.use_alchemy_pill(target_id):
			SpiritSave.consume_pill(g.profile, target_id)
			g._toast(g.tf("ui.pill_used_fmt", r_name), g.GOLD)
			_clear_combat_quick_pill_confirm_modal()
			show_battle()
		else:
			g.play_sfx("error", 0.04, -4.0)
			_clear_combat_quick_pill_confirm_modal()
	, Color("059669"), Vector2(0, 44), "")
	confirm_btn.name = "CombatQuickPillConfirmBtn"
	confirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(confirm_btn)
	vbox.add_child(btn_row)

func _clear_combat_quick_pill_confirm_modal() -> void:
	if g.overlay == null: return
	var old := g.overlay.get_node_or_null("CombatQuickPillConfirmModal")
	if old and is_instance_valid(old):
		if old.get_parent(): old.get_parent().remove_child(old)
		old.queue_free()

class HeroShaderLightingController extends Node:
	var sprite: Sprite2D
	var orb: Sprite2D

	func _process(_delta: float) -> void:
		if not is_instance_valid(sprite) or sprite.material == null or not (sprite.material is ShaderMaterial):
			return
		var mat: ShaderMaterial = sprite.material as ShaderMaterial
		if is_instance_valid(orb) and sprite.texture:
			var orb_global: Vector2 = orb.global_position
			var local_pos: Vector2 = sprite.to_local(orb_global)
			var tex_size: Vector2 = sprite.texture.get_size()
			var light_uv: Vector2 = Vector2(local_pos.x / maxf(1.0, tex_size.x) + 0.5, local_pos.y / maxf(1.0, tex_size.y) + 0.5)
			mat.set_shader_parameter("light_pos", light_uv)
		else:
			var t: float = float(Time.get_ticks_msec()) * 0.0015
			var dynamic_uv := Vector2(0.5 + sin(t) * 0.35, 0.35 + cos(t * 1.3) * 0.25)
			mat.set_shader_parameter("light_pos", dynamic_uv)



