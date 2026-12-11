extends RefCounted
class_name SpiritCombat

signal event(kind: String, payload: Dictionary)

var content: SpiritContent
var state: Dictionary = {}
var rng := RandomNumberGenerator.new()

func _init(game_content: SpiritContent) -> void:
	content = game_content

static func compute_player_max_hp(base_hp: int, equipment: Array, equipment_inscriptions: Dictionary, relics: Array, hero_bonuses: Dictionary, game_content: SpiritContent) -> int:
	var max_hp: int = base_hp
	var soul_pacts: Array = hero_bonuses.get("pagoda_soul_pacts", []) if hero_bonuses.get("pagoda_soul_pacts") is Array else []
	if soul_pacts.has("asura_blood_pact"):
		max_hp = maxi(1, int(round(float(max_hp) * 0.75)))
	if game_content != null:
		var inscr: Dictionary = game_content.aggregate_inscriptions(equipment, equipment_inscriptions)
		var inscr_hp: int = int(inscr.get("hp", 0))
		if inscr_hp > 0:
			max_hp += inscr_hp
	if relics.has("titanBell"):
		max_hp += 20
	if game_content != null:
		var active_res: Array[Dictionary] = game_content.active_relic_resonances(relics)
		for r in active_res:
			if str(r.get("id", "")) == "res_chaos_titan":
				max_hp += 15
				break
	var roots: Dictionary = hero_bonuses.get("astral_roots", {}) if hero_bonuses.get("astral_roots") is Dictionary else {}
	var r_wood: int = int(roots.get("wood", 0))
	if r_wood > 0:
		max_hp += r_wood * 5
	var bonus_max_hp: int = int(hero_bonuses.get("max_hp", 0))
	if bonus_max_hp > 0:
		max_hp += bonus_max_hp
	return max_hp

func create(seed: int, encounter: Dictionary, deck: Array, player_health: int, upgrades := {}, equipment := [], card_runes := {}, modifier := {}, relics := [], hero_bonuses := {}, equipment_tiers := {}, equipment_inscriptions := {}, card_branches := {}) -> Dictionary:
	rng.seed = seed
	var health_scale: float = modifier.get("health_scale", 1.0)
	var damage_bonus: int = modifier.get("damage_bonus", 0)
	# Only the Daily Trial's "double damage" tag ever sets this — a straight multiplier applied
	# after the flat bonus above, to the boss and its adds alike.
	var damage_mult: float = modifier.get("damage_mult", 1.0)
	var asc_level: int = int(modifier.get("ascension_level", 0))
	if asc_level >= 10:
		damage_mult *= 1.15
	if asc_level >= 15 and (bool(encounter.get("is_boss", false)) or bool(encounter.get("is_great_boss", false)) or str(encounter.get("kind", "")) in ["boss", "greatboss"]):
		health_scale *= 1.25
	var boss_art: String = str(encounter.get("art_key", encounter.get("art", "m_s001")))
	if boss_art.contains("/") or boss_art.contains("."):
		boss_art = boss_art.get_file().get_basename()
	var enc_name: String = str(encounter.get("name", "妖灵"))
	var enc_health: int = int(encounter.get("health", 20))
	var enc_damage: int = int(encounter.get("damage", 0))
	var enc_mech: Dictionary = encounter.get("mechanics", {}) if encounter.get("mechanics") is Dictionary else {}
	var enc_chapter: int = int(encounter.get("chapter", 1))
	var enemies: Array = [_enemy("boss", enc_name, str(encounter.get("name_en", enc_name)), boss_art, int(round(enc_health * health_scale)), int(round((enc_damage + damage_bonus) * damage_mult)), enc_mech)]
	enemies[0]["tier"] = int(encounter.get("tier", 1))
	enemies[0]["shield"] = maxi(int(enemies[0].get("shield", 0)), int(encounter.get("starting_shield", 0)))
	enemies[0]["poison"] = int(encounter.get("starting_poison", 0))
	if bool(encounter.get("is_ghost", false)):
		enemies[0]["is_ghost"] = true
	var add_art: String = str(encounter.get("add_art_key", encounter.get("art_key", boss_art)))
	if add_art.contains("/") or add_art.contains("."):
		add_art = add_art.get_file().get_basename()
	var add_name: String = str(encounter.get("add_name", "灵迹随从"))
	var add_name_en: String = str(encounter.get("add_name_en", "Spirit Minion"))
	for add_index in int(encounter.get("adds", 0)) + int(modifier.get("extra_enemy", 0)):
		enemies.append(_enemy("add-%d" % add_index, add_name, add_name_en, add_art, int(round((9 + enc_chapter) * health_scale)), int(round((2 + enc_chapter / 3 + damage_bonus) * damage_mult)), {}))
	var draw_pile: Array = []
	for i in deck.size(): draw_pile.append({"uid":i,"card_id":deck[i]})
	_shuffle(draw_pile)
	var active_resonances: Array[Dictionary] = content.active_relic_resonances(relics)
	var resonance_ids: Array[String] = []
	for r in active_resonances:
		resonance_ids.append(str(r.get("id", "")))

	var elem_tally: Dictionary = {}
	for c_id in deck:
		var c_info := content.card(str(c_id))
		if str(c_info.get("rarity", "")) == "Starter":
			continue
		var el := str(c_info.get("element", "")).to_lower()
		if el != "":
			elem_tally[el] = int(elem_tally.get(el, 0)) + 1
	var dominant_archetype := ""
	if int(elem_tally.get("fire", 0)) >= 4:
		dominant_archetype = "archetype_fire"
	elif int(elem_tally.get("stone", 0)) >= 4 or int(elem_tally.get("earth", 0)) >= 4:
		dominant_archetype = "archetype_stone"
	elif int(elem_tally.get("poison", 0)) >= 4 or int(elem_tally.get("wood", 0)) >= 4:
		dominant_archetype = "archetype_poison"
	elif int(elem_tally.get("gale", 0)) + int(elem_tally.get("wind", 0)) >= 4 or int(elem_tally.get("thunder", 0)) >= 4:
		dominant_archetype = "archetype_wind"
	state = {
		"player":{"health":player_health,"max_health":60,"shield":0,"burn":0,"poison":0,"focus":0,"strength":0,"weak":0,"vulnerable":0}, "enemies":enemies,
		"draw":draw_pile,"hand":[],"discard":[],"exhaust":[],"energy":2,"turn":1,"phase":"player",
		"boomerang_queue":[],"reverb_queue":[],"overload_pending":0,
		"upgrades":upgrades.duplicate(true),"card_branches":card_branches.duplicate(true),"equipment":equipment.duplicate(),"runes":card_runes.duplicate(true),
		"relics":relics.duplicate(),
		"relic_resonances":resonance_ids,
		"pact_cleansed_turns":0,
		"boons":modifier.get("boons",[]).duplicate(),
		"rune_sets":content.active_rune_sets(card_runes),
		"gale_used":false,
		"spirit_surge_active":false,
		"bastion_form_active":false,
		"shadow_clone_active":false,
		"swift_used":false,"first_attack":false,"moon_used":false,"tide_used":false,"elements":{},"mist_hits":0,"soul_heals":0,"phoenix_used":false,"phoenix_mail_used":false,"phoenix_feather_used":false,
		"revive_chance":modifier.get("revive",0.0),"revives":1 if modifier.get("revive",0.0) > 0 else 0,"modifier":modifier,
		"hero_bonuses":hero_bonuses.duplicate(true),
		"equipment_tiers":equipment_tiers.duplicate(true),
		"equipment_inscriptions":equipment_inscriptions.duplicate(true),
		"inscr_bonuses":content.aggregate_inscriptions(equipment, equipment_inscriptions),
		"encounter":encounter.duplicate(true),
		"is_great_boss":bool(encounter.get("is_great_boss", false)),
		"chapter":int(encounter.get("chapter", 1)),
		"level":int(encounter.get("level", 1)),
		"is_boss":bool(encounter.get("is_boss", false)) or int(encounter.get("level", 1)) == 5 or bool(encounter.get("is_great_boss", false)),
		"last_element":"",
		"weather_affix":str(modifier.get("weather_affix", "")),
		"turn_combo_count":0,
		"turn_attack_count":0,
		"stats":{"damage_dealt":0,"direct_damage":0,"dot_damage":0,"cards_played":0,"shield_gained":0,"shield_blocked":0,"cards_tally":{},"turns_taken":0,"turn_damage":[],"mvp_card":"","mvp_card_damage":0,"last_recorded_total_dmg":0},
		"cards_played_this_turn":0,
		"player_blocked_this_turn":0,
		"mirror_shield_active":false,
		"mirror_shield_consumed":false,
		"hero_class":str(hero_bonuses.get("hero_class", modifier.get("hero_class", "fox_spirit"))),
		"qi_gauge":0,
		"card_affixes":hero_bonuses.get("card_affixes", {}).duplicate() if hero_bonuses.get("card_affixes") is Dictionary else {},
		"active_hexagram":str(modifier.get("active_hexagram", hero_bonuses.get("active_hexagram", ""))),
		"hex_qian_ready":true,
		"hex_kan_triggered_this_turn":false,
		"is_training_dummy":bool(modifier.get("is_training_dummy", false)),
		"current_playing_affix":"",
		"deck_archetype": dominant_archetype,
		"ascension_level": asc_level,
		"is_tribulation": bool(modifier.get("is_tribulation", false)),
		"familiar_qi": 0,
		"season": str(modifier.get("season", "")),
		"spiritual_roots": hero_bonuses.get("spiritual_roots", {"metal": 1, "wood": 1, "water": 1, "fire": 1, "earth": 1}),
		"card_inscriptions": hero_bonuses.get("card_inscriptions", {}),
		"boss_phase_2_triggered": false,
		"is_pagoda": bool(encounter.get("is_pagoda", false)),
		"current_card_id": "",
		"card_mastery": hero_bonuses.get("card_mastery", {}),
		"awakened_cards": hero_bonuses.get("awakened_cards", []),
		"pagoda_soul_pacts": hero_bonuses.get("pagoda_soul_pacts", modifier.get("pagoda_soul_pacts", [])),
		"defense_played_this_turn": false,
		"player_fog_veil": 1 if str(modifier.get("weather_affix", "")) == "fog" else 0,
		"pill_used_this_combat": false,
		"taiji_retained_shield": 0,
		"destiny_boons": hero_bonuses.get("destiny_boons", modifier.get("destiny_boons", [])).duplicate() if (hero_bonuses.get("destiny_boons") is Array or modifier.get("destiny_boons") is Array) else [],
		"phoenix_rebirth_used": false,
		"five_elements_cycle_history": [],
		"heavenly_roots_proc_turn": 0,
		"bestiary_kills": (hero_bonuses.get("bestiary_kills") as Dictionary).duplicate() if hero_bonuses.get("bestiary_kills") is Dictionary else {},
	}
	if state.destiny_boons.has("alchemical_physique"):
		state.player.shield += 4
	var base_after_pact: int = maxi(1, int(round(float(60) * 0.75))) if state.pagoda_soul_pacts.has("asura_blood_pact") else 60
	var max_hp_bonuses: Dictionary = hero_bonuses.duplicate()
	max_hp_bonuses["pagoda_soul_pacts"] = state.pagoda_soul_pacts
	var computed_max_hp: int = SpiritCombat.compute_player_max_hp(60, equipment, equipment_inscriptions, relics, max_hp_bonuses, content)
	var additive_max_hp: int = computed_max_hp - base_after_pact
	if state.pagoda_soul_pacts.has("asura_blood_pact"):
		state.player.health = mini(state.player.health, base_after_pact)
	state.player.max_health = computed_max_hp
	state.player.health += additive_max_hp
	if state.pagoda_soul_pacts.has("taishang_detachment"):
		state.energy += 1
	if state.is_training_dummy:
		enemies.clear()
		enemies.append(_enemy("training_dummy", "机关木人桩", "Training Dummy", "m_s001", 99999, 0, {}))
	var is_elite_or_boss: bool = str(encounter.get("kind", "")) in ["elite", "boss"] or state.is_great_boss or bool(encounter.get("is_boss", false)) or bool(encounter.get("is_elite", false))
	if is_elite_or_boss and not state.is_training_dummy and not enemies.is_empty():
		var mut_keys := ["mut_thorns", "mut_resurrection", "mut_vampiric", "mut_swift"]
		var picked_mut: String = mut_keys[abs(seed) % mut_keys.size()]
		enemies[0]["mutation"] = picked_mut
		if picked_mut == "mut_swift":
			enemies[0]["damage"] = int(enemies[0].get("damage", 0)) + 4
	if str(state.get("active_hexagram", "")) == "hex_xun":
		_draw(1)
	if not enemies.is_empty():
		enemies[0]["is_great_boss"] = state.is_great_boss
		enemies[0]["phase"] = 1
		enemies[0]["phase_triggered"] = false
	# Phase bookkeeping for every enemy, not just the lead one: authored bosses can be fielded
	# anywhere, and a missing key would read as `false` on every check anyway — initialising it
	# explicitly keeps _check_boss_phases() a single lookup rather than a has()-then-get() pair.
	for enemy in state.enemies:
		enemy["phase3_triggered"] = false
	# Apply starting_shield mechanic (separate from shield_per_turn which is applied each enemy turn)
	for enemy in state.enemies:
		var s_shield: int = int(enemy.mechanics.get("starting_shield", 0))
		if s_shield > 0: enemy.shield = s_shield
		if asc_level >= 1 and is_elite_or_boss:
			enemy.shield = int(enemy.get("shield", 0)) + 10
	if equipment.has("jadePlate"):
		var jp_shield: int = [8, 14, 20, 28][clampi(_equip_tier("jadePlate"), 0, 3)]
		state.player.shield += jp_shield
	if equipment.has("focusCharm"):
		var fc_tier: int = clampi(_equip_tier("focusCharm"), 0, 3)
		state.player.focus += [1, 2, 2, 3][fc_tier]
		state.player.strength = int(state.player.get("strength", 0)) + [0, 0, 1, 1][fc_tier]
	var inscr_shield: int = int(state.inscr_bonuses.get("shield", 0))
	if inscr_shield > 0:
		state.player.shield += inscr_shield
	if _has_relic("titanBell"):
		state.player.shield += 15
	if _has_resonance("res_glacial_mirror"):
		state.player.shield += 12
	if _has_resonance("res_phoenix_fire"):
		for enemy in state.enemies:
			_apply_enemy_burn(enemy, 2)
	var fam_stg: int = int(hero_bonuses.get("familiar_stage", 0))
	if fam_stg >= 3:
		state.player.shield += 10
	var roots: Dictionary = hero_bonuses.get("astral_roots", {})
	var r_water: int = int(roots.get("water", 0))
	if r_water > 0:
		state.player.shield += r_water * 5
	var r_metal: int = int(roots.get("metal", 0))
	if r_metal > 0:
		state["astral_metal_bonus"] = r_metal
	var r_fire: int = int(roots.get("fire", 0))
	if r_fire > 0:
		state["astral_fire_burn"] = r_fire
	var r_earth: int = int(roots.get("earth", 0))
	if r_earth > 0:
		state["astral_earth_reduction"] = r_earth
	if _has_relic("chaosPrism"):
		for enemy in state.enemies:
			enemy.shield += 6
	var op_shield: int = int(modifier.get("enemy_opening_shield", 0))
	var elite_shield: int = int(modifier.get("elite_shield_start", 0)) if bool(encounter.get("is_elite", false)) else 0
	if op_shield > 0 or elite_shield > 0:
		for enemy in state.enemies:
			enemy.shield += op_shield + elite_shield
	# Hero Mastery: small always-on bonuses from the active hero's permanent Lv1-5 perks —
	# the same battle-start/first-attack/per-turn hooks relics and equipment already use
	# (see _resolve_effects, play(), end_turn()), just keyed off save-file progression
	# (content.gd's mastery_bonuses()) instead of an item the player is carrying.
	state.player.shield += int(hero_bonuses.get("shield_start", 0))
	state.player.strength += int(hero_bonuses.get("strength_start", 0))
	state.player.focus += int(hero_bonuses.get("focus_start", 0))
	state.energy += int(hero_bonuses.get("energy_turn1", 0))
	var energy_cap: int = int(modifier.get("energy_cap", 0))
	if energy_cap > 0:
		state.energy = mini(state.energy, energy_cap)
	for enemy in state.enemies:
		if int(hero_bonuses.get("burn_start", 0)) > 0: _apply_enemy_burn(enemy, int(hero_bonuses.burn_start))
		if int(hero_bonuses.get("vulnerable_start", 0)) > 0: enemy.vulnerable += int(hero_bonuses.vulnerable_start)
		if int(hero_bonuses.get("poison_start", 0)) > 0: enemy.poison = int(enemy.get("poison", 0)) + int(hero_bonuses.poison_start)
	# Curse Run mutators (Phase 8): applied last, after every other battle-start HP source, so
	# Glass Cannon's cap and Mirror World's swap always reflect the final numbers rather than
	# being clobbered by a relic/mastery bonus that happens to run afterward.
	var mutator_max_hp: int = int(modifier.get("player_max_hp", 0))
	if mutator_max_hp > 0:
		state.player.max_health = mutator_max_hp
		state.player.health = mini(state.player.health, mutator_max_hp)
	if modifier.get("mirror_hp", false) and not state.enemies.is_empty():
		var boss_max: int = int(state.enemies[0].max_health)
		var player_max: int = int(state.player.max_health)
		state.enemies[0].max_health = player_max
		state.enemies[0].health = player_max
		state.player.max_health = boss_max
		state.player.health = boss_max
	var draw_bonus: int = int(hero_bonuses.get("draw_turn1", 0))
	if _has_relic("voidHourglass"):
		for enemy in state.enemies:
			enemy.weak += 1
			enemy.vulnerable += 1
	if _has_relic("shadowCloak"):
		state.player.shield += 12
	if _has_relic("harmoniousBell"):
		var unique_elems := {}
		for c_id in deck:
			var dc := content.card(str(c_id))
			var el: String = str(dc.get("element", ""))
			if el != "": unique_elems[el] = true
		if unique_elems.size() >= 4:
			draw_bonus += 1
	var open_draw: int = 5 + draw_bonus + (1 if _has_relic("cursedTome") else 0)
	if fam_stg >= 2:
		open_draw += 1
	if state.get("destiny_boons", []).has("starlight_transmutation"):
		open_draw += 1
	if state.get("pagoda_soul_pacts", []).has("taishang_detachment"):
		open_draw = maxi(1, open_draw - 1)
	# Opening-hand contract: base opening hand stays 5 cards on Turn 1 even when draw_penalty
	# is active; draw_penalty reduces Turn 2+ per-turn draw in end_turn() (floored at 1).
	_draw(open_draw)
	if _has_relic("mysticScroll") and state.hand.size() < 10:
		for i in range(state.draw.size() - 1, -1, -1):
			var c_card := content.card(str(state.draw[i].card_id))
			if c_card.get("cost", 1) == 0:
				var pulled: Dictionary = state.draw[i]
				state.draw.remove_at(i)
				state.hand.append(pulled)
				break
	if _has_relic("prismaticRune") and not state.hand.is_empty():
		var pick_idx := rng.randi_range(0, state.hand.size() - 1)
		state.runes[state.hand[pick_idx].card_id] = "echo"
	if _has_relic("cursedTome"): _damage_player(2)
	_plan_intents()
	return state

