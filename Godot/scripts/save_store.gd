extends RefCounted
class_name SpiritSave

const PATH := "user://spiritbound-save.json"
# Bump when the save shape changes; the sync layer will use it to decide on migration.
const SCHEMA_VERSION := 4
const HERB_HARVEST_COOLDOWN_SECONDS := 3600
const STAMINA_OVERCAP_MAX := 150
const _CRITICAL_NUMERIC_FIELDS := [
	"gold", "spirit_jade", "spirit_dust", "card_dust", "health", "unlocked",
	"position", "updated_at", "difficulty", "cultivation_realm", "samsara_count",
	"music_volume", "sfx_volume", "text_scale", "vitality_gourd_hp"
]

static func _safe_int(val: Variant, fallback: int) -> int:
	var t := typeof(val)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return int(val)
	if t == TYPE_STRING and (val as String).is_valid_int():
		return int(val)
	return fallback

static func _safe_float(val: Variant, fallback: float) -> float:
	var t := typeof(val)
	if t == TYPE_INT or t == TYPE_FLOAT:
		return float(val)
	if t == TYPE_STRING and (val as String).is_valid_float():
		return float(val)
	return fallback

static func _is_valid_raw_profile(parsed: Variant) -> bool:
	if not (parsed is Dictionary):
		return false
	var d: Dictionary = parsed as Dictionary
	if d.has("collection"):
		var col_raw: Variant = d["collection"]
		if not (col_raw is Dictionary):
			return false
		var col_dict: Dictionary = col_raw as Dictionary
		for k in col_dict:
			var vt := typeof(col_dict[k])
			if vt != TYPE_INT and vt != TYPE_FLOAT:
				return false
	for field in _CRITICAL_NUMERIC_FIELDS:
		if d.has(field):
			var ft := typeof(d[field])
			if ft != TYPE_INT and ft != TYPE_FLOAT:
				return false
	return true

static func _is_valid_deck_card(cid: String, fused_cards: Dictionary, content: SpiritContent) -> bool:
	var c_def: Dictionary = content.card(cid)
	if not c_def.is_empty():
		return str(c_def.get("rarity", "")) != "Curse" and str(c_def.get("kind", "")) != "Curse"
	if fused_cards.has(cid):
		var fc: Variant = fused_cards[cid]
		if fc is Dictionary:
			var fc_dict: Dictionary = fc as Dictionary
			return str(fc_dict.get("rarity", "")) != "Curse" and str(fc_dict.get("kind", "")) != "Curse"
		return true
	return false

static func _ensure_starting_deck_collection(collection: Dictionary, content: SpiritContent) -> void:
	var needed: Dictionary = {}
	for raw_id in content.raw.startingDeck:
		var sid: String = str(raw_id)
		needed[sid] = int(needed.get(sid, 0)) + 1
	for sid in needed:
		collection[sid] = maxi(maxi(0, _safe_int(collection.get(sid, 0), 0)), int(needed[sid]))

static func _sanitize_deck_on_load(raw_deck: Variant, collection: Dictionary, fused_cards: Dictionary, content: SpiritContent) -> Array:
	var col_keys: Array = collection.keys()
	col_keys.sort()
	var total_valid_owned: int = 0
	for raw_k in col_keys:
		var cid: String = str(raw_k)
		if not _is_valid_deck_card(cid, fused_cards, content):
			continue
		total_valid_owned += maxi(0, _safe_int(collection.get(cid, 0), 0))
	if total_valid_owned < 25:
		_ensure_starting_deck_collection(collection, content)
		return content.raw.startingDeck.duplicate()
	if not (raw_deck is Array):
		return content.raw.startingDeck.duplicate()
	var arr: Array = raw_deck as Array
	if arr.size() < 12 or arr.size() > 50:
		return content.raw.startingDeck.duplicate()
	var sanitized: Array = []
	var used_counts: Dictionary = {}
	for item in arr:
		if sanitized.size() >= 25:
			break
		var cid: String = str(item)
		if not _is_valid_deck_card(cid, fused_cards, content):
			continue
		var owned_n: int = maxi(0, _safe_int(collection.get(cid, 0), 0))
		var used_n: int = int(used_counts.get(cid, 0))
		if used_n >= owned_n:
			continue
		sanitized.append(cid)
		used_counts[cid] = used_n + 1
	while sanitized.size() < 25:
		var added: bool = false
		for raw_k in col_keys:
			var cid: String = str(raw_k)
			if not _is_valid_deck_card(cid, fused_cards, content):
				continue
			var owned_n: int = maxi(0, _safe_int(collection.get(cid, 0), 0))
			var used_n: int = int(used_counts.get(cid, 0))
			if used_n < owned_n:
				sanitized.append(cid)
				used_counts[cid] = used_n + 1
				added = true
				break
		if not added:
			_ensure_starting_deck_collection(collection, content)
			return content.raw.startingDeck.duplicate()
	return sanitized

static func new_account() -> Dictionary:
	return {
		"id": _uuid(),
		"name": "",
		"provider": "guest",
		"user_id": "",
		"owner_user_id": "",
		"email": "",
		"linked_at": 0,
		"cloud_synced_at": 0,
		"created_at": int(Time.get_unix_time_from_system()),
	}

static func _uuid() -> String:
	# Random enough to identify a save across devices without a backend issuing ids.
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var chunks: Array[String] = []
	for i in 4: chunks.append("%08x" % rng.randi())
	return "-".join(chunks)

static func defaults(content: SpiritContent) -> Dictionary:
	var collection := {}
	for id in content.raw.startingDeck: collection[id] = collection.get(id,0) + 1
	return {"schema_version":SCHEMA_VERSION,"account":new_account(),"updated_at":0,"gold":30,"spirit_jade":10,"spirit_dust":0,"sanctuary_last_pet_day":-1,"sanctuary_last_harvest_day":-1,"health":60,"unlocked":0,"position":0,"deck":content.raw.startingDeck.duplicate(),"deck_presets":{"1":content.raw.startingDeck.duplicate(),"2":content.raw.startingDeck.duplicate(),"3":content.raw.startingDeck.duplicate()},"deck_preset_names":{"1":"方案 I","2":"方案 II","3":"方案 III"},"active_deck_preset":1,"foil_cards":[],"run_history":[],"familiar_stage":0,"familiar_affinity":0,"astral_roots":{"metal":0,"wood":0,"water":0,"fire":0,"earth":0},"astral_sparks":0,"pagoda_highest_floor":1,"card_affixes":{},"fused_cards":{},"active_hexagram":"","bestiary_kills":{},"hero_skins":{"fox_spirit":"default","stone_sentinel":"default","shadow_stalker":"default","miasma_witch":"default"},"auto_battle_enabled":false,"collection":collection,"upgrades":{},"card_branches":{},"first_boss_capstone_awarded":false,"seven_day_journey":{"unlocked_day":1,"claimed":[],"progress":{}},"relics":[],"equipment_owned":[],"equipment_slots":{},"equipment_tiers":{},"equipment_inscriptions":{},"rune_inventory":{},"card_runes":{},"difficulty":0,"language":"zh-Hans","battle_speed":1.0,"hero_class":"fox_spirit","abyss_floor":1,"abyss_record":0,"abyss_boons":[],"daily_quests":[],"daily_reset_at":0,"weekly_quests":[],"weekly_reset_at":0,"claimed_stage_events":[],"compendium_discovered":{},"compendium_milestones_claimed":[],"hero_masteries":{},"daily_trial_record":{"day":-1,"stage":0,"badges":0,"best_stage":0,"streak":0,"streak_claimed":[],"history":[]},"tutorial_seen":false,"tutorials_seen":{},"login_reward":{"week":-1,"days":[],"claimed":[]},"lifetime_stats":{},"career_stats":{"total_battles":0,"victories":0,"defeats":0,"current_win_streak":0,"longest_win_streak":0,"total_damage_dealt":0,"total_shield_gained":0,"total_cards_played":0,"elites_slain":0,"bosses_slain":0,"favorite_hero":"fox_spirit","favorite_cards":{},"hall_of_fame":[]},"achievements_unlocked":{},"achievements_claimed":{},"reduce_motion":false,"season_pass":{"season_id":1,"season_name":"灵火初醒","xp":0,"is_premium":false,"claimed_free":[],"claimed_premium":[]},"boss_rush_floor":1,"boss_rush_record":0,"text_scale":1.0,"idle_harvest":{"last_claim_time":0,"last_fast_claim_day":-1},"phantom_arena":{"day":-1,"wins_today":0,"claimed_today":false},"novice_journey":{"claimed":[]},"daily_first_win":{"day":-1,"claimed":false},"combat_consumables":{"strength":0,"focus":0,"energy":0,"shield":0,"max_hp":0},"stamina":{"current":100,"max":100,"last_regen_time":0},"samsara_count":0,"intro_seen":false,"meridians":{},"curse_run":{"selected":"","floors":{},"records":{},"cleared":[]},"world_event_record":{"period":-1,"claimed":false,"badges":[]},"feature_unlocks_seen":[],"friends":[],"first_seen_day":-1,"return_days_reported":[],"win_streak":0,"max_win_streak":0,"haptics_enabled":true,"music_volume":1.0,"sfx_volume":1.0,"ascension_level":0,"highest_ascension":0,"phantom_guard":{},"pending_sync_queue":[],"daily_challenge_runs":{},"fast_combat":false,"target_fps":60,"eco_mode":false,"card_mastery":{},"herb_garden":{"purple_lingzhi":3,"sun_grass":3,"frost_flower":3,"last_harvest_time":0},"alchemy_pills":{"qi_pill":1,"iron_shield_pill":1,"nine_turn_pill":0},"pagoda_soul_pacts":[],"destiny_boons":[],"lethal_puzzles_cleared":[],"cultivation_realm":0,"cultivation_exp":0,"purged_cards_count":0,"spiritual_roots":{"metal":1,"wood":1,"water":1,"fire":1,"earth":1},"spiritual_root_points":3,"card_inscriptions":{},"awakened_cards":[],"vitality_gourd_hp":0,"one_handed_mode":"off","map_choices":{}}

