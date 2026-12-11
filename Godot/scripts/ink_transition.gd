extends Control
class_name InkTransition

# Ink-wash Chapter / Realm Transition Curtain
# Renders an ancient parchment calligraphic reveal with ink-wash brushwork.

var chapter_num: int = 1
var chapter_title: String = "青云初试"
var realm_sub: String = ""
var _lang: String = "zh-Hans"
var _font: Font = null
var _display_font: Font = null

func _init(chap: int = 1, title: String = "", sub: String = "", lang_code: String = "zh-Hans", font: Font = null, display_font: Font = null) -> void:
	chapter_num = chap
	_lang = lang_code
	_font = font
	_display_font = display_font
	if not title.is_empty():
		chapter_title = title
	elif _lang == "en":
		chapter_title = "Azure Cloud"
	realm_sub = sub if not sub.is_empty() else SpiritContent.ui_text("ui.ink_transition_default_sub", _lang)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 600

func _ready() -> void:
	var body_font: Font = _font if _font != null else SpiritContent.load_body_font()
	var title_font: Font = _display_font if _display_font != null else SpiritContent.load_display_font()

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.04, 0.08, 0.1, 0.96)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var vbox := VBoxContainer.new()
	vbox.custom_minimum_size = Vector2(342.0, 0.0)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 14)
	center.add_child(vbox)

	# Ancient Seal Top
	var seal_lbl := Label.new()
	seal_lbl.name = "InkTransitionSeal"
	seal_lbl.text = SpiritContent.ui_text("ui.ink_transition_seal", _lang)
	seal_lbl.custom_minimum_size = Vector2(342.0, 0.0)
	seal_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	seal_lbl.add_theme_font_size_override("font_size", 14)
	seal_lbl.add_theme_color_override("font_color", Color("ffd700"))
	if body_font != null:
		seal_lbl.add_theme_font_override("font", body_font)
	vbox.add_child(seal_lbl)

	# Chapter Heading
	var title_lbl := Label.new()
	title_lbl.name = "InkTransitionTitle"
	title_lbl.text = SpiritContent.ui_text("ui.ink_transition_heading_fmt", _lang) % [chapter_num, chapter_title]
	title_lbl.custom_minimum_size = Vector2(342.0, 0.0)
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var title_fs: int = 28
	if title_font != null:
		title_lbl.add_theme_font_override("font", title_font)
		while title_fs > 20 and title_font.get_string_size(title_lbl.text, HORIZONTAL_ALIGNMENT_LEFT, -1, title_fs).x > 342.0 * 1.65:
			title_fs -= 1
	title_lbl.add_theme_font_size_override("font_size", title_fs)
	title_lbl.add_theme_color_override("font_color", Color("fef08a"))
	title_lbl.add_theme_color_override("font_outline_color", Color(0.1, 0.05, 0.02, 0.95))
	title_lbl.add_theme_constant_override("outline_size", 6)
	vbox.add_child(title_lbl)

	# Calligraphic Subtitle
	var sub_lbl := Label.new()
	sub_lbl.name = "InkTransitionSub"
	sub_lbl.text = realm_sub
	sub_lbl.custom_minimum_size = Vector2(342.0, 0.0)
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.add_theme_font_size_override("font_size", 13)
	sub_lbl.add_theme_color_override("font_color", Color("94a3b8"))
	if body_font != null:
		sub_lbl.add_theme_font_override("font", body_font)
	vbox.add_child(sub_lbl)

	# Smooth in-and-out curtain animation
	modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(self, "modulate:a", 1.0, 0.35).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_interval(1.2)
	tw.tween_property(self, "modulate:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.tween_callback(queue_free)