func _heal_player(amount: int, allow_overheal_shield: bool = false) -> int:
	if amount <= 0 or state == null or state.is_empty(): return 0
	if bool(state.get("modifier", {}).get("no_heal", false)): return 0
	var before: int = int(state.player.health)
	var max_hp: int = int(state.player.max_health)
	if allow_overheal_shield and before + amount > max_hp:
		var overheal: int = (before + amount) - max_hp
		state.player.health = max_hp
		state.player.shield += overheal
		if state.has("stats"):
			state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + overheal
		return max_hp - before
	state.player.health = mini(max_hp, before + amount)
	return int(state.player.health) - before

func _canonical_element(raw_el: String) -> String:
	var el := raw_el.to_lower().strip_edges()
	match el:
		"wood", "poison", "toxin": return "wood"
		"fire", "flame": return "fire"
		"earth", "stone": return "earth"
		"metal", "thunder", "lightning", "storm": return "metal"
		"water", "frost", "ice": return "water"
		_: return ""

func _has_relic(id: String) -> bool:
	return state.get("relics", []).has(id)

func _has_resonance(id: String) -> bool:
	return state.get("relic_resonances", []).has(id)

func _has_bestiary_mastery(enemy: Dictionary) -> bool:
	var bk: Variant = state.get("bestiary_kills", {})
	if not (bk is Dictionary):
		return false
	var mid: String = str(enemy.get("art_key", enemy.get("art", "")))
	return not mid.is_empty() and int((bk as Dictionary).get(mid, 0)) >= 5

func _is_burn_immune(enemy: Dictionary) -> bool:
	var m: Variant = enemy.get("mechanics", {})
	return m is Dictionary and bool(m.get("burn_immune", false))

func _apply_enemy_burn(enemy: Dictionary, amount: int) -> int:
	if amount <= 0 or int(enemy.get("health", 0)) <= 0 or _is_burn_immune(enemy):
		return 0
	enemy["burn"] = int(enemy.get("burn", 0)) + amount
	return amount

func _equip_tier(id: String) -> int:
	return int(state.get("equipment_tiers", {}).get(id, 0))

func _is_card_awakened(card_id: String) -> bool:
	if state.get("awakened_cards", []).has(card_id):
		return true
	var count: int = int(state.get("card_mastery", {}).get(card_id, 0))
	return count >= 60

func _is_defense_card(card: Dictionary) -> bool:
	var cid: String = str(card.get("id", ""))
	if cid in ["ward", "defend"]: return true
	var kind: String = str(card.get("kind", ""))
	if kind in ["Defense", "Shield"]: return true
	if int(card.get("shield", 0)) > 0: return true
	for effect in card.get("effects", []):
		if effect is Dictionary and str(effect.get("operation", "")) == "shield":
			return true
	return false

func use_alchemy_pill(pill_id: String) -> bool:
	if state == null or state.is_empty() or str(state.get("phase", "")) != "player":
		return false
	if bool(state.get("pill_used_this_combat", false)):
		return false
	var recipe: Dictionary = SpiritContent.ALCHEMY_RECIPES.get(pill_id, {})
	if recipe.is_empty(): return false
	state.pill_used_this_combat = true
	state.undo_state = {}
	var eff: Dictionary = recipe.get("effect", {})
	var mult: float = 1.5 if state.get("destiny_boons", []).has("alchemical_physique") else 1.0
	var gained_energy: int = 0
	var gained_shield: int = 0
	var healed: int = 0
	var cleansed: bool = false
	if eff.has("energy"):
		var gain_e: int = int(round(float(eff.energy) * mult))
		var energy_before: int = int(state.energy)
		state.energy = mini(10, state.energy + gain_e)
		gained_energy = maxi(0, int(state.energy) - energy_before)
	if eff.has("shield"):
		var gain_s: int = int(round(float(eff.shield) * mult))
		state.player.shield += gain_s
		gained_shield = gain_s
		if state.has("stats"):
			state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + gain_s
	if eff.has("heal"):
		var gain_h: int = int(round(float(eff.heal) * mult))
		var hp_before: int = int(state.player.health)
		_heal_player(gain_h)
		healed = maxi(0, int(state.player.health) - hp_before)
	if bool(eff.get("cleanse", false)):
		state.player.burn = 0
		state.player.poison = 0
		if state.player.has("vulnerable"): state.player.vulnerable = 0
		if state.player.has("weak"): state.player.weak = 0
		cleansed = true
	emit_signal("event", "pill_used", {
		"pill_id": pill_id,
		"recipe": recipe,
		"gained_energy": gained_energy,
		"gained_shield": gained_shield,
		"healed": healed,
		"cleansed": cleansed,
	})
	return true


# Intents are planned a turn ahead and executed exactly as telegraphed, so the icon the
# player reacts to always matches what actually lands.
func _plan_intents() -> void:
	for enemy in state.enemies:
		if enemy.health <= 0: continue
		enemy.intent = _roll_intent(enemy)

func _roll_intent(enemy: Dictionary) -> Dictionary:
	var damage: int = enemy.damage + (enemy.mechanics.get("below_half", 0) if enemy.health <= enemy.max_health / 2 else 0)
	if enemy.mechanics.get("critical_every", 0) > 0 and (enemy.attacks + 1) % enemy.mechanics.critical_every == 0:
		return {"kind":"critical","amount":damage * 2}

	var previous: String = str(enemy.get("intent", {}).get("kind", ""))
	var options: Array = [{"kind":"attack","amount":damage,"weight":12}]
	if enemy.mechanics.get("shield_per_turn", 0) > 0 or enemy.max_health >= 38:
		options.append({"kind":"defend","amount":maxi(4, int(enemy.max_health * 0.12)),"weight":4})
	if enemy.mechanics.get("enrage", 0) > 0 or enemy.max_health >= 52:
		options.append({"kind":"empower","amount":2,"weight":3})
	if enemy.max_health >= 30:
		options.append({"kind":"curse","amount":2,"weight":3})
	if enemy.max_health >= 46:
		options.append({"kind":"attack_defend","amount":maxi(1, int(round(damage * 0.65))),"shield":5,"weight":4})

	var total := 0
	for option in options:
		# Never telegraph the same non-attack intent twice running; it reads as the enemy stalling.
		if option.kind == previous and option.kind != "attack": option.weight = 1
		total += int(option.weight)
	var roll := rng.randi_range(0, maxi(0, total - 1))
	for option in options:
		roll -= int(option.weight)
		if roll < 0: return option
	return options[0]

func _execute_intent(enemy_index: int) -> void:
	var enemy: Dictionary = state.enemies[enemy_index]
	var intent: Dictionary = enemy.get("intent", {})
	if intent.is_empty():
		intent = {"kind": "attack", "amount": int(enemy.get("damage", 1))}
	var kind := str(intent.get("kind", "attack"))
	match kind:
		"defend":
			var defend_amt: int = int(intent.get("amount", 0))
			enemy.shield += defend_amt
			emit_signal("event","intent",{"enemy":enemy_index,"kind":kind,"amount":defend_amt})
		"empower":
			var empower_amt: int = int(intent.get("amount", 0))
			enemy.damage += empower_amt
			emit_signal("event","intent",{"enemy":enemy_index,"kind":kind,"amount":empower_amt})
		"curse":
			var curse_amt: int = int(intent.get("amount", 0))
			state.player.burn += curse_amt
			var curse_id := "decay_blight" if rng.randf() < 0.5 else "void_curse"
			state.discard.append({"card_id": curse_id})
			emit_signal("event","intent",{"enemy":enemy_index,"kind":kind,"amount":curse_amt,"curse":curse_id})
		_:
			var amount: int = int(intent.get("amount", int(enemy.get("damage", 0))))
			if kind == "attack_defend": enemy.shield += int(intent.get("shield", 0))
			# Weak is the counterplay to enrage/damage-scaling mechanics: without it a late
			# stage's damage growth is unstoppable, no matter how good the deck is.
			if int(enemy.get("weak", 0)) > 0 and amount > 0: amount = maxi(1, int(round(amount * 0.75)))
			if int(state.player.get("vulnerable", 0)) > 0 and amount > 0: amount = int(round(amount * 1.5))
			state.mist_hits += 1
			if state.equipment.has("mistCloak") and state.mist_hits % 3 == 0:
				amount = 0
				var mc_shield: int = [0, 3, 6, 10][clampi(_equip_tier("mistCloak"), 0, 3)]
				if mc_shield > 0: state.player.shield += mc_shield
				emit_signal("event","equipment",{"id":"mistCloak"})
			var taken := _damage_player(amount)
			if state.phase != "player": return
			if taken > 0 and enemy.health > 0 and str(enemy.get("mutation", "")) == "mut_vampiric":
				var v_heal: int = maxi(1, int(round(taken * 0.5)))
				enemy.health = mini(enemy.max_health, enemy.health + v_heal)
			enemy.attacks += 1
			if taken > 0 and bool(state.get("modifier", {}).get("inflict_debuffs", false)):
				if rng.randf() < 0.25:
					if rng.randf() < 0.5: state.player.weak = int(state.player.get("weak", 0)) + 1
					else: state.player.vulnerable = int(state.player.get("vulnerable", 0)) + 1
			# Chapter 10 phase 2 laces its swings with Burn — read as a flag each attack rather
			# than latched on the transition, so a reload can't drop the boss's phase-2 identity.
			if _mech_phase(enemy) >= 2:
				var burn_hit: int = int(enemy.mechanics.get("phase2_burn_on_hit", 0))
				if burn_hit > 0:
					state.player.burn = int(state.player.get("burn", 0)) + burn_hit
					emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"burn_on_hit","amount":burn_hit})
			var poison_hit: int = int(enemy.mechanics.get("poison_on_hit", enemy.mechanics.get("poison", 0)))
			if poison_hit > 0 and amount > 0:
				state.player.poison = int(state.player.get("poison", 0)) + poison_hit
				emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"poison_on_hit","amount":poison_hit})
			# Blood Price (Chapter 35): heals off its own swings. Applied whenever it attacks at
			# all — including a swing the player fully blocked — because the mechanic is "every
			# attack", not "every point of damage that got through".
			var heal_on_attack: int = int(enemy.mechanics.get("heal_on_attack", 0))
			if heal_on_attack > 0 and enemy.health > 0 and enemy.health < enemy.max_health:
				enemy.health = mini(enemy.max_health, enemy.health + heal_on_attack)
				emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"heal_on_attack","amount":heal_on_attack})
			if taken > 0 and state.equipment.has("thornArmor"):
				var ta_dmg: int = [2, 4, 6, 9][clampi(_equip_tier("thornArmor"), 0, 3)]
				ta_dmg += int(state.inscr_bonuses.get("thorns", 0))
				_damage_enemy(enemy_index, ta_dmg, false, false, true)
				emit_signal("event","equipment",{"id":"thornArmor"})
			elif taken > 0 and int(state.inscr_bonuses.get("thorns", 0)) > 0:
				_damage_enemy(enemy_index, int(state.inscr_bonuses.get("thorns", 0)), false, false, true)

func can_undo() -> bool:
	return state != null and state.has("undo_state") and not state.undo_state.is_empty() and state.phase == "player"

func undo_last_card() -> bool:
	if not can_undo(): return false
	var old_undo: Dictionary = state.undo_state.duplicate(true)
	state = old_undo
	state.undo_state = {}
	return true

func claim_epiphany(boon_id: String) -> bool:
	if state == null or state.is_empty(): return false
	if str(state.get("phase", "")) != "player": return false
	if bool(state.get("epiphany_claimed", false)): return false
	if state.has("epiphany_triggered") and not bool(state.get("epiphany_triggered", false)): return false
	if not (boon_id in ["shield", "energy", "drain"]): return false
	state.epiphany_claimed = true
	state.undo_state = {}
	match boon_id:
		"shield":
			state.player.shield += 15
			if state.has("stats"):
				state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + 15
		"energy":
			state.energy += 2
		"drain":
			state.player["lifesteal_active"] = true
	emit_signal("event", "epiphany_claimed", {"boon": boon_id})
	return true

func can_cast_ultimate() -> bool:
	return state != null and int(state.get("qi_gauge", 0)) >= 100 and state.phase == "player"

func cast_ultimate(target_index: int = 0) -> bool:
	if not can_cast_ultimate(): return false
	state.qi_gauge = 0
	state.undo_state = {}
	var h_class: String = str(state.get("hero_class", "fox_spirit"))
	var resolved_target: int = target_index
	if resolved_target < 0 or resolved_target >= state.enemies.size() or int(state.enemies[resolved_target].get("health", 0)) <= 0:
		resolved_target = _smart_target()
	var canonical_hero: String = "stone_sentinel" if h_class == "ironclad_sentinel" else h_class
	if not SpiritContent.HERO_ULTIMATES.has(canonical_hero):
		canonical_hero = "fox_spirit"
	var ult_meta: Dictionary = SpiritContent.HERO_ULTIMATES[canonical_hero]
	var payload: Dictionary = {
		"hero": canonical_hero,
		"name": str(ult_meta.get("name_zh", "")),
		"name_en": str(ult_meta.get("name_en", "")),
	}
	match canonical_hero:
		"fox_spirit":
			for ei in state.enemies.size():
				if state.phase != "player": break
				var en: Dictionary = state.enemies[ei]
				if int(en.get("health", 0)) > 0:
					_damage_enemy(ei, 28, true)
					if state.phase != "player": break
					if int(en.get("health", 0)) > 0:
						_apply_enemy_burn(en, 3)
						en["stun"] = int(en.get("stun", 0)) + 1
		"stone_sentinel":
			state.player.shield = int(state.player.shield) + 25
			if state.has("stats"): state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + 25
			var slam_dmg: int = int(state.player.shield * 2)
			payload["damage"] = slam_dmg
			if resolved_target >= 0 and resolved_target < state.enemies.size():
				_damage_enemy(resolved_target, slam_dmg, true)
		"shadow_stalker":
			payload["damage"] = 32
			if resolved_target >= 0 and resolved_target < state.enemies.size():
				var target_en: Dictionary = state.enemies[resolved_target]
				target_en["vulnerable"] = int(target_en.get("vulnerable", 0)) + 2
				_damage_enemy(resolved_target, 32, true)
			if state.phase == "player":
				_draw(2)
		"miasma_witch":
			var total_detonated := 0
			for ei in state.enemies.size():
				if state.phase != "player": break
				var en: Dictionary = state.enemies[ei]
				if int(en.get("health", 0)) > 0:
					en["poison"] = int(en.get("poison", 0)) + 6
					var det_dmg: int = int(en.get("poison", 0)) * 2
					total_detonated += det_dmg
					_damage_enemy(ei, det_dmg, true)
					if state.phase != "player": break
			payload["damage"] = total_detonated
	emit_signal("event", "ultimate_cast", payload)
	return true