static func load_profile(content: SpiritContent) -> Dictionary:
	var base := defaults(content)
	var parsed: Variant = null
	if FileAccess.file_exists(PATH):
		var file := FileAccess.open(PATH, FileAccess.READ)
		if file != null:
			var txt: String = file.get_as_text()
			if not txt.is_empty():
				var candidate: Variant = JSON.parse_string(txt)
				if _is_valid_raw_profile(candidate):
					parsed = candidate
	# If primary save is missing, unparseable, or schema-invalid, attempt recovery from .bak
	if not _is_valid_raw_profile(parsed) and FileAccess.file_exists(PATH + ".bak"):
		var bak_file := FileAccess.open(PATH + ".bak", FileAccess.READ)
		if bak_file != null:
			var bak_txt: String = bak_file.get_as_text()
			if not bak_txt.is_empty():
				var bak_parsed: Variant = JSON.parse_string(bak_txt)
				if _is_valid_raw_profile(bak_parsed):
					parsed = bak_parsed
	if not _is_valid_raw_profile(parsed): return base
	var parsed_dict: Dictionary = parsed as Dictionary
	for key in parsed_dict: base[key] = parsed_dict[key]
	base.gold = maxi(0, _safe_int(base.get("gold", 30), 30))
	base.spirit_jade = maxi(0, _safe_int(base.get("spirit_jade", 10), 10))
	var legacy_card_dust: int = maxi(0, _safe_int(base.get("card_dust", 0), 0))
	base.spirit_dust = maxi(0, _safe_int(base.get("spirit_dust", 0), 0)) + legacy_card_dust
	base.erase("card_dust")
	base.sanctuary_last_pet_day = _safe_int(base.get("sanctuary_last_pet_day", -1), -1)
	base.sanctuary_last_harvest_day = _safe_int(base.get("sanctuary_last_harvest_day", -1), -1)
	base.music_volume = clampf(_safe_float(base.get("music_volume", 1.0), 1.0), 0.0, 1.0)
	base.sfx_volume = clampf(_safe_float(base.get("sfx_volume", 1.0), 1.0), 0.0, 1.0)
	base.text_scale = clampf(_safe_float(base.get("text_scale", 1.0), 1.0), 0.8, 1.3)
	if not base.get("fused_cards") is Dictionary: base.fused_cards = {}
	var clean_col: Dictionary = {}
	var raw_col: Variant = base.get("collection", {})
	if raw_col is Dictionary:
		var col_dict: Dictionary = raw_col as Dictionary
		for raw_k in col_dict.keys():
			var cid: String = str(raw_k)
			var cnt: int = maxi(0, _safe_int(col_dict[raw_k], 0))
			if cnt <= 0:
				continue
			if not content.card(cid).is_empty() or base.fused_cards.has(cid):
				clean_col[cid] = cnt
	base.collection = clean_col
	base.deck = _sanitize_deck_on_load(base.get("deck"), base.collection, base.fused_cards, content)
	if not base.get("deck_presets") is Dictionary:
		base.deck_presets = {"1": base.deck.duplicate(), "2": base.deck.duplicate(), "3": base.deck.duplicate()}
	else:
		for p_key in base.deck_presets.keys():
			base.deck_presets[p_key] = _sanitize_deck_on_load(base.deck_presets[p_key], base.collection, base.fused_cards, content)
	if not base.get("card_branches") is Dictionary: base.card_branches = {}
	if not base.has("first_boss_capstone_awarded"): base.first_boss_capstone_awarded = false
	if not base.get("seven_day_journey") is Dictionary: base.seven_day_journey = {"unlocked_day": 1, "claimed": [], "progress": {}}
	var last_stage: int = content.encounters.size() - 1
	base.cultivation_realm = clampi(_safe_int(base.get("cultivation_realm", 0), 0), 0, 4)
	base.unlocked = clampi(_safe_int(base.get("unlocked", 0), 0), 0, content.encounters.size())
	base.position = clampi(_safe_int(base.get("position", 0), 0), 0, last_stage)
	if not base.has("intro_seen"): base.intro_seen = false
	if not base.has("samsara_count"): base.samsara_count = 0
	if not base.has("spirit_jade"): base.spirit_jade = 10
	if not base.has("spirit_dust"): base.spirit_dust = 0
	if not base.get("meridians") is Dictionary: base.meridians = {}
	if not base.get("equipment_tiers") is Dictionary: base.equipment_tiers = {}
	if not base.get("equipment_inscriptions") is Dictionary: base.equipment_inscriptions = {}
	if not base.get("tutorials_seen") is Dictionary: base.tutorials_seen = {}
	if not base.get("claimed_stage_events") is Array: base.claimed_stage_events = []
	if not base.get("abyss_boons") is Array: base.abyss_boons = []
	if not base.get("compendium_discovered") is Dictionary: base.compendium_discovered = {}
	if not base.get("compendium_milestones_claimed") is Array: base.compendium_milestones_claimed = []
	if not base.get("hero_masteries") is Dictionary: base.hero_masteries = {}
	if not base.get("daily_trial_record") is Dictionary:
		base.daily_trial_record = {"day":-1,"stage":0,"badges":0,"best_stage":0,"streak":0,"streak_claimed":[],"history":[]}
	else:
		if not base.daily_trial_record.has("streak"): base.daily_trial_record.streak = 0
		if not base.daily_trial_record.has("streak_claimed"): base.daily_trial_record.streak_claimed = []
		if not base.daily_trial_record.has("history"): base.daily_trial_record.history = []
	if not base.get("login_reward") is Dictionary: base.login_reward = {"week":-1,"days":[],"claimed":[]}
	if not base.get("lifetime_stats") is Dictionary: base.lifetime_stats = {}
	if not base.get("career_stats") is Dictionary:
		base.career_stats = {
			"total_battles": int(base.lifetime_stats.get("win_battles", 0)),
			"victories": int(base.lifetime_stats.get("win_battles", 0)),
			"defeats": 0,
			"current_win_streak": 0,
			"longest_win_streak": 0,
			"total_damage_dealt": int(base.lifetime_stats.get("deal_damage", 0)),
			"total_shield_gained": int(base.lifetime_stats.get("gain_shield", 0)),
			"total_cards_played": int(base.lifetime_stats.get("play_card", 0)),
			"elites_slain": int(base.lifetime_stats.get("clear_elite_or_boss", 0)),
			"bosses_slain": int(base.lifetime_stats.get("defeat_great_boss", 0)),
			"favorite_hero": str(base.get("hero_class", "fox_spirit")),
			"favorite_cards": {},
			"hall_of_fame": []
		}
	else:
		var cs: Dictionary = base.career_stats
		if not cs.has("total_battles"): cs.total_battles = 0
		if not cs.has("victories"): cs.victories = int(base.lifetime_stats.get("win_battles", 0))
		if not cs.has("defeats"): cs.defeats = 0
		if not cs.has("current_win_streak"): cs.current_win_streak = 0
		if not cs.has("longest_win_streak"): cs.longest_win_streak = 0
		if not cs.has("total_damage_dealt"): cs.total_damage_dealt = int(base.lifetime_stats.get("deal_damage", 0))
		if not cs.has("total_shield_gained"): cs.total_shield_gained = int(base.lifetime_stats.get("gain_shield", 0))
		if not cs.has("total_cards_played"): cs.total_cards_played = int(base.lifetime_stats.get("play_card", 0))
		if not cs.has("elites_slain"): cs.elites_slain = int(base.lifetime_stats.get("clear_elite_or_boss", 0))
		if not cs.has("bosses_slain"): cs.bosses_slain = int(base.lifetime_stats.get("defeat_great_boss", 0))
		if not cs.has("favorite_hero"): cs.favorite_hero = str(base.get("hero_class", "fox_spirit"))
		if not cs.get("favorite_cards") is Dictionary: cs.favorite_cards = {}
		if not cs.get("hall_of_fame") is Array: cs.hall_of_fame = []
	if not base.get("achievements_unlocked") is Dictionary: base.achievements_unlocked = {}
	if not base.get("achievements_claimed") is Dictionary: base.achievements_claimed = {}
	if not base.has("reduce_motion"): base.reduce_motion = false
	if not base.get("season_pass") is Dictionary:
		# Internal save-schema metadata only; Season Pass UI displays localized ui.season_pass_sub / ui.season_1_name.
		base.season_pass = {"season_id":1,"season_name":"灵火初醒","xp":0,"claimed_free":[],"claimed_premium":[]}
	if not base.get("draft_arena") is Dictionary:
		base.draft_arena = {"active": false, "wins": 0, "losses": 0, "round": 1, "deck": [], "current_pool": []}
	if not base.has("boss_rush_floor"): base.boss_rush_floor = 1
	if not base.has("boss_rush_record"): base.boss_rush_record = 0
	if not base.has("text_scale"): base.text_scale = 1.0
	if not base.get("idle_harvest") is Dictionary:
		base.idle_harvest = {"last_claim_time":0,"last_fast_claim_day":-1}
	if not base.get("phantom_arena") is Dictionary:
		base.phantom_arena = {"day":-1,"wins_today":0,"claimed_today":false}
	if not base.get("novice_journey") is Dictionary:
		base.novice_journey = {"claimed":[]}
	if not base.get("daily_first_win") is Dictionary:
		base.daily_first_win = {"day":-1,"claimed":false}
	if not base.get("combat_consumables") is Dictionary:
		base.combat_consumables = {"strength":0,"focus":0,"energy":0,"shield":0,"max_hp":0}
	else:
		for cc_key in ["strength", "focus", "energy", "shield", "max_hp"]:
			if not base.combat_consumables.has(cc_key):
				base.combat_consumables[cc_key] = 0
	if not base.get("curse_run") is Dictionary:
		base.curse_run = {"selected":"","floors":{},"records":{},"cleared":[]}
	else:
		if not base.curse_run.has("selected"): base.curse_run.selected = ""
		if not base.curse_run.get("floors") is Dictionary: base.curse_run.floors = {}
		if not base.curse_run.get("records") is Dictionary: base.curse_run.records = {}
		if not base.curse_run.get("cleared") is Array: base.curse_run.cleared = []
	if not base.get("world_event_record") is Dictionary:
		base.world_event_record = {"period":-1,"claimed":false,"badges":[]}
	else:
		if not base.world_event_record.has("period"): base.world_event_record.period = -1
		if not base.world_event_record.has("claimed"): base.world_event_record.claimed = false
		if not base.world_event_record.get("badges") is Array: base.world_event_record.badges = []
	if not base.get("feature_unlocks_seen") is Array: base.feature_unlocks_seen = []
	# Runs unconditionally on every load, not just when the field is entirely missing: a save
	# from before this field existed has necessarily already lived past whatever unlock
	# thresholds it currently exceeds, so those must be backfilled as "already seen" the same
	# way — but a save that already HAS the field (from a previous version of this game) also
	# needs each entry checked individually, because SpiritContent.FEATURE_UNLOCKS itself grows
	# over time (this is exactly what happened when the per-tier A2-A5 entries were added after
	# feature_unlocks_seen already shipped). Backfilling only on total absence would have missed
	# those for every existing player already past stage 50/100/150/200 — their very next
	# battle win would have fired 2-4 "New!" toasts back to back for tiers they'd had available
	# for weeks, since _toast() has no queue (see game._check_feature_unlocks()'s own comment).
	# Idempotent either way: an id already in the array is simply skipped, so this is safe to
	# run every single load rather than only reasoning about it once at migration time.
	var seen_unlocks: Array = base.feature_unlocks_seen
	for entry in SpiritContent.FEATURE_UNLOCKS:
		var unlock_id: String = str(entry.id)
		if seen_unlocks.has(unlock_id): continue
		var current: int = int(base.unlocked) if str(entry.kind) == "unlocked" else int(base.difficulty)
		if current >= int(entry.threshold): seen_unlocks.append(unlock_id)
	base.feature_unlocks_seen = seen_unlocks
	if not base.get("friends") is Array: base.friends = []
	# map_choices stores the player's branch path selection per stage index (String key).
	# An empty dict means no choices made yet (all nodes are undecided / use fallback).
	if not base.get("map_choices") is Dictionary: base.map_choices = {}
	if not base.get("stamina") is Dictionary:
		base.stamina = {"current":100,"max":100,"last_regen_time":0}
	else:
		var max_stam: int = maxi(10, int(base.stamina.get("max", 100)))
		base.stamina.max = max_stam
		base.stamina.current = clampi(int(base.stamina.get("current", 100)), 0, maxi(max_stam, STAMINA_OVERCAP_MAX))
		if not base.stamina.has("last_regen_time"): base.stamina.last_regen_time = 0
	# Saves written before accounts existed get one on load rather than on next write.
	if not base.get("account") is Dictionary or not base.account.has("id"): base.account = new_account()
	if not base.account.has("provider") or base.account.provider == "local": base.account.provider = "guest"
	if not base.account.has("user_id"): base.account.user_id = ""
	if not base.account.has("owner_user_id"):
		base.account.owner_user_id = str(base.account.get("user_id", ""))
	elif str(base.account.get("owner_user_id", "")).strip_edges().is_empty() and not str(base.account.get("user_id", "")).strip_edges().is_empty():
		base.account.owner_user_id = str(base.account.get("user_id", ""))
	if not base.account.has("email"): base.account.email = ""
	if not base.account.has("linked_at"): base.account.linked_at = 0
	if not base.account.has("cloud_synced_at"): base.account.cloud_synced_at = 0
	if not base.has("win_streak"): base.win_streak = int(base.get("career_stats", {}).get("current_win_streak", 0))
	if not base.has("max_win_streak"): base.max_win_streak = int(base.get("career_stats", {}).get("longest_win_streak", 0))
	if not base.has("haptics_enabled"): base.haptics_enabled = true
	if not base.has("music_volume"): base.music_volume = 1.0
	if not base.has("sfx_volume"): base.sfx_volume = 1.0
	if not base.get("deck_presets") is Dictionary:
		base.deck_presets = {"1": base.deck.duplicate(), "2": base.deck.duplicate(), "3": base.deck.duplicate()}
	if not base.get("deck_preset_names") is Dictionary:
		base.deck_preset_names = {"1": "方案 I", "2": "方案 II", "3": "方案 III"}
	if not base.has("active_deck_preset"): base.active_deck_preset = 1
	if not base.get("foil_cards") is Array: base.foil_cards = []
	if not base.get("run_history") is Array: base.run_history = []
	if not base.has("familiar_stage"): base.familiar_stage = 0
	if not base.has("familiar_affinity"): base.familiar_affinity = 0
	if not base.get("astral_roots") is Dictionary:
		base.astral_roots = {"metal": 0, "wood": 0, "water": 0, "fire": 0, "earth": 0}
	if not base.has("astral_sparks"): base.astral_sparks = 0
	if not base.has("pagoda_highest_floor"): base.pagoda_highest_floor = 1
	if not base.get("card_affixes") is Dictionary: base.card_affixes = {}
	if not base.get("fused_cards") is Dictionary: base.fused_cards = {}
	if not base.has("active_hexagram"): base.active_hexagram = ""
	if not base.get("bestiary_kills") is Dictionary: base.bestiary_kills = {}
	if not base.get("hero_skins") is Dictionary:
		base.hero_skins = {}
	for hero_id in ["fox_spirit", "stone_sentinel", "shadow_stalker", "miasma_witch"]:
		var cur_skin_val: String = str(base.hero_skins.get(hero_id, ""))
		if not base.hero_skins.has(hero_id) or cur_skin_val.is_empty() or cur_skin_val.begins_with("{"):
			base.hero_skins[hero_id] = "default"
	for sk_key in base.hero_skins.keys():
		var sk_val: String = str(base.hero_skins[sk_key])
		if sk_val.is_empty() or sk_val.begins_with("{"):
			base.hero_skins[sk_key] = "default"
	if not base.has("auto_battle_enabled"): base.auto_battle_enabled = false
	if not base.has("ascension_level"): base.ascension_level = 0
	if not base.has("highest_ascension"): base.highest_ascension = 0
	if not base.get("phantom_guard") is Dictionary: base.phantom_guard = {}
	if not base.get("pending_sync_queue") is Array: base.pending_sync_queue = []
	if not base.get("daily_challenge_runs") is Dictionary: base.daily_challenge_runs = {}
	if not base.has("cultivation_realm"): base.cultivation_realm = 0
	if not base.has("cultivation_exp"): base.cultivation_exp = 0
	if not base.get("lethal_puzzles_cleared") is Array: base.lethal_puzzles_cleared = []
	if not base.has("purged_cards_count"): base.purged_cards_count = 0
	if not base.get("spiritual_roots") is Dictionary:
		base.spiritual_roots = {"metal": 1, "wood": 1, "water": 1, "fire": 1, "earth": 1}
	if not base.has("spiritual_root_points"): base.spiritual_root_points = 3
	if not base.get("card_inscriptions") is Dictionary: base.card_inscriptions = {}
	if not base.has("one_handed_mode"): base.one_handed_mode = "off"
	if not base.has("target_fps"): base.target_fps = 60
	if not base.has("eco_mode"): base.eco_mode = false
	if not base.get("card_mastery") is Dictionary: base.card_mastery = {}
	if not base.get("herb_garden") is Dictionary:
		base.herb_garden = {"purple_lingzhi": 3, "sun_grass": 3, "frost_flower": 3, "last_harvest_time": 0}
	if not base.get("alchemy_pills") is Dictionary:
		base.alchemy_pills = {"qi_pill": 1, "iron_shield_pill": 1, "nine_turn_pill": 0}
	if not base.get("pagoda_soul_pacts") is Array: base.pagoda_soul_pacts = []
	if not base.get("destiny_boons") is Array: base.destiny_boons = []
	if not base.get("awakened_cards") is Array: base.awakened_cards = []
	if not base.get("relics") is Array: base.relics = []
	if not base.get("equipment_slots") is Dictionary: base.equipment_slots = {}
	base["vitality_gourd_hp"] = maxi(0, _safe_int(base.get("vitality_gourd_hp", 0), 0))
	var max_hp_cap: int = compute_profile_max_hp(base, content, false)
	base.health = clampi(_safe_int(base.get("health", 60), 60), 1, max_hp_cap)
	_migrate(base)
	base.schema_version = SCHEMA_VERSION
	return base

