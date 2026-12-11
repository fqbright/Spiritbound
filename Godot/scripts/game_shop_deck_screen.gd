extends RefCounted
class_name ShopDeckScreen

# Composition, not inheritance — see MapScreen's header comment (game_map_screen.gd) for
# why. `g` is the live SpiritGame instance; every reference to shared state or another
# screen's function goes through it.
var g: SpiritGame

func _init(game: SpiritGame) -> void:
	g = game

static func _starter_transmutation_replacement(card_id: String) -> String:
	var replacement_id: String = "foxfire" if card_id == "strike" else ("mirrorWard" if card_id == "ward" else ("emberClaw" if card_id == "wildSpark" else "wildSpark"))
	if replacement_id == card_id:
		replacement_id = "emberClaw" if card_id != "emberClaw" else "foxfire"
	return replacement_id

func show_deck_purge(return_callback: Callable, cost := 0, on_done := Callable()) -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("e87979"), "lantern-marsh-v1.jpg", 0.15)
	g._back_action = return_callback
	var page := g._create_page(12)

	var sub: String = g.t("ui.purge_sub") + (" · " + g.tf("ui.shop_gold", cost) if cost > 0 else "")
	var header := g._header(g.t("ui.purge_title"), sub)
	var back_btn := g._button("←", return_callback, Color("17363e"), Vector2(44, 44))
	back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(back_btn)
	page.add_child(header)

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var seen_ids: Array[String] = []
	for card_id in g.profile.deck:
		if card_id in seen_ids: continue
		seen_ids.append(card_id)
		var card: Dictionary = g.content.card(card_id)
		if card.is_empty(): continue
		var count: int = g.profile.deck.count(card_id)

		var row := PanelContainer.new()
		row.custom_minimum_size = Vector2(340, 56)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var accent := g._card_color(card)
		row.add_theme_stylebox_override("panel", g._panel(Color("10242b"), 10, accent))

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row.add_child(hbox)

		var badge := _cost_badge(int(card.cost), accent)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(badge)

		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		hbox.add_child(texts)

		var name_lbl := g._label("%s  ×%d" % [g.content.text(card.nameKey, g.lang), count], 13, g.TEXT)
		texts.add_child(name_lbl)
		var kind_lbl := g._label("%s · %s" % [g.t("kind.%s" % card.get("kind", "Skill")), g.t("rarity.%s" % card.get("rarity", "Common"))], 10, g.GOLD)
		texts.add_child(kind_lbl)

		var purge_btn := g._button(g.t("ui.purge_confirm"), func():
			if cost > 0 and int(g.profile.gold) < cost:
				g._toast(g.t("ui.shop_no_gold"))
				return
			var total_owned: int = 0
			for owned_cnt in g.profile.collection.values():
				total_owned += maxi(0, int(owned_cnt))
			var card_name: String = g.content.text(card.nameKey, g.lang)
			var dust_bonus: int = 15 if cost > 0 else 0
			if total_owned <= 25:
				if str(card.get("rarity", "")) != "Starter":
					g._toast(g.t("ui.purge_min_collection_toast"), g.EMBER)
					return
				var card_id_str: String = str(card.id)
				var replacement_id: String = _starter_transmutation_replacement(card_id_str)
				var before_cnt: int = int(g.profile.collection.get(card_id_str, 0))
				if before_cnt <= 0 or replacement_id == card_id_str:
					g._toast(g.t("ui.purge_min_collection_toast"), g.EMBER)
					return
				if cost > 0:
					g.profile.gold -= cost
				var idx: int = g.profile.deck.find(card_id_str)
				if idx >= 0:
					g.profile.deck[idx] = replacement_id
				g.profile.collection[card_id_str] = maxi(0, before_cnt - 1)
				if int(g.profile.collection.get(card_id_str, 0)) >= before_cnt:
					return
				g.profile.collection[replacement_id] = int(g.profile.collection.get(replacement_id, 0)) + 1
				g._mark_discovered("cards", replacement_id)
				if dust_bonus > 0:
					g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + dust_bonus
				g.profile["purged_cards_count"] = int(g.profile.get("purged_cards_count", 0)) + 1
				g._reconcile_all_deck_presets()
				SpiritSave.write(g.profile)
				g._haptic("heavy")
				var rep_card: Dictionary = g.content.card(replacement_id)
				var rep_name: String = g.content.text(rep_card.nameKey, g.lang) if not rep_card.is_empty() else replacement_id
				if dust_bonus > 0:
					g._toast(g.tf("ui.card_transmuted_dust_toast_fmt", [card_name, rep_name, dust_bonus]), g.JADE)
				else:
					g._toast(g.tf("ui.card_transmuted_toast_fmt", [card_name, rep_name]), g.JADE)
			else:
				if cost > 0:
					g.profile.gold -= cost
				var idx: int = g.profile.deck.find(card.id)
				if idx >= 0:
					g.profile.deck.remove_at(idx)
				if int(g.profile.collection.get(card.id, 0)) > 0:
					g.profile.collection[card.id] = maxi(0, int(g.profile.collection[card.id]) - 1)
				while g.profile.deck.size() < 25:
					var best_distinct_id: String = ""
					var best_distinct_score: float = -1e9
					var best_fallback_id: String = ""
					var best_fallback_score: float = -1e9
					for cid_raw in g.profile.collection.keys():
						var cid: String = str(cid_raw)
						var owned_n: int = int(g.profile.collection.get(cid, 0))
						var in_deck_n: int = g.profile.deck.count(cid)
						if owned_n <= in_deck_n:
							continue
						var cand: Dictionary = g.content.card(cid)
						if cand.is_empty() or str(cand.get("rarity", "")) == "Curse":
							continue
						var sc: float = _card_build_score(cand)
						if cid != str(card.id):
							if sc > best_distinct_score:
								best_distinct_score = sc
								best_distinct_id = cid
						else:
							if sc > best_fallback_score:
								best_fallback_score = sc
								best_fallback_id = cid
					var pick_id: String = best_distinct_id if not best_distinct_id.is_empty() else best_fallback_id
					if pick_id.is_empty():
						break
					g.profile.deck.append(pick_id)
				if dust_bonus > 0:
					g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + dust_bonus
				g.profile["purged_cards_count"] = int(g.profile.get("purged_cards_count", 0)) + 1
				g._reconcile_all_deck_presets()
				SpiritSave.write(g.profile)
				g._haptic("heavy")
				if dust_bonus > 0:
					g._toast(g.tf("ui.card_purged_dust_toast_fmt", [card_name, dust_bonus]), g.JADE)
				else:
					g._toast(g.tf("ui.card_purged_toast", card_name), g.JADE)
			if on_done.is_valid(): on_done.call()
			else: return_callback.call()
		, g.EMBER, Vector2(88, 44))
		purge_btn.name = "PurgeBtn_%s" % str(card.id)
		purge_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(purge_btn)

		list.add_child(row)

func _show_card_upgrade_diff_modal(card: Dictionary, up_lvl: int) -> void:
	if card.is_empty(): return
	var modal := g._modal_dialog("CardUpgradeDiffModal", func():
		var ex: Node = g.overlay.get_node_or_null("CardUpgradeDiffModal")
		if ex: ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	var pstyle := g._panel(Color("0c1a1f"), 14, g.GOLD)
	pstyle.content_margin_left = 16
	pstyle.content_margin_right = 16
	pstyle.content_margin_top = 14
	pstyle.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	var head := HBoxContainer.new()
	var card_name: String = g.content.text(card.nameKey, g.lang)
	head.add_child(g._label("%s · %s" % [card_name, g.t("ui.upgrade_preview_title")], 14, g.GOLD))
	var close_btn := g._button("✕", func(): modal.queue_free(), Color("1c333a"), Vector2(44, 44))
	close_btn.name = "UpgradeDiffCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	list.add_child(head)

	var base_cost: int = int(card.get("cost", 1))
	var base_dmg: int = int(card.get("damage", 0))
	var base_shld: int = int(card.get("shield", 0))

	# 1. Current form
	var cur_box := PanelContainer.new()
	cur_box.add_theme_stylebox_override("panel", g._panel(Color("16242c"), 8, Color("475569")))
	var cur_v := VBoxContainer.new()
	cur_v.add_theme_constant_override("separation", 4)
	cur_box.add_child(cur_v)
	var cur_title := g._label("【%s】%s" % [g.t("ui.upgrade_current_form"), " +%d" % up_lvl if up_lvl > 0 else " (+0)"], 12, g.TEXT)
	cur_v.add_child(cur_title)
	var cur_desc: String = g.content.text(card.descKey, g.lang) if card.has("descKey") else ""
	var cur_stat := g.tf("ui.upgrade_diff_cost_fmt", base_cost)
	if base_dmg > 0: cur_stat += g.tf("ui.upgrade_diff_dmg_fmt", base_dmg + up_lvl * 2)
	if base_shld > 0: cur_stat += g.tf("ui.upgrade_diff_shld_fmt", base_shld + up_lvl * 2)
	cur_v.add_child(g._label(cur_stat, 11, g.MUTED))
	if not cur_desc.is_empty():
		cur_v.add_child(g._label(cur_desc, 10, Color("94a3b8"), HORIZONTAL_ALIGNMENT_LEFT, true))
	list.add_child(cur_box)

	# 2. Flow branch form
	var flow_box := PanelContainer.new()
	flow_box.add_theme_stylebox_override("panel", g._panel(Color("0f2922"), 8, g.JADE))
	var flow_v := VBoxContainer.new()
	flow_v.add_theme_constant_override("separation", 4)
	flow_box.add_child(flow_v)
	flow_v.add_child(g._label("【%s】+%d" % [g.t("ui.upgrade_flow_form"), up_lvl + 1], 12, g.JADE))
	var flow_cost: int = maxi(0, base_cost - 1)
	var flow_stat := g.tf("ui.upgrade_diff_flow_cost_fmt", flow_cost)
	if base_dmg > 0: flow_stat += g.tf("ui.upgrade_diff_dmg_fmt", base_dmg + (up_lvl + 1) * 2)
	if base_shld > 0: flow_stat += g.tf("ui.upgrade_diff_shld_fmt", base_shld + (up_lvl + 1) * 2)
	flow_v.add_child(g._label(flow_stat, 11, Color("6ee7b7")))
	flow_v.add_child(g._label(g.t("ui.upgrade_diff_flow_desc"), 10, Color("a7f3d0"), HORIZONTAL_ALIGNMENT_LEFT, true))
	list.add_child(flow_box)

	# 3. Surge branch form
	var surge_box := PanelContainer.new()
	surge_box.add_theme_stylebox_override("panel", g._panel(Color("2d1c14"), 8, g.EMBER))
	var surge_v := VBoxContainer.new()
	surge_v.add_theme_constant_override("separation", 4)
	surge_box.add_child(surge_v)
	surge_v.add_child(g._label("【%s】+%d" % [g.t("ui.upgrade_surge_form"), up_lvl + 1], 12, g.EMBER))
	var surge_stat := g.tf("ui.upgrade_diff_cost_fmt", base_cost)
	if base_dmg > 0: surge_stat += g.tf("ui.upgrade_diff_surge_dmg_fmt", base_dmg + (up_lvl + 1) * 2 + 3)
	if base_shld > 0: surge_stat += g.tf("ui.upgrade_diff_surge_shld_fmt", base_shld + (up_lvl + 1) * 2 + 3)
	surge_v.add_child(g._label(surge_stat, 11, Color("fdba74")))
	surge_v.add_child(g._label(g.t("ui.upgrade_diff_surge_desc"), 10, Color("fed7aa"), HORIZONTAL_ALIGNMENT_LEFT, true))
	list.add_child(surge_box)

func _has_upgradable_deck_card() -> bool:
	var seen_ids: Dictionary = {}
	for card_id in g.profile.deck:
		var cid: String = str(card_id)
		if seen_ids.has(cid):
			continue
		seen_ids[cid] = true
		var card: Dictionary = g.content.card(cid)
		if card.is_empty():
			continue
		if int(g.profile.upgrades.get(cid, 0)) < SpiritContent.MAX_CARD_UPGRADE:
			return true
	return false

func show_deck_upgrade(return_callback: Callable, on_done := Callable(), before_apply := Callable()) -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("dab56e"), "lantern-marsh-v1.jpg", 0.16)
	g._back_action = return_callback
	var page := g._create_page(12)

	var header := g._header(g.t("ui.upgrade_title"), g.t("ui.upgrade_sub"))
	var back_btn := g._button("←", return_callback, Color("17363e"), Vector2(44, 44))
	back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(back_btn)
	page.add_child(header)

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	var seen_ids: Array[String] = []
	for card_id in g.profile.deck:
		if card_id in seen_ids: continue
		seen_ids.append(card_id)
		var card: Dictionary = g.content.card(card_id)
		if card.is_empty(): continue
		var up_lvl: int = int(g.profile.upgrades.get(card_id, 0))
		var maxed: bool = up_lvl >= SpiritContent.MAX_CARD_UPGRADE

		var row := PanelContainer.new()
		row.custom_minimum_size = Vector2(340, 56)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var accent := g._card_color(card)
		var row_accent := accent if up_lvl == 0 else (g.EMBER if maxed else g.GOLD)
		row.add_theme_stylebox_override("panel", g._panel(Color("10242b"), 10, row_accent))

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row.add_child(hbox)

		var badge := _cost_badge(int(card.cost), accent)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(badge)

		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		hbox.add_child(texts)

		var card_name: String = g.content.text(card.nameKey, g.lang)
		var name_lbl := g._label("%s%s" % [card_name, " +%d" % up_lvl if up_lvl > 0 else ""], 13, g.TEXT)
		texts.add_child(name_lbl)
		var kind_lbl := g._label("%s · %s" % [g.t("kind.%s" % card.get("kind", "Skill")), g.t("rarity.%s" % card.get("rarity", "Common"))], 10, g.GOLD)
		texts.add_child(kind_lbl)

		var info_btn := g._button("", func(): _show_card_upgrade_diff_modal(card, up_lvl), Color("17363e"), Vector2(44, 44))
		info_btn.name = "UpgradeDiffBtn_%s" % card_id
		info_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var info_center := CenterContainer.new()
		info_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		info_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info_center.add_child(g._vector_icon("eye", 18.0, Color("c4e6ec"), "UpgradeDiffIcon"))
		info_btn.add_child(info_center)
		hbox.add_child(info_btn)

		if not maxed:
			var next_lvl := up_lvl + 1
			var flow_title := ("+1 " if up_lvl == 0 else (g.t("ui.awaken_btn") + "·")) + g.t("ui.upgrade_branch_flow")
			var flow_btn := g._button(flow_title, func():
				if before_apply.is_valid() and not bool(before_apply.call()):
					return_callback.call()
					return
				g.profile.upgrades[card_id] = next_lvl
				if not g.profile.get("card_branches") is Dictionary: g.profile.card_branches = {}
				g.profile.card_branches[card_id] = "flow"
				SpiritSave.write(g.profile)
				g._haptic("heavy")
				g._toast(g.tf("ui.upgrade_branch_chosen", [card_name, g.t("ui.upgrade_branch_flow")]), g.JADE)
				if on_done.is_valid(): on_done.call()
				else: return_callback.call()
			, Color("1e4a42"), Vector2(84, 44))
			flow_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hbox.add_child(flow_btn)

			var surge_title := ("+1 " if up_lvl == 0 else (g.t("ui.awaken_btn") + "·")) + g.t("ui.upgrade_branch_surge")
			var surge_btn := g._button(surge_title, func():
				if before_apply.is_valid() and not bool(before_apply.call()):
					return_callback.call()
					return
				g.profile.upgrades[card_id] = next_lvl
				if not g.profile.get("card_branches") is Dictionary: g.profile.card_branches = {}
				g.profile.card_branches[card_id] = "surge"
				SpiritSave.write(g.profile)
				g._haptic("heavy")
				g._toast(g.tf("ui.upgrade_branch_chosen", [card_name, g.t("ui.upgrade_branch_surge")]), g.GOLD)
				if on_done.is_valid(): on_done.call()
				else: return_callback.call()
			, g.EMBER if up_lvl > 0 else g.GOLD, Vector2(84, 44))
			surge_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hbox.add_child(surge_btn)
		else:
			var done_lbl := g._label(g.t("ui.awakened_label"), 11, g.JADE, HORIZONTAL_ALIGNMENT_CENTER)
			done_lbl.custom_minimum_size = Vector2(74, 38)
			done_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			hbox.add_child(done_lbl)

		list.add_child(row)

const SHOP_STOCK_COUNT := 10

# Stock and the day's sale slot are derived from the day number rather than stored, so
# they need no save-file field and can't drift out of sync with the daily quest reset.
var _shop_rerolls := 0

func _shop_period() -> Dictionary:
	var day: int = g._current_day()
	return g.content.roll_shop_stock(day + _shop_rerolls * 101, SHOP_STOCK_COUNT)

func _shop_reset_at() -> int:
	var day: int = g._current_day()
	return (day + 1) * g.DAY_SECONDS

# Escalating cost is the direct fix for "just buy the same card forever": each copy already
# owned raises the price of the next one, the same shape as Slay the Spire's card-removal
# cost climbing with each use, rather than a flat price with no friction on repeat buys.
func _shop_price(card: Dictionary, owned: int) -> int:
	var base := 90 if card.rarity == "Rare" else 60 if card.rarity == "Uncommon" else 40
	return int(round(float(base) * (1.0 + float(owned) * 0.35) / 5.0)) * 5

# The shop's "◆X / ✧Y" prices let a purchase fall back to Spirit Jade when gold runs short. That
# fallback used to live inline in six different buy handlers, each re-deciding it slightly
# differently; it lives here once so the confirm dialog can name the currency that will actually
# be charged *before* the player commits, instead of the player finding out from the toast.
func _resolve_payment(gold_cost: int, jade_cost: int) -> Dictionary:
	if gold_cost > 0 and int(g.profile.gold) >= gold_cost:
		return {"kind": "gold", "amount": gold_cost}
	if jade_cost > 0 and int(g.profile.get("spirit_jade", 0)) >= jade_cost:
		return {"kind": "jade", "amount": jade_cost}
	return {"kind": "", "amount": 0}

func _can_pay(gold_cost: int, jade_cost: int) -> bool:
	return str(_resolve_payment(gold_cost, jade_cost).kind) != ""

func _spend_payment(gold_cost: int, jade_cost: int) -> bool:
	var payment := _resolve_payment(gold_cost, jade_cost)
	match str(payment.kind):
		"gold": g.profile.gold = int(g.profile.gold) - int(payment.amount)
		"jade": g.profile.spirit_jade = int(g.profile.get("spirit_jade", 0)) - int(payment.amount)
		_: return false
	return true