func _emit_card_played(card_id: String, rune: String, target_index: int, dealt: int) -> bool:
	state.current_playing_affix = ""
	state.current_card_id = ""
	emit_signal("event", "card", {"card": card_id, "rune": rune, "target": target_index, "damage": dealt})
	return true

func _discard_played_instance(hand_index: int, instance: Dictionary, card: Dictionary, rune: String, allow_boons: bool = true) -> void:
	if hand_index >= 0 and hand_index < state.hand.size() and state.hand[hand_index] == instance:
		state.hand.remove_at(hand_index)
	else:
		var found_idx: int = state.hand.find(instance)
		if found_idx >= 0:
			state.hand.remove_at(found_idx)
	# Boomerang (回旋) takes priority over the normal discard/exhaust placement — the card isn't
	# gone, it comes back to hand at the start of next turn (see end_turn()'s drain of
	# boomerang_queue). No shipped card combines this with exhaust:true; a card marking both
	# would be a content error, not something this needs to arbitrate.
	var is_exhaust: bool = bool(card.get("exhaust", false))
	if card.get("boomerang", false) and not is_exhaust:
		state.boomerang_queue.append(instance)
	elif rune == "cycle" and not is_exhaust:
		state.draw.push_front(instance)
	elif is_exhaust:
		state.exhaust.append(instance)
		if allow_boons and state.get("destiny_boons", []).has("pure_mind"):
			var pm_healed: int = _heal_player(2)
			emit_signal("event", "destiny_boon_proc", {"id": "pure_mind", "heal": pm_healed})
	else:
		state.discard.append(instance)

func effective_card_cost(card: Dictionary) -> int:
	if card.is_empty(): return 0
	var actual_cost: int = int(card.get("cost", 0))
	if state == null or state.is_empty(): return actual_cost
	var cid: String = str(card.get("id", ""))
	if state.get("pagoda_soul_pacts", []).has("adamantine_body"):
		actual_cost += 1
	var discount: int = int(state.get("next_card_cost_discount", 0))
	if discount > 0:
		actual_cost = maxi(0, actual_cost - discount)
	if str(state.get("card_branches", {}).get(cid, "")) == "flow":
		actual_cost = maxi(0, actual_cost - 1)
	if str(state.get("card_affixes", {}).get(cid, "")) == "affix_swift" and int(state.get("turn", 1)) == 1:
		actual_cost = 0
	if str(state.get("active_hexagram", "")) == "hex_qian" and bool(state.get("hex_qian_ready", false)) and int(state.get("turn", 1)) == 1:
		actual_cost = maxi(0, actual_cost - 1)
	return actual_cost

func play(hand_index: int, target_index := -1) -> bool:
	if state.phase != "player" or hand_index < 0 or hand_index >= state.hand.size(): return false
	var instance: Dictionary = state.hand[hand_index]
	var card := content.card(instance.card_id)
	if card.is_empty(): return false
	var actual_cost: int = effective_card_cost(card)
	var used_discount: bool = int(state.get("next_card_cost_discount", 0)) > 0
	var card_affix: String = str(state.get("card_affixes", {}).get(card.id, ""))
	var used_hex_qian: bool = str(state.get("active_hexagram", "")) == "hex_qian" and bool(state.get("hex_qian_ready", false)) and int(state.get("turn", 1)) == 1
	if actual_cost > state.energy: return false
	# Mirror Shield (Chapter 50, phase 2): the first card played each turn is negated outright.
	# The card stays in hand and nothing is spent, so the tax is tempo rather than card
	# advantage — the player still has the card, they just lose the turn's best first play to it.
	if bool(state.get("mirror_shield_active", false)) and not bool(state.get("mirror_shield_consumed", false)):
		state.mirror_shield_consumed = true
		emit_signal("event","mirror_shield_blocked",{"card":card.id})
		return true
	# harmful drives the damage bonuses; needs_enemy drives targeting. A pure debuff needs a
	# target but must not burn Focus or the first-attack bonuses.
	var harmful := _is_attack(card)
	if _targets_opponent(card):
		target_index = _smart_target() if target_index < 0 else target_index
		if target_index < 0 or target_index >= state.enemies.size() or state.enemies[target_index].health <= 0: return false
	else: target_index = -1
	var rune: String = state.runes.get(card.id, "")
	var snap := state.duplicate(true)
	snap.undo_state = {}
	state.undo_state = snap
	if used_discount:
		state.next_card_cost_discount = 0
	if used_hex_qian:
		state.hex_qian_ready = false
	state.energy -= actual_cost
	state.qi_gauge = mini(100, int(state.get("qi_gauge", 0)) + 10)
	state.current_playing_affix = card_affix
	if card_affix == "affix_guard":
		state.player.shield += 4
	if card_affix == "affix_echo":
		state.draw.append({"uid": rng.randi(), "card_id": card.id})
	if str(state.get("active_hexagram", "")) == "hex_kan" and not bool(state.get("hex_kan_triggered_this_turn", false)):
		var c_elem: String = str(card.get("element", ""))
		if c_elem.to_lower() in ["water", "frost", "ice"]:
			state.hex_kan_triggered_this_turn = true
			_draw(1)
			if state.phase != "player":
				_discard_played_instance(hand_index, instance, card, rune, false)
				return _emit_card_played(card.id, rune, target_index, 0)
	if state.has("stats"):
		state.stats.cards_played = int(state.stats.get("cards_played", 0)) + 1
		if not state.stats.has("cards_tally"): state.stats.cards_tally = {}
		state.stats.cards_tally[card.id] = int(state.stats.cards_tally.get(card.id, 0)) + 1
	# Counted separately from the career tally above because Chapter 25's Counterspell reads it
	# per-turn and it must reset every turn — the two have the same name but different lifetimes.
	state.cards_played_this_turn = int(state.get("cards_played_this_turn", 0)) + 1
	state.turn_combo_count = int(state.get("turn_combo_count", 0)) + 1
	if state.get("destiny_boons", []).has("avatar_of_thunder") and state.cards_played_this_turn == 3:
		var th_target := _smart_target()
		if th_target >= 0:
			_damage_enemy(th_target, 5, true)
			emit_signal("event", "destiny_boon_proc", {"id": "avatar_of_thunder", "damage": 5})
			if state.phase != "player":
				_discard_played_instance(hand_index, instance, card, rune, false)
				return _emit_card_played(card.id, rune, target_index, 0)
	state.familiar_qi = mini(100, int(state.get("familiar_qi", 0)) + 20)
	if str(state.get("deck_archetype", "")) == "archetype_wind" and state.cards_played_this_turn == 3:
		state.energy = mini(10, state.energy + 1)
		emit_signal("event", "archetype_proc", {"type": "wind", "energy": 1})
	var cur_season: String = str(state.get("season", ""))
	if cur_season == "season_spring_rain":
		var card_el: String = str(card.get("element", "")).to_lower()
		if card_el in ["water", "poison", "wood"]:
			var sr_healed: int = _heal_player(2)
			emit_signal("event", "season_proc", {"type": "spring_rain", "heal": sr_healed})
	elif cur_season == "season_autumn_wind" and state.cards_played_this_turn == 4:
		state.energy = mini(10, state.energy + 1)
		emit_signal("event", "season_proc", {"type": "autumn_wind", "energy": 1})
	state.current_card_id = card.id
	var inscribed_rune: String = str(state.get("card_inscriptions", {}).get(card.id, ""))
	if inscribed_rune == "rune_vampire" and harmful:
		_heal_player(2)
		emit_signal("event", "rune_inscribed_proc", {"card": card.id, "rune": "rune_vampire"})
	elif inscribed_rune == "rune_surging" and state.cards_played_this_turn == 1:
		state.energy += 1
		emit_signal("event", "rune_inscribed_proc", {"card": card.id, "rune": "rune_surging"})
	elif inscribed_rune == "rune_iron_wall":
		state.player.shield += 4
		emit_signal("event", "rune_inscribed_proc", {"card": card.id, "rune": "rune_iron_wall"})
	var roots_dict: Dictionary = state.get("spiritual_roots", {})
	var wood_root: int = int(roots_dict.get("wood", 1))
	if wood_root > 1 and str(card.get("element", "")).to_lower() in ["poison", "wood"]:
		_heal_player(wood_root - 1)
	if not state.has("played_cards_tally"): state.played_cards_tally = {}
	state.played_cards_tally[card.id] = int(state.played_cards_tally.get(card.id, 0)) + 1
	if _is_defense_card(card):
		state.defense_played_this_turn = true
	var is_awakened: bool = _is_card_awakened(card.id)
	if is_awakened:
		if card.id == "strike":
			if state.turn_combo_count >= 2:
				_draw(1)
				emit_signal("event", "card_awakened_proc", {"card": "strike", "bonus": "draw"})
				if state.phase != "player":
					_discard_played_instance(hand_index, instance, card, rune, false)
					return _emit_card_played(card.id, rune, target_index, 0)
		elif card.id in ["defend", "ward"]:
			state.player.shield += 3
			state.taiji_retained_shield = int(state.get("taiji_retained_shield", 0)) + 3
			emit_signal("event", "card_awakened_proc", {"card": card.id, "bonus": "taiji"})
		elif card.id in ["spiritSurge", "spirit_surge"]:
			state.energy += 1
			state.player.focus = int(state.player.get("focus", 0)) + 1
			emit_signal("event", "card_awakened_proc", {"card": card.id, "bonus": "energy_focus"})
		elif card.id in ["samadhiFire", "samadhi_fire"]:
			for en in state.enemies:
				_apply_enemy_burn(en, 3)
			emit_signal("event", "card_awakened_proc", {"card": "samadhiFire", "bonus": "aoe_burn"})
	var cur_weather: String = str(state.get("weather_affix", ""))
	if cur_weather == "rain":
		var card_el: String = str(card.get("element", "")).to_lower()
		if card_el in ["water", "frost", "wood", "poison"]:
			var rain_healed: int = _heal_player(2)
			emit_signal("event", "weather_synergy_proc", {"type": "rain", "heal": rain_healed})
	elif cur_weather == "thunderstorm" and harmful:
		var card_el: String = str(card.get("element", "")).to_lower()
		if card_el in ["thunder", "lightning", "storm", "metal"]:
			if target_index >= 0 and target_index < state.enemies.size() and state.enemies[target_index].health > 0:
				_damage_enemy(target_index, 3, true)
				emit_signal("event", "weather_synergy_proc", {"type": "thunderstorm", "damage": 3})
				if state.phase != "player":
					_discard_played_instance(hand_index, instance, card, rune, false)
					return _emit_card_played(card.id, rune, target_index, 0)
	# Plays are gated by energy alone now, so Swift's "first play is free" reads as refunding
	# that play's own cost rather than an action slot that no longer exists.
	if rune == "swift" and not state.swift_used: state.energy += actual_cost; state.swift_used = true
	if card.get("kind","") == "Tactic" and state.equipment.has("moonStaff") and not state.moon_used:
		state.energy += 1
		state.moon_used = true
		var ms_shield: int = [0, 2, 4, 7][clampi(_equip_tier("moonStaff"), 0, 3)]
		if ms_shield > 0: state.player.shield += ms_shield
	if state.get("rune_sets", []).has("set_gale") and not state.gale_used and (rune == "cycle" or _has_draw_effect(card)):
		state.energy += 1
		state.gale_used = true
	_discard_played_instance(hand_index, instance, card, rune, true)
	if card.cost >= 2 and _has_relic("swiftBoots") and not bool(state.get("swift_boots_used", false)):
		state.energy += 1
		state.swift_boots_used = true
	if bool(card.get("exhaust", false)) and _has_relic("soulLantern"):
		state.soul_lantern_pending = int(state.get("soul_lantern_pending", 0)) + 1
	if _has_relic("jadePendant"):
		var el: String = str(card.get("element", ""))
		if el != "":
			if el == str(state.get("last_played_element", "")):
				state.same_element_counter = int(state.get("same_element_counter", 0)) + 1
				if int(state.same_element_counter) >= 3:
					state.same_element_counter = 0
					_draw(1)
					if state.phase != "player":
						return _emit_card_played(card.id, rune, target_index, 0)
			else:
				state.last_played_element = el
				state.same_element_counter = 1
	if harmful and _has_relic("stormOrb"):
		state.storm_orb_counter = int(state.get("storm_orb_counter", 0)) + 1
		if int(state.storm_orb_counter) >= 4:
			state.storm_orb_counter = 0
			for e in state.enemies:
				if e.health > 0: e.vulnerable = int(e.get("vulnerable", 0)) + 1
	var bonus := int(state.upgrades.get(card.id,0))
	# Strength is the permanent counterpart to Focus's one-shot burst: it never resets, so
	# a Power card that grants it pays off over the whole fight rather than a single hit.
	if harmful:
		bonus += int(state.player.get("strength", 0))
		state.turn_attack_count = int(state.get("turn_attack_count", 0)) + 1
		if str(state.get("weather_affix", "")) == "thunder" and state.turn_attack_count == 3:
			var t_target := target_index if target_index >= 0 else _smart_target()
			if t_target >= 0:
				_damage_enemy(t_target, 8, true)
				emit_signal("event", "thunder_strike", {"damage": 8})
				if state.phase != "player":
					return _emit_card_played(card.id, rune, target_index, 0)
		if int(state.get("astral_metal_bonus", 0)) > 0:
			bonus += int(state.astral_metal_bonus)
	if harmful and int(state.player.get("burn", 0)) > 0 and _has_relic("cinderBand"): bonus += 3
	if harmful and state.player.focus > 0: bonus += 3 * state.player.focus; state.player.focus = 0
	if harmful and not state.first_attack:
		if state.equipment.has("emberBlade"):
			bonus += [3, 5, 7, 10][clampi(_equip_tier("emberBlade"), 0, 3)]
		if _has_relic("starShard"): bonus += 2
		if _has_resonance("res_star_flame") and target_index >= 0 and target_index < state.enemies.size():
			_apply_enemy_burn(state.enemies[target_index], 2)
		if state.get("boons", []).has("boon_spirit_surge"): bonus += 4
		bonus += int(state.get("hero_bonuses", {}).get("first_attack_bonus", 0))
		bonus += int(state.inscr_bonuses.get("atk", 0))
	if harmful and state.equipment.has("stoneSpear"):
		bonus += [0, 1, 2, 4][clampi(_equip_tier("stoneSpear"), 0, 3)]
	if harmful and not state.first_attack and str(state.get("deck_archetype", "")) == "archetype_fire" and target_index >= 0 and target_index < state.enemies.size():
		if _apply_enemy_burn(state.enemies[target_index], 1) > 0:
			emit_signal("event", "archetype_proc", {"type": "fire", "burn": 1})
	var is_first_attack: bool = harmful and not bool(state.get("first_attack", false))
	if harmful: state.first_attack = true
	var resonance := int(state.elements.get(card.get("element",""),0)) if rune == "resonance" else 0
	var dealt := _resolve_effects(card, target_index, bonus + resonance, 1.0, is_first_attack)
	if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	if not harmful and _has_relic("echoMirror") and not bool(state.get("echo_mirror_used", false)):
		state.echo_mirror_used = true
		_resolve_effects(card, target_index, bonus + resonance, 1.0)
		if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	if rune == "echo" and state.phase == "player":
		dealt += _resolve_effects(card, target_index, bonus + resonance, .5)
		if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	# Reverb (余韵): a full free re-cast queued for the START of next turn, not this same turn —
	# unlike the "echo" rune above (immediate, same turn, half value), so the two don't stack
	# into one card doing the exact same thing twice under different names. Captures bonus+
	# resonance now (this cast's own values) since the queued re-cast should hit exactly as hard
	# as the original did, not be recomputed against next turn's (possibly different) state.
	if card.get("reverb", false): state.reverb_queue.append({"card_id": card.id, "bonus": bonus + resonance})
	# Overload (过载): the drawback is a next-turn energy debt, not anything paid now — see
	# end_turn()'s drain of overload_pending, floored at 1 energy the same way titanBell's own
	# growth-cancelling discount never goes negative.
	var overload_amount: int = int(card.get("overload", 0))
	if overload_amount > 0: state.overload_pending = int(state.get("overload_pending", 0)) + overload_amount
	if rune == "chain" and harmful:
		var other := _other_target(target_index)
		if other >= 0:
			dealt += _damage_enemy(other, maxi(1, int(round(_base_damage(card, bonus + resonance) * .4))), false)
			if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	if rune == "siphon" and dealt > 0:
		var siphoned: int = maxi(1, int(dealt * .25))
		state.player.shield += siphoned
		if state.has("stats"): state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + siphoned
	if rune == "burning" and harmful and target_index >= 0 and target_index < state.enemies.size():
		_apply_enemy_burn(state.enemies[target_index], 2)
	if rune == "guardian":
		state.player.shield += 4
		if state.has("stats"): state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + 4
	if rune == "cleanse":
		state.player.burn = 0
		state.player.poison = 0
	var element: String = card.get("element","")
	if not element.is_empty():
		state.elements[element] = state.elements.get(element,0) + 1
		var prev_element: String = str(state.get("last_element", ""))
		if not prev_element.is_empty():
			var prev_norm := _canonical_element(prev_element)
			var cur_norm := _canonical_element(element)
			var resonance_bonus: int = 3 if state.get("destiny_boons", []).has("five_elements_transcendence") else 0
			var is_cycle_step := false

			var prev_el_low := prev_element.to_lower()
			var cur_el_low := element.to_lower()

			# 1. Classical pairs (Backward compatibility & legacy synergies)
			if (prev_el_low == "fire" and cur_el_low in ["spirit", "gale"]) or (prev_el_low in ["spirit", "gale"] and cur_el_low == "fire"):
				for enemy_idx in state.enemies.size():
					if enemy_idx != target_index and state.enemies[enemy_idx].health > 0:
						_damage_enemy(enemy_idx, 3 + resonance_bonus, false)
						if state.phase != "player":
							emit_signal("event", "resonance", {"type": "combustion", "amount": 3 + resonance_bonus})
							return _emit_card_played(card.id, rune, target_index, dealt)
				emit_signal("event", "resonance", {"type": "combustion", "amount": 3 + resonance_bonus})
			elif (prev_el_low == "water" and cur_el_low in ["stone", "poison"]) or (prev_el_low in ["stone", "poison"] and cur_el_low == "water"):
				if target_index >= 0 and state.enemies[target_index].health > 0:
					var stripped: int = mini(5 + resonance_bonus, int(state.enemies[target_index].shield))
					state.enemies[target_index].shield = maxi(0, int(state.enemies[target_index].shield) - stripped)
					state.enemies[target_index].vulnerable = int(state.enemies[target_index].get("vulnerable", 0)) + 1
					emit_signal("event", "resonance", {"type": "sunder", "target": target_index})
			elif (prev_el_low == "stone" and cur_el_low in ["spirit", "stone"]) or (prev_el_low == "spirit" and cur_el_low == "stone"):
				state.player.shield += 4 + resonance_bonus
				if state.has("stats"): state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + 4 + resonance_bonus
				emit_signal("event", "resonance", {"type": "fortify", "amount": 4 + resonance_bonus})

			# 2. Authentic Five Elements Generative Cycle (弈仙牌 · 五行相生)
			# Wood -> Fire -> Earth -> Metal -> Water -> Wood
			if prev_norm == "wood" and cur_norm == "fire":
				is_cycle_step = true
				if target_index >= 0 and target_index < state.enemies.size():
					_apply_enemy_burn(state.enemies[target_index], 4 + resonance_bonus)
				_draw(1)
				emit_signal("event", "elemental_cycle_proc", {"type": "wood_fire", "from": prev_norm, "to": cur_norm})
				if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
			elif prev_norm == "fire" and cur_norm == "earth":
				is_cycle_step = true
				var gain_s: int = 6 + resonance_bonus
				state.player.shield += gain_s
				if state.has("stats"): state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + gain_s
				emit_signal("event", "elemental_cycle_proc", {"type": "fire_earth", "from": prev_norm, "to": cur_norm, "shield": gain_s})
			elif prev_norm == "earth" and cur_norm == "metal":
				is_cycle_step = true
				var p_dmg: int = 5 + resonance_bonus
				var s_target := target_index if target_index >= 0 else _smart_target()
				if s_target >= 0 and state.enemies[s_target].health > 0:
					_damage_enemy(s_target, p_dmg, true)
					if state.phase != "player":
						emit_signal("event", "elemental_cycle_proc", {"type": "earth_metal", "from": prev_norm, "to": cur_norm, "damage": p_dmg})
						return _emit_card_played(card.id, rune, target_index, dealt)
					if state.enemies[s_target].health > 0:
						state.enemies[s_target].vulnerable = int(state.enemies[s_target].get("vulnerable", 0)) + 1
				emit_signal("event", "elemental_cycle_proc", {"type": "earth_metal", "from": prev_norm, "to": cur_norm, "damage": p_dmg})
			elif prev_norm == "metal" and cur_norm == "water":
				is_cycle_step = true
				var heal_amt: int = 5 + resonance_bonus
				var mw_healed: int = _heal_player(heal_amt)
				state.energy = mini(10, state.energy + 1)
				emit_signal("event", "elemental_cycle_proc", {"type": "metal_water", "from": prev_norm, "to": cur_norm, "heal": mw_healed})
			elif prev_norm == "water" and cur_norm == "wood":
				is_cycle_step = true
				if target_index >= 0 and target_index < state.enemies.size() and state.enemies[target_index].health > 0:
					state.enemies[target_index].poison = int(state.enemies[target_index].get("poison", 0)) + 4 + resonance_bonus
				_draw(1)
				emit_signal("event", "elemental_cycle_proc", {"type": "water_wood", "from": prev_norm, "to": cur_norm})
				if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)

			if is_cycle_step:
				if state.get("destiny_boons", []).has("heavenly_roots") and state.turn != int(state.get("heavenly_roots_proc_turn", 0)):
					state.energy = mini(10, state.energy + 1)
					state.heavenly_roots_proc_turn = state.turn
					emit_signal("event", "destiny_boon_proc", {"id": "heavenly_roots", "energy": 1})
				var hist: Array = state.get("five_elements_cycle_history", [])
				hist.append(cur_norm)
				if hist.has("wood") and hist.has("fire") and hist.has("earth") and hist.has("metal") and hist.has("water"):
					state.five_elements_cycle_history = []
					for ei in state.enemies.size():
						if state.enemies[ei].health > 0:
							_damage_enemy(ei, 25 + resonance_bonus * 2, true)
							if state.phase != "player":
								emit_signal("event", "great_elemental_wheel", {"damage": 25 + resonance_bonus * 2})
								return _emit_card_played(card.id, rune, target_index, dealt)
					emit_signal("event", "great_elemental_wheel", {"damage": 25 + resonance_bonus * 2})
		state.last_element = element
	var sp := str(card.get("special", ""))
	if sp == "stun" and target_index >= 0: state.enemies[target_index].stun += 1
	elif sp == "recoverExhaust" and not state.exhaust.is_empty() and state.hand.size() < 10: state.hand.append(state.exhaust.pop_back())
	elif sp == "recycleDiscard":
		for i in mini(2,state.discard.size()): state.draw.push_front(state.discard.pop_back())
	elif sp == "samadhi_burst" and target_index >= 0:
		var e: Dictionary = state.enemies[target_index]
		if int(e.get("burn", 0)) > 0 and not _is_burn_immune(e):
			var burst_dmg: int = int(e.burn) * 2
			var b_hit := _damage_enemy(target_index, burst_dmg, true)
			dealt += b_hit
			if state.phase != "player":
				emit_signal("event", "samadhi_burst", {"target": target_index, "damage": burst_dmg})
				return _emit_card_played(card.id, rune, target_index, dealt)
			if e.health > 0 and not _is_burn_immune(e):
				e.burn = int(e.burn) * 2
			emit_signal("event", "samadhi_burst", {"target": target_index, "damage": burst_dmg})
	elif sp == "spirit_surge":
		state.spirit_surge_active = true
		emit_signal("event", "spirit_surge", {})
	elif sp == "shield_slam" and target_index >= 0:
		var slam_dmg: int = maxi(1, int(state.player.shield))
		if _is_card_awakened("shieldSlam") or _is_card_awakened("shield_slam"):
			slam_dmg = int(round(slam_dmg * 1.5))
			if state.enemies[target_index].health > 0:
				state.enemies[target_index].stun = int(state.enemies[target_index].get("stun", 0)) + 1
		var hit := _damage_enemy(target_index, slam_dmg, true)
		dealt += hit
		emit_signal("event", "shield_slam", {"target": target_index, "damage": slam_dmg})
		if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	elif sp == "bastion_form":
		state.bastion_form_active = true
		emit_signal("event", "bastion_form", {})
	elif sp == "thousand_blades" and target_index >= 0:
		var hand_bonus: int = state.hand.size() * 4
		var hit := _damage_enemy(target_index, hand_bonus, false)
		dealt += hit
		emit_signal("event", "thousand_blades", {"target": target_index, "bonus": hand_bonus})
		if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	elif sp == "shadow_clone":
		state.shadow_clone_active = true
		emit_signal("event", "shadow_clone", {})
	elif sp == "catalyst_poison" and target_index >= 0:
		var cur_p: int = int(state.enemies[target_index].get("poison", 0))
		if cur_p > 0:
			state.enemies[target_index].poison = cur_p * 2
			emit_signal("event", "catalyst", {"target": target_index, "poison": cur_p * 2})
	elif sp == "blood_pact":
		state.player.health = maxi(1, int(state.player.health) - 5)
		state.energy = mini(10, state.energy + 2)
		_draw(2)
		emit_signal("event", "blood_pact", {"energy": 2, "cards": 3, "health_cost": 5})
		if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	elif sp == "dual_vaporize" and target_index >= 0:
		var e: Dictionary = state.enemies[target_index]
		if int(e.get("burn", 0)) > 0:
			var vap_dmg := 8
			dealt += _damage_enemy(target_index, vap_dmg, true)
			emit_signal("event", "dual_vaporize", {"target": target_index, "damage": vap_dmg})
			if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	elif sp == "dual_gale_surge":
		_draw(1)
		if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
		state["next_card_cost_discount"] = 1
		emit_signal("event", "dual_gale_surge", {"draw": 1, "discount": 1})
	elif sp == "dual_toxic_vine" and target_index >= 0:
		var e: Dictionary = state.enemies[target_index]
		e["poison"] = int(e.get("poison", 0)) + 4
		e["weak"] = int(e.get("weak", 0)) + 1
		emit_signal("event", "dual_toxic_vine", {"target": target_index, "poison": 4, "weak": 1})
	elif sp == "dual_magma_molten" and target_index >= 0:
		if state.player.shield > 0:
			var m_bonus := 6
			dealt += _damage_enemy(target_index, m_bonus, false)
			emit_signal("event", "dual_magma_molten", {"target": target_index, "bonus": m_bonus})
			if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
	elif sp == "dual_frost_tempest":
		for i in state.enemies.size():
			if i != target_index and state.enemies[i].health > 0:
				dealt += _damage_enemy(i, 10, false)
				if state.phase != "player":
					emit_signal("event", "dual_frost_tempest", {"damage": 10, "vulnerable": 2})
					return _emit_card_played(card.id, rune, target_index, dealt)
				if state.enemies[i].health > 0:
					state.enemies[i]["vulnerable"] = int(state.enemies[i].get("vulnerable", 0)) + 2
		if target_index >= 0 and state.enemies[target_index].health > 0:
			state.enemies[target_index]["vulnerable"] = int(state.enemies[target_index].get("vulnerable", 0)) + 2
		emit_signal("event", "dual_frost_tempest", {"damage": 10, "vulnerable": 2})
	elif sp == "dual_holy_flame":
		state.player["burn"] = 0
		state.player["weak"] = 0
		emit_signal("event", "dual_holy_flame", {"cleanse": true})
	elif sp == "dual_dark_miasma" and target_index >= 0:
		var e: Dictionary = state.enemies[target_index]
		e["poison"] = int(e.get("poison", 0)) + 5
		e["vulnerable"] = int(e.get("vulnerable", 0)) + 2
		emit_signal("event", "dual_dark_miasma", {"target": target_index, "poison": 5, "vulnerable": 2})
	elif sp == "dual_thunder_earth" and target_index >= 0:
		var e: Dictionary = state.enemies[target_index]
		var e_sh: int = int(e.get("shield", 0))
		var stolen := mini(10, e_sh)
		if stolen > 0:
			e["shield"] = e_sh - stolen
			state.player.shield += stolen
			emit_signal("event", "dual_thunder_earth", {"target": target_index, "stolen_shield": stolen})

	if bool(state.get("shadow_clone_active", false)) and sp != "shadow_clone":
		state.shadow_clone_active = false
		emit_signal("event", "shadow_clone_proc", {"card": card.id})
		dealt += _resolve_effects(card, target_index, bonus + resonance, 1.0)
		if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)

	if bool(state.get("spirit_surge_active", false)):
		_draw(1)
		if state.phase != "player": return _emit_card_played(card.id, rune, target_index, dealt)
		state.player.shield += 2
		emit_signal("event", "spirit_surge_proc", {"draw": 1, "shield": 2})

	if state.phase == "player" and not bool(state.get("epiphany_triggered", false)):
		var low_hp: bool = state.player.health > 0 and float(state.player.health) <= float(state.player.max_health) * 0.28
		var same_el: bool = int(state.get("same_element_counter", 0)) >= 3
		if low_hp or same_el:
			state.epiphany_triggered = true
			emit_signal("event", "epiphany_ready", {})

	return _emit_card_played(card.id, rune, target_index, dealt)