const LEGACY_PHANTOM_RUNE_MAP: Dictionary = {
	"r_fire_1": "burning",
	"r_water_1": "siphon",
	"r_wood_1": "swift",
	"r_stone_1": "guardian",
	"r_void_1": "echo",
}

static func _migrate(profile: Dictionary) -> Dictionary:
	var inv_raw: Variant = profile.get("rune_inventory", null)
	if inv_raw is Dictionary:
		var inv: Dictionary = inv_raw as Dictionary
		for legacy_id in LEGACY_PHANTOM_RUNE_MAP:
			if inv.has(legacy_id):
				var cnt: int = maxi(0, _safe_int(inv[legacy_id], 0))
				inv.erase(legacy_id)
				if cnt > 0:
					var canon_id: String = str(LEGACY_PHANTOM_RUNE_MAP[legacy_id])
					inv[canon_id] = maxi(0, _safe_int(inv.get(canon_id, 0), 0)) + cnt
	var disc_raw: Variant = profile.get("compendium_discovered", null)
	if disc_raw is Dictionary:
		var disc_runes_raw: Variant = (disc_raw as Dictionary).get("runes", null)
		if disc_runes_raw is Dictionary:
			var disc_runes: Dictionary = disc_runes_raw as Dictionary
			for legacy_id in LEGACY_PHANTOM_RUNE_MAP:
				if disc_runes.has(legacy_id):
					var was_disc: bool = bool(disc_runes[legacy_id])
					disc_runes.erase(legacy_id)
					if was_disc:
						disc_runes[str(LEGACY_PHANTOM_RUNE_MAP[legacy_id])] = true
	return profile