# Reported problem: one tap bought or recycled outright. _bind_touch_guard() only rejects a
# *drag* — a clean tap anywhere on the button fired instantly, and on the 390pt-wide shop the
# price button sits directly under the card art while the recycle button sits beside a card row,
# so a mis-tap spent real currency or destroyed a real copy with nothing to undo it. These are
# infrequent, deliberate actions (unlike a battle card tap, which stays instant and recoverable),
# so an explicit second confirmation costs almost nothing and removes the whole failure mode.
func _confirm_shop_action(node_name: String, title: String, body_lines: Array, accent: Color, on_confirm: Callable) -> void:
	if g.overlay.get_node_or_null(node_name) != null: return

	var close := func():
		var stale: Node = g.overlay.get_node_or_null(node_name)
		if stale != null:
			if stale.get_parent() != null: stale.get_parent().remove_child(stale)
			stale.queue_free()

	var modal := g._modal_dialog(node_name, close)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var vp_w: int = int(g.get_viewport_rect().size.x)
	var panel := PanelContainer.new()
	panel.name = "%sPanel" % node_name
	panel.custom_minimum_size = Vector2(mini(330, vp_w - 24), 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0b171c"), 14, accent))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	pad.add_child(col)

	var title_lbl := g._label(title, 16, accent, HORIZONTAL_ALIGNMENT_CENTER)
	title_lbl.name = "%sTitle" % node_name
	col.add_child(title_lbl)

	for entry in body_lines:
		if entry is Control:
			var holder := CenterContainer.new()
			holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
			holder.add_child(entry as Control)
			col.add_child(holder)
		else:
			col.add_child(g._label(str(entry), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(buttons)

	# Cancel first and widest-on-the-left: the dismissive option is the one the thumb may already
	# be heading for, so a mis-tap inside the dialog errs toward not spending anything.
	var cancel_btn := g._button(g.t("ui.confirm_cancel"), close, Color("1b2a30"), Vector2(110, 44))
	cancel_btn.name = "%sCancelBtn" % node_name
	buttons.add_child(cancel_btn)

	var confirm_btn := g._button(g.t("ui.confirm_ok"), func():
		close.call()
		on_confirm.call()
	, accent.darkened(0.55), Vector2(110, 44), "")
	confirm_btn.name = "%sConfirmBtn" % node_name
	buttons.add_child(confirm_btn)

# "Will charge: [coin]150". A price shown as "◆150 / ✧15" is ambiguous about which wallet the
# fallback actually takes from, so every confirmation states it outright before committing.
func _pay_line(gold_cost: int, jade_cost: int) -> Control:
	var payment := _resolve_payment(gold_cost, jade_cost)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if str(payment.kind) == "":
		row.add_child(g._label(g.t("ui.shop_no_gold"), 11, Color("ff7373")))
		return row
	var prefix := g._label(g.t("ui.shop_confirm_pay_prefix"), 11, g.MUTED)
	prefix.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(prefix)
	row.add_child(g._currency_amount(str(payment.kind), int(payment.amount), 15, g.GOLD, 11))
	return row

# Shared shape for every priced purchase: what you get, what it costs, which wallet pays.
func _confirm_purchase(node_name: String, title: String, detail_lines: Array, gold_cost: int, jade_cost: int, accent: Color, on_confirm: Callable) -> void:
	var lines: Array = detail_lines.duplicate()
	var options: Array = []
	if gold_cost > 0: options.append(["gold", gold_cost])
	if jade_cost > 0: options.append(["jade", jade_cost])
	if options.size() > 1: lines.append(g._currency_costs(options, 16, g.GOLD, 12))
	lines.append(_pay_line(gold_cost, jade_cost))
	_confirm_shop_action(node_name, title, lines, accent, on_confirm)

func _buy_relic(relic: Dictionary, price_gold: int, price_jade: int, display_name: String) -> void:
	if not _spend_payment(price_gold, price_jade):
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.t("ui.shop_no_gold"))
		return
	g.profile.relics.append(relic.id)
	g._mark_discovered("relics", relic.id)
	g._advance_quest("shop_purchase", 1)
	SpiritSave.write(g.profile)
	g.play_sfx("coin", 0.05, -2.0)
	g._haptic("heavy")
	g._toast(g.tf("ui.boon_acquired_toast", display_name), g.GOLD)
	show_shop()

func _buy_rune(rune: Dictionary, price_gold: int, price_jade: int, display_name: String) -> void:
	if not _spend_payment(price_gold, price_jade):
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.t("ui.shop_no_gold"))
		return
	g.profile.rune_inventory[rune.id] = int(g.profile.rune_inventory.get(rune.id, 0)) + 1
	g._mark_discovered("runes", rune.id)
	g._advance_quest("shop_purchase", 1)
	SpiritSave.write(g.profile)
	g.play_sfx("coin", 0.05, -2.0)
	g._haptic("tap")
	g._toast(g.tf("ui.boon_acquired_toast", display_name), g.GOLD)
	show_shop()

func _buy_consumable(item: Dictionary, price_gold: int, price_jade: int, display_name: String) -> void:
	if str(item.id) == "upgrade_stone":
		if not _has_upgradable_deck_card():
			g.play_sfx("error", 0.04, -4.0)
			g._toast(g.t("ui.shop_upgrade_stone_all_maxed"), g.MUTED)
			return
		if not _can_pay(price_gold, price_jade):
			g.play_sfx("error", 0.04, -4.0)
			g._toast(g.t("ui.shop_no_gold"))
			return
		g.play_sfx("button", 0.05, -7.0)
		g._haptic("tap")
		show_deck_upgrade(show_shop, show_shop, func() -> bool:
			if not _spend_payment(price_gold, price_jade):
				g.play_sfx("error", 0.04, -4.0)
				g._toast(g.t("ui.shop_no_gold"))
				return false
			g.play_sfx("coin", 0.05, -2.0)
			g._advance_quest("shop_purchase", 1)
			return true
		)
		return
	if not _spend_payment(price_gold, price_jade):
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.t("ui.shop_no_gold"))
		return
	if not (g.profile.get("combat_consumables") is Dictionary):
		g.profile["combat_consumables"] = {"strength": 0, "focus": 0, "energy": 0, "shield": 0, "max_hp": 0}
	var cc: Dictionary = g.profile["combat_consumables"]
	for cc_key in ["strength", "focus", "energy", "shield", "max_hp"]:
		if not cc.has(cc_key):
			cc[cc_key] = 0
	match str(item.id):
		"elixir_vitality":
			cc["max_hp"] = int(cc.get("max_hp", 0)) + 15
			cc["shield"] = int(cc.get("shield", 0)) + 12
			g._toast(g.tf("ui.shop_item_bought", display_name), g.JADE)
			SpiritSave.write(g.profile)
			show_shop()
		"elixir_might":
			cc["strength"] = int(cc.get("strength", 0)) + 2
			g._toast(g.tf("ui.shop_item_bought", display_name), g.EMBER)
			SpiritSave.write(g.profile)
			show_shop()
		"elixir_focus":
			cc["energy"] = int(cc.get("energy", 0)) + 1
			cc["focus"] = int(cc.get("focus", 0)) + 1
			g._toast(g.tf("ui.shop_item_bought", display_name), g.GOLD)
			SpiritSave.write(g.profile)
			show_shop()
		"dust_ore":
			g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + 35
			g._toast(g.tf("ui.shop_item_bought", display_name), Color("c79bff"))
			SpiritSave.write(g.profile)
			show_shop()
	g._advance_quest("shop_purchase", 1)
	g.play_sfx("coin", 0.05, -2.0)
	g._haptic("tap")

func show_shop() -> void:
	g._clear(); g._play_music(false)
	g._back_action = g.show_map
	g._add_screen_atmosphere(Color("dab56e"), "lantern-marsh-v1.jpg", 0.18)
	var page := g._create_page(8)
	page.add_child(g._header(g.t("ui.shop_title"), g.t("ui.shop_sub"), g.show_map))
	page.add_child(_tab_bar([["curated", g.t("ui.shop_tab_curated")], ["exchange", g.t("ui.shop_tab_exchange")]], g.shop_tab, func(id): g.shop_tab = id; show_shop()))

	if g.shop_tab == "curated":
		g._maybe_show_tutorial("shop_overview")
		_build_shop_curated(page)
	else:
		_build_shop_exchange(page)

func _build_shop_curated(page: VBoxContainer) -> void:
	var restock_bar := PanelContainer.new()
	restock_bar.name = "ShopRestockHeaderBar"
	restock_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var rb_style := g._panel(Color("0c1c22", 0.88), 10, g.BTN_BORDER_SLATE)
	rb_style.set_border_width_all(1)
	rb_style.content_margin_left = 10
	rb_style.content_margin_right = 8
	rb_style.content_margin_top = 4
	rb_style.content_margin_bottom = 4
	restock_bar.add_theme_stylebox_override("panel", rb_style)

	var timer_row := HBoxContainer.new()
	timer_row.alignment = BoxContainer.ALIGNMENT_CENTER
	timer_row.add_theme_constant_override("separation", 8)
	var countdown_lbl := g._label(g.tf("ui.shop_refresh", g._format_countdown(_shop_reset_at())), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT)
	countdown_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	countdown_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	timer_row.add_child(countdown_lbl)

	var restock_cost := 15
	var can_restock: bool = int(g.profile.gold) >= restock_cost
	var restock_bg := Color("1f2937") if can_restock else Color("111827")
	var restock_btn := g._button("", func():
		if int(g.profile.gold) >= restock_cost:
			g.profile.gold -= restock_cost
			_shop_rerolls += 1
			SpiritSave.write(g.profile)
			g.play_sfx("coin")
			g._toast(g.t("ui.shop_restock_toast"), g.GOLD)
			show_shop()
		else:
			g.play_sfx("error", 0.04, -4.0)
			g._toast(g.t("ui.gold_insufficient"), Color("ef4444"))
	, restock_bg, Vector2(124, 44), "")
	restock_btn.name = "ShopRestockBtn"
	restock_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var restock_row := HBoxContainer.new()
	restock_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	restock_row.alignment = BoxContainer.ALIGNMENT_CENTER
	restock_row.add_theme_constant_override("separation", 4)
	restock_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var restock_lbl := g._label(g.t("ui.shop_restock_btn"), 12, g._ink_for(restock_bg))
	restock_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	restock_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	restock_row.add_child(restock_lbl)
	restock_row.add_child(g._currency_icon("gold", 14))
	var restock_cost_lbl := g._label("%d" % restock_cost, 12, g.GOLD)
	restock_cost_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	restock_cost_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	restock_row.add_child(restock_cost_lbl)
	restock_btn.add_child(restock_row)
	timer_row.add_child(restock_btn)
	restock_bar.add_child(timer_row)
	page.add_child(restock_bar)

	var svc_row := HBoxContainer.new()
	svc_row.custom_minimum_size.y = 64
	svc_row.add_theme_constant_override("separation", 8)
	page.add_child(svc_row)

	var purge_svc := Button.new()
	purge_svc.name = "ShopPurgeBtn"
	purge_svc.custom_minimum_size.y = 64
	purge_svc.clip_contents = true
	purge_svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	purge_svc.focus_mode = Control.FOCUS_NONE
	var can_purge: bool = int(g.profile.gold) >= 50
	purge_svc.add_theme_stylebox_override("normal", g._panel(Color("261d36"), 12, Color("c79bff") if can_purge else Color("2a3d42")))
	purge_svc.add_theme_stylebox_override("hover", g._panel(Color("37264f"), 12, Color("c79bff")))
	purge_svc.add_theme_stylebox_override("pressed", g._panel(Color("1c142b"), 12, g.GOLD))
	g._bind_touch_guard(purge_svc, func(): show_deck_purge(show_shop, 50))
	svc_row.add_child(purge_svc)

	var purge_row := HBoxContainer.new()
	purge_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	purge_row.offset_left = 8.0
	purge_row.offset_right = -8.0
	purge_row.offset_top = 4.0
	purge_row.offset_bottom = -4.0
	purge_row.add_theme_constant_override("separation", 6)
	purge_row.alignment = BoxContainer.ALIGNMENT_CENTER
	purge_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	purge_svc.add_child(purge_row)
	var purge_badge := CenterContainer.new()
	purge_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	purge_badge.add_child(g._icon_badge("✦", Color("c79bff"), 32, 16))
	purge_row.add_child(purge_badge)
	var purge_texts := VBoxContainer.new()
	purge_texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	purge_texts.alignment = BoxContainer.ALIGNMENT_CENTER
	purge_texts.add_theme_constant_override("separation", 1)
	purge_texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	purge_row.add_child(purge_texts)
	var purge_lbl := g._label(g.t("ui.shop_purge_service"), 11, g.TEXT)
	purge_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	purge_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	purge_texts.add_child(purge_lbl)
	purge_texts.add_child(g._currency_amount("gold", 50, 14, g.GOLD, 11))

	var pack_btn := Button.new()
	pack_btn.name = "ShopPackBtn"
	pack_btn.custom_minimum_size.y = 64
	pack_btn.clip_contents = true
	pack_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pack_btn.focus_mode = Control.FOCUS_NONE
	var pack_cost_gold := 120
	var pack_cost_jade := 12
	var can_pack: bool = int(g.profile.gold) >= pack_cost_gold or int(g.profile.get("spirit_jade", 0)) >= pack_cost_jade
	pack_btn.add_theme_stylebox_override("normal", g._panel(Color("1b2a36"), 12, Color("78e9ff") if can_pack else Color("2a3d42")))
	pack_btn.add_theme_stylebox_override("hover", g._panel(Color("263d4d"), 12, Color("78e9ff")))
	pack_btn.add_theme_stylebox_override("pressed", g._panel(Color("131f28"), 12, g.GOLD))
	g._bind_touch_guard(pack_btn, func():
		_confirm_purchase("ShopConfirmPack", g.t("ui.shop_confirm_pack_title"),
			[g.t("ui.shop_pack_title"), g.t("ui.shop_pack_desc")],
			pack_cost_gold, pack_cost_jade, Color("78e9ff"),
			func(): _buy_booster_pack(pack_cost_gold, pack_cost_jade)))
	svc_row.add_child(pack_btn)

	var pack_row := HBoxContainer.new()
	pack_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	pack_row.offset_left = 8.0
	pack_row.offset_right = -8.0
	pack_row.offset_top = 4.0
	pack_row.offset_bottom = -4.0
	pack_row.add_theme_constant_override("separation", 6)
	pack_row.alignment = BoxContainer.ALIGNMENT_CENTER
	pack_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pack_btn.add_child(pack_row)
	var pack_badge := CenterContainer.new()
	pack_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pack_badge.add_child(g._icon_texture_badge("res://assets/icons/cards.png", Color("78e9ff"), 32, "★"))
	pack_row.add_child(pack_badge)
	var pack_texts := VBoxContainer.new()
	pack_texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pack_texts.alignment = BoxContainer.ALIGNMENT_CENTER
	pack_texts.add_theme_constant_override("separation", 1)
	pack_texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pack_row.add_child(pack_texts)
	var pack_lbl := g._label(g.t("ui.shop_pack_title"), 11, g.TEXT)
	pack_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pack_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pack_texts.add_child(pack_lbl)
	pack_texts.add_child(g._currency_costs([["gold", pack_cost_gold], ["jade", pack_cost_jade]], 14, Color("78e9ff"), 11))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var content_col := VBoxContainer.new()
	content_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_col.add_theme_constant_override("separation", 10)
	scroll.add_child(content_col)

	var stock: Dictionary = _shop_period()

	# Featured Cards render first above the fold so players immediately see purchasable cards
	var featured_hdr := g._label(g.t("ui.shop_featured_cards"), 13, g.GOLD)
	featured_hdr.name = "ShopFeaturedCardsHeader"
	content_col.add_child(featured_hdr)

	var grid := GridContainer.new()
	grid.name = "ShopFeaturedCardsGrid"
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	content_col.add_child(grid)

	var stock_cards: Array = stock.cards
	for i in stock_cards.size():
		var card: Dictionary = stock_cards[i]
		var owned: int = int(g.profile.collection.get(card.id, 0))
		var price := _shop_price(card, owned)
		var on_sale: bool = i == int(stock.sale_index)
		if on_sale: price = maxi(5, int(round(float(price) * 0.7 / 5.0)) * 5)
		grid.add_child(_shop_card_tile(card, price, on_sale))

	var has_relic: bool = not stock.get("relic", {}).is_empty()
	var has_rune: bool = not stock.get("rune", {}).is_empty()
	if has_relic or has_rune:
		var offers_col := VBoxContainer.new()
		offers_col.add_theme_constant_override("separation", 6)
		offers_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if has_relic:
			offers_col.add_child(_shop_relic_tile(stock.relic))
		if has_rune:
			offers_col.add_child(_shop_rune_tile(stock.rune))
		content_col.add_child(offers_col)

	content_col.add_child(_shop_specialties_shelf())