func end_turn() -> void:
	if state.phase != "player": return
	# Authored boss mechanics that read the player's just-finished turn (hand size, cards
	# played, damage blocked) — resolved here, before those trackers are reset below and
	# before any enemy acts.
	_apply_boss_player_turn_end()
	if state.phase != "player": return
	# Player Weak affects outgoing damage during the player's turn, so it decays before enemy actions.
	# Player Vulnerable amplifies incoming enemy attacks, so we snapshot pre-existing stacks here and
	# decay after the enemy action phase (ensuring newly enemy-applied stacks survive into next turn
	# while existing stacks apply to this enemy phase before decaying).
	if int(state.player.get("weak", 0)) > 0:
		state.player["weak"] = maxi(0, int(state.player["weak"]) - 1)
	var pre_enemy_vulnerable: int = int(state.player.get("vulnerable", 0))
	for enemy_index in state.enemies.size():
		var enemy: Dictionary = state.enemies[enemy_index]
		if enemy.health <= 0: continue
		enemy.shield = enemy.mechanics.get("shield_per_turn",0)
		enemy.health = mini(enemy.max_health, enemy.health + enemy.mechanics.get("regeneration",0))
		# Chapter 50 phase 3 attacks twice per turn: snapshot before Swing 1 so a boss pushed into
		# phase 3 mid-turn by thornArmor retaliation does not take an untelegraphed second swing,
		# and Swing 1's attack_defend shield is preserved across Swing 2.
		var attacks_twice: bool = _attacks_twice(enemy)
		if enemy.stun > 0: enemy.stun -= 1
		else:
			_execute_intent(enemy_index)
			if state.phase != "player": return
			if attacks_twice and enemy.health > 0:
				_execute_intent(enemy_index)
				if state.phase != "player": return
		if enemy.burn > 0 and enemy.health > 0:
			if _is_burn_immune(enemy):
				enemy.burn = 0
			else:
				var burn_damage: int = enemy.burn + (1 if _has_relic("emberCore") else 0) + (1 if _has_resonance("res_star_flame") else 0)
				if _has_resonance("res_phoenix_fire"):
					burn_damage = int(round(burn_damage * 1.3))
				if str(state.get("active_hexagram", "")) == "hex_li":
					burn_damage = int(round(burn_damage * 1.35))
				if str(state.get("season", "")) == "season_summer_blaze":
					burn_damage = int(round(burn_damage * 1.5))
				var fire_r: int = int(state.get("spiritual_roots", {}).get("fire", 1))
				if fire_r > 1:
					burn_damage = int(round(burn_damage * (1.0 + float(fire_r - 1) * 0.1)))
				_damage_enemy(enemy_index, burn_damage, false, true)
				enemy.burn = maxi(0,enemy.burn - 1)
				if state.phase != "player": return
		# Poison is Burn's non-decaying counterpart — Miasma Witch's whole identity is that it
		# keeps ticking every turn until the target is healed or dies, not worn down by 1 each
		# turn the way Burn is. Deliberately no "poison = maxi(0, poison - 1)" line here.
		if int(enemy.get("poison", 0)) > 0 and enemy.health > 0:
			var poison_mult: float = 1.2 if str(state.get("deck_archetype", "")) == "archetype_poison" else 1.0
			var p_dmg: int = int(round(float(enemy.poison) * poison_mult))
			_damage_enemy(enemy_index, p_dmg, false, true)
			if state.phase != "player": return
		if int(enemy.get("vulnerable",0)) > 0: enemy.vulnerable = maxi(0, int(enemy.vulnerable) - 1)
		if int(enemy.get("weak",0)) > 0: enemy.weak = maxi(0, int(enemy.weak) - 1)
		if state.phase != "player": return
		enemy.damage += enemy.mechanics.get("enrage",0)
		if bool(enemy.get("is_enraged", false)):
			enemy["is_enraged"] = false
			enemy["rage"] = 0
			enemy["damage"] = maxi(1, int(enemy.get("damage", 0)) - 4)
			emit_signal("event", "boss_calmed", {"enemy": enemy_index})

	if state.phase != "player": return
	if pre_enemy_vulnerable > 0 and int(state.player.get("vulnerable", 0)) > 0:
		state.player["vulnerable"] = maxi(0, int(state.player["vulnerable"]) - 1)

	if state.player.burn > 0:
		var self_burn: int = state.player.burn
		state.player.health = maxi(0, state.player.health - self_burn)
		state.player.burn = maxi(0, self_burn - 1)
		emit_signal("event","player_burn",{"amount":self_burn})
		if state.player.health <= 0 and _resolve_player_lethal():
			return
	if int(state.player.get("poison", 0)) > 0:
		var self_poison: int = int(state.player.poison)
		state.player.health = maxi(0, state.player.health - self_poison)
		state.player.poison = maxi(0, self_poison - 1)
		emit_signal("event","player_poison",{"amount":self_poison})
		if state.player.health <= 0 and _resolve_player_lethal():
			return

	# Curse cards punish holding onto them rather than resolving on their own: decay_blight
	# pokes for 3 every turn it survives in hand (deliberately does NOT clear itself — playing
	# it for its own exhaust, or a Purify Altar/Shop Purge, is the actual way to get rid of
	# it), while void_curse is already unplayable at 99 cost and just clears itself out.
	for instance in state.hand:
		if str(instance.card_id) == "decay_blight":
			_damage_player(3)
			if state.phase != "player": return
	if int(state.get("ascension_level", 0)) >= 20 and state.player.health > 0:
		_damage_player(3)
		if state.phase != "player": return
	state.empty_hand_at_end = state.hand.is_empty()
	var kept_hand: Array = []
	for instance in state.hand:
		if str(instance.card_id) == "void_curse": state.exhaust.append(instance)
		else: kept_hand.append(instance)
	state.hand = kept_hand

	state.turn += 1
	state.hex_kan_triggered_this_turn = false
	if state.has("stats"): state.stats.turns_taken = int(state.stats.get("turns_taken", 0)) + 1
	var energy_growth: int = int((state.turn - 1) / 2)
	if _has_relic("titanBell"): energy_growth = 0
	var retained_energy: int = 0
	if state.get("destiny_boons", []).has("void_dao_bones"):
		retained_energy = mini(1, maxi(0, int(state.get("energy", 0))))
	state.energy = 2 + energy_growth + retained_energy
	if _has_relic("foxCharm") and state.turn == 2: state.energy += 1
	var sl_pending: int = int(state.get("soul_lantern_pending", 0))
	if sl_pending > 0:
		state.energy += sl_pending
		state.soul_lantern_pending = 0
	var overload_due: int = int(state.get("overload_pending", 0))
	if overload_due > 0:
		state.energy = maxi(1, state.energy - overload_due)
		state.overload_pending = 0
	var kept_shield: int = 0
	if state.get("pagoda_soul_pacts", []).has("adamantine_body"):
		kept_shield = state.player.shield
	elif _has_resonance("res_sun_moon") or _has_resonance("res_bastion_unbreakable"):
		kept_shield = state.player.shield
	elif _has_resonance("res_glacial_mirror"):
		kept_shield = int(state.player.shield * 0.6)
	elif _has_relic("spiritArmor"):
		kept_shield = mini(30, state.player.shield)
	elif bool(state.get("bastion_form_active", false)):
		kept_shield = mini(35, state.player.shield)
	elif _has_relic("mirrorScale"):
		kept_shield = int(state.player.shield / 2)
	elif str(state.get("active_hexagram", "")) == "hex_kun":
		kept_shield = mini(8, state.player.shield)
	if int(state.get("taiji_retained_shield", 0)) > 0:
		kept_shield = maxi(kept_shield, int(state.taiji_retained_shield))
	state.player.shield = kept_shield
	state.spirit_surge_active = false
	state.shadow_clone_active = false
	if state.get("boons", []).has("boon_iron_core"): state.player.shield += 5
	if str(state.get("deck_archetype", "")) == "archetype_stone":
		state.player.shield += 3
		emit_signal("event", "archetype_proc", {"type": "stone", "shield": 3})
	var earth_r: int = int(state.get("spiritual_roots", {}).get("earth", 1))
	if earth_r > 1:
		state.player.shield += (earth_r - 1) * 2
	if state.has("stats"):
		if not state.stats.has("turn_damage"): state.stats.turn_damage = []
		var prev_tot: int = int(state.stats.get("last_recorded_total_dmg", 0))
		var cur_tot: int = int(state.stats.get("damage_dealt", 0))
		state.stats.turn_damage.append(cur_tot - prev_tot)
		state.stats.last_recorded_total_dmg = cur_tot
	if bool(state.get("is_tribulation", false)) and state.turn % 3 == 0:
		_damage_player(15)
		if state.phase != "player": return
		for ti in state.enemies.size():
			if state.enemies[ti].health > 0:
				_damage_enemy(ti, 25, true)
				if state.phase != "player": return
		emit_signal("event", "tribulation_lightning", {"damage_player": 15, "damage_enemy": 25})
	var weather: String = str(state.get("weather_affix", ""))
	if weather == "solar":
		state.player.burn = int(state.player.get("burn", 0)) + 1
		for enemy in state.enemies:
			_apply_enemy_burn(enemy, 1)
	elif weather == "frost":
		state.player.shield = maxi(state.player.shield, 6)
	elif weather in ["leyline", "qi_surge"]:
		state.qi_gauge = mini(100, int(state.get("qi_gauge", 0)) + 15)
		if state.turn % 2 == 0:
			state.energy = mini(10, state.energy + 1)
		emit_signal("event", "leyline_surge", {"qi": 15})
	var fam_stg: int = int(state.get("hero_bonuses", {}).get("familiar_stage", 0))
	if state.turn % 3 == 0 and fam_stg >= 1:
		var fam_heal: int = 2 + fam_stg
		state.player.shield += fam_heal
		emit_signal("event", "familiar_assist", {"stage": fam_stg, "shield": fam_heal})
	if _has_relic("venomFlask"):
		for vi in state.enemies.size():
			var ven_e: Dictionary = state.enemies[vi]
			if ven_e.health > 0 and int(ven_e.get("poison", 0)) > 0:
				var v_dmg := maxi(1, int(round(float(ven_e.poison) * 0.5)))
				_damage_enemy(vi, v_dmg, true, true)
				if state.phase != "player": return
	if _has_resonance("res_blood_seed"):
		_heal_player(4, true)
	elif _has_relic("ancientSeed"):
		_heal_player(2)
	var mastery_heal: int = int(state.get("hero_bonuses", {}).get("heal_per_turn", 0))
	if mastery_heal > 0: _heal_player(mastery_heal)
	var inscr_heal: int = int(state.inscr_bonuses.get("heal", 0))
	if inscr_heal > 0 and state.player.health > 0:
		_heal_player(inscr_heal)
	if _has_relic("thunderSeal") and state.turn % 3 == 0:
		state.energy += 2 + (2 if _has_resonance("res_sun_moon") else 0)
	if state.get("pagoda_soul_pacts", []).has("taishang_detachment"):
		state.energy = mini(10, state.energy + 1)
	var energy_cap: int = int(state.get("modifier", {}).get("energy_cap", 0))
	if energy_cap > 0: state.energy = mini(state.energy, energy_cap)
	state.swift_used = false; state.first_attack = false; state.moon_used = false; state.tide_used = false; state.gale_used = false; state.elements = {}; state.last_element = ""; state.swift_boots_used = false; state.echo_mirror_used = false; state.undo_state = {}
	state.turn_combo_count = 0; state.turn_attack_count = 0
	state.defense_played_this_turn = false
	state.taiji_retained_shield = 0
	var turn_draw: int = 2 + (1 if state.get("boons", []).has("boon_wind_stride") else 0) + (1 if _has_relic("cursedTome") else 0) + (1 if (_has_resonance("res_fox_wind") and state.turn == 2) else 0)
	if weather == "leyline":
		turn_draw += 1
	if _has_relic("moonstone"):
		if state.turn % 2 == 1: turn_draw += 1
		else: state.player.shield += 6
	if _has_relic("lotusIncense") and bool(state.get("empty_hand_at_end", false)):
		turn_draw += 2
	if state.get("pagoda_soul_pacts", []).has("taishang_detachment"):
		turn_draw = maxi(1, turn_draw - 1)
	# Fewer Draws (Phase 8 Curse Run mutator): floored at 1 so a long fight can never fully
	# stall the hand from growing at all.
	turn_draw = maxi(1, turn_draw - int(state.get("modifier", {}).get("draw_penalty", 0)))
	_draw(turn_draw)
	if state.phase != "player": return
	# Boomerang (回旋): cards played last turn with this tag return straight to hand now,
	# instead of having gone to discard/exhaust when they were played (see play()'s own branch).
	if not state.boomerang_queue.is_empty():
		for instance in state.boomerang_queue: state.hand.append(instance)
		state.boomerang_queue = []
	# Reverb (余韵): a free, full-value re-cast of what was played last turn, queued in play().
	# Re-targets fresh rather than reusing the original target_index — that enemy may already
	# be dead by the time this actually fires, same reasoning _smart_target() exists for at all.
	if not state.reverb_queue.is_empty():
		var queued_reverbs: Array = state.reverb_queue.duplicate()
		state.reverb_queue = []
		for entry in queued_reverbs:
			var rv_card: Dictionary = content.card(str(entry.get("card_id", "")))
			if rv_card.is_empty(): continue
			var rv_needs_target: bool = _targets_opponent(rv_card)
			var rv_target: int = _smart_target() if rv_needs_target else -1
			if rv_needs_target and rv_target < 0: continue
			_resolve_effects(rv_card, rv_target, int(entry.get("bonus", 0)), 1.0)
			if state.phase != "player": return
	if _has_relic("cursedTome"):
		if _has_resonance("res_nether_pact") and int(state.get("pact_cleansed_turns", 0)) > 0:
			state.pact_cleansed_turns = int(state.pact_cleansed_turns) - 1
		else:
			_damage_player(2)
			if state.phase != "player": return
	# Per-turn trackers reset *after* the boss mechanics above have read them and *before* the
	# player's new turn starts, so each turn's counts are independent.
	state.cards_played_this_turn = 0
	state.player_blocked_this_turn = 0
	state.mirror_shield_consumed = false
	state.mirror_shield_active = false
	_apply_boss_player_turn_start()
	if state.phase != "player": return
	_plan_intents()
	emit_signal("event","turn",{"turn":state.turn})