static var _cached_starting_collection: Dictionary = {}

static func _starting_collection_counts(content: SpiritContent = null) -> Dictionary:
	if content != null:
		var d: Dictionary = {}
		for raw_id in content.raw.startingDeck:
			var sid: String = str(raw_id)
			d[sid] = int(d.get(sid, 0)) + 1
		return d
	if _cached_starting_collection.is_empty():
		var c := SpiritContent.new()
		for raw_id in c.raw.startingDeck:
			var sid: String = str(raw_id)
			_cached_starting_collection[sid] = int(_cached_starting_collection.get(sid, 0)) + 1
	return _cached_starting_collection

static func has_meaningful_progress(profile: Dictionary, content: SpiritContent = null) -> bool:
	if profile.is_empty():
		return false
	if _safe_int(profile.get("unlocked", 0), 0) > 0: return true
	if _safe_int(profile.get("position", 0), 0) > 0: return true
	if _safe_int(profile.get("samsara_count", 0), 0) > 0: return true
	if _safe_int(profile.get("cultivation_realm", 0), 0) > 0: return true
	if _safe_int(profile.get("cultivation_exp", 0), 0) > 0: return true
	if _safe_int(profile.get("gold", 30), 30) != 30: return true
	if _safe_int(profile.get("spirit_jade", 10), 10) != 10: return true
	if _safe_int(profile.get("spirit_dust", 0), 0) > 0: return true
	if _safe_int(profile.get("vitality_gourd_hp", 0), 0) > 0: return true
	if _safe_int(profile.get("abyss_record", 0), 0) > 0: return true
	if _safe_int(profile.get("boss_rush_record", 0), 0) > 0: return true
	if _safe_int(profile.get("pagoda_highest_floor", 1), 1) > 1: return true
	var sp_raw: Variant = profile.get("season_pass", {})
	if sp_raw is Dictionary:
		var sp: Dictionary = sp_raw as Dictionary
		if _safe_int(sp.get("xp", 0), 0) > 0 or bool(sp.get("is_premium", false)):
			return true
	for arr_key in ["relics", "equipment_owned", "lethal_puzzles_cleared", "claimed_stage_events"]:
		var a_raw: Variant = profile.get(arr_key, [])
		if a_raw is Array and not (a_raw as Array).is_empty():
			return true
	for dict_key in ["rune_inventory", "upgrades", "card_runes", "fused_cards"]:
		var d_raw: Variant = profile.get(dict_key, {})
		if d_raw is Dictionary and not (d_raw as Dictionary).is_empty():
			return true
	var cs_raw: Variant = profile.get("career_stats", {})
	if cs_raw is Dictionary and _safe_int((cs_raw as Dictionary).get("total_battles", 0), 0) > 0:
		return true
	var col_raw: Variant = profile.get("collection", null)
	if col_raw is Dictionary:
		var col: Dictionary = col_raw as Dictionary
		if not col.is_empty():
			var def_col: Dictionary = _starting_collection_counts(content)
			if col.size() != def_col.size():
				return true
			for k in col:
				if _safe_int(col[k], 0) != int(def_col.get(k, -1)):
					return true
	return false