func _shop_relic_tile(relic: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size.y = 62
	var owned: bool = g.profile.relics.has(relic.id)
	var price_gold := 150
	var price_jade := 15
	var can_afford: bool = _can_pay(price_gold, price_jade)
	panel.add_theme_stylebox_override("panel", g._panel(Color("161f28"), 10, Color("9e8249") if not owned else Color("2a3d42")))

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	panel.add_child(hbox)

	var badge := CenterContainer.new()
	badge.custom_minimum_size = Vector2(36, 36)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_child(g._relic_icon_badge(relic, Color(relic.get("color", "ffd700")), 34))
	hbox.add_child(badge)

	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(texts)
	var r_name: String = relic.get("en", "") if g.lang == "en" else relic.get("zh", "")
	texts.add_child(g._label("%s · %s" % [g.t("ui.shop_relic_slot"), r_name], 11, g.TEXT))
	var r_desc: String = relic.get("detail_en", "") if g.lang == "en" else relic.get("detail", "")
	texts.add_child(g._label(r_desc, 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	if owned:
		var owned_lbl := g._label(g.t("ui.obtained"), 11, g.JADE, HORIZONTAL_ALIGNMENT_CENTER)
		owned_lbl.custom_minimum_size = Vector2(70, 32)
		owned_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(owned_lbl)
	else:
		var buy_btn := g._currency_button([["gold", price_gold], ["jade", price_jade]], func():
			_confirm_purchase("ShopConfirmRelic", g.t("ui.shop_confirm_relic_title"), [r_name, r_desc],
				price_gold, price_jade, Color(relic.get("color", "ffd700")),
				func(): _buy_relic(relic, price_gold, price_jade, r_name))
		, Color("204a44"), Color("78e9ff"), Vector2(84, 44), can_afford)
		buy_btn.name = "ShopRelicBuyBtn"
		buy_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(buy_btn)

	return panel

func _shop_rune_tile(rune: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size.y = 62
	var price_gold := 80
	var price_jade := 8
	var can_afford: bool = _can_pay(price_gold, price_jade)
	var rune_color := Color(rune.get("color", "78e9ff"))
	panel.add_theme_stylebox_override("panel", g._panel(Color("161f28"), 10, Color("2b565c")))

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	panel.add_child(hbox)

	var badge := CenterContainer.new()
	badge.custom_minimum_size = Vector2(36, 36)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.add_child(g._rune_icon_badge(rune, rune_color, 34))
	hbox.add_child(badge)

	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_child(texts)
	var r_name: String = g.content.rune_name(rune, g.lang)
	var owned_count: int = int(g.profile.rune_inventory.get(rune.id, 0))
	texts.add_child(g._label("%s · %s%s" % [g.t("ui.shop_rune_slot"), r_name, " (×%d)" % owned_count if owned_count > 0 else ""], 11, g.TEXT))
	var r_desc: String = g.content.rune_detail(rune, g.lang)
	texts.add_child(g._label(r_desc, 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var buy_btn := g._currency_button([["gold", price_gold], ["jade", price_jade]], func():
		_confirm_purchase("ShopConfirmRune", g.t("ui.shop_confirm_rune_title"), [r_name, r_desc],
			price_gold, price_jade, rune_color,
			func(): _buy_rune(rune, price_gold, price_jade, r_name))
	, Color("204a44"), Color("78e9ff"), Vector2(84, 44), can_afford)
	buy_btn.name = "ShopRuneBuyBtn"
	buy_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(buy_btn)

	return panel

func _shop_specialties_shelf() -> Control:
	var col := VBoxContainer.new()
	col.name = "ShopSpecialtiesShelf"
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var hdr := HBoxContainer.new()
	hdr.add_child(g._label(g.t("ui.shop_specialties"), 13, Color("78e9c0")))
	col.add_child(hdr)

	for item in SpiritContent.STORE_CONSUMABLES:
		var panel := PanelContainer.new()
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panel.custom_minimum_size.y = 58
		var item_color: Color = Color(str(item.get("color", "78e9c0")))
		panel.add_theme_stylebox_override("panel", g._panel(Color("132026"), 10, Color("2b565c")))

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		panel.add_child(hbox)

		var badge := CenterContainer.new()
		badge.custom_minimum_size = Vector2(34, 34)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var c_icon_path: String = str(item.get("icon_path", ""))
		badge.add_child(g._icon_texture_badge(c_icon_path, item_color, 30, str(item.get("icon", "★"))))
		hbox.add_child(badge)

		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.add_theme_constant_override("separation", 1)
		hbox.add_child(texts)

		var item_name: String = str(item.get("en" if g.lang == "en" else "zh", ""))
		var item_desc: String = str(item.get("detail_en" if g.lang == "en" else "detail_zh", ""))
		texts.add_child(g._label(item_name, 12, g.TEXT))
		texts.add_child(g._label(item_desc, 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

		var p_gold: int = int(item.get("price_gold", 0))
		if str(item.get("id", "")) == "upgrade_stone" and p_gold > 0:
			p_gold = g._card_upgrade_gold_cost(p_gold)
		var p_jade: int = int(item.get("price_jade", 0))
		var can_buy: bool = _can_pay(p_gold, p_jade)

		var costs: Array = []
		if p_gold > 0: costs.append(["gold", p_gold])
		if p_jade > 0: costs.append(["jade", p_jade])
		if costs.is_empty(): costs.append(["gold", 0])

		var buy_btn := g._currency_button(costs, func():
			if str(item.id) == "upgrade_stone" and not _has_upgradable_deck_card():
				g._toast(g.t("ui.shop_upgrade_stone_all_maxed"), g.MUTED)
				return
			_confirm_purchase("ShopConfirmItem_%s" % str(item.id), g.t("ui.shop_confirm_item_title"),
				[item_name, item_desc], p_gold, p_jade, item_color,
				func(): _buy_consumable(item, p_gold, p_jade, item_name))
		, Color("1e4a3d"), item_color, Vector2(84, 44), can_buy)
		buy_btn.name = "ShopItemBuyBtn_%s" % str(item.id)
		buy_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(buy_btn)

		col.add_child(panel)

	return col

func _buy_booster_pack(cost_gold: int, cost_jade: int) -> void:
	if not _spend_payment(cost_gold, cost_jade):
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.t("ui.shop_no_gold"))
		return

	var pool: Array = g.content.cards.filter(func(c): return c.rarity != "Starter" and c.get("rarity", "") != "Curse")
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	pool.shuffle()
	var uncommons_or_better: Array = pool.filter(func(c): return c.rarity != "Common")

	var awarded: Array = []
	if not uncommons_or_better.is_empty():
		awarded.append(uncommons_or_better[0])
		pool.erase(uncommons_or_better[0])
	while awarded.size() < 3 and not pool.is_empty():
		awarded.append(pool.pop_front())

	for card in awarded:
		var c_id: String = card.id
		if int(g.profile.collection.get(c_id, 0)) == 0:
			g._advance_quest("collect_cards", 1)
		g.profile.collection[c_id] = int(g.profile.collection.get(c_id, 0)) + 1

	g._advance_quest("shop_purchase", 1)
	SpiritSave.write(g.profile)
	g.play_sfx("chest_open", 0.0, -1.0)
	g.play_sfx_delayed("card_draw", 0.16, 0.05, -2.0)
	g._haptic("heavy")
	g._toast(g.t("ui.shop_pack_opened"), g.GOLD)
	show_shop()

func _build_shop_exchange(page: VBoxContainer) -> void:
	g._maybe_show_tutorial("card_exchange")

	var dust_banner := PanelContainer.new()
	dust_banner.custom_minimum_size.y = 50
	dust_banner.add_theme_stylebox_override("panel", g._panel(Color("0f232c"), 12, Color("78e9ff")))
	page.add_child(dust_banner)

	var b_box := HBoxContainer.new()
	b_box.add_theme_constant_override("separation", 10)
	b_box.alignment = BoxContainer.ALIGNMENT_CENTER
	dust_banner.add_child(b_box)

	var dust_icon := g._currency_icon("dust", 26)
	b_box.add_child(dust_icon)

	var d_val := int(g.profile.get("spirit_dust", 0))
	var d_label := g._label("%s: %d" % [g.t("ui.currency_dust"), d_val], 15, Color("78e9ff"))
	d_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b_box.add_child(d_label)

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var content_box := VBoxContainer.new()
	content_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_box.add_theme_constant_override("separation", 14)
	scroll.add_child(content_box)

	# --- Section 1: Recycle (炼化分解) ---
	var recycle_header := VBoxContainer.new()
	recycle_header.add_theme_constant_override("separation", 2)
	recycle_header.add_child(g._label(g.t("ui.shop_recycle_card"), 14, g.GOLD))
	recycle_header.add_child(g._label(g.content.ui("tutorial.card_exchange.desc", g.lang), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	content_box.add_child(recycle_header)

	var recycle_list := VBoxContainer.new()
	recycle_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	recycle_list.add_theme_constant_override("separation", 6)
	content_box.add_child(recycle_list)

	var owned_card_ids: Array = g.profile.collection.keys()
	owned_card_ids.sort()

	for card_id in owned_card_ids:
		var count: int = int(g.profile.collection.get(card_id, 0))
		if count <= 0: continue
		var card: Dictionary = g.content.card(card_id)
		if card.is_empty(): continue

		var row := PanelContainer.new()
		row.custom_minimum_size = Vector2(340, 60)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var accent := g._card_color(card)
		row.add_theme_stylebox_override("panel", g._panel(Color("10242b"), 10, accent))

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row.add_child(hbox)

		var badge := _cost_badge(int(card.cost), accent)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(badge)

		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		hbox.add_child(texts)

		var card_name: String = g.content.text(card.nameKey, g.lang)
		texts.add_child(g._label("%s  ×%d" % [card_name, count], 12, g.TEXT))
		texts.add_child(g._label("%s · %s" % [g.t("kind.%s" % card.get("kind", "Skill")), g.t("rarity.%s" % card.get("rarity", "Common"))], 10, g.GOLD))

		var is_soulbound: bool = g.content.is_card_soulbound(card_id)
		if is_soulbound:
			var sb_lbl := g._label(g.t("ui.shop_soulbound"), 11, Color("9eb5bc"), HORIZONTAL_ALIGNMENT_CENTER)
			sb_lbl.custom_minimum_size = Vector2(90, 34)
			sb_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hbox.add_child(sb_lbl)
		else:
			var dust_val := g.content.card_recycle_dust_value(card)
			# Recycle used to fire on the first tap, destroying a real copy irreversibly. Now the
			# dialog names the card, the copy count and the dust before anything is removed.
			var recycle_btn := g._currency_button([["dust", dust_val]], func():
				_confirm_shop_action("ShopConfirmRecycle", g.t("ui.shop_recycle_confirm_title"),
					["%s  ×%d" % [card_name, count],
					g._currency_amount("dust", dust_val, 18, Color("c79bff"), 13),
					g.t("ui.shop_recycle_confirm_body")],
					Color("c79bff"), func():
						g.profile.collection[card_id] = maxi(0, int(g.profile.collection[card_id]) - 1)
						g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) + dust_val
						if g.profile.deck.count(card_id) > int(g.profile.collection[card_id]):
							var idx: int = g.profile.deck.find(card_id)
							if idx >= 0:
								g.profile.deck[idx] = ""
								var best_id: String = ""
								var best_score: float = -INF
								for raw_cid in g.profile.collection.keys():
									var cand_id: String = str(raw_cid)
									if int(g.profile.collection.get(cand_id, 0)) <= g.profile.deck.count(cand_id):
										continue
									var cand_card: Dictionary = g.content.card(cand_id)
									if cand_card.is_empty() or str(cand_card.get("rarity", "")) == "Curse":
										continue
									var sc: float = g._card_build_score(cand_card)
									if cand_id == card_id:
										sc -= 1000.0
									if sc > best_score:
										best_score = sc
										best_id = cand_id
								if not best_id.is_empty():
									g.profile.deck[idx] = best_id
								else:
									g.profile.collection["strike"] = int(g.profile.collection.get("strike", 0)) + 1
									g.profile.deck[idx] = "strike"
						g._reconcile_all_deck_presets()
						SpiritSave.write(g.profile)
						g.play_sfx("coin", 0.06, -3.0)
						g._haptic("tap")
						g._toast(g.tf("ui.recycle_success_toast", dust_val), g.JADE)
						show_shop())
			, Color("204a44"), Color("78e9ff"), Vector2(96, 44), true, "+")
			recycle_btn.name = "RecycleBtn_%s" % card_id
			recycle_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			hbox.add_child(recycle_btn)

		recycle_list.add_child(row)

	# --- Section 2: Transmute / Craft (凝聚置换) ---
	var craft_header := VBoxContainer.new()
	craft_header.add_theme_constant_override("separation", 2)
	craft_header.add_child(g._label(g.t("ui.shop_craft_card"), 14, Color("78e9ff")))
	craft_header.add_child(g._label(g.t("ui.shop_craft_card") + " - " + g.t("ui.shop_sub"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	content_box.add_child(craft_header)

	var craft_list := VBoxContainer.new()
	craft_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	craft_list.add_theme_constant_override("separation", 6)
	content_box.add_child(craft_list)

	var craftable_pool: Array = g.content.cards.filter(func(c): return c.rarity != "Starter" and c.get("rarity", "") != "Curse")
	for card in craftable_pool:
		var craft_cost := g.content.card_craft_dust_cost(card)
		var can_craft: bool = int(g.profile.get("spirit_dust", 0)) >= craft_cost

		var row := PanelContainer.new()
		row.custom_minimum_size = Vector2(340, 62)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var accent := g._card_color(card)
		row.add_theme_stylebox_override("panel", g._panel(Color("10242b"), 10, accent))

		var hbox := HBoxContainer.new()
		hbox.add_theme_constant_override("separation", 8)
		row.add_child(hbox)

		var badge := _cost_badge(int(card.cost), accent)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(badge)

		var texts := VBoxContainer.new()
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		hbox.add_child(texts)

		var card_name: String = g.content.text(card.nameKey, g.lang)
		var owned_cnt: int = int(g.profile.collection.get(card.id, 0))
		texts.add_child(g._label("%s%s" % [card_name, " (×%d)" % owned_cnt if owned_cnt > 0 else ""], 12, g.TEXT))
		texts.add_child(g._label("%s · %s" % [g.t("kind.%s" % card.get("kind", "Skill")), g.t("rarity.%s" % card.get("rarity", "Common"))], 10, g.GOLD))

		var craft_btn := g._currency_button([["dust", craft_cost]], func():
			_confirm_shop_action("ShopConfirmCraft", g.t("ui.shop_craft_confirm_title"),
				[card_name, g._currency_amount("dust", craft_cost, 18, Color("c79bff"), 13)],
				Color("78e9ff"), func():
					if int(g.profile.get("spirit_dust", 0)) < craft_cost:
						g.play_sfx("error", 0.04, -4.0)
						g._toast(g.t("ui.insufficient_dust"))
						return
					g.profile.spirit_dust = int(g.profile.get("spirit_dust", 0)) - craft_cost
					if int(g.profile.collection.get(card.id, 0)) == 0:
						g._advance_quest("collect_cards", 1)
					g.profile.collection[card.id] = int(g.profile.collection.get(card.id, 0)) + 1
					g._mark_discovered("cards", card.id)
					SpiritSave.write(g.profile)
					g.play_sfx("card_upgrade", 0.03, -1.5)
					g._haptic("heavy")
					g._toast(g.tf("ui.transmute_success_toast", card_name), g.GOLD)
					show_shop())
		, Color("1e4b52"), Color("78e9ff"), Vector2(96, 44), can_craft, "-")
		craft_btn.name = "CraftBtn_%s" % card.id
		craft_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hbox.add_child(craft_btn)

		craft_list.add_child(row)

func _shop_card_tile(card: Dictionary, price: int, on_sale := false) -> Control:
	var accent := g._card_color(card)
	var can_afford: bool = int(g.profile.gold) >= price
	var owned: int = int(g.profile.collection.get(card.id, 0))

	# The tile is inert; only the price button below buys, so brushing a card cannot spend gold.
	var btn := Panel.new()
	btn.name = "ShopTile_%s" % card.id
	btn.custom_minimum_size = Vector2(176, 270)
	btn.size = btn.custom_minimum_size
	btn.pivot_offset = Vector2(88, 135)
	var border_color: Color = g.GOLD if on_sale else (accent if can_afford else Color("24373d"))
	var tile_style := g._panel(Color("1d1a10") if on_sale else Color("11242a"), 12, border_color)
	if on_sale: tile_style.border_width_left = 2; tile_style.border_width_right = 2; tile_style.border_width_top = 2; tile_style.border_width_bottom = 2
	btn.add_theme_stylebox_override("panel", tile_style)
	btn.clip_contents = true

	# 1. Full-bleed card illustration covering the entire tile
	var art := TextureRect.new()
	art.texture = g._get_card_texture(card.id)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g._apply_card_foil(art, str(card.get("rarity", "Common")), false)
	btn.add_child(art)

	# 2. Ornate frame around the entire card perimeter
	_add_ornate_frame(btn, btn.custom_minimum_size, border_color, str(card.get("rarity", "Common")))

	# 3. Top elements (Cost badge, Rarity stars, Sale tag)
	var badge := _cost_badge(int(card.cost), accent)
	badge.position = Vector2(8, 8)
	btn.add_child(badge)

	var rarity_row := _rarity_star_row(str(card.rarity), g.GOLD, BoxContainer.ALIGNMENT_END)
	rarity_row.position = Vector2(88, 10)
	rarity_row.size = Vector2(76, 16)
	btn.add_child(rarity_row)

	if on_sale:
		var sale_badge := PanelContainer.new()
		sale_badge.custom_minimum_size = Vector2(44, 20)
		sale_badge.position = Vector2(8, 40)
		var sale_style := g._panel(Color("a83232"), 8, Color("e06060"))
		sale_style.content_margin_left = 6
		sale_style.content_margin_right = 6
		sale_badge.add_theme_stylebox_override("panel", sale_style)
		var sale_lbl := g._label(g.t("ui.shop_sale"), 10, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		sale_badge.add_child(sale_lbl)
		btn.add_child(sale_badge)

	# 4. Carved-out space in the lower portion for card info (sized to fit wrapped English text without clipping BuyButton)
	var info_box := PanelContainer.new()
	info_box.position = Vector2(8, 108)
	info_box.custom_minimum_size = Vector2(160, 154)
	info_box.size = info_box.custom_minimum_size
	var box_style := g._panel(Color(0.04, 0.08, 0.10, 0.48), 8, border_color)
	# Slender border g.overlay margin
	box_style.content_margin_left = 8; box_style.content_margin_right = 8
	box_style.content_margin_top = 2; box_style.content_margin_bottom = 2
	info_box.add_theme_stylebox_override("panel", box_style)
	info_box.mouse_filter = Control.MOUSE_FILTER_PASS
	btn.add_child(info_box)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 1)
	stack.mouse_filter = Control.MOUSE_FILTER_PASS
	info_box.add_child(stack)

	var name_lbl := g._label(g.content.text(card.nameKey, g.lang), 11, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	name_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	name_lbl.add_theme_constant_override("outline_size", 2)
	stack.add_child(name_lbl)

	var kind_lbl := g._label(g._kind_element_line(card), 10, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER, true)
	kind_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kind_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	kind_lbl.add_theme_constant_override("outline_size", 2)
	stack.add_child(kind_lbl)

	var desc := g._label(g._card_description(card), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
	desc.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	desc.add_theme_constant_override("outline_size", 2)
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(desc)

	var owned_row := HBoxContainer.new()
	owned_row.alignment = BoxContainer.ALIGNMENT_CENTER
	owned_row.add_theme_constant_override("separation", 4)
	owned_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(owned_row)
	if owned > 0:
		var dots := HBoxContainer.new()
		dots.add_theme_constant_override("separation", 2)
		dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
		owned_row.add_child(dots)
		for i in mini(owned, 6):
			var dot := Panel.new()
			dot.custom_minimum_size = Vector2(6, 6)
			dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			dot.add_theme_stylebox_override("panel", g._panel(g.JADE, 3))
			dots.add_child(dot)
		if owned > 6: owned_row.add_child(g._label("+%d" % (owned - 6), 10, g.JADE))
	else:
		owned_row.add_child(g._label(g.t("ui.loadout_unobtained"), 10, g.MUTED))

	var price_row := VBoxContainer.new()
	price_row.add_theme_constant_override("separation", 1)
	stack.add_child(price_row)

	var buy := Button.new()
	buy.name = "BuyButton"
	buy.custom_minimum_size.y = 44
	buy.focus_mode = Control.FOCUS_NONE
	# The price used to be welded into this button's own text ("购买 ◆200"). A Label cannot embed
	# a texture, which is exactly why the coin had to be a glyph; the price is now a real
	# TextureRect child laid over the button's right edge, with the word pushed left out of its way.
	buy.text = g.t("ui.shop_buy")
	buy.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if g.font_cjk: buy.add_theme_font_override("font", g.font_cjk)
	buy.add_theme_font_size_override("font_size", 12)
	var buy_price_color: Color = Color("0f1d10") if can_afford else Color("c78b7f")
	buy.add_theme_color_override("font_color", buy_price_color)
	buy.add_theme_color_override("font_hover_color", Color("0f1d10"))
	buy.add_theme_color_override("font_disabled_color", buy_price_color)
	var buy_normal := g._panel(g.GOLD if can_afford else Color("3a2723"), 8, g.GOLD if can_afford else Color("6b4038"))
	var buy_hover := g._panel(g.GOLD.lightened(0.15) if can_afford else Color("46302b"), 8, Color.WHITE)
	var buy_pressed := g._panel(g.GOLD.darkened(0.2), 8, g.EMBER)
	var buy_disabled := g._panel(Color("2a2320"), 8, Color("53403a"))
	for buy_style in [buy_normal, buy_hover, buy_pressed, buy_disabled]:
		buy_style.content_margin_left = 10
		buy_style.content_margin_right = 10
	buy.add_theme_stylebox_override("normal", buy_normal)
	buy.add_theme_stylebox_override("hover", buy_hover)
	buy.add_theme_stylebox_override("pressed", buy_pressed)
	buy.add_theme_stylebox_override("disabled", buy_disabled)
	buy.disabled = not can_afford

	var price_overlay := HBoxContainer.new()
	price_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	price_overlay.offset_left = 46
	price_overlay.offset_right = -9
	price_overlay.alignment = BoxContainer.ALIGNMENT_END
	price_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buy.add_child(price_overlay)
	price_overlay.add_child(g._currency_amount("gold", price, 14, buy_price_color, 12))

	# Two taps, not one: this button sits directly beneath the card art inside the same tile, and
	# a single clean tap used to deduct gold on the spot. See _confirm_shop_action().
	g._bind_touch_guard(buy, func():
		_confirm_shop_action("ShopConfirmBuy_%s" % card.id, g.t("ui.shop_confirm_card_title"),
			[g.content.text(card.nameKey, g.lang), g._currency_amount("gold", price, 18, g.GOLD, 13)],
			g.GOLD, func(): _buy_card_with_feedback(btn, card, price)))
	price_row.add_child(buy)
	if owned > 0 and not on_sale:
		var next_row := HBoxContainer.new()
		next_row.add_theme_constant_override("separation", 3)
		next_row.alignment = BoxContainer.ALIGNMENT_CENTER
		next_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var next_lbl := g._label(g.t("ui.shop_next_price"), 10, g.MUTED)
		next_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		next_row.add_child(next_lbl)
		next_row.add_child(g._currency_amount("gold", _shop_price(card, owned + 1), 11, g.MUTED, 10))
		price_row.add_child(next_row)

	return btn

func _buy_card(card: Dictionary, price: int) -> void:
	if g.profile.gold < price:
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.t("ui.shop_no_gold"))
		return
	g.profile.gold -= price
	if int(g.profile.collection.get(card.id, 0)) == 0: g._advance_quest("collect_cards", 1)
	g.profile.collection[card.id] = g.profile.collection.get(card.id, 0) + 1
	SpiritSave.write(g.profile)
	g._advance_quest("shop_purchase", 1)
	g.play_sfx("coin", 0.05, -2.0)
	show_shop()
	g._toast(g.tf("ui.shop_bought", g.content.text(card.nameKey, g.lang)), g.JADE)

# A purchase is deliberate and infrequent, unlike a card tap in battle, so it earns a
# synced haptic + flash rather than the plain instant rebuild _buy_card used to do alone —
# haptic timing should land on the visual peak, not fire blind before anything is on screen.
func _buy_card_with_feedback(tile: Panel, card: Dictionary, price: int) -> void:
	if int(g.profile.gold) < price:
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.t("ui.shop_no_gold"))
		return
	if tile and is_instance_valid(tile):
		var buy_btn: Button = tile.get_node_or_null("BuyButton") as Button
		if buy_btn: buy_btn.disabled = true
		var pop := tile.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tile.tree_exited.connect(pop.kill)
		pop.tween_property(tile, "scale", Vector2(1.06, 1.06), 0.09)
		pop.tween_property(tile, "scale", Vector2.ONE, 0.14)
		g._haptic("tap")
		pop.finished.connect(func(): _buy_card(card, price))
		return
	_buy_card(card, price)

func _card_art_panel(card_id: String, art_size: Vector2, radius := 8) -> Control:
	var clip := Panel.new()
	clip.custom_minimum_size = art_size
	clip.size = art_size
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_theme_stylebox_override("panel", g._panel(Color("07161a"), radius))
	var art := TextureRect.new()
	art.texture = g._get_card_texture(card_id)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.add_child(art)

	# No frame texture here on purpose: this panel is used at thumbnail sizes down to 34x46,
	# and the ornate filigree frame (native 896x1200) turns into a solid muddy smear at that
	# scale — the same "washed out" failure the full-size hand card had, just worse. A plain
	# border reads correctly at any size.
	return clip

func _cost_badge(cost: int, accent: Color, diameter := 26) -> Panel:
	return g._create_card_cost_badge(cost, accent, true, float(diameter)) as Panel

# A single rounded border reads as a plain panel; a thin inset accent line plus a small leaf
# ornament at each corner is what turns it into something that reads as a picture frame,
# matching the ornate-border reference for the shop and deck-building screens.
func _add_ornate_frame(tile: Control, size: Vector2, accent: Color, rarity: String = "Common") -> void:
	var inset := Panel.new()
	inset.position = Vector2(3, 3)
	inset.size = size - Vector2(6, 6)
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var inset_style := StyleBoxFlat.new()
	inset_style.bg_color = Color.TRANSPARENT
	inset_style.corner_radius_top_left = 6; inset_style.corner_radius_top_right = 6
	inset_style.corner_radius_bottom_left = 6; inset_style.corner_radius_bottom_right = 6
	inset_style.border_width_left = 1; inset_style.border_width_right = 1
	inset_style.border_width_top = 1; inset_style.border_width_bottom = 1
	inset_style.border_color = Color(accent.r, accent.g, accent.b, 0.45)
	inset.add_theme_stylebox_override("panel", inset_style)
	tile.add_child(inset)

	var frame_overlay := TextureRect.new()
	frame_overlay.texture = g._get_card_frame_texture(rarity)
	frame_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame_overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame_overlay.stretch_mode = TextureRect.STRETCH_SCALE
	frame_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(frame_overlay)

# Three tiers of the card's own rarity read as a row of small drawn stars instead of a raw
# English rarity word left untranslated in the Chinese UI.
func _rarity_star_row(rarity: String, color := g.GOLD, align := BoxContainer.ALIGNMENT_CENTER) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.alignment = align
	row.add_theme_constant_override("separation", 2)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var count: int = 3 if rarity == "Rare" else (2 if rarity == "Uncommon" else 1)
	for i in count:
		var star := GameIcon.new()
		star.kind = "star"
		star.icon_color = color
		star.custom_minimum_size = Vector2(11, 11)
		star.size = star.custom_minimum_size
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(star)
	return row

func _build_deck_analytics_box() -> PanelContainer:
	var box := PanelContainer.new()
	box.name = "DeckAnalyticsBox"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_style := g._panel(Color("0d1a1e", 0.92), 10, Color("1e3d47"))
	b_style.content_margin_left = 12; b_style.content_margin_right = 12
	b_style.content_margin_top = 8; b_style.content_margin_bottom = 8
	box.add_theme_stylebox_override("panel", b_style)

	var hbox := HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 14)
	box.add_child(hbox)

	# 1. Mana Curve Column
	var curve_vbox := VBoxContainer.new()
	curve_vbox.add_theme_constant_override("separation", 4)
	var curve_hdr := HBoxContainer.new()
	curve_hdr.add_theme_constant_override("separation", 4)
	curve_hdr.add_child(g._inline_icon("res://assets/icons/hud_stamina.png", 12.0))
	var curve_title := g._label(g.t("ui.deck_mana_curve"), 10, g.GOLD)
	curve_hdr.add_child(curve_title)
	curve_vbox.add_child(curve_hdr)

	var cost_counts := {0: 0, 1: 0, 2: 0, 3: 0}
	var type_counts := {"Attack": 0, "Skill": 0, "Power": 0, "Tactic": 0, "Curse": 0}
	var elem_counts := {}

	for card_id in g.profile.deck:
		var c: Dictionary = g.content.card(str(card_id))
		var cost: int = int(c.get("cost", 1))
		var capped_cost: int = mini(cost, 3)
		cost_counts[capped_cost] = cost_counts.get(capped_cost, 0) + 1
		var kind: String = str(c.get("kind", "Attack"))
		if type_counts.has(kind):
			type_counts[kind] += 1
		else:
			type_counts["Skill"] += 1
		var elem: String = str(c.get("element", ""))
		if not elem.is_empty():
			elem_counts[elem] = elem_counts.get(elem, 0) + 1

	var max_cost_c: int = 1
	for k in cost_counts:
		max_cost_c = maxi(max_cost_c, int(cost_counts[k]))

	var bars_row := HBoxContainer.new()
	bars_row.add_theme_constant_override("separation", 8)
	curve_vbox.add_child(bars_row)

	var cost_colors := [Color("48dbfb"), Color("1dd1a1"), Color("feca57"), Color("ff6b6b")]
	for i in range(4):
		var col := VBoxContainer.new()
		col.alignment = BoxContainer.ALIGNMENT_END
		col.add_theme_constant_override("separation", 2)
		var c_val: int = int(cost_counts.get(i, 0))
		var num_lbl := g._label(str(c_val), 10, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
		col.add_child(num_lbl)

		var bar := ColorRect.new()
		var bar_h: float = maxf(4.0, float(c_val) / float(max_cost_c) * 22.0)
		bar.custom_minimum_size = Vector2(16, bar_h)
		bar.color = cost_colors[i]
		col.add_child(bar)

		var cost_lbl := g._label("%d" % i if i < 3 else "3+", 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
		col.add_child(cost_lbl)
		bars_row.add_child(col)

	hbox.add_child(curve_vbox)

	var sep := VSeparator.new()
	hbox.add_child(sep)

	# 2. Archetype Ratio Column
	var type_vbox := VBoxContainer.new()
	type_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	type_vbox.add_theme_constant_override("separation", 4)
	var type_title := g._label(g.t("ui.deck_archetype_ratio"), 10, g.GOLD)
	type_vbox.add_child(type_title)

	var t_row := HFlowContainer.new()
	t_row.name = "DeckTypeCountsRow"
	t_row.add_theme_constant_override("h_separation", 6)
	t_row.add_theme_constant_override("v_separation", 2)
	t_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var atk_pair := HBoxContainer.new()
	atk_pair.name = "DeckTypeAttackPair"
	atk_pair.add_theme_constant_override("separation", 3)
	atk_pair.add_child(g._inline_icon("res://assets/icons/swords.png", 12.0))
	atk_pair.add_child(g._label("%s: %d" % [g.t("ui.deck_type_attack"), type_counts["Attack"]], 10, Color("fca5a5")))
	t_row.add_child(atk_pair)
	var skl_pair := HBoxContainer.new()
	skl_pair.name = "DeckTypeSkillPair"
	skl_pair.add_theme_constant_override("separation", 3)
	skl_pair.add_child(g._inline_icon("res://assets/icons/shield.png", 12.0))
	skl_pair.add_child(g._label("%s: %d" % [g.t("ui.deck_type_skill"), type_counts["Skill"]], 10, Color("93c5fd")))
	t_row.add_child(skl_pair)
	var pwr_pair := HBoxContainer.new()
	pwr_pair.name = "DeckTypePowerPair"
	pwr_pair.add_theme_constant_override("separation", 3)
	pwr_pair.add_child(g._inline_icon("res://assets/icons/star.png", 12.0))
	pwr_pair.add_child(g._label("%s: %d" % [g.t("ui.deck_type_power"), type_counts["Power"]], 10, Color("fde047")))
	t_row.add_child(pwr_pair)
	var tac_pair := HBoxContainer.new()
	tac_pair.name = "DeckTypeTacticPair"
	tac_pair.add_theme_constant_override("separation", 3)
	tac_pair.add_child(g._inline_icon("res://assets/icons/cards.png", 12.0))
	tac_pair.add_child(g._label("%s: %d" % [g.t("ui.deck_type_tactic"), type_counts["Tactic"]], 10, Color("67e8f9")))
	t_row.add_child(tac_pair)
	if int(type_counts["Curse"]) > 0:
		var crs_pair := HBoxContainer.new()
		crs_pair.name = "DeckTypeCursePair"
		crs_pair.add_theme_constant_override("separation", 3)
		crs_pair.add_child(g._inline_icon("res://assets/icons/cursedTome.png", 12.0))
		crs_pair.add_child(g._label("%s: %d" % [g.t("ui.deck_type_curse"), type_counts["Curse"]], 10, Color("f0abfc")))
		t_row.add_child(crs_pair)
	type_vbox.add_child(t_row)

	# Dominant Element (if any element has >= 2 cards)
	var dom_elem := ""
	var dom_max := 1
	for e in elem_counts:
		if int(elem_counts[e]) > dom_max:
			dom_max = int(elem_counts[e])
			dom_elem = str(e)
	var arch_info := _evaluate_deck_archetype(g.profile.deck)
	var arch_row := HBoxContainer.new()
	arch_row.name = "DeckArchetypeRow"
	arch_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arch_row.add_theme_constant_override("separation", 4)
	var arch_icon := g._inline_icon(str(arch_info.icon_path), 14.0)
	arch_icon.name = "DeckArchetypeIcon"
	arch_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arch_row.add_child(arch_icon)
	var arch_lbl := g._label("%s: %s" % [g.t("ui.run_recap_archetype").replace(": %s", ""), arch_info.name], 10, Color("fef08a"), HORIZONTAL_ALIGNMENT_LEFT, true)
	arch_lbl.name = "DeckArchetypeLabel"
	arch_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arch_row.add_child(arch_lbl)
	type_vbox.add_child(arch_row)

	if not dom_elem.is_empty():
		var dom_key := "element." + dom_elem
		var dom_name: String = g.t(dom_key) if g.t(dom_key) != dom_key else dom_elem.capitalize()
		var elem_tag := g._label("✦ %s: %s (%d)" % [g.t("ui.deck_dominant_element"), dom_name, dom_max], 10, g.JADE, HORIZONTAL_ALIGNMENT_LEFT, true)
		elem_tag.name = "DeckDominantElementLabel"
		elem_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		type_vbox.add_child(elem_tag)

	hbox.add_child(type_vbox)
	return box

func _evaluate_deck_archetype(p_deck: Array) -> Dictionary:
	var counts := {"fire": 0, "poison": 0, "stone": 0, "thunder": 0, "gale": 0, "water": 0}
	for cid in p_deck:
		var c := g.content.card(cid)
		if str(c.get("rarity", "")) == "Starter":
			continue
		var el: String = str(c.get("element", "")).to_lower()
		if el == "wind":
			el = "gale"
		elif el == "frost" or el == "ice":
			el = "water"
		if el in counts:
			counts[el] += 1
		else:
			for eff in c.get("effects", []):
				if typeof(eff) == TYPE_DICTIONARY:
					var st: String = str(eff.get("status", "")).to_lower()
					var op: String = str(eff.get("operation", "")).to_lower()
					if st == "burn":
						counts["fire"] += 1
						break
					elif st == "poison":
						counts["poison"] += 1
						break
					elif op == "shield":
						counts["stone"] += 1
						break

	var top_el := ""
	var top_cnt := 0
	for el in counts:
		if counts[el] > top_cnt:
			top_cnt = counts[el]
			top_el = el

	var result := {"name": g.t("ui.archetype_balanced"), "icon": "☯", "icon_path": "res://assets/icons/star.png", "element": top_el, "count": top_cnt}
	if top_cnt >= 3:
		match top_el:
			"fire":
				result.name = g.t("ui.archetype_burn")
				result.icon = "▲"
				result.icon_path = "res://assets/icons/rune_burning.png"
			"poison":
				result.name = g.t("ui.archetype_poison")
				result.icon = "☠"
				result.icon_path = "res://assets/icons/rune_siphon.png"
			"stone":
				result.name = g.t("ui.archetype_shield")
				result.icon = "◆"
				result.icon_path = "res://assets/icons/shield.png"
			"thunder":
				result.name = g.t("ui.archetype_combo")
				result.icon = "ϟ"
				result.icon_path = "res://assets/icons/rune_chain.png"
			"gale":
				result.name = g.t("ui.archetype_gale")
				result.icon = "༄"
				result.icon_path = "res://assets/icons/rune_chain.png"
			"water":
				result.name = g.t("ui.archetype_water")
				result.icon = "≈"
				result.icon_path = "res://assets/icons/rune_cleanse.png"
	return result

func _calc_preset_archetype(p_deck: Array) -> String:
	var counts := {"fire": 0, "frost": 0, "water": 0, "thunder": 0, "gale": 0, "stone": 0, "poison": 0}
	for cid in p_deck:
		var c := g.content.card(cid)
		if str(c.get("rarity", "")) == "Starter":
			continue
		var el: String = str(c.get("element", "")).to_lower()
		if el in counts:
			counts[el] += 1
	var top_el := ""
	var top_cnt := 0
	for el in counts:
		if counts[el] > top_cnt:
			top_cnt = counts[el]
			top_el = el
	if top_cnt >= 3:
		match top_el:
			"fire": return g.t("ui.preset_arch_fire")
			"frost", "water": return g.t("ui.preset_arch_water")
			"thunder", "gale": return g.t("ui.preset_arch_wind")
			"stone": return g.t("ui.preset_arch_stone")
			"poison": return g.t("ui.preset_arch_poison")
	return g.t("ui.preset_arch_balanced")

func _resolve_preset_name(slot_idx: int) -> String:
	var raw_name: String = str(g.profile.get("deck_preset_names", {}).get(str(slot_idx), "")).strip_edges()
	if raw_name.is_empty():
		return g.t("ui.deck_preset_%d" % slot_idx)
	var roman_map: Dictionary = {1: "I", 2: "II", 3: "III"}
	var roman: String = str(roman_map.get(slot_idx, str(slot_idx)))
	var default_names: Array[String] = [
		"预设 %d" % slot_idx,
		"方案 %s" % roman,
		"Preset %s" % roman,
	]
	if raw_name in default_names:
		return g.t("ui.deck_preset_%d" % slot_idx)
	return raw_name

func _rename_preset_modal(slot_idx: int) -> void:
	var modal := g._modal_dialog("PresetRenameModal", func():
		var ex: Node = g.overlay.get_node_or_null("PresetRenameModal")
		if ex: ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 0)
	var pstyle := g._panel(Color("0c1a1f"), 14, g.GOLD)
	pstyle.content_margin_left = 16
	pstyle.content_margin_right = 16
	pstyle.content_margin_top = 14
	pstyle.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	var head := HBoxContainer.new()
	var title_lbl := g._label(g.t("ui.preset_rename_title"), 14, g.GOLD)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_lbl)
	var close_btn := g._button("✕", func(): modal.queue_free(), Color("1c333a"), Vector2(44, 44))
	close_btn.name = "PresetRenameCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	list.add_child(head)

	list.add_child(g._label(g.t("ui.preset_rename_prompt"), 11, g.TEXT))

	var input := LineEdit.new()
	input.name = "PresetNameInput"
	if g.font_cjk: input.add_theme_font_override("font", g.font_cjk)
	input.max_length = 16
	var cur_name: String = _resolve_preset_name(slot_idx)
	input.text = cur_name
	input.custom_minimum_size = Vector2(0, 44)
	list.add_child(input)

	var save_btn := g._button(g.t("ui.confirm"), func():
		var new_name: String = input.text.strip_edges()
		if new_name.is_empty():
			new_name = g.t("ui.deck_preset_%d" % slot_idx)
		if not g.profile.get("deck_preset_names") is Dictionary:
			g.profile.deck_preset_names = {"1": g.t("ui.deck_preset_1"), "2": g.t("ui.deck_preset_2"), "3": g.t("ui.deck_preset_3")}
		g.profile.deck_preset_names[str(slot_idx)] = new_name
		SpiritSave.write(g.profile)
		modal.queue_free()
		g._toast(g.tf("ui.preset_renamed_toast", new_name), g.GOLD)
		show_deck()
	, g.GOLD, Vector2(0, 44))
	save_btn.name = "PresetRenameConfirmBtn"
	input.text_submitted.connect(func(_t: String) -> void: save_btn.pressed.emit())
	list.add_child(save_btn)

func _render_archetype_synergy_compass(parent: Control) -> Control:
	if parent == null or not is_instance_valid(parent): return null
	var deck: Array = g.profile.deck if (g.profile and g.profile.get("deck") is Array) else []
	var counts := {"fire": 0, "water": 0, "frost": 0, "thunder": 0, "gale": 0, "stone": 0, "poison": 0, "void": 0, "spirit": 0}
	var stance_counts := {"fire": 0, "water": 0, "frost": 0, "thunder": 0, "gale": 0, "stone": 0, "poison": 0, "void": 0, "spirit": 0}
	for cid in deck:
		var c := g.content.card(cid)
		var el: String = str(c.get("element", "")).to_lower()
		var mapped_el: String = ""
		if el in counts:
			mapped_el = el
		elif el == "ice":
			mapped_el = "frost"
		elif el == "wind":
			mapped_el = "gale"
		if not mapped_el.is_empty():
			counts[mapped_el] += 1
			if str(c.get("rarity", "")) != "Starter":
				stance_counts[mapped_el] += 1

	var water_frost: int = counts["frost"] + counts["water"]
	var fire_cnt: int = counts["fire"]
	var stone_cnt: int = counts["stone"]
	var poison_cnt: int = counts["poison"]
	var void_cnt: int = counts["void"]

	var st_water_frost: int = stance_counts["frost"] + stance_counts["water"]
	var st_thunder_gale: int = stance_counts["thunder"] + stance_counts["gale"]
	var st_fire_cnt: int = stance_counts["fire"]
	var st_stone_cnt: int = stance_counts["stone"]
	var st_poison_cnt: int = stance_counts["poison"]
	var st_void_cnt: int = stance_counts["void"]

	var top_type := "balanced"
	var max_cnt := 0

	if st_fire_cnt > max_cnt:
		max_cnt = st_fire_cnt
		top_type = "fire"
	if st_water_frost > max_cnt:
		max_cnt = st_water_frost
		top_type = "frost"
	if st_thunder_gale > max_cnt:
		max_cnt = st_thunder_gale
		top_type = "thunder"
	if st_stone_cnt > max_cnt:
		max_cnt = st_stone_cnt
		top_type = "stone"
	if st_poison_cnt > max_cnt:
		max_cnt = st_poison_cnt
		top_type = "poison"
	if st_void_cnt > max_cnt:
		max_cnt = st_void_cnt
		top_type = "void"

	if max_cnt < 3:
		top_type = "balanced"

	var arch_title := ""
	var arch_color := g.GOLD
	var arch_icon_path := "res://assets/icons/swords.png"
	var synergy_rank := ""

	if max_cnt >= 7:
		synergy_rank = g.t("ui.synergy_rank_high")
	elif max_cnt >= 4:
		synergy_rank = g.t("ui.synergy_rank_mid")
	else:
		synergy_rank = g.t("ui.synergy_rank_low")

	match top_type:
		"fire":
			arch_title = g.t("ui.stance_fire")
			arch_color = Color("f97316")
			arch_icon_path = "res://assets/icons/rune_burning.png"
		"frost":
			arch_title = g.t("ui.stance_frost")
			arch_color = Color("38bdf8")
			arch_icon_path = "res://assets/icons/rune_cleanse.png"
		"thunder":
			arch_title = g.t("ui.stance_thunder")
			arch_color = Color("c084fc")
			arch_icon_path = "res://assets/icons/rune_chain.png"
		"stone":
			arch_title = g.t("ui.stance_stone")
			arch_color = Color("f59e0b")
			arch_icon_path = "res://assets/icons/rune_guardian.png"
		"poison":
			arch_title = g.t("ui.stance_poison")
			arch_color = Color("4ade80")
			arch_icon_path = "res://assets/icons/rune_siphon.png"
		"void":
			arch_title = g.t("ui.stance_void")
			arch_color = Color("a78bfa")
			arch_icon_path = "res://assets/icons/nav_abyss.png"
		_:
			arch_title = g.t("ui.stance_balanced")
			arch_color = g.GOLD
			arch_icon_path = "res://assets/icons/swords.png"

	var box := PanelContainer.new()
	box.name = "DeckSynergyCompass"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_style := g._panel(Color(0.06, 0.12, 0.16, 0.94), 10, arch_color * Color(1, 1, 1, 0.75))
	b_style.content_margin_left = 12
	b_style.content_margin_right = 12
	b_style.content_margin_top = 6
	b_style.content_margin_bottom = 6
	box.add_theme_stylebox_override("panel", b_style)

	var compass_stack := VBoxContainer.new()
	compass_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	compass_stack.add_theme_constant_override("separation", 5)
	box.add_child(compass_stack)

	var hbox := HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 8)
	compass_stack.add_child(hbox)

	hbox.add_child(g._icon_texture_badge(arch_icon_path, arch_color, 28, "★"))

	var left_vbox := VBoxContainer.new()
	left_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_vbox.add_theme_constant_override("separation", 1)
	hbox.add_child(left_vbox)

	var title_lbl := g._label(arch_title, 13, arch_color)
	left_vbox.add_child(title_lbl)

	var rank_lbl := g._label(synergy_rank, 10, g.MUTED)
	left_vbox.add_child(rank_lbl)

	# Color-coded element breakdown pills (no raw OS color emojis)
	var el_row := HFlowContainer.new()
	el_row.name = "DeckSynergyElementPills"
	el_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	el_row.add_theme_constant_override("h_separation", 4)
	el_row.add_theme_constant_override("v_separation", 3)
	var add_el_pill := func(txt: String, col: Color):
		var pill := PanelContainer.new()
		var ps := g._panel(Color(col.r * 0.18, col.g * 0.18, col.b * 0.18, 0.92), 6, col * Color(1, 1, 1, 0.55))
		ps.content_margin_left = 5; ps.content_margin_right = 5
		ps.content_margin_top = 1; ps.content_margin_bottom = 1
		pill.add_theme_stylebox_override("panel", ps)
		pill.add_child(g._label(txt, 10, col))
		el_row.add_child(pill)
	var gale_cnt: int = counts["gale"]
	var thunder_cnt: int = counts["thunder"]
	var spirit_cnt: int = counts["spirit"]
	if fire_cnt > 0:
		add_el_pill.call(g.tf("ui.elem_pill_fire", fire_cnt), Color("fdba74"))
	if water_frost > 0:
		add_el_pill.call(g.tf("ui.elem_pill_frost", water_frost), Color("7dd3fc"))
	if gale_cnt > 0:
		add_el_pill.call(g.tf("ui.elem_pill_gale", gale_cnt), Color("99f6e4"))
	if thunder_cnt > 0:
		add_el_pill.call(g.tf("ui.elem_pill_thunder", thunder_cnt), Color("e9d5ff"))
	if stone_cnt > 0:
		add_el_pill.call(g.tf("ui.elem_pill_stone", stone_cnt), Color("fde68a"))
	if poison_cnt > 0:
		add_el_pill.call(g.tf("ui.elem_pill_poison", poison_cnt), Color("86efac"))
	if void_cnt > 0:
		add_el_pill.call(g.tf("ui.elem_pill_void", void_cnt), Color("ddd6fe"))
	if spirit_cnt > 0:
		add_el_pill.call(g.tf("ui.elem_pill_spirit", spirit_cnt), Color("5eead4"))
	if el_row.get_child_count() > 0:
		compass_stack.add_child(el_row)

	parent.add_child(box)
	return box

func show_deck() -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("83e4c1"), "lantern-marsh-v1.jpg", 0.15)
	g._back_action = _exit_deck
	var page := g._create_page(6)

	var active_filter_count := 0
	if g.deck_filter_kind != "all": active_filter_count += 1
	if g.deck_filter_element != "all": active_filter_count += 1
	if not g.deck_search_query.strip_edges().is_empty(): active_filter_count += 1
	var toggle_label: String = g.t("ui.deck_tools_collapse") if g.deck_tools_expanded else g.t("ui.deck_tools_expand")
	if active_filter_count > 0:
		toggle_label += " (%d)" % active_filter_count

	var top_bar := HBoxContainer.new()
	top_bar.name = "DeckTopBar"
	top_bar.add_theme_constant_override("separation", 8)
	top_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var back_btn := g._button("‹", _exit_deck, Color("17363e"), Vector2(44, 44))
	back_btn.name = "DeckBackBtn"
	back_btn.add_theme_font_size_override("font_size", 20)
	back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_bar.add_child(back_btn)

	var tools_toggle_btn := g._button(toggle_label, func():
		g.deck_tools_expanded = not g.deck_tools_expanded
		show_deck()
	, Color("1a343d") if g.deck_tools_expanded else Color("13262e"), Vector2(0, 44))
	tools_toggle_btn.name = "DeckToolsToggleBtn"
	tools_toggle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools_toggle_btn.add_theme_font_size_override("font_size", 11)
	tools_toggle_btn.clip_text = true
	tools_toggle_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_bar.add_child(tools_toggle_btn)
	page.add_child(top_bar)

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)

	var sections := VBoxContainer.new()
	sections.add_theme_constant_override("separation", 14)
	sections.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(sections)

	if g.deck_tools_expanded:
		var drawer := VBoxContainer.new()
		drawer.name = "DeckToolsDrawer"
		drawer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		drawer.add_theme_constant_override("separation", 6)
		sections.add_child(drawer)

		# 1. Deck Loadout Presets (Phase 12 & 17)
		var preset_row := HBoxContainer.new()
		preset_row.name = "DeckPresetRow"
		preset_row.add_theme_constant_override("separation", 6)
		var active_slot: int = int(g.profile.get("active_deck_preset", 1))
		for slot_idx: int in [1, 2, 3]:
			var is_active: bool = (slot_idx == active_slot)
			var preset_name: String = _resolve_preset_name(slot_idx)
			var btn_label: String = preset_name
			var target_slot: int = slot_idx
			var on_slot_select := func():
				if not (g.profile.get("deck_presets") is Dictionary):
					g.profile.deck_presets = {}
				var old_slot_key: String = str(int(g.profile.get("active_deck_preset", 1)))
				var outgoing_raw: Variant = g.profile.get("deck", [])
				var outgoing_deck: Array = _reconcile_deck_against_collection(outgoing_raw if outgoing_raw is Array else [])
				g.profile.deck_presets[old_slot_key] = outgoing_deck.duplicate()
				g.profile.active_deck_preset = target_slot
				var target_key: String = str(target_slot)
				var loaded_raw: Variant = g.profile.deck_presets.get(target_key, outgoing_deck)
				var loaded_deck: Array = loaded_raw if loaded_raw is Array else outgoing_deck
				var clean_target: Array = _reconcile_deck_against_collection(loaded_deck)
				g.profile.deck = clean_target
				g.profile.deck_presets[target_key] = clean_target.duplicate()
				g._deck_entry_snapshot = g.profile.deck.duplicate()
				SpiritSave.write(g.profile)
				g._toast("%s" % btn_label, g.GOLD)
				show_deck()
			var p_btn := g._button(btn_label, on_slot_select, Color("164b46") if is_active else Color("15242a"), Vector2(0, 44))
			p_btn.name = "PresetBtn_%d" % slot_idx
			p_btn.add_theme_font_size_override("font_size", 11)
			if is_active:
				p_btn.add_theme_color_override("font_color", Color("fff5dc"))
			p_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			p_btn.clip_text = true
			p_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			for st_name in ["normal", "hover", "pressed", "disabled"]:
				var sb: StyleBox = p_btn.get_theme_stylebox(st_name)
				if sb is StyleBoxFlat:
					(sb as StyleBoxFlat).content_margin_left = 5
					(sb as StyleBoxFlat).content_margin_right = 5
					if is_active and st_name != "disabled":
						(sb as StyleBoxFlat).border_color = g.GOLD
						(sb as StyleBoxFlat).set_border_width_all(2)
			preset_row.add_child(p_btn)
		var rename_btn := g._button(g.t("ui.account_rename"), func(): _rename_preset_modal(active_slot), Color("152f37"), Vector2(68, 44))
		rename_btn.name = "PresetRenameBtn"
		rename_btn.add_theme_font_size_override("font_size", 11)
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = rename_btn.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				(sb as StyleBoxFlat).content_margin_left = 6
				(sb as StyleBoxFlat).content_margin_right = 6
		rename_btn.tooltip_text = g.t("ui.preset_rename_title")
		preset_row.add_child(rename_btn)
		drawer.add_child(preset_row)

		# 2. Share & Import Action Row (2x2 grid so English labels never truncate)
		var action_row := GridContainer.new()
		action_row.name = "DeckActionRow"
		action_row.columns = 2
		action_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_row.add_theme_constant_override("h_separation", 8)
		action_row.add_theme_constant_override("v_separation", 6)
		var share_btn := g._button(g.t("ui.deck_share_btn"), _export_deck_code, Color("152f37"), Vector2(0, 44))
		share_btn.name = "DeckExportBtn"
		share_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_row.add_child(share_btn)
		var import_btn := g._button(g.t("ui.deck_import_btn"), _show_import_deck_dialog, Color("152f37"), Vector2(0, 44))
		import_btn.name = "DeckImportBtn"
		import_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_row.add_child(import_btn)
		var lens_btn := g._button(g.t("ui.deck_lens_btn"), _show_deck_lens_modal, Color("152f37"), Vector2(0, 44))
		lens_btn.name = "BuildLensBtn"
		lens_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_row.add_child(lens_btn)
		var purge_altar_btn := g._button(g.t("ui.purge_title"), func(): show_deck_purge(show_deck, 50), Color("3d1b20"), Vector2(0, 44))
		purge_altar_btn.name = "DeckPurgeAltarBtn"
		purge_altar_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		action_row.add_child(purge_altar_btn)
		drawer.add_child(action_row)

		# 3. Card Inscription Bar
		var inscribe_bar := HBoxContainer.new()
		inscribe_bar.name = "DeckInscribeBar"
		inscribe_bar.add_theme_constant_override("separation", 8)
		var inscribe_btn := g._button("", func(): _show_card_inscribe_modal(), Color("152f37"), Vector2(0, 44))
		inscribe_btn.name = "DeckInscribeBtn"
		inscribe_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var insc_center := CenterContainer.new()
		insc_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		insc_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var insc_row := HBoxContainer.new()
		insc_row.name = "DeckInscribeRow"
		insc_row.alignment = BoxContainer.ALIGNMENT_CENTER
		insc_row.add_theme_constant_override("separation", 6)
		insc_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var insc_icon := g._inline_icon("res://assets/icons/hud_dust.png", 16.0)
		insc_icon.name = "DeckInscribeIcon"
		insc_row.add_child(insc_icon)
		var insc_lbl := g._label(g.t("ui.card_inscribe_title"), 12, g._ink_for(Color("152f37")), HORIZONTAL_ALIGNMENT_CENTER)
		insc_lbl.name = "DeckInscribeLabel"
		insc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		insc_row.add_child(insc_lbl)
		insc_center.add_child(insc_row)
		inscribe_btn.add_child(insc_center)
		inscribe_bar.add_child(inscribe_btn)
		drawer.add_child(inscribe_bar)

		# 4. Search & Filter Chips (F3)
		var search_row := HBoxContainer.new()
		search_row.add_theme_constant_override("separation", 6)
		var search_edit := LineEdit.new()
		search_edit.name = "DeckSearchInput"
		if g.font_cjk: search_edit.add_theme_font_override("font", g.font_cjk)
		search_edit.max_length = 32
		search_edit.placeholder_text = g.t("ui.deck_search_placeholder")
		search_edit.text = g.deck_search_query
		search_edit.custom_minimum_size = Vector2(0, 44)
		search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		search_edit.text_submitted.connect(func(new_text: String):
			g.deck_search_query = new_text
			show_deck()
		)
		search_row.add_child(search_edit)
		if not g.deck_search_query.is_empty():
			var clear_btn := g._button("✕", func():
				g.deck_search_query = ""
				show_deck()
			, Color("2d2218"), Vector2(44, 44))
			clear_btn.name = "DeckSearchClearBtn"
			search_row.add_child(clear_btn)
		drawer.add_child(search_row)

		# 5. Kind Filter Chips
		var kind_chips := HBoxContainer.new()
		kind_chips.name = "DeckKindChips"
		kind_chips.add_theme_constant_override("separation", 4)
		for item in [["all", g.t("ui.deck_filter_all")], ["Attack", g.t("ui.deck_filter_attack")], ["Skill", g.t("ui.deck_filter_skill")], ["Power", g.t("ui.deck_filter_power")], ["Tactic", g.t("ui.deck_filter_tactic")]]:
			var k_id: String = item[0]
			var k_name: String = item[1]
			var active: bool = g.deck_filter_kind == k_id
			var chip := g._button(k_name, func(): g.deck_filter_kind = k_id; show_deck(), Color("164b46") if active else Color("13242a"), Vector2(0, 44))
			chip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			chip.add_theme_font_size_override("font_size", 11)
			if active:
				chip.add_theme_color_override("font_color", Color("fff5dc"))
			for st_name in ["normal", "hover", "pressed", "disabled"]:
				var sb: StyleBox = chip.get_theme_stylebox(st_name)
				if sb is StyleBoxFlat:
					(sb as StyleBoxFlat).content_margin_left = 4
					(sb as StyleBoxFlat).content_margin_right = 4
					if active and st_name != "disabled":
						(sb as StyleBoxFlat).border_color = g.GOLD
						(sb as StyleBoxFlat).set_border_width_all(2)
			kind_chips.add_child(chip)
		drawer.add_child(kind_chips)

		# 6. Element Filter Chips (compact single-row horizontal scroll with non-overlapping zero-shift gutters)
		var elem_wrap := HBoxContainer.new()
		elem_wrap.name = "DeckElementScrollWrap"
		elem_wrap.add_theme_constant_override("separation", 2)
		elem_wrap.custom_minimum_size = Vector2(0, 48)
		elem_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var _make_scroll_gutter := func(gutter_name: String, hint_name: String, glyph: String) -> Dictionary:
			var gutter := Control.new()
			gutter.name = gutter_name
			gutter.custom_minimum_size = Vector2(20, 48)
			gutter.size = Vector2(20, 48)
			gutter.visible = true
			gutter.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var pill := Panel.new()
			pill.name = hint_name
			pill.custom_minimum_size = Vector2(18, 24)
			pill.size = pill.custom_minimum_size
			pill.position = Vector2(1.0, 12.0)
			pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pill.add_theme_stylebox_override("panel", g._panel(Color("0b191f", 0.92), 8, Color("dab56e", 0.78)))
			var lbl := g._label(glyph, 11, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
			lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pill.add_child(lbl)
			gutter.add_child(pill)
			return {"gutter": gutter, "hint": pill}

		var left_pack: Dictionary = _make_scroll_gutter.call("DeckElementScrollLeftGutter", "DeckElementScrollHintLeft", "‹")
		var left_gutter: Control = left_pack["gutter"]
		var hint_left: Control = left_pack["hint"]
		hint_left.visible = false
		elem_wrap.add_child(left_gutter)

		var elem_scroll := TouchScrollContainer.new()
		elem_scroll.name = "DeckElementScroll"
		elem_scroll.allow_horizontal = true
		elem_scroll.allow_vertical = false
		elem_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		elem_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		elem_scroll.custom_minimum_size = Vector2(0, 48)
		elem_scroll.clip_contents = true
		var elem_chips := GridContainer.new()
		elem_chips.name = "DeckElementChips"
		elem_chips.columns = 9
		elem_chips.add_theme_constant_override("h_separation", 4)
		elem_chips.add_theme_constant_override("v_separation", 4)
		for item in [
			["all", g.t("ui.deck_filter_elem_all")],
			["spirit", g.t("ui.deck_filter_elem_spirit")],
			["fire", g.t("ui.deck_filter_elem_fire")],
			["water", g.t("ui.deck_filter_elem_water")],
			["gale", g.t("ui.deck_filter_elem_gale")],
			["stone", g.t("ui.deck_filter_elem_stone")],
			["poison", g.t("ui.deck_filter_elem_poison")],
			["thunder", g.t("ui.deck_filter_elem_thunder")],
			["void", g.t("ui.deck_filter_elem_void")],
		]:
			var e_id: String = item[0]
			var e_name: String = item[1]
			var active: bool = g.deck_filter_element == e_id
			var chip := g._button(e_name, func(): g.deck_filter_element = e_id; show_deck(), g.BTN_ACTIVE_JADE if active else Color("112226"), Vector2(56, 44))
			chip.name = "DeckElemChip_%s" % e_id
			chip.add_theme_font_size_override("font_size", 11)
			if active:
				chip.add_theme_color_override("font_color", Color("fff5dc"))
			chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
			for st_name in ["normal", "hover", "pressed", "disabled"]:
				var sb: StyleBox = chip.get_theme_stylebox(st_name)
				if sb is StyleBoxFlat:
					(sb as StyleBoxFlat).content_margin_left = 8
					(sb as StyleBoxFlat).content_margin_right = 8
					if active and st_name != "disabled":
						(sb as StyleBoxFlat).border_color = g.GOLD
						(sb as StyleBoxFlat).set_border_width_all(2)
			elem_chips.add_child(chip)
		elem_scroll.add_child(elem_chips)
		elem_wrap.add_child(elem_scroll)

		var right_pack: Dictionary = _make_scroll_gutter.call("DeckElementScrollRightGutter", "DeckElementScrollHintRight", "›")
		var right_gutter: Control = right_pack["gutter"]
		var hint_right: Control = right_pack["hint"]
		hint_right.visible = true
		elem_wrap.add_child(right_gutter)

		var h_bar := elem_scroll.get_h_scroll_bar()
		var _update_elem_hints := func(_val: float = 0.0) -> void:
			if not is_instance_valid(elem_scroll) or not is_instance_valid(hint_left) or not is_instance_valid(hint_right):
				return
			var sx: float = float(elem_scroll.scroll_horizontal)
			hint_left.visible = sx > 4.0
			var hb := elem_scroll.get_h_scroll_bar()
			if hb != null and hb.max_value > hb.page + 4.0:
				hint_right.visible = sx < (hb.max_value - hb.page - 4.0)
			else:
				hint_right.visible = sx <= 4.0
		if h_bar != null:
			h_bar.value_changed.connect(_update_elem_hints)
		elem_scroll.resized.connect(func(): _update_elem_hints.call(0.0))

		drawer.add_child(elem_wrap)

		# 7. Synergy Compass & Deck Analytics
		_render_archetype_synergy_compass(drawer)
		drawer.add_child(_build_deck_analytics_box())

	# Grouped by rarity, richest first — a roster of thirty-some cards read as one undivided
	# grid before; a section header with its own star row tells you what you're looking at.
	var shown := 0
	var all_deck_cards: Array = g.content.all_cards_including_custom()
	for rarity in ["Rare", "Uncommon", "Common", "Starter"]:
		var group: Array = []
		for card in all_deck_cards:
			var card_rarity: String = str(card.get("rarity", ""))
			if card_rarity == "Curse": continue
			var display_rarity: String = card_rarity if card_rarity in ["Rare", "Uncommon", "Common", "Starter"] else "Rare"
			if display_rarity != rarity: continue
			if int(g.profile.collection.get(card.id, 0)) == 0: continue
			if g.deck_filter_kind != "all" and str(card.get("kind", "")) != g.deck_filter_kind: continue
			if g.deck_filter_element != "all" and str(card.get("element", "")) != g.deck_filter_element: continue
			if not g.deck_search_query.strip_edges().is_empty():
				var q: String = g.deck_search_query.to_lower().strip_edges()
				var c_name: String = g._card_name(card).to_lower()
				var c_desc: String = g._card_description(card).to_lower()
				if not (q in c_name or q in c_desc or q in str(card.id).to_lower()): continue
			group.append(card)
		if group.is_empty(): continue

		var header := HBoxContainer.new()
		header.add_theme_constant_override("separation", 6)
		header.add_child(_rarity_star_row(rarity))
		header.add_child(g._label(g.t("rarity.%s" % rarity), 12, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
		sections.add_child(header)

		var grid := GridContainer.new()
		grid.columns = 2
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 10)
		sections.add_child(grid)
		for card in group:
			grid.add_child(_deck_card_tile(card, int(g.profile.collection.get(card.id, 0))))
			shown += 1
	if shown == 0:
		sections.add_child(g._label(g.t("ui.deck_need_cards"), 12, g.MUTED))

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	page.add_child(footer)
	var auto_btn := g._button(g.t("ui.deck_auto_build"), _auto_build_deck, Color("2f4c68"))
	auto_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auto_btn.custom_minimum_size = Vector2(0, 48)
	footer.add_child(auto_btn)
	var ready: bool = g.profile.deck.size() == 25
	var confirm := g._button("%s %d/25" % [g.t("ui.deck_confirm"), g.profile.deck.size()], _confirm_deck, g.BTN_PRIMARY_LACQUER if ready else Color("34464b"))
	confirm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm.custom_minimum_size = Vector2(0, 48)
	footer.add_child(confirm)

func _show_deck_lens_modal() -> void:
	if g.overlay == null: return
	var modal := g._modal_dialog("DeckLensModal", func():
		var ex: Node = g.overlay.get_node_or_null("DeckLensModal")
		if ex: ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	var pstyle := g._panel(Color("0f1520"), 14, Color("c084fc"))
	pstyle.content_margin_left = 16
	pstyle.content_margin_right = 16
	pstyle.content_margin_top = 14
	pstyle.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	var head := HBoxContainer.new()
	var lens_title := g._label(g.t("ui.deck_lens_title"), 14, Color("e9d5ff"))
	lens_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(lens_title)
	var close_btn := g._button("✕", func(): modal.queue_free(), Color("2a1d3b"), Vector2(44, 44))
	close_btn.name = "DeckLensCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	list.add_child(head)

	var total_cards: int = g.profile.deck.size()
	var costs := {0: 0, 1: 0, 2: 0, 3: 0}
	var archetypes := {"burn": 0, "shield": 0, "draw": 0, "poison": 0, "strike": 0}
	var total_cost: int = 0

	for c_id in g.profile.deck:
		var c: Dictionary = g.content.card(str(c_id))
		if c.is_empty(): continue
		var cost: int = int(c.get("cost", 1))
		total_cost += cost
		if cost <= 0: costs[0] += 1
		elif cost == 1: costs[1] += 1
		elif cost == 2: costs[2] += 1
		else: costs[3] += 1

		var desc: String = str(c.get("desc", "")) + " " + str(c.get("desc_en", "")) + " " + str(c.get("name", ""))
		if "灼烧" in desc or "Burn" in desc or "fire" in str(c_id) or "cinder" in str(c_id) or "flame" in str(c_id):
			archetypes["burn"] += 1
		if "护盾" in desc or "Shield" in desc or "shield" in str(c_id) or "bastion" in str(c_id) or "defend" in str(c_id):
			archetypes["shield"] += 1
		if "抽" in desc or "Draw" in desc or "energy" in desc or "能量" in desc or "draw" in str(c_id):
			archetypes["draw"] += 1
		if "中毒" in desc or "Poison" in desc or "decay" in desc or "catalyst" in str(c_id) or "venom" in str(c_id):
			archetypes["poison"] += 1
		if str(c.get("kind", "")) == "Attack":
			archetypes["strike"] += 1

	var avg_cost: float = float(total_cost) / float(maxi(1, total_cards))

	var curve_box := VBoxContainer.new()
	var curve_hdr := HBoxContainer.new()
	curve_hdr.add_theme_constant_override("separation", 4)
	curve_hdr.add_child(g._inline_icon("res://assets/icons/hud_stamina.png", 12.0))
	curve_hdr.add_child(g._label(g.tf("ui.deck_lens_energy_curve_fmt", avg_cost), 11, g.GOLD))
	curve_box.add_child(curve_hdr)
	var curve_row := HBoxContainer.new()
	curve_row.add_theme_constant_override("separation", 8)
	for cost_val in [0, 1, 2, 3]:
		var cost_label: String = g.tf("ui.deck_lens_cost_fmt", cost_val) if cost_val < 3 else g.t("ui.deck_lens_cost_3plus")
		var cnt: int = int(costs.get(cost_val, 0))
		var col_box := VBoxContainer.new()
		col_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col_box.add_child(g._label(str(cnt), 12, Color("38bdf8"), HORIZONTAL_ALIGNMENT_CENTER))
		col_box.add_child(g._label(cost_label, 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		curve_row.add_child(col_box)
	curve_box.add_child(curve_row)
	list.add_child(curve_box)

	var arch_box := VBoxContainer.new()
	arch_box.add_child(g._label(g.t("ui.deck_lens_archetypes"), 11, Color("e879f9")))
	var arch_row := HBoxContainer.new()
	arch_row.add_theme_constant_override("separation", 6)
	var tags := [
		[g.t("ui.deck_lens_tag_burn"), archetypes["burn"], Color("f97316")],
		[g.t("ui.deck_lens_tag_shield"), archetypes["shield"], Color("67e8f9")],
		[g.t("ui.deck_lens_tag_draw"), archetypes["draw"], Color("60a5fa")],
		[g.t("ui.deck_lens_tag_poison"), archetypes["poison"], Color("4ade80")]
	]
	for t_info in tags:
		var tag_panel := PanelContainer.new()
		var t_style := g._panel(Color("161b2e"), 6, t_info[2])
		t_style.content_margin_left = 6; t_style.content_margin_right = 6
		t_style.content_margin_top = 4; t_style.content_margin_bottom = 4
		tag_panel.add_theme_stylebox_override("panel", t_style)
		tag_panel.add_child(g._label("%s %d" % [t_info[0], t_info[1]], 10, t_info[2]))
		arch_row.add_child(tag_panel)
	arch_box.add_child(arch_row)
	list.add_child(arch_box)

	var advice := g.t("ui.deck_advice_balanced")
	if avg_cost > 2.0:
		advice = g.t("ui.deck_advice_high_cost")
	elif total_cards < 10:
		advice = g.t("ui.deck_advice_lean")
	elif total_cards > 25:
		advice = g.t("ui.deck_advice_thick")
	var advice_row := HBoxContainer.new()
	advice_row.name = "DeckCoachAdviceRow"
	advice_row.add_theme_constant_override("separation", 5)
	advice_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	advice_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	advice_row.add_child(g._vector_icon("star", 13.0, Color("fef08a"), "DeckCoachStarIcon"))
	var advice_lbl := g._label(advice, 10, Color("fef08a"), HORIZONTAL_ALIGNMENT_LEFT, true)
	advice_lbl.name = "DeckCoachAdviceLabel"
	advice_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	advice_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	advice_row.add_child(advice_lbl)
	list.add_child(advice_row)

func _export_deck_code() -> void:
	var deck_cards: Array = g.profile.deck.duplicate()
	var json_str := JSON.stringify(deck_cards)
	var b64 := Marshalls.utf8_to_base64(json_str)
	var deck_code := "SPB1:%s" % b64
	g._clipboard_set(deck_code)
	g._toast(g.t("ui.deck_copied_toast"), g.GOLD)

func _show_import_deck_dialog() -> void:
	var modal := g._modal_dialog("DeckImportModal", func():
		var ex: Node = g.overlay.get_node_or_null("DeckImportModal")
		if ex: ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(330, 0)
	var pstyle := g._panel(Color("0c1a1f"), 14, g.GOLD)
	pstyle.content_margin_left = 16
	pstyle.content_margin_right = 16
	pstyle.content_margin_top = 14
	pstyle.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	var head := HBoxContainer.new()
	var title_lbl := g._label(g.t("ui.deck_import_title"), 14, g.GOLD)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_lbl)
	var close_btn := g._button("✕", func(): modal.queue_free(), Color("1c333a"), Vector2(44, 44))
	close_btn.name = "DeckImportCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	list.add_child(head)

	list.add_child(g._label(g.t("ui.deck_code_import_desc"), 10, g.MUTED))

	var code_input := LineEdit.new()
	code_input.name = "DeckCodeInput"
	if g.font_cjk: code_input.add_theme_font_override("font", g.font_cjk)
	code_input.max_length = 1024
	code_input.placeholder_text = g.t("ui.deck_import_placeholder")
	code_input.custom_minimum_size = Vector2(0, 44)
	var clip_text := g._clipboard_get().strip_edges()
	if clip_text.begins_with("SPRT:") or clip_text.begins_with("SPB1:"):
		code_input.text = clip_text
	list.add_child(code_input)

	var confirm_btn := g._button(g.t("ui.deck_import_btn"), func():
		var raw_code := code_input.text.strip_edges()
		var b64_part := ""
		if raw_code.begins_with("SPRT:"):
			b64_part = raw_code.substr(5).strip_edges()
		elif raw_code.begins_with("SPB1:"):
			b64_part = raw_code.substr(5).strip_edges()
		else:
			g._toast(g.t("ui.deck_invalid_toast"), g.EMBER)
			return
		var json_str := Marshalls.base64_to_utf8(b64_part)
		var test_json := JSON.new()
		if test_json.parse(json_str) != OK:
			g._toast(g.t("ui.deck_invalid_toast"), g.EMBER)
			return
		var imported_cards: Array = []
		if test_json.data is Array:
			imported_cards = test_json.data
		elif test_json.data is Dictionary and test_json.data.has("deck") and test_json.data.deck is Array:
			imported_cards = test_json.data.deck
		else:
			g._toast(g.t("ui.deck_invalid_toast"), g.EMBER)
			return
		if imported_cards.size() != 25:
			g._toast(g.t("ui.deck_invalid_toast"), g.EMBER)
			return
		var counts: Dictionary = {}
		var clean_deck: Array = []
		for cid in imported_cards:
			var card_id := str(cid)
			var card_def: Dictionary = g.content.card(card_id)
			if card_def.is_empty():
				g._toast(g.t("ui.deck_invalid_toast"), g.EMBER)
				return
			if str(card_def.get("rarity", "")) == "Curse":
				g._toast(g.t("ui.deck_import_curse_blocked"), g.EMBER)
				return
			counts[card_id] = int(counts.get(card_id, 0)) + 1
			if int(counts[card_id]) > int(g.profile.collection.get(card_id, 0)):
				g._toast(g.t("ui.deck_import_unowned_toast"), g.EMBER)
				return
			clean_deck.append(card_id)
		g.profile.deck = clean_deck
		_sync_active_deck_preset()
		g._deck_entry_snapshot = g.profile.deck.duplicate()
		SpiritSave.write(g.profile)
		modal.queue_free()
		g._toast(g.t("ui.deck_imported_toast"), g.GOLD)
		show_deck()
	, g.EMBER, Vector2(0, 44))
	confirm_btn.name = "DeckImportConfirmBtn"
	code_input.text_submitted.connect(func(_t: String) -> void: confirm_btn.pressed.emit())
	list.add_child(confirm_btn)

func _deck_card_tile(card: Dictionary, owned: int) -> Control:
	var in_deck: int = g.profile.deck.count(card.id)
	var accent := g._card_color(card)
	var rune_id: String = g.profile.card_runes.get(card.id, "")
	var up_lvl: int = int(g.profile.upgrades.get(card.id, 0))

	var border_color: Color = accent if in_deck > 0 else Color("24373d")
	if up_lvl > 0:
		border_color = border_color.lerp(g.GOLD, 0.55)
	var is_foil: bool = g.profile.get("foil_cards", []).has(card.id)
	if is_foil:
		border_color = Color("ffd700")
	var tile := Panel.new()
	tile.custom_minimum_size = Vector2(176, 304)
	tile.size = tile.custom_minimum_size
	tile.add_theme_stylebox_override("panel", g._panel(Color("11242a"), 12, border_color))
	tile.clip_contents = true

	# 1. Full-bleed card illustration covering the entire tile
	var art := TextureRect.new()
	art.texture = g._get_card_texture(card.id)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	g._apply_card_foil(art, str(card.get("rarity", "Common")), up_lvl > 0 or is_foil)
	tile.add_child(art)

	# 2. Ornate frame around the entire card perimeter
	_add_ornate_frame(tile, tile.custom_minimum_size, border_color, str(card.get("rarity", "Common")))

	# 3. Top elements (Cost badge, Rune icon, Rarity stars)
	var badge := _cost_badge(int(card.cost), accent)
	badge.position = Vector2(8, 8)
	tile.add_child(badge)

	if not rune_id.is_empty():
		var rune_info := g.content.rune(rune_id)
		var rune_path := "res://assets/icons/rune_%s.png" % rune_id
		if ResourceLoader.exists(rune_path):
			var r_tr := TextureRect.new()
			r_tr.texture = load(rune_path)
			r_tr.position = Vector2(38, 8)
			r_tr.custom_minimum_size = Vector2(22, 22)
			r_tr.size = r_tr.custom_minimum_size
			r_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			r_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			r_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tile.add_child(r_tr)
		else:
			var rune_lbl := g._label(rune_info.icon, 15, Color(rune_info.color), HORIZONTAL_ALIGNMENT_CENTER)
			rune_lbl.position = Vector2(40, 8)
			rune_lbl.size = Vector2(20, 20)
			tile.add_child(rune_lbl)

	var rarity_row := _rarity_star_row(str(card.rarity), g.GOLD, BoxContainer.ALIGNMENT_END)
	rarity_row.position = Vector2(88, 10)
	rarity_row.size = Vector2(76, 16)
	tile.add_child(rarity_row)

	# 4. Carved-out space in the lower portion for card info (leaves 152px of clear portrait showcase above)
	var art_vignette := TextureRect.new()
	art_vignette.name = "ArtBottomVignette"
	art_vignette.position = Vector2(0, 124)
	art_vignette.size = Vector2(tile.custom_minimum_size.x, tile.custom_minimum_size.y - 124)
	art_vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art_vignette.stretch_mode = TextureRect.STRETCH_SCALE
	var vig_grad := Gradient.new()
	vig_grad.offsets = PackedFloat32Array([0.0, 0.38, 1.0])
	vig_grad.colors = PackedColorArray([
		Color(0.02, 0.05, 0.07, 0.0),
		Color(0.02, 0.05, 0.07, 0.58),
		Color(0.02, 0.05, 0.07, 0.86),
	])
	var vig_tex := GradientTexture2D.new()
	vig_tex.gradient = vig_grad
	vig_tex.fill = GradientTexture2D.FILL_LINEAR
	vig_tex.fill_from = Vector2(0.5, 0.0)
	vig_tex.fill_to = Vector2(0.5, 1.0)
	vig_tex.width = 4
	vig_tex.height = 180
	art_vignette.texture = vig_tex
	art_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(art_vignette)

	var info_box := PanelContainer.new()
	info_box.name = "CardInfoBox"
	info_box.position = Vector2(6, 152)
	info_box.custom_minimum_size = Vector2(164, 146)
	info_box.size = info_box.custom_minimum_size
	var box_style := StyleBoxFlat.new()
	box_style.bg_color = Color(0.04, 0.08, 0.11, 0.78)
	box_style.corner_radius_top_left = 8
	box_style.corner_radius_top_right = 8
	box_style.corner_radius_bottom_left = 8
	box_style.corner_radius_bottom_right = 8
	box_style.border_width_top = 2
	box_style.border_color = border_color
	# Slender border overlay margin
	box_style.content_margin_left = 6; box_style.content_margin_right = 6
	box_style.content_margin_top = 2; box_style.content_margin_bottom = 2
	info_box.add_theme_stylebox_override("panel", box_style)
	info_box.mouse_filter = Control.MOUSE_FILTER_PASS
	tile.add_child(info_box)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 1)
	stack.mouse_filter = Control.MOUSE_FILTER_PASS
	info_box.add_child(stack)

	var name_lbl := g._label(g.content.text(card.nameKey, g.lang) + (" +%d" % up_lvl if up_lvl > 0 else ""), 12, Color("fff8eb"), HORIZONTAL_ALIGNMENT_CENTER)
	name_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
	name_lbl.add_theme_constant_override("outline_size", 2)
	stack.add_child(name_lbl)

	var kind_lbl := g._label(g._kind_element_line(card), 10, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER, true)
	kind_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	kind_lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	kind_lbl.add_theme_constant_override("outline_size", 2)
	stack.add_child(kind_lbl)

	var desc := g._label(g._card_description(card), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
	desc.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	desc.add_theme_constant_override("outline_size", 2)
	desc.max_lines_visible = 3
	desc.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	desc.custom_minimum_size.y = 24
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(desc)

	var counts := g._label("%s %d · %s %d" % [g.t("ui.deck_in_deck"), in_deck, g.t("ui.deck_owned_short"), owned], 10, g.JADE if in_deck > 0 else g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true)
	counts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stack.add_child(counts)

	var controls := HBoxContainer.new()
	controls.add_theme_constant_override("separation", 4)
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_child(controls)
	var disabled_step_style := g._panel(Color("1a262c"), 10, Color("354c56"))
	var minus := g._button("−", func(): _deck_change(card.id, -1), Color("593b32"), Vector2(44, 44))
	minus.name = "DeckMinusBtn_%s" % card.id
	minus.add_theme_stylebox_override("disabled", disabled_step_style)
	minus.add_theme_color_override("font_disabled_color", Color("9ab5be"))
	minus.disabled = in_deck <= 0
	controls.add_child(minus)
	var plus := g._button("+", func(): _deck_change(card.id, 1), Color("245247"), Vector2(44, 44))
	plus.name = "DeckPlusBtn_%s" % card.id
	plus.add_theme_stylebox_override("disabled", disabled_step_style)
	plus.add_theme_color_override("font_disabled_color", Color("9ab5be"))
	plus.disabled = in_deck >= owned or g.profile.deck.size() >= 25
	controls.add_child(plus)

	var inspect_btn := g._button("", func(): _show_card_detail_modal(card), Color("172a30"), Vector2(44, 44))
	inspect_btn.name = "InspectBtn_%s" % card.id
	var inspect_center := CenterContainer.new()
	inspect_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inspect_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inspect_center.add_child(g._vector_icon("search", 18.0, Color("c4e6ec"), "InspectIcon"))
	inspect_btn.add_child(inspect_center)
	controls.add_child(inspect_btn)

	g._bind_scroll_safe_tap(tile, func(): _show_card_detail_modal(card))

	return tile

func _close_card_detail_modal() -> void:
	if g.overlay == null: return
	var existing: Node = g.overlay.get_node_or_null("CardDetailModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

func _show_card_detail_modal(card: Dictionary) -> void:
	if g.overlay == null: return
	_close_card_detail_modal()
	var modal := g._modal_dialog("CardDetailModal", func():
		_close_card_detail_modal()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(330, 540)
	var accent := g._card_color(card)
	panel.add_theme_stylebox_override("panel", g._panel(Color("0f1f26"), 16, accent))
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	pad.add_child(vbox)

	var card_name: String = g.content.text(card.nameKey, g.lang)
	var head := HBoxContainer.new()
	var title_lbl := g._label(card_name, 17, g.GOLD)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_lbl)

	var close_btn := g._button("✕", func(): _close_card_detail_modal(), Color("1c333a"), Vector2(44, 44))
	close_btn.name = "CardDetailCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	vbox.add_child(head)

	var scroll := TouchScrollContainer.new()
	scroll.name = "CardDetailScroll"
	scroll.allow_vertical = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var body_vbox := VBoxContainer.new()
	body_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(body_vbox)

	var art_box := CenterContainer.new()
	var art_frame := Panel.new()
	art_frame.custom_minimum_size = Vector2(170, 200)
	art_frame.clip_contents = true
	var is_foil: bool = g.profile.get("foil_cards", []).has(card.id)
	var up_lvl: int = int(g.profile.upgrades.get(card.id, 0))
	art_frame.add_theme_stylebox_override("panel", g._panel(Color("11242a"), 12, Color("ffd700") if is_foil else accent))

	var art := TextureRect.new()
	art.texture = g._get_card_texture(card.id)
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	g._apply_card_foil(art, str(card.get("rarity", "Common")), up_lvl > 0 or is_foil)
	art_frame.add_child(art)

	var border_tr := TextureRect.new()
	border_tr.texture = g._get_card_frame_texture(str(card.get("rarity", "Common")))
	border_tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	border_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	border_tr.stretch_mode = TextureRect.STRETCH_SCALE
	border_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_frame.add_child(border_tr)

	var cost_badge := g._create_card_cost_badge(int(card.cost), accent, true, 28.0)
	cost_badge.position = Vector2(4, 4)
	art_frame.add_child(cost_badge)
	art_box.add_child(art_frame)
	body_vbox.add_child(art_box)

	var info_row := HBoxContainer.new()
	info_row.add_theme_constant_override("separation", 6)
	var kind_elem_str := g._kind_element_line(card)
	info_row.add_child(g._label(kind_elem_str, 12, g.GOLD))
	var cost_lbl := g._label(g.tf("ui.card_detail_cost_fmt", int(card.cost)), 12, g.EMBER)
	cost_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cost_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	info_row.add_child(cost_lbl)
	body_vbox.add_child(info_row)

	var desc_lbl := g._label(g._card_description(card), 11, Color("cbd5e1"), HORIZONTAL_ALIGNMENT_LEFT, true)
	body_vbox.add_child(desc_lbl)

	var branch_box := PanelContainer.new()
	branch_box.add_theme_stylebox_override("panel", g._panel(Color("162c35"), 8, Color("20404a")))
	var b_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: b_pad.add_theme_constant_override("margin_%s" % s, 6)
	branch_box.add_child(b_pad)
	var b_vbox := VBoxContainer.new()
	b_vbox.add_theme_constant_override("separation", 3)
	b_pad.add_child(b_vbox)

	var cur_branch: String = str(g.profile.get("card_branches", {}).get(card.id, "base"))
	var branch_label_val: String = g.t("ui.card_detail_branch_flow") if cur_branch == "flow" else (g.t("ui.card_detail_branch_surge") if cur_branch == "surge" else g.t("ui.card_detail_branch_base"))
	var branch_title: String = g.tf("ui.card_detail_branch_fmt", branch_label_val)
	b_vbox.add_child(g._label(branch_title, 10, g.JADE if cur_branch == "flow" else (g.EMBER if cur_branch == "surge" else g.MUTED), HORIZONTAL_ALIGNMENT_LEFT, true))

	var rune_id: String = str(g.profile.get("card_runes", {}).get(card.id, ""))
	var r_info: Dictionary = g.content.rune(rune_id) if not rune_id.is_empty() else {}
	var rune_text: String
	if not r_info.is_empty():
		rune_text = g.tf("ui.card_detail_rune_inscribed_fmt", [g.content.rune_name(r_info, g.lang), g.content.rune_detail(r_info, g.lang)])
	else:
		rune_text = g.t("ui.card_detail_rune_empty")
	b_vbox.add_child(g._label(rune_text, 10, Color("fef08a") if not r_info.is_empty() else g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var inscr_id: String = str(g.profile.get("card_inscriptions", {}).get(card.id, ""))
	if not inscr_id.is_empty() and SpiritContent.CARD_INSCRIPTIONS.has(inscr_id):
		var inscr_info: Dictionary = SpiritContent.CARD_INSCRIPTIONS[inscr_id]
		var i_name: String = str(inscr_info.get("name_en" if g.lang == "en" else "name_zh", inscr_id))
		var i_desc: String = str(inscr_info.get("desc_en" if g.lang == "en" else "desc_zh", ""))
		var inscr_lbl := g._label(g.tf("ui.card_detail_inscription_fmt", [i_name, i_desc]), 10, Color("c4b5fd"), HORIZONTAL_ALIGNMENT_LEFT, true)
		inscr_lbl.name = "CardDetailInscriptionLabel"
		b_vbox.add_child(inscr_lbl)

	var affix_id: String = str(g.profile.get("card_affixes", {}).get(card.id, ""))
	if not affix_id.is_empty() and SpiritContent.CARD_AFFIXES.has(affix_id):
		var affix_info: Dictionary = SpiritContent.CARD_AFFIXES[affix_id]
		var a_name: String = str(affix_info.get("prefix_en" if g.lang == "en" else "prefix_zh", affix_id)).strip_edges()
		if a_name.ends_with("·"):
			a_name = a_name.substr(0, a_name.length() - 1)
		var a_desc: String = str(affix_info.get("desc_en" if g.lang == "en" else "desc_zh", ""))
		var affix_lbl := g._label(g.tf("ui.card_detail_affix_fmt", [a_name, a_desc]), 10, Color("7dd3fc"), HORIZONTAL_ALIGNMENT_LEFT, true)
		affix_lbl.name = "CardDetailAffixLabel"
		b_vbox.add_child(affix_lbl)
	body_vbox.add_child(branch_box)

	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 8)
	var in_deck: int = g.profile.deck.count(card.id)
	var owned: int = int(g.profile.collection.get(card.id, 0))
	var count_lbl := g._label(g.tf("ui.card_detail_deck_owned_fmt", [in_deck, owned]), 11, g.TEXT)
	count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	act_row.add_child(count_lbl)

	var minus_btn := g._button(g.t("ui.card_detail_remove_btn"), func():
		_deck_change(card.id, -1)
		_close_card_detail_modal()
		_show_card_detail_modal(card)
	, Color("593b32"), Vector2(68, 44))
	minus_btn.name = "DetailMinusBtn"
	minus_btn.disabled = in_deck <= 0
	act_row.add_child(minus_btn)

	var plus_btn := g._button(g.t("ui.card_detail_add_btn"), func():
		_deck_change(card.id, 1)
		_close_card_detail_modal()
		_show_card_detail_modal(card)
	, Color("245247"), Vector2(68, 44))
	plus_btn.name = "DetailPlusBtn"
	plus_btn.disabled = in_deck >= owned or g.profile.deck.size() >= 25
	act_row.add_child(plus_btn)
	body_vbox.add_child(act_row)

	var is_curse_card: bool = str(card.get("kind", "")).to_lower() == "curse" or str(card.get("rarity", "")).to_lower() == "curse"
	if owned > 0 and not is_curse_card:
		var has_affix: bool = not affix_id.is_empty() and SpiritContent.CARD_AFFIXES.has(affix_id)
		var temper_btn := g._button(g.t("ui.temper_affix_reroll_btn") if has_affix else g.t("ui.temper_affix_btn"), func():
			_request_temper_affix(card, func():
				_close_card_detail_modal()
				_show_card_detail_modal(card)
			)
		, Color("163d4f") if has_affix else Color("173442"), Vector2(0, 44))
		temper_btn.name = "TemperAffixBtn_%s" % card.id
		temper_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		temper_btn.add_theme_color_override("font_color", Color("7dd3fc"))
		body_vbox.add_child(temper_btn)

	var foil_btn := g._button("✦ " + g.t("ui.foil_inscribed_tag") if is_foil else "✦ " + g.t("ui.foil_btn_short"), func():
		_request_foil_reforge(card, func():
			_close_card_detail_modal()
			_show_card_detail_modal(card)
		)
	, Color("3d2c0b") if is_foil else Color("1e2a30"), Vector2(0, 44))
	foil_btn.name = "FoilBtn_%s" % card.id
	foil_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if is_foil:
		foil_btn.add_theme_color_override("font_color", Color("ffd700"))
	body_vbox.add_child(foil_btn)

func _request_temper_affix(card: Dictionary, on_confirmed: Callable = Callable()) -> void:
	var dust_cost := 30
	var cur_dust: int = int(g.profile.get("spirit_dust", 0))
	if cur_dust < dust_cost:
		g._toast(g.tf("ui.temper_affix_need_dust_fmt", dust_cost), Color("ff8a8a"))
		return
	if g.overlay == null:
		return
	var close_confirm := func():
		if g.overlay == null: return
		var ex: Node = g.overlay.get_node_or_null("TemperAffixConfirmModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	close_confirm.call()
	var confirm_modal := g._modal_dialog("TemperAffixConfirmModal", close_confirm)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	confirm_modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(316, 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("112028"), 14, Color("38bdf8")))
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	col.add_child(g._label(g.t("ui.temper_affix_confirm_title"), 16, Color("7dd3fc"), HORIZONTAL_ALIGNMENT_CENTER))
	var card_name: String = g.content.text(card.nameKey, g.lang)
	col.add_child(g._label(g.tf("ui.temper_affix_confirm_desc_fmt", [dust_cost, card_name]), 11, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER, true))

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	var cancel_btn := g._button(g.t("ui.cancel"), close_confirm, Color("1c333a"), Vector2(0, 44))
	cancel_btn.name = "TemperAffixCancelBtn"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(cancel_btn)

	var ok_btn := g._button(g.t("ui.temper_affix_confirm_btn"), func():
		close_confirm.call()
		_apply_temper_affix(card, dust_cost)
		if on_confirmed.is_valid():
			on_confirmed.call()
	, Color("164e63"), Vector2(0, 44), "")
	ok_btn.name = "TemperAffixConfirmBtn"
	ok_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(ok_btn)
	col.add_child(btn_row)

func _apply_temper_affix(card: Dictionary, dust_cost: int = 30) -> void:
	var cur_dust: int = int(g.profile.get("spirit_dust", 0))
	if cur_dust < dust_cost:
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.tf("ui.temper_affix_need_dust_fmt", dust_cost), Color("ff8a8a"))
		return
	if not (g.profile.get("card_affixes") is Dictionary):
		g.profile["card_affixes"] = {}
	var cid: String = str(card.get("id", ""))
	var cur_affix: String = str(g.profile.card_affixes.get(cid, ""))
	var candidates: Array[String] = []
	for k in SpiritContent.CARD_AFFIXES.keys():
		var ks: String = str(k)
		if ks != cur_affix:
			candidates.append(ks)
	if candidates.is_empty():
		for k in SpiritContent.CARD_AFFIXES.keys():
			candidates.append(str(k))
	if candidates.is_empty():
		g.play_sfx("error", 0.04, -4.0)
		return
	var picked: String = candidates[randi() % candidates.size()]
	g.profile.spirit_dust = cur_dust - dust_cost
	g.profile.card_affixes[cid] = picked
	SpiritSave.write(g.profile)
	g.play_sfx("card_upgrade", 0.04, -1.5)
	var info: Dictionary = SpiritContent.CARD_AFFIXES[picked]
	var a_name: String = str(info.get("prefix_en" if g.lang == "en" else "prefix_zh", picked)).strip_edges()
	if a_name.ends_with("·"):
		a_name = a_name.substr(0, a_name.length() - 1)
	var a_desc: String = str(info.get("desc_en" if g.lang == "en" else "desc_zh", ""))
	g._toast(g.tf("ui.temper_affix_success_toast", [a_name, a_desc]), Color("7dd3fc"))

func _request_foil_reforge(card: Dictionary, on_confirmed: Callable = Callable()) -> void:
	if not (g.profile.get("foil_cards") is Array):
		g.profile.foil_cards = []
	if g.profile.foil_cards.has(card.id):
		g._toast(g.t("ui.foil_inscribed_tag"), Color("ffd700"))
		return
	var dust_cost := 50
	var cur_dust: int = int(g.profile.get("spirit_dust", 0))
	if cur_dust < dust_cost:
		g._toast(g.tf("ui.foil_need_dust_fmt", dust_cost), Color("ff8a8a"))
		return
	if g.overlay == null:
		return
	var close_confirm := func():
		if g.overlay == null: return
		var ex: Node = g.overlay.get_node_or_null("FoilConfirmModal")
		if ex != null:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	var confirm_modal := g._modal_dialog("FoilConfirmModal", close_confirm)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	confirm_modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(316, 0)
	panel.add_theme_stylebox_override("panel", g._panel(Color("112028"), 14, Color("ffd700")))
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	col.add_child(g._label(g.t("ui.foil_confirm_title"), 16, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER))
	var card_name: String = g.content.text(card.nameKey, g.lang)
	col.add_child(g._label(g.tf("ui.foil_confirm_desc_fmt", [dust_cost, card_name]), 11, g.TEXT, HORIZONTAL_ALIGNMENT_CENTER, true))

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	var cancel_btn := g._button(g.t("ui.cancel"), close_confirm, Color("1c333a"), Vector2(0, 44))
	cancel_btn.name = "FoilCancelBtn"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(cancel_btn)

	var ok_btn := g._button(g.t("ui.foil_confirm_btn"), func():
		close_confirm.call()
		_toggle_foil_reforge(card)
		if on_confirmed.is_valid():
			on_confirmed.call()
	, Color("6b4c11"), Vector2(0, 44), "")
	ok_btn.name = "FoilConfirmBtn"
	ok_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(ok_btn)
	col.add_child(btn_row)

func _toggle_foil_reforge(card: Dictionary) -> void:
	if not g.profile.get("foil_cards") is Array:
		g.profile.foil_cards = []
	if g.profile.foil_cards.has(card.id):
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.t("ui.foil_inscribed_tag"), Color("ffd700"))
		return
	var dust_cost := 50
	var cur_dust: int = int(g.profile.get("spirit_dust", 0))
	if cur_dust < dust_cost:
		g.play_sfx("error", 0.04, -4.0)
		g._toast(g.tf("ui.foil_need_dust_fmt", dust_cost), Color("ff8a8a"))
		return
	g.profile.spirit_dust = cur_dust - dust_cost
	g.profile.foil_cards.append(card.id)
	SpiritSave.write(g.profile)
	g.play_sfx("card_upgrade", 0.03, -1.0)
	g._toast(g.t("ui.foil_inscribed_tag") + " ✦ " + g.content.text(card.nameKey, g.lang), Color("ffd700"))
	show_deck()

func _sync_active_deck_preset() -> void:
	if not (g.profile.get("deck_presets") is Dictionary):
		g.profile.deck_presets = {}
	g.profile.deck_presets[str(int(g.profile.get("active_deck_preset", 1)))] = g.profile.deck.duplicate()

func _reconcile_deck_against_collection(deck_in: Array) -> Array:
	var sanitized: Array = []
	var used_counts: Dictionary = {}
	for raw_cid in deck_in:
		if sanitized.size() >= 25:
			break
		var cid: String = str(raw_cid)
		if cid.is_empty():
			continue
		var card_def: Dictionary = g.content.card(cid)
		if card_def.is_empty() or str(card_def.get("rarity", "")) == "Curse":
			continue
		var owned_n: int = int(g.profile.collection.get(cid, 0))
		var used_n: int = int(used_counts.get(cid, 0))
		if used_n >= owned_n:
			continue
		sanitized.append(cid)
		used_counts[cid] = used_n + 1
	while sanitized.size() < 25:
		var best_id: String = ""
		var best_score: float = -INF
		for raw_key in g.profile.collection.keys():
			var cid: String = str(raw_key)
			var owned_n: int = int(g.profile.collection.get(cid, 0))
			if owned_n <= int(used_counts.get(cid, 0)):
				continue
			var cand: Dictionary = g.content.card(cid)
			if cand.is_empty() or str(cand.get("rarity", "")) == "Curse":
				continue
			var sc: float = _card_build_score(cand)
			if sc > best_score:
				best_score = sc
				best_id = cid
		if not best_id.is_empty():
			sanitized.append(best_id)
			used_counts[best_id] = int(used_counts.get(best_id, 0)) + 1
		else:
			g.profile.collection["strike"] = int(g.profile.collection.get("strike", 0)) + 1
			sanitized.append("strike")
			used_counts["strike"] = int(used_counts.get("strike", 0)) + 1
	return sanitized

func _reconcile_all_deck_presets() -> void:
	if not (g.profile.get("deck_presets") is Dictionary):
		g.profile.deck_presets = {}
	var active_key: String = str(int(g.profile.get("active_deck_preset", 1)))
	var current_raw: Variant = g.profile.get("deck", [])
	var clean_active: Array = _reconcile_deck_against_collection(current_raw if current_raw is Array else [])
	g.profile.deck = clean_active
	g.profile.deck_presets[active_key] = clean_active.duplicate()
	for slot_key_raw in g.profile.deck_presets.keys():
		var slot_key: String = str(slot_key_raw)
		if slot_key == active_key:
			continue
		var slot_raw: Variant = g.profile.deck_presets.get(slot_key, [])
		var slot_deck: Array = slot_raw if slot_raw is Array else []
		g.profile.deck_presets[slot_key] = _reconcile_deck_against_collection(slot_deck)
	g._deck_entry_snapshot = g.profile.deck.duplicate()

func _confirm_deck() -> void:
	if g.profile.deck.size() != 25:
		g._toast(g.tf("ui.deck_sub", g.profile.deck.size()))
		return
	_sync_active_deck_preset()
	g._deck_entry_snapshot = g.profile.deck.duplicate()
	SpiritSave.write(g.profile)
	g.show_map()

func _is_valid_deck_snapshot(snapshot: Array) -> bool:
	if snapshot.size() != 25:
		return false
	var counts: Dictionary = {}
	for cid in snapshot:
		var card_id: String = str(cid)
		var card_def: Dictionary = g.content.card(card_id)
		if card_def.is_empty() or str(card_def.get("rarity", "")) == "Curse":
			return false
		counts[card_id] = int(counts.get(card_id, 0)) + 1
		if int(counts[card_id]) > int(g.profile.collection.get(card_id, 0)):
			return false
	return true

func _exit_deck() -> void:
	if g.profile.deck.size() == 25:
		_sync_active_deck_preset()
		g._deck_entry_snapshot = g.profile.deck.duplicate()
		SpiritSave.write(g.profile)
		g.show_map()
		return
	if _is_valid_deck_snapshot(g._deck_entry_snapshot):
		g.profile.deck = g._deck_entry_snapshot.duplicate()
	else:
		var rebuilt: Array = _compute_auto_build_deck()
		if rebuilt.size() == 25:
			g.profile.deck = rebuilt
	_sync_active_deck_preset()
	g._deck_entry_snapshot = g.profile.deck.duplicate()
	SpiritSave.write(g.profile)
	g.show_map()
	g._toast(g.t("ui.deck_reverted_toast"), g.GOLD)

func _deck_change(id: String, amount: int) -> void:
	if amount > 0:
		if g.profile.deck.size() >= 25: g._toast(g.t("ui.deck_full")); return
		if g.profile.deck.count(id) >= int(g.profile.collection.get(id, 0)): return
		g.profile.deck.append(id)
	elif amount < 0 and g.profile.deck.has(id):
		g.profile.deck.erase(id)
	SpiritSave.write(g.profile)
	show_deck()

# This drives both auto-build and smart-add, so it has to judge what a card actually
# does. It used to be almost pure rarity (Rare +30 vs Common +12, minus a small cost
# penalty), which happily filled a deck with every Power/Tactic utility card the shop
# offered — foxBlessing, soulBrand, mountainSeal, titanForm — while starving it of the
# reliable single-target damage that closes out fights. On real g.content that deck lost
# repeatedly to a chapter-7 boss with two enemies, because nothing in hand ever finished
# the add before it added up. Rarity now nudges the score instead of dominating it.
func _card_build_score(card: Dictionary) -> float:
	var score := 0.0
	var attack_double: float = 2.0 if str(card.get("special", "")) == "critical" else 1.0
	for effect in card.effects:
		match effect.operation:
			"damage": score += float(effect.amount) * 2.2 * attack_double
			"shield": score += float(effect.amount) * 2.0
			"heal": score += float(effect.amount) * 1.0
			"draw": score += float(effect.amount) * 3.0
			"energy": score += float(effect.amount) * 4.0
			"status":
				match str(effect.get("status", "")):
					"burn": score += float(effect.amount) * 1.3
					"poison": score += float(effect.amount) * 1.5
					"focus": score += float(effect.amount) * 2.0
					"strength": score += float(effect.amount) * 3.0
					"vulnerable", "weak": score += float(effect.amount) * 1.8
	match str(card.get("special", "")):
		"cleave": score *= 1.35
		"pierce": score += 3.0
		"stun": score += 5.0
		"recoverExhaust", "recycleDiscard": score += 4.0

	# Boomerang/Reverb/Overload (Phase 7) live as top-level card fields, not effects or
	# `special`, so without these cases they'd silently score as plain vanilla cards.
	if bool(card.get("boomerang", false)): score += 3.5
	if bool(card.get("reverb", false)): score *= 1.5
	score -= float(int(card.get("overload", 0))) * 2.5

	score += {"Rare": 4.0, "Uncommon": 2.0, "Common": 1.0}.get(card.get("rarity", "Common"), 0.0)
	score += float(int(g.profile.upgrades.get(card.id, 0))) * 6.0
	# With costs now up to 3, an expensive card has to earn a bigger share of a turn.
	score -= float(int(card.cost)) * 3.0
	if not str(g.profile.card_runes.get(card.id, "")).is_empty(): score += 8.0
	return score

func _compute_auto_build_deck() -> Array:
	var pool: Array = []
	for card in g.content.all_cards_including_custom():
		if str(card.get("rarity", "")) == "Curse":
			continue
		for i in int(g.profile.collection.get(card.id, 0)): pool.append(card)
	if pool.size() < 25:
		return []
	pool.sort_custom(func(a, b): return _card_build_score(a) > _card_build_score(b))

	# Aim for a playable curve rather than just the highest-rarity cards. Each pool entry is one
	# owned copy, so tracking consumed indices keeps the deck within what the collection holds.
	var picked: Array = []
	var used := {}
	var attacks := 0
	var defence := 0
	for i in pool.size():
		if picked.size() >= 25: break
		var card: Dictionary = pool[i]
		var kind: String = card.get("kind", "Skill")
		if kind == "Attack" and attacks >= 14: continue
		if kind in ["Skill", "Power"] and defence >= 9: continue
		picked.append(card.id)
		used[i] = true
		if kind == "Attack": attacks += 1
		elif kind in ["Skill", "Power"]: defence += 1
	for i in pool.size():
		if picked.size() >= 25: break
		if used.has(i): continue
		picked.append(pool[i].id)
	return picked

func _auto_build_deck() -> void:
	var picked: Array = _compute_auto_build_deck()
	if picked.size() < 25:
		g._toast(g.t("ui.deck_need_cards"))
		return
	g.profile.deck = picked
	_sync_active_deck_preset()
	g._deck_entry_snapshot = g.profile.deck.duplicate()
	SpiritSave.write(g.profile)
	show_deck()
	g._toast(g.t("ui.deck_auto_done"), g.JADE)

func _tab_bar(tabs: Array, active: String, on_pick: Callable) -> Control:
	var multi_row: bool = tabs.size() > 4
	var rad: int = 10 if multi_row else 22
	var base_font_sz: int = (10 if g.lang == "en" else 11) if multi_row else (11 if tabs.size() > 3 else 13)
	var approx_tab_w: float = (358.0 - 12.0) / 4.0 if multi_row else 366.0 / float(maxi(1, tabs.size()))

	var container: Control
	var bar: Control
	if multi_row:
		var p := PanelContainer.new()
		p.name = "TabBarGridPanel"
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var p_style := g._panel(Color("0c1a1f"), 14, Color("1f404d"))
		p_style.content_margin_left = 4; p_style.content_margin_right = 4
		p_style.content_margin_top = 4; p_style.content_margin_bottom = 4
		p.add_theme_stylebox_override("panel", p_style)
		var grid := GridContainer.new()
		grid.name = "TabBarGrid"
		grid.columns = 4
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		p.add_child(grid)
		bar = p
		container = grid
	else:
		var p := Panel.new()
		p.custom_minimum_size.y = 44
		p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p.add_theme_stylebox_override("panel", g._panel(Color("0c1a1f"), 22, Color("1f404d")))
		var row := HBoxContainer.new()
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.add_theme_constant_override("separation", 0)
		p.add_child(row)
		bar = p
		container = row

	for entry in tabs:
		var id: String = entry[0]
		var label_text: String = str(entry[1])
		var is_active: bool = id == active
		var btn := Button.new()
		btn.name = "TabBtn_%s" % id
		btn.text = label_text
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 44)
		btn.clip_text = false
		btn.focus_mode = Control.FOCUS_NONE
		var font_sz: int = base_font_sz
		if g.font_cjk:
			btn.add_theme_font_override("font", g.font_cjk)
			while font_sz > 10 and g.font_cjk.get_string_size(label_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_sz).x > approx_tab_w - 6.0:
				font_sz -= 1
		btn.add_theme_font_size_override("font_size", font_sz)
		btn.add_theme_color_override("font_color", Color("fff5dc") if is_active else g.MUTED)
		btn.add_theme_color_override("font_hover_color", Color("fff5dc") if is_active else g.TEXT)
		var active_style := g._panel(Color("164b46"), rad, g.GOLD)
		active_style.set_border_width_all(2)
		active_style.content_margin_left = 2; active_style.content_margin_right = 2
		var active_pressed := g._panel(Color("164b46").darkened(0.1), rad, g.GOLD)
		active_pressed.set_border_width_all(2)
		active_pressed.content_margin_left = 2; active_pressed.content_margin_right = 2
		var inactive_hover := g._panel(Color(1, 1, 1, 0.06), rad)
		inactive_hover.content_margin_left = 2; inactive_hover.content_margin_right = 2
		var inactive_normal := StyleBoxEmpty.new()
		inactive_normal.content_margin_left = 2; inactive_normal.content_margin_right = 2
		var inactive_pressed := g._panel(Color(1, 1, 1, 0.1), rad)
		inactive_pressed.content_margin_left = 2; inactive_pressed.content_margin_right = 2
		btn.add_theme_stylebox_override("normal", active_style if is_active else inactive_normal)
		btn.add_theme_stylebox_override("hover", active_style if is_active else inactive_hover)
		btn.add_theme_stylebox_override("pressed", active_pressed if is_active else inactive_pressed)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
		btn.add_theme_stylebox_override("disabled", inactive_normal)
		g._bind_touch_guard(btn, func():
			if not is_active:
				g.play_sfx("tab_switch", 0.04, -3.0)
			on_pick.call(id)
		, 14.0, "")
		container.add_child(btn)
	return bar

func show_loadout() -> void:
	g._clear(); g._play_music(false)
	g._add_screen_atmosphere(Color("83e4c1"), "lantern-marsh-v1.jpg", 0.15)
	g._back_action = g.show_map
	var page := g._create_page(6)
	page.add_child(g._header(g.t("ui.loadout_title"), g.t("ui.loadout_sub"), g.show_map))
	page.add_child(_tab_bar([["equipment", g.t("ui.tab_equipment")], ["runes", g.t("ui.tab_runes")]], g.loadout_tab, func(id): g.loadout_tab = id; show_loadout()))

	var scroll := TouchScrollContainer.new()
	scroll.allow_vertical = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	if g.loadout_tab == "equipment":
		_build_equipment_tab(list)
	else:
		g._maybe_show_tutorial("rune_resonance")
		_build_rune_tab(list)

func _build_equipment_tab(list: VBoxContainer) -> void:
	list.add_child(g._label(g.t("ui.loadout_cur_equip"), 13, g.JADE))
	var slots := HBoxContainer.new()
	slots.add_theme_constant_override("separation", 8)
	list.add_child(slots)
	for slot in ["weapon", "armor", "charm"]:
		var item_id: String = str(g.profile.equipment_slots.get(slot, ""))
		var item := g.content.equipment(item_id)
		var filled: bool = not item.is_empty()
		var tier: int = int(g.profile.get("equipment_tiers", {}).get(item_id, 0)) if filled else 0
		var tier_col: Color = g.content.equip_tier_color(tier) if filled else Color("2a3d42")
		var card := Panel.new()
		card.custom_minimum_size = Vector2(0, 96)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel", g._panel(Color("16333a") if filled else Color("101f24"), 12, tier_col if filled else Color("2a3d42")))
		var stack := VBoxContainer.new()
		stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.alignment = BoxContainer.ALIGNMENT_CENTER
		stack.add_theme_constant_override("separation", 2)
		card.add_child(stack)
		var badge_row := HBoxContainer.new()
		badge_row.alignment = BoxContainer.ALIGNMENT_CENTER
		stack.add_child(badge_row)
		badge_row.add_child(g._equip_icon_badge(item, tier_col, 38) if filled else g._icon_badge("＋", Color("3c5057"), 38, 18))
		stack.add_child(g._label(g.t("ui.slot_%s" % slot), 10, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		var name_str: String = ("【%s】" % g.content.equip_tier_name(tier, g.lang) + g._equip_name(item)) if filled else g.t("ui.loadout_empty")
		stack.add_child(g._label(name_str, 10, g.TEXT if filled else g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		slots.add_child(card)

	list.add_child(g._label(g.t("ui.loadout_collection"), 13, g.JADE))
	for item in SpiritContent.EQUIPMENT:
		var owned: bool = g.profile.equipment_owned.has(item.id)
		var equipped: bool = g.profile.equipment_slots.get(item.slot, "") == item.id
		var tier: int = int(g.profile.get("equipment_tiers", {}).get(item.id, 0)) if owned else 0
		var tier_col: Color = g.content.equip_tier_color(tier) if owned else Color("3c5057")
		var accent: Color = g.JADE if equipped else (tier_col if owned else Color("3c5057"))

		var item_card := PanelContainer.new()
		item_card.custom_minimum_size.y = 74
		item_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		item_card.add_theme_stylebox_override("panel", g._panel(Color("15383a") if equipped else Color("13282e"), 12, accent))
		list.add_child(item_card)

		var pad := MarginContainer.new()
		for side in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % side, 10)
		for side in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % side, 6)
		item_card.add_child(pad)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.alignment = BoxContainer.ALIGNMENT_BEGIN
		pad.add_child(row)

		var badge_holder := CenterContainer.new()
		badge_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_holder.add_child(g._equip_icon_badge(item, accent, 44))
		row.add_child(badge_holder)

		var texts := VBoxContainer.new()
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_theme_constant_override("separation", 2)
		row.add_child(texts)

		var title_row := HBoxContainer.new()
		title_row.add_theme_constant_override("separation", 6)
		texts.add_child(title_row)
		title_row.add_child(g._label(g._equip_name(item), 13, g.TEXT if owned else g.MUTED))
		if owned:
			title_row.add_child(g._label("【%s】" % g.content.equip_tier_name(tier, g.lang), 11, tier_col))
		title_row.add_child(g._label("· %s" % g.t("ui.slot_%s" % item.slot), 11, g.MUTED))

		var detail := g._label(g.content.equip_detail_tiered(item, tier, g.lang), 11, g.JADE if owned else Color("9eb5bc"), HORIZONTAL_ALIGNMENT_LEFT, true)
		detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_child(detail)

		if owned:
			var affixes: Array = g.profile.get("equipment_inscriptions", {}).get(item.id, [])
			if not affixes.is_empty():
				var aff_texts: Array[String] = []
				for aff in affixes:
					if aff is Dictionary:
						var txt: String = g.content.inscription_text(aff, g.lang)
						if not txt.is_empty(): aff_texts.append("✦ " + txt)
				if not aff_texts.is_empty():
					texts.add_child(g._label(" ".join(aff_texts), 11, Color("78e9ff"), HORIZONTAL_ALIGNMENT_LEFT, true))

		var btn_col := HBoxContainer.new()
		btn_col.add_theme_constant_override("separation", 6)
		btn_col.alignment = BoxContainer.ALIGNMENT_END
		btn_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(btn_col)

		if owned:
			var reforge_btn := g._button(g.t("ui.reforge_btn"), func(): show_reforge_modal(item.id), Color("173e44"), Vector2(48, 44))
			reforge_btn.name = "ReforgeBtn_" + item.id
			btn_col.add_child(reforge_btn)

			var equip_btn_text := g.t("ui.loadout_unequip") if equipped else g.t("ui.loadout_equip")
			var equip_btn := g._button(equip_btn_text, func(): g._equip(item), Color("144c45") if equipped else Color("1b3238"), Vector2(48, 44))
			equip_btn.name = "EquipBtn_" + item.id
			btn_col.add_child(equip_btn)
		else:
			var status := g._label(g.t("ui.loadout_unobtained"), 11, Color("9eb5bc"), HORIZONTAL_ALIGNMENT_RIGHT)
			status.custom_minimum_size.x = 54
			btn_col.add_child(status)

func _build_rune_tab(list: VBoxContainer) -> void:
	list.add_child(g._label(g.t("ui.loadout_runes_bag"), 13, g.JADE))
	list.add_child(g._label(g.t("ui.rune_none_selected"), 11, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var bag := GridContainer.new()
	bag.columns = 5
	bag.add_theme_constant_override("h_separation", 6)
	bag.add_theme_constant_override("v_separation", 6)
	list.add_child(bag)
	for rune in SpiritContent.RUNES:
		var available: int = int(g.profile.rune_inventory.get(rune.id, 0)) - g.profile.card_runes.values().count(rune.id)
		var color := Color(rune.color)
		var is_selected: bool = g.selected_rune == rune.id
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(66, 74)
		btn.focus_mode = Control.FOCUS_NONE
		btn.disabled = available <= 0
		btn.add_theme_stylebox_override("normal", g._panel(Color("173a40") if is_selected else Color("12262b"), 12, color if is_selected else Color("28393e")))
		btn.add_theme_stylebox_override("hover", g._panel(Color("1b444b"), 12, color))
		btn.add_theme_stylebox_override("pressed", g._panel(Color("102026"), 12, color))
		btn.add_theme_stylebox_override("disabled", g._panel(Color("0e191d"), 12, Color("222e31")))
		g._bind_touch_guard(btn, func(): g.selected_rune = "" if is_selected else rune.id; show_loadout())
		bag.add_child(btn)

		var stack := VBoxContainer.new()
		stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.alignment = BoxContainer.ALIGNMENT_CENTER
		stack.add_theme_constant_override("separation", 1)
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(stack)
		var rune_badge := g._rune_icon_badge(rune, color if available > 0 else Color("3c5057"), 34)
		var rune_badge_holder := CenterContainer.new()
		rune_badge_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rune_badge_holder.add_child(rune_badge)
		stack.add_child(rune_badge_holder)
		stack.add_child(g._label(g._rune_name(rune), 10, g.TEXT if available > 0 else g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		stack.add_child(g._label("×%d" % maxi(0, available), 10, g.GOLD if available > 0 else g.MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	if not g.selected_rune.is_empty():
		var chosen := g.content.rune(g.selected_rune)
		var hint := g._label("%s %s · %s" % [chosen.icon, g._rune_name(chosen), g._rune_detail(chosen)], 11, Color(chosen.color), HORIZONTAL_ALIGNMENT_CENTER, true)
		list.add_child(hint)

	list.add_child(g._label(g.t("ui.rune_resonance_title"), 13, g.JADE))
	var active_sets: Array = g.content.active_rune_sets(g.profile.card_runes)
	for rune_set in SpiritContent.RUNE_SETS:
		var is_active: bool = active_sets.has(rune_set.id)
		var set_color: Color = Color(rune_set.color)
		var row := Panel.new()
		row.custom_minimum_size.y = 66
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_stylebox_override("panel", g._panel(Color("173a2e") if is_active else Color("101f24"), 12, set_color if is_active else Color("28393e")))
		list.add_child(row)
		var set_pad := MarginContainer.new()
		set_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right"]: set_pad.add_theme_constant_override("margin_%s" % side, 10)
		set_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(set_pad)
		var set_stack := VBoxContainer.new()
		set_stack.alignment = BoxContainer.ALIGNMENT_CENTER
		set_stack.add_theme_constant_override("separation", 1)
		set_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_pad.add_child(set_stack)
		var set_head := HBoxContainer.new()
		set_head.alignment = BoxContainer.ALIGNMENT_CENTER
		set_head.add_theme_constant_override("separation", 6)
		set_head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_stack.add_child(set_head)
		set_head.add_child(g._label(g.t("set.%s.name" % str(rune_set.id).trim_prefix("set_")), 12, set_color if is_active else g.TEXT))
		set_head.add_child(g._label(g.t("ui.rune_resonance_active") if is_active else g.t("ui.rune_resonance_inactive"), 11, g.JADE if is_active else g.MUTED))
		set_stack.add_child(g._label(g.t("set.%s.desc" % str(rune_set.id).trim_prefix("set_")), 11, g.MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))

	list.add_child(g._label(g.t("ui.loadout_deck_runes"), 13, g.JADE))
	for id in g._unique(g.profile.deck):
		var card := g.content.card(id)
		var installed: Dictionary = g.content.rune(g.profile.card_runes.get(id, ""))
		var has_rune: bool = not installed.is_empty()
		var accent: Color = Color(installed.color) if has_rune else Color("2a3d42")

		var row_panel := Panel.new()
		row_panel.custom_minimum_size.y = 58
		row_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_panel.add_theme_stylebox_override("panel", g._panel(Color("12262b"), 12, accent))
		list.add_child(row_panel)

		var pad := MarginContainer.new()
		pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		for side in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % side, 8)
		row_panel.add_child(pad)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		pad.add_child(row)

		var art_holder := CenterContainer.new()
		art_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art_holder.add_child(_card_art_panel(id, Vector2(34, 46), 6))
		row.add_child(art_holder)

		var texts := VBoxContainer.new()
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.add_theme_constant_override("separation", 1)
		texts.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(texts)
		texts.add_child(g._label(g.content.text(card.nameKey, g.lang), 12, g.TEXT))
		texts.add_child(g._label("%s %s" % [installed.icon, g._rune_name(installed)] if has_rune else g.t("ui.loadout_unsocketed"), 11, accent if has_rune else g.MUTED))

		var actions := HBoxContainer.new()
		actions.add_theme_constant_override("separation", 6)
		actions.alignment = BoxContainer.ALIGNMENT_END
		actions.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(actions)
		if has_rune:
			actions.add_child(g._button(g.t("ui.loadout_remove"), func(): g.profile.card_runes.erase(id); SpiritSave.write(g.profile); show_loadout(), Color("593b32"), Vector2(52, 44)))
		else:
			var socket_btn := g._button(g.t("ui.loadout_socket"), func(): g._socket(id), Color("245247"), Vector2(52, 44))
			socket_btn.disabled = g.selected_rune.is_empty()
			actions.add_child(socket_btn)

func _close_reforge_modal() -> void:
	if g.overlay != null and g.overlay.has_node("ReforgeModal"):
		var existing: Node = g.overlay.get_node("ReforgeModal")
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

func show_reforge_modal(item_id: String) -> void:
	_close_reforge_modal()
	var item: Dictionary = g.content.equipment(item_id)
	if item.is_empty(): return

	var modal := g._modal_dialog("ReforgeModal", func(): _close_reforge_modal(); show_loadout())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "ReforgeModalPanel"
	var vp_w: int = int(g.get_viewport_rect().size.x)
	panel.custom_minimum_size = Vector2(mini(360, vp_w - 20), 520)
	panel.add_theme_stylebox_override("panel", g._panel(Color("091316"), 14, g.GOLD))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	pad.add_child(vbox)

	_populate_reforge_modal(vbox, item)

func _populate_reforge_modal(vbox: VBoxContainer, item: Dictionary) -> void:
	for ch in vbox.get_children():
		vbox.remove_child(ch)
		ch.queue_free()

	var tier: int = int(g.profile.get("equipment_tiers", {}).get(item.id, 0))
	var tier_col: Color = g.content.equip_tier_color(tier)
	var tier_str: String = g.content.equip_tier_name(tier, g.lang)

	# 1. Header row
	var header_row := HBoxContainer.new()
	header_row.add_theme_constant_override("separation", 6)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_theme_constant_override("separation", 2)
	title_box.add_child(g._label(g.t("ui.reforge_title"), 15, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	title_box.add_child(g._label(g._equip_name(item) + " · " + g.t("ui.slot_%s" % item.slot), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT))
	header_row.add_child(title_box)

	var close_btn := g._button("✕", func(): _close_reforge_modal(); show_loadout(), Color("223640"), Vector2(44, 44))
	close_btn.name = "ReforgeCloseBtn"
	close_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header_row.add_child(close_btn)
	vbox.add_child(header_row)

	var scroll := TouchScrollContainer.new()
	scroll.name = "ReforgeModalScroll"
	scroll.allow_vertical = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var body_col := VBoxContainer.new()
	body_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_col.add_theme_constant_override("separation", 10)
	scroll.add_child(body_col)

	# 2. Currency bar (Gold & Spirit Dust) — same designed icons as the HUD, not ◈/✧ glyphs.
	var currency_row := HBoxContainer.new()
	currency_row.add_theme_constant_override("separation", 14)
	currency_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	currency_row.add_child(g._currency_amount("gold", int(g.profile.gold), 20, g.GOLD, 12))
	currency_row.add_child(g._currency_amount("dust", int(g.profile.spirit_dust), 20, Color("80d6ff"), 12))
	body_col.add_child(currency_row)

	# 3. Item Card Showcase
	var item_box := PanelContainer.new()
	item_box.add_theme_stylebox_override("panel", g._panel(Color("12242a"), 10, tier_col))
	var item_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: item_pad.add_theme_constant_override("margin_%s" % s, 10)
	item_box.add_child(item_pad)
	var item_row := HBoxContainer.new()
	item_row.add_theme_constant_override("separation", 10)
	item_pad.add_child(item_row)

	item_row.add_child(g._equip_icon_badge(item, tier_col, 50))
	var item_info := VBoxContainer.new()
	item_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_info.add_theme_constant_override("separation", 3)
	item_row.add_child(item_info)

	var name_line := HBoxContainer.new()
	name_line.add_theme_constant_override("separation", 6)
	item_info.add_child(name_line)
	name_line.add_child(g._label(g._equip_name(item), 14, g.TEXT))
	name_line.add_child(g._label("【%s】" % tier_str, 12, tier_col))

	var cur_desc: String = g.content.equip_detail_tiered(item, tier, g.lang)
	item_info.add_child(g._label(cur_desc, 10, g.JADE, HORIZONTAL_ALIGNMENT_LEFT, true))
	body_col.add_child(item_box)

	# 4. Reforge Section (进阶重铸)
	var reforge_box := PanelContainer.new()
	reforge_box.add_theme_stylebox_override("panel", g._panel(Color("101d22"), 10, Color("2a444d")))
	var reforge_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: reforge_pad.add_theme_constant_override("margin_%s" % s, 8)
	reforge_box.add_child(reforge_pad)
	var reforge_col := VBoxContainer.new()
	reforge_col.add_theme_constant_override("separation", 6)
	reforge_pad.add_child(reforge_col)

	reforge_col.add_child(g._label(g.t("ui.reforge_tab_title"), 12, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT))

	if tier < 3:
		var cost: Dictionary = g.content.equip_tier_cost(tier)
		var gold_cost: int = int(cost.get("gold", 100))
		var dust_cost: int = int(cost.get("dust", 20))
		var next_tier_str: String = g.content.equip_tier_name(tier + 1, g.lang)
		var next_desc: String = g.content.equip_detail_tiered(item, tier + 1, g.lang)

		reforge_col.add_child(g._label(g.tf("ui.reforge_next_tier", "【%s】" % next_tier_str), 10, g.content.equip_tier_color(tier + 1), HORIZONTAL_ALIGNMENT_LEFT))
		reforge_col.add_child(g._label(next_desc, 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

		var cost_lbl := g._label(g.tf("ui.reforge_cost_fmt", [gold_cost, dust_cost]), 10, g.GOLD if (g.profile.gold >= gold_cost and g.profile.spirit_dust >= dust_cost) else Color("ff7373"), HORIZONTAL_ALIGNMENT_LEFT)
		reforge_col.add_child(cost_lbl)

		var can_upgrade: bool = g.profile.gold >= gold_cost and g.profile.spirit_dust >= dust_cost
		var up_btn := g._button(g.t("ui.reforge_upgrade_btn"), func():
			if not (g.profile.gold >= gold_cost and g.profile.spirit_dust >= dust_cost):
				g._toast(g.t("ui.reforge_insufficient"), Color("ff7373"))
				return
			g.profile.gold -= gold_cost
			g.profile.spirit_dust -= dust_cost
			g.profile.equipment_tiers[item.id] = tier + 1
			SpiritSave.write(g.profile)
			g._toast(g.tf("ui.reforge_toast_success", [g._equip_name(item), next_tier_str]), g.GOLD)
			if g.sfx != null: g.sfx.play("victory")
			_populate_reforge_modal(vbox, item)
		, Color("1d4f40") if can_upgrade else Color("223035"), Vector2(0, 44))
		up_btn.name = "ReforgeUpgradeBtn"
		up_btn.disabled = not can_upgrade
		reforge_col.add_child(up_btn)
	else:
		reforge_col.add_child(g._label(g.t("ui.reforge_maxed"), 11, g.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	body_col.add_child(reforge_box)

	# 5. Inscriptions Section (灵纹洗练)
	var inscribe_box := PanelContainer.new()
	inscribe_box.add_theme_stylebox_override("panel", g._panel(Color("101d22"), 10, Color("2a444d")))
	var inscribe_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: inscribe_pad.add_theme_constant_override("margin_%s" % s, 8)
	inscribe_box.add_child(inscribe_pad)
	var inscribe_col := VBoxContainer.new()
	inscribe_col.add_theme_constant_override("separation", 6)
	inscribe_pad.add_child(inscribe_col)

	inscribe_col.add_child(g._label(g.t("ui.inscribe_title"), 12, Color("78e9ff"), HORIZONTAL_ALIGNMENT_LEFT))

	var current_inscriptions: Array = g.profile.get("equipment_inscriptions", {}).get(item.id, [])
	var max_slots: int = 3
	var unlocked_slots: int = clampi(tier, 0, 3)

	for slot_idx in range(max_slots):
		var slot_box := PanelContainer.new()
		slot_box.add_theme_stylebox_override("panel", g._panel(Color("0d181c"), 6, Color("1c2f35")))
		var slot_pad := MarginContainer.new()
		for s in ["left", "right", "top", "bottom"]: slot_pad.add_theme_constant_override("margin_%s" % s, 4)
		slot_box.add_child(slot_pad)

		if slot_idx < unlocked_slots:
			if slot_idx < current_inscriptions.size():
				var aff: Dictionary = current_inscriptions[slot_idx]
				var aff_txt: String = g.content.inscription_text(aff, g.lang)
				var aff_lbl := g._label(g.t("ui.inscribe_affix_prefix") + aff_txt, 10, Color("78e9ff"), HORIZONTAL_ALIGNMENT_LEFT, true)
				slot_pad.add_child(aff_lbl)
			else:
				var empty_lbl := g._label(g.t("ui.inscribe_empty"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
				slot_pad.add_child(empty_lbl)
		else:
			var lock_tier_str: String = g.content.equip_tier_name(slot_idx + 1, g.lang)
			var lock_lbl := g._label(g.tf("ui.inscribe_slot_locked", lock_tier_str), 10, Color("8aa2aa"), HORIZONTAL_ALIGNMENT_LEFT, true)
			slot_pad.add_child(lock_lbl)
		inscribe_col.add_child(slot_box)

	var inscribe_cost: Dictionary = g.content.equip_inscribe_cost()
	var insc_gold: int = int(inscribe_cost.get("gold", 30))
	var insc_dust: int = int(inscribe_cost.get("dust", 10))

	var insc_cost_lbl := g._label(g.tf("ui.inscribe_cost_fmt", [insc_gold, insc_dust]), 10, g.GOLD if (g.profile.gold >= insc_gold and g.profile.spirit_dust >= insc_dust) else Color("ff7373"), HORIZONTAL_ALIGNMENT_LEFT)
	inscribe_col.add_child(insc_cost_lbl)

	var can_inscribe: bool = unlocked_slots > 0 and g.profile.gold >= insc_gold and g.profile.spirit_dust >= insc_dust
	var inscribe_btn := g._button(g.t("ui.inscribe_btn"), func():
		if unlocked_slots <= 0:
			g._toast(g.t("ui.inscribe_no_slots"), Color("ff7373"))
			return
		if not (g.profile.gold >= insc_gold and g.profile.spirit_dust >= insc_dust):
			g._toast(g.t("ui.reforge_insufficient"), Color("ff7373"))
			return
		g.profile.gold -= insc_gold
		g.profile.spirit_dust -= insc_dust
		var rolled: Array = g.content.roll_inscription_affixes(tier)
		g.profile.equipment_inscriptions[item.id] = rolled
		SpiritSave.write(g.profile)
		g._toast(g.t("ui.inscribe_toast_success"), Color("78e9ff"))
		if g.sfx != null: g.sfx.play("rune")
		_populate_reforge_modal(vbox, item)
	, Color("1a404a") if can_inscribe else Color("223035"), Vector2(0, 44))
	inscribe_btn.name = "InscribeRollBtn"
	inscribe_btn.disabled = not can_inscribe
	inscribe_col.add_child(inscribe_btn)

	body_col.add_child(inscribe_box)

func _show_card_inscribe_modal(selected_card_id: String = "") -> void:
	if g.overlay == null: return
	var existing: Node = g.overlay.get_node_or_null("CardInscribeModal")
	if existing != null:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

	var unique_ids: Array[String] = []
	for cid_raw in g.profile.get("deck", []):
		var cid: String = str(cid_raw)
		if not unique_ids.has(cid):
			unique_ids.append(cid)
	if unique_ids.is_empty():
		return

	var target_id: String = ""
	if not selected_card_id.is_empty() and unique_ids.has(selected_card_id):
		target_id = selected_card_id
	else:
		for cid in unique_ids:
			var c_info: Dictionary = g.content.card(cid)
			if str(c_info.get("rarity", "")) != "Starter":
				target_id = cid
				break
		if target_id.is_empty():
			target_id = unique_ids[0]

	var target_card: Dictionary = g.content.card(target_id)
	var target_name: String = g.content.text(target_card.nameKey, g.lang) if not target_card.is_empty() else target_id
	var inscriptions_map: Dictionary = g.profile.get("card_inscriptions", {}) if g.profile.get("card_inscriptions") is Dictionary else {}
	var current_target_rune: String = str(inscriptions_map.get(target_id, ""))

	var modal := g._modal_dialog("CardInscribeModal", func():
		var ex: Node = g.overlay.get_node_or_null("CardInscribeModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(346, 0)
	var pstyle := g._panel(Color("0f172a"), 14, Color("38bdf8"))
	pstyle.content_margin_left = 14
	pstyle.content_margin_right = 14
	pstyle.content_margin_top = 14
	pstyle.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", pstyle)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var head := HBoxContainer.new()
	var inscribe_title := g._label(g.t("ui.card_inscribe_title"), 15, Color("38bdf8"))
	inscribe_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(inscribe_title)
	var close_btn := g._button("✕", func():
		if modal.get_parent(): modal.get_parent().remove_child(modal)
		modal.queue_free()
	, Color("221730"), Vector2(44, 44))
	close_btn.name = "CardInscribeCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	vbox.add_child(head)

	vbox.add_child(g._label(g.t("ui.card_inscribe_sub"), 10, g.MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var picker_scroll := TouchScrollContainer.new()
	picker_scroll.name = "InscribeCardPickerScroll"
	picker_scroll.allow_horizontal = true
	picker_scroll.allow_vertical = false
	picker_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	picker_scroll.custom_minimum_size = Vector2(0, 50)
	picker_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var picker_row := HBoxContainer.new()
	picker_row.name = "InscribeCardPickerRow"
	picker_row.add_theme_constant_override("separation", 6)
	picker_scroll.add_child(picker_row)
	for cid in unique_ids:
		var c_dict: Dictionary = g.content.card(cid)
		var c_label: String = g.content.text(c_dict.nameKey, g.lang) if not c_dict.is_empty() else cid
		var has_rune: bool = not str(inscriptions_map.get(cid, "")).is_empty()
		var chip_text: String = ("✦ " + c_label) if has_rune else c_label
		var is_sel: bool = (cid == target_id)
		var chip_bg: Color = Color("0c4a6e") if is_sel else Color("172334")
		var chip_border: Color = g.GOLD if is_sel else (Color("38bdf8") if has_rune else Color("2a3d4f"))
		var pick_id: String = cid
		var chip_btn := g._button(chip_text, func(): _show_card_inscribe_modal(pick_id), chip_bg, Vector2(56, 44))
		chip_btn.name = "InscribeCardPickBtn_" + cid
		chip_btn.add_theme_font_size_override("font_size", 11)
		for st_name in ["normal", "hover", "pressed"]:
			var st := g._button_style(chip_bg, 8, chip_border, st_name)
			st.content_margin_left = 10
			st.content_margin_right = 10
			st.content_margin_top = 4
			st.content_margin_bottom = 4
			chip_btn.add_theme_stylebox_override(st_name, st)
		picker_row.add_child(chip_btn)
	vbox.add_child(picker_scroll)

	var target_hdr := g._label(g.tf("ui.card_inscribe_target_fmt", target_name), 12, g.GOLD, HORIZONTAL_ALIGNMENT_LEFT, true)
	target_hdr.name = "InscribeTargetHeader"
	vbox.add_child(target_hdr)

	for r_id in g.content.CARD_INSCRIPTIONS:
		var r_data: Dictionary = g.content.CARD_INSCRIPTIONS[r_id]
		var r_name: String = str(r_data.get("name_zh" if g.lang != "en" else "name_en", r_id))
		var r_desc: String = str(r_data.get("desc_zh" if g.lang != "en" else "desc_en", ""))
		var is_cur_rune: bool = (current_target_rune == r_id)
		var rune_bg: Color = Color("173042") if is_cur_rune else Color("1e293b")
		var rune_border: Color = g.GOLD if is_cur_rune else Color("334155")
		var chosen_r_id: String = r_id
		var chosen_r_name: String = r_name
		var r_btn := g._button("", func():
			SpiritSave.inscribe_card(g.profile, target_id, chosen_r_id)
			g._toast(g.tf("ui.card_inscribe_done_toast_fmt", [target_name, chosen_r_name]), g.GOLD)
			if modal.get_parent(): modal.get_parent().remove_child(modal)
			modal.queue_free()
			show_deck()
		, rune_bg, Vector2(0, 56))
		r_btn.name = "RuneOptBtn_" + r_id
		r_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		r_btn.clip_contents = true
		for st_name in ["normal", "hover", "pressed"]:
			r_btn.add_theme_stylebox_override(st_name, g._button_style(rune_bg, 10, rune_border, st_name))
		var r_pad := MarginContainer.new()
		r_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		r_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for s in ["left", "right"]: r_pad.add_theme_constant_override("margin_%s" % s, 12)
		for s in ["top", "bottom"]: r_pad.add_theme_constant_override("margin_%s" % s, 6)
		var r_v := VBoxContainer.new()
		r_v.alignment = BoxContainer.ALIGNMENT_CENTER
		r_v.add_theme_constant_override("separation", 2)
		r_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var rn_lbl := g._label(("✦ " + r_name) if is_cur_rune else r_name, 12, g.GOLD if is_cur_rune else Color("e2e8f0"), HORIZONTAL_ALIGNMENT_LEFT)
		rn_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r_v.add_child(rn_lbl)
		var rd_lbl := g._label(r_desc, 10, Color("cbd5e1"), HORIZONTAL_ALIGNMENT_LEFT, true)
		rd_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r_v.add_child(rd_lbl)
		r_pad.add_child(r_v)
		r_btn.add_child(r_pad)
		vbox.add_child(r_btn)