func _resolve_effects(card: Dictionary, target_index: int, bonus: int, scale: float, is_first_attack: bool = false) -> int:
	if state.phase != "player": return 0
	var dealt := 0
	var surge_bonus: int = 3 if state.get("card_branches", {}).get(card.id, "") == "surge" else 0
	if state.get("destiny_boons", []).has("convergence_of_all"):
		surge_bonus += state.get("elements", {}).size()
	for effect in card.effects:
		if state.phase != "player": break
		var amount := maxi(1,int(round((effect.amount + bonus + surge_bonus if effect.operation == "damage" else effect.amount + int(state.upgrades.get(card.id,0)) + surge_bonus) * scale)))
		match effect.operation:
			"damage":
				var targets := range(state.enemies.size()) if card.get("special","") == "cleave" else [target_index]
				# Curse Run's Glass Cannon/Berserker's Pact mutators (Phase 8) boost outgoing
				# damage; read once per effect rather than per target since it never changes mid-swing.
				var dmg_mult: float = float(state.get("modifier", {}).get("player_dmg_mult", 1.0))
				if int(state.player.get("weak", 0)) > 0:
					dmg_mult *= 0.75
				if state.get("pagoda_soul_pacts", []).has("ten_thousand_swords") and not bool(state.get("defense_played_this_turn", false)):
					dmg_mult *= 2.0
				if state.get("destiny_boons", []).has("sword_heart") and int(state.get("turn_attack_count", 0)) <= 1:
					dmg_mult *= 1.5
				if state.turn == 1 and _has_relic("celestialBell"):
					dmg_mult *= 1.25
				if card.id == "strike" and _is_card_awakened("strike"):
					amount += 3
				for index in targets:
					if state.phase != "player": break
					if index < 0 or index >= state.enemies.size() or state.enemies[index].health <= 0: continue
					var execute := 1.5 if state.runes.get(card.id,"") == "execute" and state.enemies[index].health <= state.enemies[index].max_health * .25 else 1.0
					var has_inscr_crit: bool = is_first_attack and int(state.inscr_bonuses.get("crit", 0)) > 0 and rng.randi_range(1, 100) <= int(state.inscr_bonuses.get("crit", 0))
					var critical := 2 if (card.get("special","") == "critical" or has_inscr_crit) else 1
					# Flame Resonance rewards hitting a target that is already burning, rather
					# than boosting burn's own damage tick — it only applies to a card actually
					# landing a hit, checked per target since cleave can hit a mix of burning
					# and non-burning enemies in the same swing.
					var flame_bonus := 3 if state.get("rune_sets", []).has("set_flame") and int(state.enemies[index].get("burn", 0)) > 0 else 0
					var target_mult: float = dmg_mult
					if int(state.enemies[index].get("poison", 0)) > 0 and _has_relic("serpentFang"):
						target_mult *= 1.35
					if _has_bestiary_mastery(state.enemies[index]):
						target_mult *= 1.05
					var hit := _damage_enemy(index, maxi(1, int(round(amount * execute * critical * target_mult))) + flame_bonus, card.get("special","") == "pierce" or state.equipment.has("stoneSpear"))
					dealt += hit
					if state.phase != "player": break
					if hit > 0 and _has_relic("chaosPrism") and state.enemies[index].health > 0:
						state.enemies[index].vulnerable = int(state.enemies[index].get("vulnerable", 0)) + 1
			"shield":
				var shield_gain := amount
				if state.get("destiny_boons", []).has("earth_embrace"):
					shield_gain += 2
				var water_r: int = int(state.get("spiritual_roots", {}).get("water", 1))
				if water_r > 1: shield_gain += (water_r - 1)
				if state.get("rune_sets", []).has("set_stone") and rng.randf() < 0.25:
					shield_gain = int(round(shield_gain * 1.5))
					emit_signal("event","rune_set",{"id":"set_stone"})
				state.player.shield += shield_gain
				if state.has("stats"): state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + shield_gain
				if _has_relic("heavyAnchor") and shield_gain >= 15:
					var anchor_target := _smart_target()
					if anchor_target >= 0:
						_damage_enemy(anchor_target, 6, false)
						if state.phase != "player": break
				if state.equipment.has("tideCharm") and not state.tide_used:
					state.tide_used = true
					_draw(1)
					if state.phase != "player": break
					var tc_shield: int = [0, 2, 4, 6][clampi(_equip_tier("tideCharm"), 0, 3)]
					if tc_shield > 0: state.player.shield += tc_shield
			"heal":
				_heal_player(amount)
			"draw": _draw(amount)
			"energy": state.energy += amount
			"status":
				if effect.target == "actor":
					if amount > 0:
						state.player[effect.status] = state.player.get(effect.status, 0) + amount
				elif target_index >= 0 and target_index < state.enemies.size() and state.enemies[target_index].health > 0:
					var target_enemy: Dictionary = state.enemies[target_index]
					var final_amt: int = amount
					if effect.status == "burn":
						if _is_burn_immune(target_enemy):
							final_amt = 0
						else:
							if state.get("boons", []).has("boon_flame_affinity"):
								final_amt += 2
							if _has_relic("blazingBrazier") and rng.randf() < 0.5:
								final_amt += 2
							if int(state.get("astral_fire_burn", 0)) > 0:
								final_amt += int(state.astral_fire_burn)
					if final_amt > 0:
						if str(state.get("weather_affix", "")) == "blizzard" and effect.status in ["stun", "freeze", "weak"]:
							final_amt += 1
						if effect.status == "poison" and state.get("destiny_boons", []).has("nether_venom"):
							final_amt += 1
						var applied: int = final_amt
						if effect.status == "burn":
							applied = _apply_enemy_burn(target_enemy, final_amt)
						else:
							target_enemy[effect.status] = int(target_enemy.get(effect.status, 0)) + final_amt
						if applied > 0 and _has_relic("frostNeedle"):
							target_enemy.shield = maxi(0, int(target_enemy.get("shield", 0)) - 2)
		if state.phase != "player": break
	return dealt