static func compute_profile_max_hp(profile: Dictionary, content: SpiritContent = null, include_consumables: bool = false) -> int:
	var bonus_max_hp: int = 0
	if content != null:
		var hero_id: String = str(profile.get("hero_class", "fox_spirit"))
		var hm_raw: Variant = profile.get("hero_masteries", {})
		var xp: int = 0
		if hm_raw is Dictionary:
			var hero_entry: Variant = (hm_raw as Dictionary).get(hero_id, {})
			if hero_entry is Dictionary:
				xp = _safe_int((hero_entry as Dictionary).get("xp", 0), 0)
		var m_bonuses: Dictionary = content.mastery_bonuses(hero_id, content.mastery_level_for_xp(xp))
		bonus_max_hp += _safe_int(m_bonuses.get("max_hp", 0), 0)
		var samsara_cnt: int = maxi(0, _safe_int(profile.get("samsara_count", 0), 0))
		if samsara_cnt > 0:
			bonus_max_hp += _safe_int(content.samsara_bonuses(samsara_cnt).get("max_hp", 0), 0)
		var meridians: Dictionary = profile.get("meridians", {}) as Dictionary if profile.get("meridians") is Dictionary else {}
		bonus_max_hp += _safe_int(content.meridian_bonuses(meridians).get("max_hp", 0), 0)
	bonus_max_hp += maxi(0, _safe_int(profile.get("vitality_gourd_hp", 0), 0))
	bonus_max_hp += maxi(0, _safe_int(profile.get("cultivation_realm", 0), 0)) * 10
	if include_consumables:
		var cc_dict: Variant = profile.get("combat_consumables", {})
		if cc_dict is Dictionary:
			bonus_max_hp += maxi(0, _safe_int((cc_dict as Dictionary).get("max_hp", 0), 0))
	var roots: Dictionary = profile.get("astral_roots", {}) as Dictionary if profile.get("astral_roots") is Dictionary else {}
	var pacts: Array = profile.get("pagoda_soul_pacts", []) as Array if profile.get("pagoda_soul_pacts") is Array else []
	var read_only_bonuses: Dictionary = {
		"max_hp": bonus_max_hp,
		"astral_roots": roots,
		"pagoda_soul_pacts": pacts,
	}
	var equipped: Array = (profile.get("equipment_slots") as Dictionary).values() if profile.get("equipment_slots") is Dictionary else []
	var inscriptions: Dictionary = profile.get("equipment_inscriptions", {}) as Dictionary if profile.get("equipment_inscriptions") is Dictionary else {}
	var relics: Array = profile.get("relics", []) as Array if profile.get("relics") is Array else []
	return SpiritCombat.compute_player_max_hp(60, equipped, inscriptions, relics, read_only_bonuses, content)

static func write(profile: Dictionary, preserve_updated_at: bool = false) -> void:
	# updated_at is what cloud sync compares to resolve which copy is newer.
	if not preserve_updated_at:
		profile.updated_at = int(Time.get_unix_time_from_system())
	profile.schema_version = SCHEMA_VERSION
	var json_payload := JSON.stringify(profile, "  ")
	# 1. Write to temporary file first (atomic write)
	var tmp_path := PATH + ".tmp"
	var tmp_file := FileAccess.open(tmp_path, FileAccess.WRITE)
	if tmp_file != null:
		tmp_file.store_string(json_payload)
		tmp_file.close()
		# 2. Backup existing valid save only if it parses & passes schema validation
		if FileAccess.file_exists(PATH):
			var cur_file := FileAccess.open(PATH, FileAccess.READ)
			if cur_file != null:
				var cur_text := cur_file.get_as_text()
				cur_file.close()
				if not cur_text.is_empty():
					var cur_parsed: Variant = JSON.parse_string(cur_text)
					if _is_valid_raw_profile(cur_parsed):
						var bak_file := FileAccess.open(PATH + ".bak", FileAccess.WRITE)
						if bak_file != null:
							bak_file.store_string(cur_text)
							bak_file.close()
		# 3. Commit tmp to target PATH
		var dir := DirAccess.open("user://")
		if dir != null:
			if FileAccess.file_exists(PATH):
				dir.remove(PATH.get_file())
			dir.rename(tmp_path.get_file(), PATH.get_file())
		else:
			var direct_file := FileAccess.open(PATH, FileAccess.WRITE)
			if direct_file != null:
				direct_file.store_string(json_payload)
				direct_file.close()
	else:
		var direct_file := FileAccess.open(PATH, FileAccess.WRITE)
		if direct_file != null:
			direct_file.store_string(json_payload)
			direct_file.close()

static func invest_spiritual_root(profile: Dictionary, element: String) -> bool:
	if int(profile.get("spiritual_root_points", 0)) <= 0: return false
	if not profile.get("spiritual_roots") is Dictionary:
		profile.spiritual_roots = {"metal": 1, "wood": 1, "water": 1, "fire": 1, "earth": 1}
	if not profile.spiritual_roots.has(element): return false
	profile.spiritual_roots[element] = int(profile.spiritual_roots[element]) + 1
	profile.spiritual_root_points = int(profile.get("spiritual_root_points", 0)) - 1
	write(profile)
	return true

static func inscribe_card(profile: Dictionary, card_id: String, rune_kind: String) -> bool:
	if not profile.get("card_inscriptions") is Dictionary:
		profile.card_inscriptions = {}
	profile.card_inscriptions[card_id] = rune_kind
	write(profile)
	return true

static func record_pagoda_progress(profile: Dictionary, floor: int) -> void:
	profile.pagoda_highest_floor = maxi(int(profile.get("pagoda_highest_floor", 1)), floor)
	write(profile)

static func purge_card_from_deck(profile: Dictionary, card_id: String, content: SpiritContent = null) -> bool:
	if not profile.get("deck") is Array: return false
	var deck: Array = profile.deck
	if deck.size() < 25: return false
	var idx := deck.find(card_id)
	if idx == -1: return false
	if deck.size() > 25:
		deck.remove_at(idx)
		if profile.get("collection") is Dictionary:
			var cur_col: int = _safe_int(profile.collection.get(card_id, 0), 0)
			if cur_col > 0:
				profile.collection[card_id] = cur_col - 1
		profile.purged_cards_count = _safe_int(profile.get("purged_cards_count", 0), 0) + 1
		write(profile)
		return true
	# deck.size() == 25: require a distinct owned un-decked non-Curse card to atomically refill
	if not (profile.get("collection") is Dictionary):
		return false
	var col: Dictionary = profile.collection
	var fused: Dictionary = profile.get("fused_cards", {}) if profile.get("fused_cards") is Dictionary else {}
	var c: SpiritContent = content if content != null else SpiritContent.new()
	var col_keys: Array = col.keys()
	col_keys.sort()
	var replacement_id: String = ""
	for raw_k in col_keys:
		var cid: String = str(raw_k)
		if cid == card_id:
			continue
		var owned_n: int = maxi(0, _safe_int(col.get(cid, 0), 0))
		if owned_n <= deck.count(cid):
			continue
		if not _is_valid_deck_card(cid, fused, c):
			continue
		replacement_id = cid
		break
	if replacement_id.is_empty():
		return false
	var cur_owned: int = _safe_int(col.get(card_id, 0), 0)
	if cur_owned > 0:
		col[card_id] = cur_owned - 1
	deck[idx] = replacement_id
	profile.purged_cards_count = _safe_int(profile.get("purged_cards_count", 0), 0) + 1
	write(profile)
	return true

static func advance_cultivation_realm(profile: Dictionary, content: SpiritContent = null) -> bool:
	var cur: int = _safe_int(profile.get("cultivation_realm", 0), 0)
	if cur >= 4: return false
	profile.cultivation_realm = cur + 1
	profile.cultivation_exp = 0
	# Award realm breakthrough bonus
	var max_hp_cap: int = compute_profile_max_hp(profile, content, false)
	profile.health = clampi(_safe_int(profile.get("health", 60), 60) + 10, 1, max_hp_cap)
	profile.spiritual_root_points = _safe_int(profile.get("spiritual_root_points", 0), 0) + 2
	write(profile)
	return true

static func has_account_name(profile: Dictionary) -> bool:
	return not str(profile.get("account", {}).get("name", "")).strip_edges().is_empty()

static func is_cloud_linked(profile: Dictionary) -> bool:
	var provider: String = str(profile.get("account", {}).get("provider", "guest"))
	var user_id: String = str(profile.get("account", {}).get("user_id", "")).strip_edges()
	return (provider in ["apple", "google", "supabase", "email", "device"]) and not user_id.is_empty()

static func account_provider(profile: Dictionary) -> String:
	return str(profile.get("account", {}).get("provider", "guest"))

static func owner_user_id(profile: Dictionary) -> String:
	var acc_raw: Variant = profile.get("account", {})
	if not (acc_raw is Dictionary):
		return ""
	var acc: Dictionary = acc_raw as Dictionary
	var owner: String = str(acc.get("owner_user_id", "")).strip_edges()
	if not owner.is_empty():
		return owner
	return str(acc.get("user_id", "")).strip_edges()

static func link_account(profile: Dictionary, provider: String, user_id: String, email: String = "", display_name: String = "", persist_metadata_only: bool = true) -> void:
	if not profile.get("account") is Dictionary:
		profile.account = new_account()
	profile.account.provider = provider
	profile.account.user_id = user_id
	if not user_id.strip_edges().is_empty():
		profile.account.owner_user_id = user_id
	if not email.is_empty():
		profile.account.email = email
	if not display_name.is_empty():
		profile.account.name = display_name
	profile.account.linked_at = int(Time.get_unix_time_from_system())
	write(profile, persist_metadata_only)