func _damage_enemy(index: int, amount: int, pierce: bool, is_dot: bool = false, is_retaliation: bool = false) -> int:
	if state.phase != "player": return 0
	if index < 0 or index >= state.enemies.size(): return 0
	var enemy: Dictionary = state.enemies[index]
	if enemy.health <= 0: return 0
	if not is_dot:
		if str(state.get("active_hexagram", "")) == "hex_zhen" and state.turn <= 2 and not pierce:
			amount += 3
		enemy.hits += 1
		if enemy.mechanics.get("dodge_every",0) > 0 and enemy.hits % enemy.mechanics.dodge_every == 0: emit_signal("event","dodge",{"enemy":index}); return 0
	if int(enemy.mechanics.get("frost_armor", 0)) > 0:
		amount = maxi(1, amount - int(enemy.mechanics.frost_armor))
	if int(enemy.get("vulnerable", 0)) > 0:
		var metal_r: int = int(state.get("spiritual_roots", {}).get("metal", 1))
		amount = int(round(amount * 1.5)) + (2 if _has_resonance("res_chaos_titan") else 0) + (metal_r - 1 if metal_r > 1 else 0)
	var old_shield: int = int(enemy.shield)
	var absorbed := 0 if pierce else mini(enemy.shield,amount)
	enemy.shield -= absorbed
	if _has_relic("obsidianIdol") and old_shield > 0 and enemy.shield == 0 and not pierce:
		var sh_dmg := 16 if _has_resonance("res_bastion_unbreakable") else 8
		var shatter_dealt: int = mini(maxi(0, int(enemy.health)), sh_dmg)
		enemy.health = maxi(0, int(enemy.health) - shatter_dealt)
		emit_signal("event", "shatter", {"enemy": index, "amount": shatter_dealt})
	var dealt := mini(maxi(0, int(enemy.health)), maxi(0, amount - absorbed))
	enemy.health = maxi(0, int(enemy.health) - dealt)
	if state.get("pagoda_soul_pacts", []).has("asura_blood_pact") and dealt > 0:
		var leech: int = maxi(1, int(round(float(dealt) * 0.20)))
		var leeched: int = _heal_player(leech)
		if leeched > 0:
			emit_signal("event", "pact_leech", {"amount": leeched})
	if _has_resonance("res_abyssal_drain") and int(enemy.get("poison", 0)) > 0:
		_heal_player(1)
	emit_signal("event", "damage_dealt", {
		"enemy": index,
		"damage": dealt,
		"absorbed": absorbed,
		"pierce": pierce,
		"is_dot": is_dot,
		"vulnerable": int(enemy.get("vulnerable", 0)) > 0,
		"lethal": enemy.health <= 0,
		"heavy": dealt >= 25 or amount >= 25
	})
	if state.has("stats"):
		var hit_total: int = dealt + absorbed
		state.stats.damage_dealt = int(state.stats.get("damage_dealt", 0)) + hit_total
		if is_dot:
			state.stats.dot_damage = int(state.stats.get("dot_damage", 0)) + hit_total
		else:
			state.stats.direct_damage = int(state.stats.get("direct_damage", 0)) + hit_total
		if not is_dot and str(state.get("current_card_id", "")) != "":
			var cid: String = str(state.current_card_id)
			if not state.stats.has("card_damage_tally"): state.stats.card_damage_tally = {}
			var new_dmg: int = int(state.stats.card_damage_tally.get(cid, 0)) + hit_total
			state.stats.card_damage_tally[cid] = new_dmg
			if new_dmg > int(state.stats.get("mvp_card_damage", 0)):
				state.stats.mvp_card = cid
				state.stats.mvp_card_damage = new_dmg
	if index == 0 and bool(state.get("is_great_boss", false)) and not bool(enemy.get("phase_triggered", false)) and enemy.health > 0 and enemy.health <= enemy.max_health / 2:
		_trigger_great_boss_phase_2(enemy)
		if state.phase != "player": return dealt
	if index == 0 and bool(state.get("is_boss", false)) and not bool(state.get("is_great_boss", false)) and not bool(state.get("boss_phase_2_triggered", false)) and enemy.health > 0 and enemy.health <= enemy.max_health / 2:
		state.boss_phase_2_triggered = true
		enemy.damage = int(enemy.get("damage", 0)) + 3
		enemy.shield = int(enemy.get("shield", 0)) + 12
		emit_signal("event", "boss_phase_transition", {
			"boss_name": str(enemy.get("name", "")),
			"boss_name_en": str(enemy.get("name_en", enemy.get("name", ""))),
			"enrage_quote_key": "ui.boss_phase2_enrage_quote",
			"bonus_shield": 12,
			"bonus_damage": 3
		})
	_check_mechanics_phases(index, enemy)
	if enemy.health > 0 and enemy.health <= enemy.max_health * 0.25 and not bool(enemy.get("weakpoint_shattered", false)) and (bool(state.is_great_boss) or bool(enemy.get("is_boss", false))):
		enemy["weakpoint_shattered"] = true
		enemy["stun"] = int(enemy.get("stun", 0)) + 1
	var is_boss_or_elite: bool = int(enemy.get("tier", 1)) >= 2 or bool(state.get("is_great_boss", false)) or bool(enemy.get("is_boss", false))
	if is_boss_or_elite and enemy.health > 0:
		if not bool(enemy.get("is_enraged", false)):
			var rage_gain: int = int(dealt * 1.5) + 6
			enemy["rage"] = mini(100, int(enemy.get("rage", 0)) + rage_gain)
			if int(enemy["rage"]) >= 100:
				enemy["is_enraged"] = true
				enemy["damage"] = int(enemy.get("damage", 0)) + 4
				emit_signal("event", "boss_enraged", {"enemy": index, "rage": enemy.rage})
	var has_thorns_mut: bool = (str(enemy.get("mutation", "")) == "mut_thorns" or (enemy.get("affixes") is Array and enemy.affixes.has("mut_thorns")))
	if not is_dot and not is_retaliation and dealt > 0 and (int(enemy.mechanics.get("thorns", 0)) > 0 or has_thorns_mut):
		var t_amt: int = 2 if has_thorns_mut else int(enemy.mechanics.thorns)
		_damage_player(t_amt, false, true)
		emit_signal("event","thorns",{"enemy":index,"amount":t_amt})
		if state.phase != "player": return dealt
	if enemy.health <= 0:
		var has_res_mut: bool = (str(enemy.get("mutation", "")) == "mut_resurrection" or (enemy.get("affixes") is Array and enemy.affixes.has("mut_resurrection")))
		if has_res_mut and not bool(enemy.get("mutation_revived", false)):
			enemy["mutation_revived"] = true
			enemy.health = maxi(1, int(enemy.max_health * 0.3))
			emit_signal("event","revive",{"enemy":index,"amount":enemy.health})
			return dealt
		if str(state.get("current_playing_affix", "")) == "affix_leech":
			_heal_player(4)
		# Authored Undying (Chapter 30): unconditional, unlike the player-facing revive_chance
		# roll below — the whole point of the mechanic is that the player *knows* it will come
		# back, so a dice roll here would make the fight's most memorable beat a coin flip.
		if float(enemy.mechanics.get("revive_hp_pct", 0.0)) > 0.0 and not bool(enemy.get("mech_revived", false)):
			enemy["mech_revived"] = true
			enemy.health = maxi(1, int(ceil(enemy.max_health * float(enemy.mechanics.revive_hp_pct))))
			enemy.shield = 0; enemy.burn = 0; enemy.poison = 0; enemy.vulnerable = 0; enemy.weak = 0
			emit_signal("event","boss_mechanic",{"enemy":index,"kind":"undying","amount":enemy.health})
			var pierce_amt: int = int(enemy.mechanics.get("revive_attack_pierce", 0))
			if pierce_amt > 0:
				_damage_player(pierce_amt, true)
			return dealt
		if not enemy.revived and state.revives > 0 and rng.randf() < state.revive_chance:
			enemy.health = maxi(1,int(ceil(enemy.max_health * .35))); enemy.revived = true; state.revives -= 1
			emit_signal("event","revive",{"enemy":index,"amount":enemy.health}); return dealt
		emit_signal("event","death",{"enemy":index})
		if state.equipment.has("soulPendant"):
			var sp_max_heals: int = [3, 3, 4, 4][clampi(_equip_tier("soulPendant"), 0, 3)]
			var sp_heal_amt: int = [2, 3, 4, 6][clampi(_equip_tier("soulPendant"), 0, 3)]
			if state.soul_heals < sp_max_heals:
				if _heal_player(sp_heal_amt) > 0:
					state.soul_heals += 1
		if state.equipment.has("stormBow"):
			var sb_draw: int = [1, 1, 1, 2][clampi(_equip_tier("stormBow"), 0, 3)]
			var sb_shield: int = [0, 2, 4, 5][clampi(_equip_tier("stormBow"), 0, 3)]
			_draw(sb_draw)
			if state.phase != "player": return dealt
			if sb_shield > 0: state.player.shield += sb_shield
		if _has_relic("bloodJade"): _heal_player(3)
		if _has_relic("bloodChalice"):
			for h_inst in state.hand:
				var h_c: Dictionary = content.card(str(h_inst.get("card_id", "")))
				if _is_attack(h_c):
					state.upgrades[h_c.id] = int(state.upgrades.get(h_c.id, 0)) + 2
		if _has_relic("spiritBanner") and index > 0 and not state.enemies.is_empty() and state.enemies[0].health > 0:
			_damage_enemy(0, 12, true)
			if state.phase != "player": return dealt
		if _has_resonance("res_nether_pact"):
			state.pact_cleansed_turns = int(state.get("pact_cleansed_turns", 0)) + 1
			_draw(1)
			if state.phase != "player": return dealt
		if state.get("boons", []).has("boon_blood_lust"): _heal_player(8)
		if state.phase == "player" and _living_count() == 0: state.phase = "won"
	else: emit_signal("event","hit",{"enemy":index,"amount":dealt})
	return dealt

func _trigger_great_boss_phase_2(enemy: Dictionary) -> void:
	enemy.phase = 2
	enemy.phase_triggered = true
	var chapter: int = int(state.get("chapter", 1))
	match chapter:
		10:
			enemy.damage += 4
			enemy.burn = 0
			enemy.mechanics.burn_immune = true
			state.player.burn = int(state.player.get("burn", 0)) + 3
			emit_signal("event", "boss_phase", {"chapter": 10, "phase": 2, "name": "烬火狂怒", "name_en": "Ember Berserk", "desc": "攻击力提升4点，获得灼烧免疫，点燃玩家！", "desc_en": "+4 Damage, Burn Immunity, inflicts 3 Burn on player!"})
		20:
			enemy.shield += 25
			enemy.mechanics.frost_armor = 2
			emit_signal("event", "boss_phase", {"chapter": 20, "phase": 2, "name": "寒霜要塞", "name_en": "Glacial Bastion", "desc": "获得25点坚冰护盾，受到攻击伤害减少2点！", "desc_en": "Gains 25 Frost Shield, reduces all incoming damage by 2!"})
		30:
			state.player.vulnerable = int(state.player.get("vulnerable", 0)) + 2
			if _living_count() < 3:
				var clone: Dictionary = _enemy("boss_clone", "暗影化身", "Shadow Avatar", "m_s150", maxi(10, int(round(enemy.max_health * 0.35))), maxi(2, int(round(enemy.damage * 0.5))), {})
				clone["chapter"] = chapter
				clone["intent"] = _roll_intent(clone)
				state.enemies.append(clone)
			emit_signal("event", "boss_phase", {"chapter": 30, "phase": 2, "name": "暗影分身", "name_en": "Shadow Legion", "desc": "召唤暗影化身协助作战，使玩家获得2层易伤！", "desc_en": "Summons a Shadow Clone, inflicts 2 Vulnerable on player!"})
		40:
			enemy.mechanics.dodge_every = 2
			state.player.weak = int(state.player.get("weak", 0)) + 2
			emit_signal("event", "boss_phase", {"chapter": 40, "phase": 2, "name": "风暴领域", "name_en": "Cyclone Domain", "desc": "开启风暴护体每2次受击闪避1次，使玩家陷入2层虚弱！", "desc_en": "Gains Dodge every 2 hits, inflicts 2 Weak on player!"})
		50:
			enemy.damage += 8
			enemy.shield += 30
			enemy.burn = 0
			enemy.poison = 0
			enemy.vulnerable = 0
			enemy.weak = 0
			var drained := _damage_player(6)
			if state.phase != "player": return
			enemy.health = mini(enemy.max_health, enemy.health + drained)
			state.draw.push_front({"uid": 9999, "card_id": "void_curse"})
			emit_signal("event", "boss_phase", {"chapter": 50, "phase": 2, "name": "深渊觉醒", "name_en": "Abyssal Awakening", "desc": "净化全部弱化状态，汲取玩家6点生命，注入虚空诅咒！", "desc_en": "Cleanses all debuffs, drains 6 HP from player, injects Void Curse!"})
		_:
			enemy.damage += 3
			enemy.shield += 15
			emit_signal("event", "boss_phase", {"chapter": chapter, "phase": 2, "name": "首领狂怒", "name_en": "Boss Enrage", "desc": "首领生命过半，进入二阶段狂暴！", "desc_en": "Boss health below half, enters Phase 2 Enrage!"})

# ---------------------------------------------------------------------------------------------
# Authored boss mechanics (see content.gd's ENEMIES `mechanics` dicts).
#
# These are read as *flags at their use site* rather than as one-off mutations applied when a
# phase flips, so a boss can't be "caught" mid-phase by a save/reload or a resumed auto-battle
# and silently lose its identity — e.g. phase2_mirror_shield is consulted in play() every card,
# not latched once on the transition.
#
# The hardcoded chapter-matched _trigger_great_boss_phase_2() above is kept as-is for the five
# great-boss chapters that shipped with it; the mechanics-driven path below is what the
# remaining authored bosses use. Both can coexist on one enemy without double-applying damage
# boosts, because each guards on its own flag (phase_triggered vs mech_phase2).
# ---------------------------------------------------------------------------------------------

func _hp_ratio(enemy: Dictionary) -> float:
	return float(enemy.health) / float(maxi(1, int(enemy.max_health)))

# Phase 2 / Phase 3 detection for mechanics-authored bosses. Guarded by its own flags so it's
# idempotent — _damage_enemy can call this on every single hit.
func _check_mechanics_phases(enemy_index: int, enemy: Dictionary) -> void:
	if enemy.health <= 0: return
	var m: Dictionary = enemy.mechanics
	var ratio := _hp_ratio(enemy)
	var p2: float = float(m.get("phase2_threshold", 0.0))
	if p2 > 0.0 and ratio <= p2 and not bool(enemy.get("mech_phase2", false)):
		enemy["mech_phase2"] = true
		enemy["phase"] = maxi(2, int(enemy.get("phase", 1)))
		var boost2: int = int(m.get("phase2_damage_boost", 0))
		# The five great-boss chapters already apply their own hardcoded phase-2 boost inside
		# _trigger_great_boss_phase_2(), which runs off the same HP threshold. Applying the
		# authored boost as well would double-count it, so the authored path yields to the
		# hardcoded one when both describe the same transition.
		if boost2 > 0 and not bool(enemy.get("phase_triggered", false)): enemy.damage += boost2
		emit_signal("event", "boss_phase_change", {"enemy": enemy_index, "phase": 2})
	var p3: float = float(m.get("phase3_threshold", 0.0))
	if p3 > 0.0 and ratio <= p3 and not bool(enemy.get("mech_phase3", false)):
		enemy["mech_phase3"] = true
		enemy["phase"] = 3
		var boost3: int = int(m.get("phase3_damage_boost", 0))
		if boost3 > 0: enemy.damage += boost3
		emit_signal("event", "boss_phase_change", {"enemy": enemy_index, "phase": 3})

# Helper for mechanics that behave differently per phase (e.g. phase-2 Summon shuts off).
func _mech_phase(enemy: Dictionary) -> int:
	return int(enemy.get("phase", 1))

func _attacks_twice(enemy: Dictionary) -> bool:
	var m: Variant = enemy.get("mechanics", {})
	return m is Dictionary and bool(m.get("phase3_double_attack", false)) and _mech_phase(enemy) >= 3

# Runs at the *end of the player's turn* — inside end_turn(), before any enemy executes its
# intent, so the player's choices (how many cards they kept, how many they played, whether they
# stacked burn) determine what happens.
func _apply_boss_player_turn_end() -> void:
	for enemy_index in state.enemies.size():
		var enemy: Dictionary = state.enemies[enemy_index]
		if enemy.health <= 0: continue
		var m: Dictionary = enemy.mechanics
		# Hunter's Mark (Chapter 5): punishes ending the turn holding cards.
		if m.has("mark_hand_penalty") and state.hand.size() > int(m.get("mark_hand_threshold", 0)):
			var mark: int = int(m.mark_hand_penalty)
			_damage_player(mark)
			emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"mark","amount":mark})
			if state.phase != "player": return
		# Counterspell (Chapter 25): punishes playing a long chain of cards in one turn.
		if m.has("counterspell_threshold") and int(state.get("cards_played_this_turn", 0)) >= int(m.counterspell_threshold):
			var cb: int = int(m.get("counterspell_burn", 1))
			state.player.burn = int(state.player.get("burn", 0)) + cb
			emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"counterspell","amount":cb})
		# Absorb Burn (Chapter 10, phase-1 identity): converts the player's Burn into its own
		# Shield, which makes stacking Burn on it actively counterproductive — the intended
		# counterplay is to hold Burn until after the absorb turn rather than to stop using it.
		if m.has("absorb_burn_every") and int(m.absorb_burn_every) > 0 and state.turn % int(m.absorb_burn_every) == 0:
			var burn_stacks: int = int(state.player.get("burn", 0))
			if burn_stacks > 0:
				var gained: int = burn_stacks * int(m.get("shield_per_absorbed_burn", 0))
				enemy.shield += gained
				state.player.burn = 0
				emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"absorb_burn","amount":gained})
		# Enrage Stack (Chapter 45): rewards the player for *not* over-blocking.
		if m.has("enrage_on_block_threshold") and int(state.get("player_blocked_this_turn", 0)) > int(m.enrage_on_block_threshold):
			var atk_boost: int = int(m.get("enrage_attack_boost", 0))
			if atk_boost > 0:
				enemy.damage += atk_boost
				emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"enrage","amount":atk_boost})

# Runs at the *start of the player's turn* — the tail of end_turn(), alongside the boomerang and
# reverb drains, so these land after the energy/draw reset and before the player can act.
func _apply_boss_player_turn_start() -> void:
	state.mirror_shield_active = false
	for enemy_index in state.enemies.size():
		var enemy: Dictionary = state.enemies[enemy_index]
		if enemy.health <= 0: continue
		var m: Dictionary = enemy.mechanics
		# Soul Tide (Chapter 20): clogs the hand with unplayable curses. Removed at the end of
		# the player's turn by end_turn()'s existing void_curse sweep, so the hand isn't
		# permanently bricked — only that turn's draw is taxed.
		if m.has("soul_tide_curse"):
			var curses_due: int = int(m.get("phase2_soul_tide", 2)) if _mech_phase(enemy) >= 2 else int(m.get("soul_tide_count", 1))
			for c in curses_due:
				if state.hand.size() < 10:
					state.hand.append({"uid": 9000 + c, "card_id": str(m.soul_tide_curse)})
			emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"soul_tide","count":curses_due})
		# Memory Erase (Chapter 40): permanently exhausts the player's most expensive card.
		if m.has("exhaust_hand_every") and int(m.exhaust_hand_every) > 0:
			var interval: int = int(m.get("phase2_exhaust_every", 2)) if _mech_phase(enemy) >= 2 else int(m.exhaust_hand_every)
			if state.turn % interval == 0 and not state.hand.is_empty():
				var idx := _most_expensive_hand_index()
				if idx >= 0:
					var erased: Dictionary = state.hand[idx]
					state.hand.remove_at(idx)
					state.exhaust.append(erased)
		# Mirror Shield (Chapter 50, phase 2): arms the negate, consumed by play().
		if bool(m.get("phase2_mirror_shield", false)) and _mech_phase(enemy) >= 2:
			state.mirror_shield_active = true
			emit_signal("event","boss_mechanic",{"enemy":enemy_index,"kind":"mirror_shield"})
		# Summon (Chapter 50, phase 1): adds reinforcements on a fixed cadence, capped so a long
		# fight can't drown the player in bodies the engine never intended to hold.
		if m.has("summon_every") and int(m.summon_every) > 0 and _mech_phase(enemy) < 2 and state.turn % int(m.summon_every) == 0:
			_summon_boss_add(enemy_index, enemy)

func _most_expensive_hand_index() -> int:
	var best := -1
	var best_cost := -1
	for i in state.hand.size():
		var card := content.card(str(state.hand[i].card_id))
		if card.is_empty(): continue
		var cost: int = int(card.get("cost", 0))
		# Ties go to the earlier card, so the same hand always erases the same card — makes the
		# mechanic reproducible in a test rather than a coin flip between equal-cost cards.
		if cost > best_cost:
			best_cost = cost
			best = i
	return best

func _summon_boss_add(owner_index: int, owner: Dictionary) -> void:
	if _living_count() >= 3: return
	var chapter: int = int(state.get("chapter", 1))
	var add_health: int = maxi(8, int(round(owner.max_health * 0.12)))
	var add_damage: int = maxi(2, int(round(owner.damage * 0.4)))
	var add: Dictionary = _enemy("boss_add", "天道余烬", "Cosmic Ember", "m_s246", add_health, add_damage, {"shield_per_turn": 2})
	add["chapter"] = chapter
	add["phase"] = 1
	add["phase3_triggered"] = false
	add["intent"] = _roll_intent(add)
	state.enemies.append(add)
	emit_signal("event","boss_mechanic",{"enemy":owner_index,"kind":"summon","count":1})

# `pierce` bypasses the player's Shield entirely (the readable counterpart to _damage_enemy's
# own pierce flag) — Chapter 30's revive attack is authored as unavoidable, so it can't be
# absorbed or it would just be a normal swing.
func _damage_player(amount: int, pierce := false, is_retaliation := false) -> int:
	if state.phase != "player": return 0
	if int(state.get("player_fog_veil", 0)) > 0:
		state.player_fog_veil -= 1
		emit_signal("event", "fog_veil_evaded", {})
		return 0
	var red: int = int(state.get("astral_earth_reduction", 0))
	if red > 0:
		amount = maxi(1, amount - red)
	if str(state.get("active_hexagram", "")) == "hex_gen" and amount > 2:
		amount = maxi(1, amount - 2)
	var absorbed := 0 if pierce else mini(state.player.shield, amount)
	state.player.shield -= absorbed
	# Tracks how much Shield actually ate this turn — the input to Chapter 45's enrage-on-block.
	# Accumulated in the damage funnel rather than at each call site so every source (enemy
	# swings, Burn, curses) counts, not just the one path someone remembered to instrument.
	if state.has("player_blocked_this_turn"):
		state.player_blocked_this_turn = int(state.player_blocked_this_turn) + absorbed
	if state.has("stats"):
		state.stats.shield_blocked = int(state.stats.get("shield_blocked", 0)) + absorbed
	var dealt := mini(state.player.health, amount - absorbed)
	state.player.health -= dealt
	if state.player.health <= 0:
		_resolve_player_lethal()
	emit_signal("event","player_hit",{"amount":dealt})
	if state.phase != "player": return dealt
	if dealt > 0:
		state.qi_gauge = mini(100, int(state.get("qi_gauge", 0)) + 5)
		if _has_relic("dragonScale"):
			_draw(1)
			if state.phase != "player": return dealt
		if not is_retaliation and _has_relic("ironThorns"):
			var thorn_target := _smart_target()
			if thorn_target >= 0:
				_damage_enemy(thorn_target, 3, true, false, true)
	return dealt

func _resolve_player_lethal() -> bool:
	if state.equipment.has("phoenixMail") and not bool(state.get("phoenix_mail_used", false)):
		var pm_hp: int = [15, 22, 30, 40][clampi(_equip_tier("phoenixMail"), 0, 3)]
		state.player.health = mini(state.player.max_health, pm_hp)
		state.phoenix_mail_used = true
		state.phoenix_used = true
		emit_signal("event","equipment",{"id":"phoenixMail"})
		return false
	elif _has_relic("phoenixFeather") and not bool(state.get("phoenix_feather_used", false)):
		state.player.health = maxi(1, int(state.player.max_health * 0.2))
		state.phoenix_feather_used = true
		state.phoenix_used = true
		emit_signal("event","relic",{"id":"phoenixFeather"})
		return false
	elif state.get("destiny_boons", []).has("phoenix_rebirth") and not bool(state.get("phoenix_rebirth_used", false)):
		state.player.health = mini(state.player.max_health, 15)
		state.phoenix_rebirth_used = true
		emit_signal("event", "destiny_boon_proc", {"id": "phoenix_rebirth", "heal": 15})
		return false
	state.phase = "lost"
	return true

func _draw(count: int) -> void:
	for i in count:
		if state.phase != "player": return
		if state.hand.size() >= 10: return
		if state.draw.is_empty():
			if state.discard.is_empty(): return
			state.draw = state.discard.duplicate()
			state.discard.clear()
			_shuffle(state.draw)
			if _has_relic("windChime") and state.hand.size() < 10 and not state.draw.is_empty():
				_draw_one()
				if state.phase != "player": return
			if _has_resonance("res_fox_wind"):
				state.energy += 1
			if state.hand.size() >= 10 or state.draw.is_empty(): return
		_draw_one()
		if state.phase != "player": return

# Pulled out of _draw's loop body so both the normal draw and windChime's bonus draw run the
# same "a curse card punishes you the moment it's drawn" check exactly once per card, instead
# of duplicating it at both call sites.
func _draw_one() -> void:
	if state.phase != "player" or state.draw.is_empty() or state.hand.size() >= 10: return
	var instance: Dictionary = state.draw.pop_back()
	state.hand.append(instance)
	if str(instance.card_id) == "void_curse": _damage_player(2)

func _shuffle(cards: Array) -> void:
	for i in range(cards.size() - 1,0,-1):
		var j := rng.randi_range(0,i)
		var value = cards[i]; cards[i] = cards[j]; cards[j] = value

func _enemy(id: String, title: String, title_en: String, art: String, health: int, damage: int, mechanics: Dictionary) -> Dictionary:
	var start_shield: int = maxi(int(mechanics.get("shield_per_turn", 0)), int(mechanics.get("starting_shield", int(mechanics.get("shield", 0)))))
	return {"id":id,"name":title,"name_en":title_en,"art":art,"art_key":art,"health":health,"max_health":health,"shield":start_shield,"damage":damage,"burn":0,"poison":0,"stun":0,"vulnerable":0,"weak":0,"attacks":0,"hits":0,"revived":false,"intent":{},"mechanics":mechanics.duplicate(true),"rage":0,"rage_max":100,"is_enraged":false}

func _is_attack(card: Dictionary) -> bool:
	for effect in card.effects:
		if effect.operation == "damage" and effect.target == "opponent": return true
	return false

# Whether the card needs an enemy at all. Wider than _is_attack, which only counts damage:
# a card that only applies Burn was being played with no target, and _resolve_effects drops
# opponent statuses when target_index is -1, so those cards silently did nothing.
func _targets_opponent(card: Dictionary) -> bool:
	if card.get("special", "") in ["shield_slam", "catalyst_poison", "dual_vaporize", "dual_toxic_vine", "dual_magma_molten", "dual_dark_miasma", "dual_thunder_earth"]: return true
	for effect in card.effects:
		if effect.get("target", "") == "opponent": return true
	return false

# Gale Resonance's "first cycle/draw each turn" bonus needs to recognize plain draw cards
# (spiritCurrent, etc.), not just the "cycle" rune — a card can have a draw effect without
# being socketed with cycle at all.
func _has_draw_effect(card: Dictionary) -> bool:
	for effect in card.effects:
		if effect.operation == "draw": return true
	return false

func _base_damage(card: Dictionary, bonus: int) -> int:
	var total := 0
	for effect in card.effects:
		if effect.operation == "damage": total += effect.amount + bonus
	return total

func _smart_target() -> int:
	var result := -1
	for i in state.enemies.size():
		if state.enemies[i].health > 0 and (result < 0 or state.enemies[i].health < state.enemies[result].health): result = i
	return result

func _other_target(excluded: int) -> int:
	for i in state.enemies.size():
		if i != excluded and state.enemies[i].health > 0: return i
	return -1

func _living_count() -> int:
	var result := 0
	for enemy in state.enemies:
		if enemy.health > 0: result += 1
	return result