static func unlink_account(profile: Dictionary) -> void:
	if not profile.get("account") is Dictionary:
		profile.account = new_account()
	var existing_owner: String = str(profile.account.get("owner_user_id", "")).strip_edges()
	var existing_uid: String = str(profile.account.get("user_id", "")).strip_edges()
	if existing_owner.is_empty() and not existing_uid.is_empty():
		profile.account.owner_user_id = existing_uid
	profile.account.provider = "guest"
	profile.account.user_id = ""
	profile.account.email = ""
	profile.account.linked_at = 0
	profile.account.cloud_synced_at = 0
	write(profile, true)
	clear_backup()

static func clear_backup() -> void:
	if FileAccess.file_exists(PATH + ".tmp"): DirAccess.remove_absolute(PATH + ".tmp")
	if FileAccess.file_exists(PATH + ".bak"): DirAccess.remove_absolute(PATH + ".bak")

static func reset() -> void:
	if FileAccess.file_exists(PATH): DirAccess.remove_absolute(PATH)
	clear_backup()

static func _merge_max_int_map(dst_raw: Variant, src_raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if dst_raw is Dictionary:
		var dst: Dictionary = dst_raw as Dictionary
		for k in dst:
			out[k] = maxi(0, _safe_int(dst[k], 0))
	if src_raw is Dictionary:
		var src: Dictionary = src_raw as Dictionary
		for k in src:
			var sv: int = maxi(0, _safe_int(src[k], 0))
			out[k] = maxi(int(out.get(k, 0)), sv)
	return out

static func _merge_array_union(dst_raw: Variant, src_raw: Variant) -> Array:
	var out: Array = []
	if dst_raw is Array:
		for item in (dst_raw as Array):
			if not out.has(item):
				out.append(item)
	if src_raw is Array:
		for item in (src_raw as Array):
			if not out.has(item):
				out.append(item)
	return out

static func _merge_dict_add_missing(dst_raw: Variant, src_raw: Variant) -> Dictionary:
	var out: Dictionary = (dst_raw as Dictionary).duplicate(true) if dst_raw is Dictionary else {}
	if src_raw is Dictionary:
		var src: Dictionary = src_raw as Dictionary
		for k in src:
			if not out.has(k):
				var v: Variant = src[k]
				out[k] = v.duplicate(true) if (v is Dictionary or v is Array) else v
	return out

static func merge_profiles(local_p: Dictionary, cloud_p: Dictionary) -> Dictionary:
	var local_ts: int = _safe_int(local_p.get("updated_at", 0), 0)
	var cloud_ts: int = _safe_int(cloud_p.get("updated_at", 0), 0)
	var cloud_newer: bool = cloud_ts > local_ts
	var base: Dictionary = cloud_p.duplicate(true) if cloud_newer else local_p.duplicate(true)
	var other: Dictionary = local_p if cloud_newer else cloud_p
	var merged: Dictionary = base

	# Mutable currencies strictly follow the authoritative newer snapshot (no maxi duplication)
	merged["gold"] = maxi(0, _safe_int(base.get("gold", 0), 0))
	merged["spirit_jade"] = maxi(0, _safe_int(base.get("spirit_jade", 0), 0))
	var base_dust: int = maxi(0, _safe_int(base.get("spirit_dust", 0), 0)) + maxi(0, _safe_int(base.get("card_dust", 0), 0))
	merged["spirit_dust"] = base_dust
	merged.erase("card_dust")

	# High-water progression scalars (unlocked/position coupled to samsara_count to prevent NG+ stage skipping)
	var base_samsara: int = _safe_int(base.get("samsara_count", 0), 0)
	var other_samsara: int = _safe_int(other.get("samsara_count", 0), 0)
	merged["samsara_count"] = maxi(base_samsara, other_samsara)
	if base_samsara > other_samsara:
		merged["unlocked"] = _safe_int(base.get("unlocked", 0), 0)
		merged["position"] = _safe_int(base.get("position", 0), 0)
	elif other_samsara > base_samsara:
		merged["unlocked"] = _safe_int(other.get("unlocked", 0), 0)
		merged["position"] = _safe_int(other.get("position", 0), 0)
	else:
		merged["unlocked"] = maxi(_safe_int(base.get("unlocked", 0), 0), _safe_int(other.get("unlocked", 0), 0))
		merged["position"] = maxi(_safe_int(base.get("position", 0), 0), _safe_int(other.get("position", 0), 0))
	merged["highest_ascension"] = maxi(_safe_int(base.get("highest_ascension", 0), 0), _safe_int(other.get("highest_ascension", 0), 0))
	merged["ascension_level"] = mini(int(merged["highest_ascension"]), maxi(_safe_int(base.get("ascension_level", 0), 0), _safe_int(other.get("ascension_level", 0), 0)))
	merged["sanctuary_last_pet_day"] = maxi(_safe_int(base.get("sanctuary_last_pet_day", -1), -1), _safe_int(other.get("sanctuary_last_pet_day", -1), -1))
	merged["sanctuary_last_harvest_day"] = maxi(_safe_int(base.get("sanctuary_last_harvest_day", -1), -1), _safe_int(other.get("sanctuary_last_harvest_day", -1), -1))
	merged["abyss_floor"] = maxi(_safe_int(base.get("abyss_floor", 1), 1), _safe_int(other.get("abyss_floor", 1), 1))
	merged["abyss_record"] = maxi(_safe_int(base.get("abyss_record", 0), 0), _safe_int(other.get("abyss_record", 0), 0))
	merged["boss_rush_floor"] = maxi(_safe_int(base.get("boss_rush_floor", 1), 1), _safe_int(other.get("boss_rush_floor", 1), 1))
	merged["boss_rush_record"] = maxi(_safe_int(base.get("boss_rush_record", 0), 0), _safe_int(other.get("boss_rush_record", 0), 0))
	merged["pagoda_highest_floor"] = maxi(_safe_int(base.get("pagoda_highest_floor", 1), 1), _safe_int(other.get("pagoda_highest_floor", 1), 1))
	merged["vitality_gourd_hp"] = maxi(maxi(0, _safe_int(base.get("vitality_gourd_hp", 0), 0)), maxi(0, _safe_int(other.get("vitality_gourd_hp", 0), 0)))
	merged["cultivation_realm"] = maxi(_safe_int(base.get("cultivation_realm", 0), 0), _safe_int(other.get("cultivation_realm", 0), 0))
	merged["familiar_stage"] = maxi(_safe_int(base.get("familiar_stage", 0), 0), _safe_int(other.get("familiar_stage", 0), 0))
	merged["familiar_affinity"] = maxi(_safe_int(base.get("familiar_affinity", 0), 0), _safe_int(other.get("familiar_affinity", 0), 0))
	merged["max_win_streak"] = maxi(_safe_int(base.get("max_win_streak", 0), 0), _safe_int(other.get("max_win_streak", 0), 0))
	merged["updated_at"] = maxi(local_ts, cloud_ts)

	# Monotonic integer maps (maxi per key)
	for int_map_key in ["collection", "upgrades", "rune_inventory", "equipment_tiers", "card_mastery", "bestiary_kills", "astral_roots", "spiritual_roots", "meridians", "lifetime_stats"]:
		if base.has(int_map_key) or other.has(int_map_key):
			merged[int_map_key] = _merge_max_int_map(base.get(int_map_key), other.get(int_map_key))

	# Hero masteries (per hero xp = maxi)
	if base.has("hero_masteries") or other.has("hero_masteries"):
		var hm: Dictionary = (base.get("hero_masteries") as Dictionary).duplicate(true) if base.get("hero_masteries") is Dictionary else {}
		if other.get("hero_masteries") is Dictionary:
			var other_hm: Dictionary = other["hero_masteries"] as Dictionary
			for hero_id in other_hm:
				var other_entry: Variant = other_hm[hero_id]
				if not (other_entry is Dictionary):
					continue
				if not hm.has(hero_id) or not (hm[hero_id] is Dictionary):
					hm[hero_id] = (other_entry as Dictionary).duplicate(true)
				else:
					var base_entry: Dictionary = hm[hero_id] as Dictionary
					base_entry["xp"] = maxi(_safe_int(base_entry.get("xp", 0), 0), _safe_int((other_entry as Dictionary).get("xp", 0), 0))
					hm[hero_id] = base_entry
		merged["hero_masteries"] = hm

	# Deduplicated set/array unions
	for arr_key in [
		"relics", "equipment_owned", "foil_cards", "awakened_cards",
		"claimed_stage_events", "compendium_milestones_claimed", "lethal_puzzles_cleared",
		"feature_unlocks_seen", "pagoda_soul_pacts", "destiny_boons", "abyss_boons",
		"return_days_reported"
	]:
		if base.has(arr_key) or other.has(arr_key):
			merged[arr_key] = _merge_array_union(base.get(arr_key), other.get(arr_key))

	# Compendium discovered: supports both live Dictionary categories ({id: true}) and legacy Array categories
	var base_disc_raw: Variant = base.get("compendium_discovered", {})
	var c_disc: Dictionary = (base_disc_raw as Dictionary).duplicate(true) if base_disc_raw is Dictionary else {}
	var other_disc_raw: Variant = other.get("compendium_discovered", {})
	var other_disc: Dictionary = other_disc_raw as Dictionary if other_disc_raw is Dictionary else {}
	for k in other_disc:
		var b_cat: Variant = c_disc.get(k, null)
		var o_cat: Variant = other_disc[k]
		if b_cat is Dictionary or o_cat is Dictionary:
			var cat_dict: Dictionary = {}
			if b_cat is Dictionary:
				for dk in (b_cat as Dictionary):
					if bool((b_cat as Dictionary)[dk]):
						cat_dict[dk] = true
			elif b_cat is Array:
				for item in (b_cat as Array):
					cat_dict[str(item)] = true
			if o_cat is Dictionary:
				for dk in (o_cat as Dictionary):
					if bool((o_cat as Dictionary)[dk]):
						cat_dict[dk] = true
			elif o_cat is Array:
				for item in (o_cat as Array):
					cat_dict[str(item)] = true
			c_disc[k] = cat_dict
		else:
			c_disc[k] = _merge_array_union(b_cat if b_cat is Array else [], o_cat if o_cat is Array else [])
	merged["compendium_discovered"] = c_disc

	# Dict unions (add missing keys from other)
	for dict_key in [
		"achievements_unlocked", "achievements_claimed", "tutorials_seen",
		"equipment_inscriptions", "card_inscriptions", "card_affixes", "fused_cards",
		"card_branches"
	]:
		if base.has(dict_key) or other.has(dict_key):
			merged[dict_key] = _merge_dict_add_missing(base.get(dict_key), other.get(dict_key))

	# Hero skins: preserve unlocked non-default skins from other when base has default/empty
	if base.has("hero_skins") or other.has("hero_skins"):
		var hs: Dictionary = (base.get("hero_skins") as Dictionary).duplicate(true) if base.get("hero_skins") is Dictionary else {}
		if other.get("hero_skins") is Dictionary:
			var other_hs: Dictionary = other["hero_skins"] as Dictionary
			for hero_id in other_hs:
				var other_skin: String = str(other_hs[hero_id]).strip_edges()
				var base_skin: String = str(hs.get(hero_id, "")).strip_edges()
				if not other_skin.is_empty() and other_skin != "default" and (base_skin.is_empty() or base_skin == "default"):
					hs[hero_id] = other_skin
				elif not hs.has(hero_id):
					hs[hero_id] = other_skin if not other_skin.is_empty() else "default"
		merged["hero_skins"] = hs

	# Career stats: monotonic maxi across lifetime counters, favorite_cards map, and hall_of_fame union
	if base.has("career_stats") or other.has("career_stats"):
		var cs: Dictionary = (base.get("career_stats") as Dictionary).duplicate(true) if base.get("career_stats") is Dictionary else {}
		var other_cs: Dictionary = other.get("career_stats") as Dictionary if other.get("career_stats") is Dictionary else {}
		for cs_key in [
			"total_battles", "victories", "defeats", "longest_win_streak",
			"total_damage_dealt", "total_shield_gained", "total_cards_played",
			"elites_slain", "bosses_slain"
		]:
			if cs.has(cs_key) or other_cs.has(cs_key):
				cs[cs_key] = maxi(_safe_int(cs.get(cs_key, 0), 0), _safe_int(other_cs.get(cs_key, 0), 0))
		if cs.has("favorite_cards") or other_cs.has("favorite_cards"):
			cs["favorite_cards"] = _merge_max_int_map(cs.get("favorite_cards", {}), other_cs.get("favorite_cards", {}))
		if cs.has("hall_of_fame") or other_cs.has("hall_of_fame"):
			cs["hall_of_fame"] = _merge_array_union(cs.get("hall_of_fame", []), other_cs.get("hall_of_fame", []))
		merged["career_stats"] = cs

	# Nested progression dicts
	if base.has("novice_journey") or other.has("novice_journey"):
		var nj: Dictionary = (base.get("novice_journey") as Dictionary).duplicate(true) if base.get("novice_journey") is Dictionary else {"claimed": []}
		var other_nj: Dictionary = other.get("novice_journey") as Dictionary if other.get("novice_journey") is Dictionary else {}
		nj["claimed"] = _merge_array_union(nj.get("claimed", []), other_nj.get("claimed", []))
		merged["novice_journey"] = nj

	if base.has("seven_day_journey") or other.has("seven_day_journey"):
		var sdj: Dictionary = (base.get("seven_day_journey") as Dictionary).duplicate(true) if base.get("seven_day_journey") is Dictionary else {"unlocked_day": 1, "claimed": [], "progress": {}}
		var other_sdj: Dictionary = other.get("seven_day_journey") as Dictionary if other.get("seven_day_journey") is Dictionary else {}
		sdj["unlocked_day"] = maxi(_safe_int(sdj.get("unlocked_day", 1), 1), _safe_int(other_sdj.get("unlocked_day", 1), 1))
		sdj["claimed"] = _merge_array_union(sdj.get("claimed", []), other_sdj.get("claimed", []))
		merged["seven_day_journey"] = sdj

	if base.has("season_pass") or other.has("season_pass"):
		var sp: Dictionary = (base.get("season_pass") as Dictionary).duplicate(true) if base.get("season_pass") is Dictionary else {"season_id": 1, "season_name": "灵火初醒", "xp": 0, "claimed_free": [], "claimed_premium": [], "is_premium": false}
		var other_sp: Dictionary = other.get("season_pass") as Dictionary if other.get("season_pass") is Dictionary else {}
		sp["xp"] = maxi(_safe_int(sp.get("xp", 0), 0), _safe_int(other_sp.get("xp", 0), 0))
		sp["claimed_free"] = _merge_array_union(sp.get("claimed_free", []), other_sp.get("claimed_free", []))
		sp["claimed_premium"] = _merge_array_union(sp.get("claimed_premium", []), other_sp.get("claimed_premium", []))
		# Take is_premium strictly from the authoritative newer snapshot (base) to prevent reviving revoked entitlements
		sp["is_premium"] = bool((base.get("season_pass") as Dictionary).get("is_premium", false)) if base.get("season_pass") is Dictionary else false
		merged["season_pass"] = sp

	if base.has("entitlements") or other.has("entitlements"):
		var ent: Dictionary = (base.get("entitlements") as Dictionary).duplicate(true) if base.get("entitlements") is Dictionary else {}
		if base.get("entitlements") is Dictionary and (base["entitlements"] as Dictionary).has(PurchaseService.ENTITLEMENT_SEASON_PASS):
			ent[PurchaseService.ENTITLEMENT_SEASON_PASS] = bool((base["entitlements"] as Dictionary).get(PurchaseService.ENTITLEMENT_SEASON_PASS, false))
		elif merged.get("season_pass") is Dictionary:
			ent[PurchaseService.ENTITLEMENT_SEASON_PASS] = bool((merged["season_pass"] as Dictionary).get("is_premium", false))
		merged["entitlements"] = ent

	if base.has("curse_run") or other.has("curse_run"):
		var cr: Dictionary = (base.get("curse_run") as Dictionary).duplicate(true) if base.get("curse_run") is Dictionary else {"selected": "", "floors": {}, "records": {}, "cleared": []}
		var other_cr: Dictionary = other.get("curse_run") as Dictionary if other.get("curse_run") is Dictionary else {}
		cr["cleared"] = _merge_array_union(cr.get("cleared", []), other_cr.get("cleared", []))
		cr["records"] = _merge_max_int_map(cr.get("records", {}), other_cr.get("records", {}))
		merged["curse_run"] = cr

	if base.has("world_event_record") or other.has("world_event_record"):
		var wer: Dictionary = (base.get("world_event_record") as Dictionary).duplicate(true) if base.get("world_event_record") is Dictionary else {"period": -1, "claimed": false, "badges": []}
		var other_wer: Dictionary = other.get("world_event_record") as Dictionary if other.get("world_event_record") is Dictionary else {}
		wer["badges"] = _merge_array_union(wer.get("badges", []), other_wer.get("badges", []))
		merged["world_event_record"] = wer

	if base.has("daily_trial_record") or other.has("daily_trial_record"):
		var dtr: Dictionary = (base.get("daily_trial_record") as Dictionary).duplicate(true) if base.get("daily_trial_record") is Dictionary else {"day": -1, "stage": 0, "badges": 0, "best_stage": 0, "streak": 0, "streak_claimed": [], "history": []}
		var other_dtr: Dictionary = other.get("daily_trial_record") as Dictionary if other.get("daily_trial_record") is Dictionary else {}
		dtr["best_stage"] = maxi(_safe_int(dtr.get("best_stage", 0), 0), _safe_int(other_dtr.get("best_stage", 0), 0))
		dtr["streak_claimed"] = _merge_array_union(dtr.get("streak_claimed", []), other_dtr.get("streak_claimed", []))
		merged["daily_trial_record"] = dtr

	if base.has("weekly_challenge_record") or other.has("weekly_challenge_record"):
		var wcr: Dictionary = (base.get("weekly_challenge_record") as Dictionary).duplicate(true) if base.get("weekly_challenge_record") is Dictionary else {"week": -1, "stage": 0, "badges": 0, "best_stage": 0}
		var other_wcr: Dictionary = other.get("weekly_challenge_record") as Dictionary if other.get("weekly_challenge_record") is Dictionary else {}
		wcr["best_stage"] = maxi(_safe_int(wcr.get("best_stage", 0), 0), _safe_int(other_wcr.get("best_stage", 0), 0))
		wcr["badges"] = maxi(_safe_int(wcr.get("badges", 0), 0), _safe_int(other_wcr.get("badges", 0), 0))
		var base_week: int = _safe_int(wcr.get("week", -1), -1)
		var other_week: int = _safe_int(other_wcr.get("week", -1), -1)
		if base_week != -1 and base_week == other_week:
			wcr["stage"] = maxi(_safe_int(wcr.get("stage", 0), 0), _safe_int(other_wcr.get("stage", 0), 0))
		elif base_week == -1 and other_week != -1:
			wcr["week"] = other_week
			wcr["stage"] = _safe_int(other_wcr.get("stage", 0), 0)
		merged["weekly_challenge_record"] = wcr

	# Preserve linked account metadata when merging a cloud save with a local save
	if not is_cloud_linked(merged) and is_cloud_linked(other):
		merged["account"] = (other["account"] as Dictionary).duplicate(true)
	elif is_cloud_linked(merged) and is_cloud_linked(other):
		var m_acc: Dictionary = merged["account"] as Dictionary
		var o_acc: Dictionary = other["account"] as Dictionary
		m_acc["cloud_synced_at"] = maxi(_safe_int(m_acc.get("cloud_synced_at", 0), 0), _safe_int(o_acc.get("cloud_synced_at", 0), 0))
		if str(m_acc.get("owner_user_id", "")).is_empty() and not str(o_acc.get("owner_user_id", "")).is_empty():
			m_acc["owner_user_id"] = o_acc["owner_user_id"]
		if str(m_acc.get("name", "")).is_empty() and not str(o_acc.get("name", "")).is_empty():
			m_acc["name"] = o_acc["name"]
		if str(m_acc.get("email", "")).is_empty() and not str(o_acc.get("email", "")).is_empty():
			m_acc["email"] = o_acc["email"]
		merged["account"] = m_acc

	_migrate(merged)
	return merged

static func get_mastery_tier_for_count(count: int) -> int:
	if count >= 60: return 3 # 出神入化 (Awakened)
	if count >= 30: return 2 # 融会贯通
	if count >= 10: return 1 # 初窥门径
	return 0 # 未入流

static func add_card_mastery(profile: Dictionary, card_id: String, amount: int = 1) -> Dictionary:
	if not profile.get("card_mastery") is Dictionary:
		profile.card_mastery = {}
	var cur: int = int(profile.card_mastery.get(card_id, 0))
	var new_val: int = cur + amount
	profile.card_mastery[card_id] = new_val
	var old_tier := get_mastery_tier_for_count(cur)
	var new_tier := get_mastery_tier_for_count(new_val)
	write(profile)
	return {"card_id": card_id, "count": new_val, "tier": new_tier, "leveled_up": new_tier > old_tier}

static func get_card_mastery_tier(profile: Dictionary, card_id: String) -> int:
	var count: int = int(profile.get("card_mastery", {}).get(card_id, 0))
	return get_mastery_tier_for_count(count)

static func is_card_awakened(profile: Dictionary, card_id: String) -> bool:
	return get_card_mastery_tier(profile, card_id) >= 3

static func herb_harvest_remaining_seconds(profile: Dictionary, now_ts: int = -1) -> int:
	var garden_raw: Variant = profile.get("herb_garden", {})
	if not (garden_raw is Dictionary):
		return 0
	var last_ts: int = _safe_int((garden_raw as Dictionary).get("last_harvest_time", 0), 0)
	if last_ts <= 0:
		return 0
	var cur_now: int = now_ts if now_ts >= 0 else int(Time.get_unix_time_from_system())
	var elapsed: int = cur_now - last_ts
	if elapsed < 0:
		return HERB_HARVEST_COOLDOWN_SECONDS
	return maxi(0, HERB_HARVEST_COOLDOWN_SECONDS - elapsed)

static func harvest_herbs(profile: Dictionary, now_ts: int = -1) -> Dictionary:
	if not profile.get("herb_garden") is Dictionary:
		profile.herb_garden = {"purple_lingzhi": 0, "sun_grass": 0, "frost_flower": 0, "last_harvest_time": 0}
	var cur_now: int = now_ts if now_ts >= 0 else int(Time.get_unix_time_from_system())
	var rem: int = herb_harvest_remaining_seconds(profile, cur_now)
	if rem > 0:
		return {}
	var gained := {
		"purple_lingzhi": 2,
		"sun_grass": 2,
		"frost_flower": 2
	}
	for herb in gained:
		profile.herb_garden[herb] = _safe_int(profile.herb_garden.get(herb, 0), 0) + int(gained[herb])
	profile.herb_garden.last_harvest_time = cur_now
	write(profile)
	return gained

static func craft_pill(profile: Dictionary, recipe_id: String) -> bool:
	if not profile.get("herb_garden") is Dictionary:
		profile.herb_garden = {"purple_lingzhi": 0, "sun_grass": 0, "frost_flower": 0, "last_harvest_time": 0}
	if not profile.get("alchemy_pills") is Dictionary:
		profile.alchemy_pills = {"qi_pill": 0, "iron_shield_pill": 0, "nine_turn_pill": 0}
	var recipe: Dictionary = SpiritContent.ALCHEMY_RECIPES.get(recipe_id, {})
	if recipe.is_empty(): return false
	var cost: Dictionary = recipe.get("cost", {})
	for herb in cost:
		if int(profile.herb_garden.get(herb, 0)) < int(cost[herb]):
			return false
	for herb in cost:
		profile.herb_garden[herb] = int(profile.herb_garden.get(herb, 0)) - int(cost[herb])
	profile.alchemy_pills[recipe_id] = int(profile.alchemy_pills.get(recipe_id, 0)) + 1
	write(profile)
	return true

static func consume_pill(profile: Dictionary, pill_id: String) -> bool:
	if not profile.get("alchemy_pills") is Dictionary:
		return false
	var cur: int = int(profile.alchemy_pills.get(pill_id, 0))
	if cur <= 0: return false
	profile.alchemy_pills[pill_id] = cur - 1
	write(profile)
	return true

static func bind_soul_pact(profile: Dictionary, pact_id: String) -> bool:
	if not profile.get("pagoda_soul_pacts") is Array:
		profile.pagoda_soul_pacts = []
	if not SpiritContent.PAGODA_SOUL_PACTS.has(pact_id):
		return false
	if profile.pagoda_soul_pacts.has(pact_id):
		return false
	profile.pagoda_soul_pacts.append(pact_id)
	write(profile)
	return true

static func unbind_soul_pact(profile: Dictionary, pact_id: String) -> bool:
	if not profile.get("pagoda_soul_pacts") is Array: return false
	var idx: int = profile.pagoda_soul_pacts.find(pact_id)
	if idx == -1: return false
	profile.pagoda_soul_pacts.remove_at(idx)
	write(profile)
	return true

static func set_target_fps(profile: Dictionary, fps: int, content: SpiritContent = null) -> void:
	profile.target_fps = fps
	write(profile, not has_meaningful_progress(profile, content))

static func set_eco_mode(profile: Dictionary, enabled: bool, content: SpiritContent = null) -> void:
	profile.eco_mode = enabled
	write(profile, not has_meaningful_progress(profile, content))