func preview_card_damage_breakdown(card: Dictionary, target_index: int) -> Dictionary:
	var empty_res: Dictionary = {"damage": 0, "blocked": 0, "lethal": false, "is_attack": false}
	if state == null or state.is_empty() or state.get("phase", "") != "player":
		return empty_res
	if target_index < 0 or target_index >= state.enemies.size():
		return empty_res
	var enemy: Dictionary = state.enemies[target_index]
	if int(enemy.get("health", 0)) <= 0:
		return empty_res
	if card.is_empty() or not _is_attack(card):
		return empty_res
	# Mirror Shield (Chapter 50, phase 2): first card played each turn is negated outright.
	if bool(state.get("mirror_shield_active", false)) and not bool(state.get("mirror_shield_consumed", false)):
		return {"damage": 0, "blocked": 0, "lethal": false, "is_attack": true}

	var enemy_mech: Dictionary = enemy.get("mechanics", {}) if enemy.get("mechanics") is Dictionary else {}
	var frost_armor: int = int(enemy_mech.get("frost_armor", 0))
	var dodge_every: int = int(enemy_mech.get("dodge_every", 0))
	var has_obsidian: bool = _has_relic("obsidianIdol")
	var has_bastion_res: bool = _has_resonance("res_bastion_unbreakable")
	var has_chaos_titan: bool = _has_resonance("res_chaos_titan")
	var has_chaos_prism: bool = _has_relic("chaosPrism")
	var has_hex_zhen: bool = str(state.get("active_hexagram", "")) == "hex_zhen" and int(state.get("turn", 1)) <= 2
	var metal_root: int = int(state.get("spiritual_roots", {}).get("metal", 1))
	var water_root: int = int(state.get("spiritual_roots", {}).get("water", 1))
	var cid: String = str(card.get("id", ""))
	var rune: String = str(state.get("runes", {}).get(cid, ""))
	var card_affix: String = str(state.get("card_affixes", {}).get(cid, ""))
	var inscribed_rune: String = str(state.get("card_inscriptions", {}).get(cid, ""))
	var sim := {
		"hp": int(enemy.get("health", 0)),
		"shield": int(enemy.get("shield", 0)),
		"vuln": int(enemy.get("vulnerable", 0)),
		"hits": int(enemy.get("hits", 0)),
		"burn": int(enemy.get("burn", 0)),
		"poison": int(enemy.get("poison", 0)),
		"player_shield": int(state.player.get("shield", 0)),
		"tide_used": bool(state.get("tide_used", false)),
		"dealt": 0,
		"hp_lost": 0,
		"blocked": 0,
	}

	var sim_hit := func(raw_amt: int, is_pierce: bool) -> int:
		if int(sim.hp) <= 0:
			return 0
		var amt: int = raw_amt
		if has_hex_zhen and not is_pierce:
			amt += 3
		sim.hits = int(sim.hits) + 1
		if dodge_every > 0 and int(sim.hits) % dodge_every == 0:
			return 0
		if frost_armor > 0:
			amt = maxi(1, amt - frost_armor)
		if int(sim.vuln) > 0:
			amt = int(round(amt * 1.5)) + (2 if has_chaos_titan else 0) + (metal_root - 1 if metal_root > 1 else 0)
		var old_shield: int = int(sim.shield)
		var absorbed: int = 0 if is_pierce else mini(old_shield, amt)
		sim.shield = old_shield - absorbed
		sim.blocked = int(sim.blocked) + absorbed
		if has_obsidian and old_shield > 0 and int(sim.shield) == 0 and not is_pierce:
			var sh_dmg: int = 16 if has_bastion_res else 8
			var shatter_dealt: int = mini(maxi(0, int(sim.hp)), sh_dmg)
			sim.hp = maxi(0, int(sim.hp) - shatter_dealt)
			sim.hp_lost = int(sim.hp_lost) + shatter_dealt
		var dealt: int = mini(maxi(0, int(sim.hp)), maxi(0, amt - absorbed))
		sim.hp = maxi(0, int(sim.hp) - dealt)
		sim.hp_lost = int(sim.hp_lost) + dealt
		return dealt

	# Pre-effect triggers in exact play() order (before _resolve_effects)
	if card_affix == "affix_guard":
		sim.player_shield = int(sim.player_shield) + 4
	var next_cards_played: int = int(state.get("cards_played_this_turn", 0)) + 1
	if state.get("destiny_boons", []).has("avatar_of_thunder") and next_cards_played == 3 and _smart_target() == target_index:
		sim_hit.call(5, true)
	if inscribed_rune == "rune_iron_wall":
		sim.player_shield = int(sim.player_shield) + 4
	var burn_immune: bool = _is_burn_immune(enemy)
	if _is_card_awakened(cid):
		if cid in ["defend", "ward"]:
			sim.player_shield = int(sim.player_shield) + 3
		elif cid in ["samadhiFire", "samadhi_fire"] and not burn_immune:
			sim.burn = int(sim.burn) + 3

	var cur_weather: String = str(state.get("weather_affix", ""))
	var card_el: String = str(card.get("element", "")).to_lower()
	if cur_weather == "thunderstorm" and card_el in ["thunder", "lightning", "storm", "metal"]:
		sim_hit.call(3, true)
	if str(card.get("kind", "")) == "Tactic" and state.equipment.has("moonStaff") and not bool(state.get("moon_used", false)):
		var ms_shield: int = [0, 2, 4, 7][clampi(_equip_tier("moonStaff"), 0, 3)]
		sim.player_shield = int(sim.player_shield) + ms_shield

	if _has_relic("stormOrb") and int(state.get("storm_orb_counter", 0)) + 1 >= 4 and int(sim.hp) > 0:
		sim.vuln = int(sim.vuln) + 1

	var next_atk_count: int = int(state.get("turn_attack_count", 0)) + 1
	if cur_weather == "thunder" and next_atk_count == 3:
		sim_hit.call(8, true)

	# Deterministic bonuses & multipliers
	var bonus: int = int(state.get("upgrades", {}).get(cid, 0))
	bonus += int(state.player.get("strength", 0))
	if int(state.get("astral_metal_bonus", 0)) > 0:
		bonus += int(state.astral_metal_bonus)
	if int(state.player.get("burn", 0)) > 0 and _has_relic("cinderBand"):
		bonus += 3
	if int(state.player.get("focus", 0)) > 0:
		bonus += 3 * int(state.player.focus)
	var is_first_atk: bool = not bool(state.get("first_attack", false))
	if is_first_atk:
		if state.equipment.has("emberBlade"):
			bonus += [3, 5, 7, 10][clampi(_equip_tier("emberBlade"), 0, 3)]
		if _has_relic("starShard"):
			bonus += 2
		if _has_resonance("res_star_flame") and not burn_immune:
			sim.burn = int(sim.burn) + 2
		if state.get("boons", []).has("boon_spirit_surge"):
			bonus += 4
		bonus += int(state.get("hero_bonuses", {}).get("first_attack_bonus", 0))
		bonus += int(state.inscr_bonuses.get("atk", 0))
		if str(state.get("deck_archetype", "")) == "archetype_fire" and not burn_immune:
			sim.burn = int(sim.burn) + 1
	if state.equipment.has("stoneSpear"):
		bonus += [0, 1, 2, 4][clampi(_equip_tier("stoneSpear"), 0, 3)]
	var resonance: int = int(state.elements.get(card.get("element", ""), 0)) if rune == "resonance" else 0
	var total_bonus: int = bonus + resonance
	var surge_bonus: int = 3 if str(state.get("card_branches", {}).get(cid, "")) == "surge" else 0
	if state.get("destiny_boons", []).has("convergence_of_all"):
		surge_bonus += state.get("elements", {}).size()

	var sim_def_played: bool = bool(state.get("defense_played_this_turn", false)) or _is_defense_card(card)
	var dmg_mult: float = float(state.get("modifier", {}).get("player_dmg_mult", 1.0))
	if int(state.player.get("weak", 0)) > 0:
		dmg_mult *= 0.75
	if state.get("pagoda_soul_pacts", []).has("ten_thousand_swords") and not sim_def_played:
		dmg_mult *= 2.0
	if state.get("destiny_boons", []).has("sword_heart") and next_atk_count <= 1:
		dmg_mult *= 1.5
	if int(state.get("turn", 1)) == 1 and _has_relic("celestialBell"):
		dmg_mult *= 1.25
	var has_serpent_fang: bool = _has_relic("serpentFang")
	var has_bestiary_mastery: bool = _has_bestiary_mastery(enemy)
	var has_nether_venom: bool = state.get("destiny_boons", []).has("nether_venom")
	var has_frost_needle: bool = _has_relic("frostNeedle")

	var has_set_flame: bool = state.get("rune_sets", []).has("set_flame")
	var is_awakened_strike: bool = cid == "strike" and _is_card_awakened("strike")
	var sp: String = str(card.get("special", ""))
	var pierce: bool = sp == "pierce" or state.equipment.has("stoneSpear")
	var is_crit_card: bool = sp == "critical"
	var max_hp_val: int = int(enemy.get("max_health", 1))
	var card_upgrade: int = int(state.get("upgrades", {}).get(cid, 0))
	var has_flame_boon: bool = state.get("boons", []).has("boon_flame_affinity")
	var has_earth_embrace: bool = state.get("destiny_boons", []).has("earth_embrace")
	var has_heavy_anchor: bool = _has_relic("heavyAnchor")
	var has_tide_charm: bool = state.equipment.has("tideCharm")
	var tide_charm_bonus: int = [0, 2, 4, 6][clampi(_equip_tier("tideCharm"), 0, 3)] if has_tide_charm else 0
	var astral_fire: int = int(state.get("astral_fire_burn", 0))

	var sim_pass := func(scale: float) -> void:
		for effect in card.get("effects", []):
			if int(sim.hp) <= 0:
				break
			var op: String = str(effect.get("operation", ""))
			if op == "damage":
				var amount: int = maxi(1, int(round((int(effect.get("amount", 0)) + total_bonus + surge_bonus) * scale)))
				if is_awakened_strike:
					amount += 3
				var execute: float = 1.5 if rune == "execute" and int(sim.hp) <= max_hp_val * 0.25 else 1.0
				var critical: int = 2 if is_crit_card else 1
				var flame_bonus: int = 3 if has_set_flame and int(sim.burn) > 0 else 0
				var hit_mult: float = dmg_mult
				if int(sim.poison) > 0 and has_serpent_fang:
					hit_mult *= 1.35
				if has_bestiary_mastery:
					hit_mult *= 1.05
				var hit_raw: int = maxi(1, int(round(amount * execute * critical * hit_mult))) + flame_bonus
				var hit: int = sim_hit.call(hit_raw, pierce)
				sim.dealt = int(sim.dealt) + hit
				if hit > 0 and has_chaos_prism and int(sim.hp) > 0:
					sim.vuln = int(sim.vuln) + 1
			elif op == "shield":
				var shield_gain: int = maxi(1, int(round((int(effect.get("amount", 0)) + card_upgrade + surge_bonus) * scale)))
				if has_earth_embrace:
					shield_gain += 2
				if water_root > 1:
					shield_gain += (water_root - 1)
				sim.player_shield = int(sim.player_shield) + shield_gain
				if has_heavy_anchor and shield_gain >= 15 and _smart_target() == target_index:
					sim_hit.call(6, false)
				if has_tide_charm and not bool(sim.tide_used):
					sim.tide_used = true
					if tide_charm_bonus > 0:
						sim.player_shield = int(sim.player_shield) + tide_charm_bonus
			elif op == "status" and str(effect.get("target", "")) == "opponent":
				var st_amt: int = maxi(1, int(round((int(effect.get("amount", 0)) + card_upgrade + surge_bonus) * scale)))
				var st_name: String = str(effect.get("status", ""))
				var applied: int = 0
				if st_name == "vulnerable":
					sim.vuln = int(sim.vuln) + st_amt
					applied = st_amt
				elif st_name == "poison":
					var p_amt: int = st_amt + (1 if has_nether_venom else 0)
					sim.poison = int(sim.poison) + p_amt
					applied = p_amt
				elif st_name == "burn" and not burn_immune:
					var b_amt: int = st_amt + (2 if has_flame_boon else 0) + maxi(0, astral_fire)
					sim.burn = int(sim.burn) + b_amt
					applied = b_amt
				elif st_name != "burn":
					applied = st_amt
				if applied > 0 and has_frost_needle:
					sim.shield = maxi(0, int(sim.shield) - 2)

	# Hit passes: Main (1.0), Echo (0.5), rune post-effects
	sim_pass.call(1.0)
	if rune == "echo" and int(sim.hp) > 0:
		sim_pass.call(0.5)
	if rune == "siphon" and int(sim.dealt) > 0:
		sim.player_shield = int(sim.player_shield) + maxi(1, int(int(sim.dealt) * 0.25))
	if rune == "burning" and not burn_immune and int(sim.hp) > 0:
		sim.burn = int(sim.burn) + 2
	if rune == "guardian":
		sim.player_shield = int(sim.player_shield) + 4

	# Classical resonance & Five Elements Cycle (exact play() order before special)
	var element: String = str(card.get("element", ""))
	if not element.is_empty():
		var prev_element: String = str(state.get("last_element", ""))
		if not prev_element.is_empty():
			var prev_el_low: String = prev_element.to_lower()
			var cur_el_low: String = element.to_lower()
			var prev_norm: String = _canonical_element(prev_element)
			var cur_norm: String = _canonical_element(element)
			var resonance_bonus: int = 3 if state.get("destiny_boons", []).has("five_elements_transcendence") else 0
			var is_cycle_step := false
			if (prev_el_low == "water" and cur_el_low in ["stone", "poison"]) or (prev_el_low in ["stone", "poison"] and cur_el_low == "water"):
				if int(sim.hp) > 0:
					var stripped: int = mini(5 + resonance_bonus, int(sim.shield))
					sim.shield = maxi(0, int(sim.shield) - stripped)
					sim.vuln = int(sim.vuln) + 1
			elif (prev_el_low == "stone" and cur_el_low in ["spirit", "stone"]) or (prev_el_low == "spirit" and cur_el_low == "stone"):
				sim.player_shield = int(sim.player_shield) + 4 + resonance_bonus

			if prev_norm == "wood" and cur_norm == "fire":
				is_cycle_step = true
				if not burn_immune and int(sim.hp) > 0:
					sim.burn = int(sim.burn) + 4 + resonance_bonus
			elif prev_norm == "fire" and cur_norm == "earth":
				is_cycle_step = true
				sim.player_shield = int(sim.player_shield) + 6 + resonance_bonus
			elif prev_norm == "earth" and cur_norm == "metal":
				is_cycle_step = true
				if int(sim.hp) > 0:
					sim_hit.call(5 + resonance_bonus, true)
					if int(sim.hp) > 0:
						sim.vuln = int(sim.vuln) + 1
			elif prev_norm == "metal" and cur_norm == "water":
				is_cycle_step = true
			elif prev_norm == "water" and cur_norm == "wood":
				is_cycle_step = true
				# Water -> Wood applies Poison (not direct damage) in play(), which boosts subsequent hits (e.g. shadow_clone) with serpentFang
				if int(sim.hp) > 0:
					sim.poison = int(sim.poison) + 4 + resonance_bonus

			if is_cycle_step and int(sim.hp) > 0:
				var hist: Array = state.get("five_elements_cycle_history", []).duplicate()
				hist.append(cur_norm)
				if hist.has("wood") and hist.has("fire") and hist.has("earth") and hist.has("metal") and hist.has("water"):
					sim_hit.call(25 + resonance_bonus * 2, true)

	# Special-driven damage & status effects (exact play() order before shadow_clone)
	if int(sim.hp) > 0:
		if sp == "samadhi_burst":
			if int(sim.burn) > 0 and not burn_immune:
				sim_hit.call(int(sim.burn) * 2, true)
				if int(sim.hp) > 0:
					sim.burn = int(sim.burn) * 2
		elif sp == "shield_slam":
			var slam_dmg: int = maxi(1, int(sim.player_shield))
			if _is_card_awakened("shieldSlam") or _is_card_awakened("shield_slam"):
				slam_dmg = int(round(slam_dmg * 1.5))
			sim_hit.call(slam_dmg, true)
		elif sp == "thousand_blades":
			var hand_bonus: int = maxi(0, state.hand.size() - 1) * 4
			sim_hit.call(hand_bonus, false)
		elif sp == "catalyst_poison":
			if int(sim.poison) > 0:
				sim.poison = int(sim.poison) * 2
		elif sp == "dual_vaporize":
			if int(sim.burn) > 0:
				sim_hit.call(8, true)
		elif sp == "dual_toxic_vine":
			sim.poison = int(sim.poison) + 4
		elif sp == "dual_magma_molten":
			if int(sim.player_shield) > 0:
				sim_hit.call(6, false)
		elif sp == "dual_frost_tempest":
			sim.vuln = int(sim.vuln) + 2
		elif sp == "dual_dark_miasma":
			sim.poison = int(sim.poison) + 5
			sim.vuln = int(sim.vuln) + 2
		elif sp == "dual_thunder_earth":
			var stolen: int = mini(10, int(sim.shield))
			if stolen > 0:
				sim.shield = int(sim.shield) - stolen
				sim.player_shield = int(sim.player_shield) + stolen

	if bool(state.get("shadow_clone_active", false)) and sp != "shadow_clone" and int(sim.hp) > 0:
		sim_pass.call(1.0)

	return {
		"damage": int(sim.hp_lost),
		"blocked": int(sim.blocked),
		"lethal": int(sim.hp) <= 0,
		"is_attack": true,
	}

func preview_card_damage(hand_index: int, target_index: int) -> int:
	if state == null or state.is_empty() or state.get("phase", "") != "player":
		return 0
	if hand_index < 0 or hand_index >= state.hand.size():
		return 0
	var card: Dictionary = content.card(str(state.hand[hand_index].card_id))
	return int(preview_card_damage_breakdown(card, target_index).get("damage", 0))

func is_lethal(hand_index: int, target_index: int) -> bool:
	if state == null or state.is_empty() or state.get("phase", "") != "player":
		return false
	if hand_index < 0 or hand_index >= state.hand.size():
		return false
	var card: Dictionary = content.card(str(state.hand[hand_index].card_id))
	return bool(preview_card_damage_breakdown(card, target_index).get("lethal", false))

func effective_enemy_intent_breakdown(enemy: Dictionary) -> Dictionary:
	var intent: Dictionary = enemy.get("intent", {})
	var kind: String = str(intent.get("kind", ""))
	var raw: int = int(intent.get("amount", 0))
	var is_stunned: bool = int(enemy.get("stun", 0)) > 0
	if (enemy.has("health") and int(enemy.get("health", 0)) <= 0) or is_stunned:
		return {
			"kind": kind,
			"raw": raw,
			"per_hit": 0,
			"hits": 0,
			"total": 0,
			"stunned": is_stunned,
			"weak_applied": false,
			"vuln_applied": false,
		}
	if not (kind in ["attack", "attack_defend", "critical"]):
		return {
			"kind": kind,
			"raw": raw,
			"per_hit": 0,
			"hits": 0,
			"total": 0,
			"stunned": false,
			"weak_applied": false,
			"vuln_applied": false,
		}
	var per_hit: int = raw
	var weak_applied: bool = false
	var vuln_applied: bool = false
	if int(enemy.get("weak", 0)) > 0 and per_hit > 0:
		per_hit = maxi(1, int(round(per_hit * 0.75)))
		weak_applied = true
	if state != null and state.has("player") and int(state.player.get("vulnerable", 0)) > 0 and per_hit > 0:
		per_hit = int(round(per_hit * 1.5))
		vuln_applied = true
	var hits: int = 2 if _attacks_twice(enemy) else 1
	var total: int = per_hit * hits
	return {
		"kind": kind,
		"raw": raw,
		"per_hit": per_hit,
		"hits": hits,
		"total": total,
		"stunned": false,
		"weak_applied": weak_applied,
		"vuln_applied": vuln_applied,
	}

func effective_enemy_intent_damage(enemy: Dictionary) -> int:
	return int(effective_enemy_intent_breakdown(enemy).get("total", 0))

func total_incoming_damage() -> int:
	var total := 0
	for enemy in state.enemies:
		total += effective_enemy_intent_damage(enemy)
	return total

func ai_best_play() -> Dictionary:
	if state.phase != "player" or state.hand.is_empty():
		return {"hand_index": -1, "target_index": -1}

	var incoming := total_incoming_damage()
	var player_shield: int = int(state.player.shield)
	var player_hp: int = int(state.player.health)
	var shield_deficit: int = maxi(0, incoming - player_shield)

	var best_idx := -1
	var best_target := -1
	var best_score := -99999.0

	for i in state.hand.size():
		var instance: Dictionary = state.hand[i]
		var card: Dictionary = content.card(instance.card_id)
		if card.is_empty(): continue
		var eff_cost: int = effective_card_cost(card)
		if eff_cost > state.energy: continue

		var score: float = 0.0
		var target := -1
		var is_atk: bool = _is_attack(card)
		var targets_opp: bool = _targets_opponent(card)

		if targets_opp:
			target = _smart_target()
			if target < 0: continue

		var card_shield := 0
		var card_heal := 0
		for effect in card.effects:
			if effect.operation == "shield": card_shield += int(effect.amount)
			elif effect.operation == "heal": card_heal += int(effect.amount)

		# 1. Survival defense when incoming damage exceeds current shield
		if shield_deficit > 0 and card_shield > 0:
			score += minf(float(card_shield), float(shield_deficit)) * 4.5
		if player_hp < 40 and card_heal > 0:
			score += float(card_heal) * 3.5

		# 2. Attack and lethal elimination
		if is_atk and target >= 0:
			var enemy_hp: int = state.enemies[target].health + state.enemies[target].shield
			var est_damage: int = preview_card_damage(i, target)
			score += float(est_damage) * 2.0
			if est_damage >= enemy_hp:
				score += 60.0 # Huge bonus for removing an active enemy

		# 3. Powers / Stuns / Buffs
		if card.get("kind", "") == "Power": score += 25.0
		if card.get("special", "") == "stun": score += 30.0
		if eff_cost == 0: score += 15.0
		if _has_draw_effect(card): score += 12.0

		# 4. Elemental resonance bonus
		var el: String = card.get("element", "")
		var prev_el: String = str(state.get("last_element", ""))
		if not el.is_empty() and not prev_el.is_empty():
			if (prev_el == "fire" and el in ["spirit", "gale"]) or (prev_el in ["spirit", "gale"] and el == "fire"):
				score += 15.0
			elif (prev_el == "water" and el in ["stone", "poison"]) or (prev_el in ["stone", "poison"] and el == "water"):
				score += 12.0
			elif (prev_el == "stone" and el in ["spirit", "stone"]) or (prev_el == "spirit" and el == "stone"):
				score += 10.0

		# Cost efficiency penalty
		score -= float(eff_cost) * 2.5
		# Overload (Phase 7): the burst damage above already counted in full, so the AI needs
		# an explicit counterweight for the next-turn energy debt it's about to take on — same
		# per-point weight as a normal energy cost, since it's the same resource paid later.
		var overload_cost: int = int(card.get("overload", 0))
		if overload_cost > 0: score -= float(overload_cost) * 2.5

		if score > best_score:
			best_score = score
			best_idx = i
			best_target = target

	return {"hand_index": best_idx, "target_index": best_target}

func activate_familiar_ultimate() -> Dictionary:
	if state == null or state.is_empty() or str(state.get("phase", "")) != "player":
		return {"ok": false, "reason": "combat_ended"}
	if int(state.get("familiar_qi", 0)) < 100:
		return {"ok": false, "reason": "qi_not_full"}
	state.familiar_qi = 0
	state.undo_state = {}
	state.player.shield = int(state.player.get("shield", 0)) + 14
	if state.has("stats"):
		state.stats.shield_gained = int(state.stats.get("shield_gained", 0)) + 14
	for enemy in state.enemies:
		if enemy.health > 0:
			enemy.weak = int(enemy.get("weak", 0)) + 2
	emit_signal("event", "familiar_ultimate", {"shield": 14, "weak": 2})
	return {"ok": true, "shield": 14, "weak": 2}

