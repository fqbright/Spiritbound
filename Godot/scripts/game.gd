extends Control
class_name SpiritGame

var content := SpiritContent.new()
var profile: Dictionary
var combat: SpiritCombat
var battle_log: BattleLog
var current_stage := 0
var active_modifier: Dictionary = {}
var root: Control
var overlay: Control
var map_canvas: Control
var map_scroll: TouchScrollContainer
var traveler: Sprite2D
var current_map_chapter: int = 0
var _map_screen: MapScreen
var _battle_screen: BattleScreen
var _rewards_screen: RewardsScreen
var _shop_deck_screen: ShopDeckScreen
var _camp_screen: CampScreen
var enemy_boxes: Array[Control] = []
var hand_zone: Control
var _last_hand_size := 0
var battle_telemetry: Dictionary = {"turns": 1, "dmg_dealt": 0, "dmg_blocked": 0, "card_impact": {}}
var last_played_card_id := ""
var selected_rune := ""
var muted := false
var lang := "zh-Hans"
var resolving := false
# Bumped by begin_battle() (a new battle starts) and _leave_battle() (the current one ends) —
# a cancellation token for _resolve_play()'s long await chain (card-fly, buff/heal/shield
# animations, a per-enemy attack loop, then show_battle()/_maybe_end_turn()). Without it, a
# stale _resolve_play() coroutine that was still mid-animation when the player left (a loss, a
# manual retreat, anything reaching _leave_battle()) would resume once its timer/tween fires
# regardless, and its tail's show_battle() call unconditionally wipes whatever screen is
# current — silently replacing the map (or wherever _leave_battle() navigated to) with the old
# battle's UI. See _resolve_play()'s own guard for where this is checked.
var battle_session := 0
var battle_result_recorded_session: int = -1
var card_mastery_settled_session: int = -1
# Bumped by _clear() itself — the one shared choke point every screen transition goes through
# (show_map/show_camp/show_battle/show_shop/... all call it). A general-purpose cancellation
# token for any fire-and-forget coroutine that survives past a point where the player could
# plausibly navigate elsewhere before it finishes — see _travel_to()'s own guard (tapping a
# distant stage pin starts a multi-second hop animation with no input lock; tapping Camp/
# Quests/another pin mid-animation used to leave that stale coroutine to unconditionally call
# show_event()/begin_battle() on whatever screen the player had already moved to once its tween
# finished) for the shape of bug this exists to prevent. battle_session above solves the same
# problem for _resolve_play() specifically (and also resets g.resolving, which this doesn't) —
# this is the general version for everything else.
var screen_generation := 0
# -1 (the default) means "disabled" — every begin_*_battle() function seeds SpiritCombat from
# _battle_seed() below instead of inlining Time.get_unix_time_from_system() itself, the same
# formula duplicated across 7 call sites (begin_battle, begin_boss_rush_battle,
# begin_curse_run_battle, begin_sandbox_battle, begin_abyss_battle, begin_world_event_battle,
# begin_phantom_arena) until this was added. A real player's shuffle and flavor-modifier roll
# differing every battle is intended, not a bug — but that same non-determinism produced two
# separately-diagnosed flakiness bugs in one session before either was traced back to this
# exact line (ui_smoke.gd's finishing-blow banner check, and visual_snapshots.gd's battle-
# screen capture — see AGENTS.md's Traps section for both). Set this to a fixed value before
# calling any begin_*_battle() function to make its shuffle, flavor modifier, and enemy count
# fully reproducible instead of hand-patching combat state after the fact per-test; never
# touched by real gameplay.
var test_seed_override := -1
# Same shape as test_seed_override above, for the OTHER wall-clock-driven non-determinism
# source in this codebase: "today" as a day-index, used by _current_day() below to roll the
# shop's daily stock/sale/rune/relic (game_shop_deck_screen.gd's _shop_period()/_shop_reset_at()),
# Daily Trial, Phantom Arena, and idle-harvest's fast-claim cooldown. Found the same way
# test_seed_override was: visual_snapshots.gd's shop-screen capture depends on _shop_period(),
# so its baseline silently bakes in whatever the real calendar day was on capture day and drifts
# out from under the Pixel-Diff gate the next time the date actually rolls over — a slower-
# motion version of the exact same "wall-clock content defeats a visual-diff threshold" bug
# already fixed for battles (see test_seed_override's own comment). -1 means "disabled" (real
# gameplay); set to a fixed day index before capturing/asserting anything day-rotation-dependent.
var test_day_override := -1
var loadout_tab := "equipment"
var pending_rewards: Dictionary = {}
var selected_card := -1
var advancing_to_reward := false
var pre_battle_health := 60
var in_abyss := false
var pending_boon_draft := false
var in_daily_trial := false
var in_daily_challenge := false
var in_weekly_challenge := false
var in_draft_battle := false
var in_boss_rush := false
var in_curse_run := false
var in_sandbox := false
var sandbox_stage := 0
var compendium_tab := "cards"
var camp_tab := "character"
var shop_tab := "curated"
var battle_speed := 1.0
const BATTLE_SPEED_OPTIONS: Array[float] = [1.0, 1.5, 2.0, 3.0, 4.0]
var auto_battle_active: bool = false
var auto_battle_stats: Dictionary = {"stages_cleared": 0, "gold_earned": 0}
# Kept deliberately conservative (vs. e.g. iOS Dynamic Type's much wider range) — every screen
# in this game was laid out and hand-verified assuming a fixed font size, so a large jump risks
# clipping text against a tightly-sized badge or card tile that nothing here re-flows for.
const TEXT_SCALE_OPTIONS: Array[float] = [0.9, 1.0, 1.1, 1.2]
var deck_filter_kind: String = "all"
var deck_filter_element: String = "all"
var deck_search_query: String = ""
var deck_tools_expanded: bool = false
var _deck_entry_snapshot: Array = []
var in_phantom_arena: bool = false
var in_world_event: bool = false
var in_ghost_arena: bool = false
# Set by game_camp_screen.gd's leaderboard-row duel button right before calling
# begin_ghost_arena_battle() — the identity/strength of whichever real leaderboard entry the
# player chose to duel. See content.ghost_arena_encounter()'s own comment for why this becomes
# a synthesized Encounter rather than a literal replay.
var ghost_arena_target: Dictionary = {}
var current_screen_name: String = "map"
var clipboard_cache: String = ""
var _back_action := Callable()
var _swipe_origin := Vector2.ZERO
var _swipe_tracking := false
var map_music: AudioStreamPlayer
var map_music_streams: Array[AudioStream] = []
var _current_map_biome_idx: int = -1
var _current_battle_stage_idx: int = -1
var battle_music: AudioStreamPlayer
var battle_tension_music: AudioStreamPlayer
var _music_fade_out_player: AudioStreamPlayer
var battle_music_streams: Array[AudioStream] = []
const MUSIC_HEADROOM_DB := -8.0
const MUSIC_SILENT_DB := -80.0
const MUSIC_CROSSFADE_SEC := 0.65
var _boss_phase_music_active: bool = false
var _low_hp_tension_active: bool = false
var _music_fade_tween: Tween = null
var _music_fade_gen: int = 0
var _tension_tween: Tween = null
var sfx_muted := false
var _shutting_down := false
var _sfx_pool: Array[AudioStreamPlayer] = []
var _sfx_pool_index: int = 0
var _sfx_delay_gen: int = 0
var _sfx_cache: Dictionary = {}
const SFX_POOL_SIZE := 8
const TONAL_SFX: Array[String] = [
	"battle_victory", "battle_defeat", "boss_phase2", "heal", "buff", "shield_gain",
	"resonance_combustion", "resonance_sunder", "resonance_fortify",
	"card_upgrade", "equip", "ultimate",
	"turn_start", "coin", "chest_open",
]
const STAMINA_OVERCAP_MAX := 150
static func _load_game_font() -> Font:
	return SpiritContent.load_body_font()

var font_cjk: Font = SpiritContent.load_body_font()
var font_display: Font = SpiritContent.load_display_font()

var _char_atlas_tex: Texture2D = null
var _card_atlas_1: Texture2D = null
var _card_atlas_2: Texture2D = null
var _road_texture: NoiseTexture2D = null
var _mote_texture: GradientTexture2D = null
var _hit_flash_shader: Shader = null
var _hero_volumetric_shader: Shader = null
var _card_foil_shader: Shader = null
var _ember_texture: GradientTexture2D = null
var _terrain_grain_texture: NoiseTexture2D = null
var _terrain_wash_cache: Dictionary = {}
var _radial_glow_cache: Dictionary = {}
var _atmosphere_vignette_tex: GradientTexture2D = null
var _map_pin_rune_tex: Texture2D = null
var _card_frame_border_tex: Texture2D = null
var _card_frame_cache: Dictionary = {}

func _get_card_frame_texture(rarity: String = "Common") -> Texture2D:
	if _card_frame_cache.has(rarity):
		return _card_frame_cache[rarity]
	var path := ""
	match rarity:
		"Starter": path = "res://assets/card_frame_starter.png"
		"Uncommon": path = "res://assets/card_frame_uncommon.png"
		"Rare": path = "res://assets/card_frame_rare.png"
		_: path = "res://assets/card_frame_common.png"
	if ResourceLoader.exists(path):
		var tex: Texture2D = load(path)
		if tex != null:
			_card_frame_cache[rarity] = tex
			return tex
	if _card_frame_border_tex == null:
		_card_frame_border_tex = load("res://assets/card_frame_golden_border.png")
	return _card_frame_border_tex

var _card_back_tex: Texture2D = null
var _localized_logo_cache: Dictionary = {}

func _get_localized_logo_texture() -> Texture2D:
	var key: String = "zh" if lang == "zh-Hans" else "en"
	if _localized_logo_cache.has(key) and _localized_logo_cache[key] != null:
		return _localized_logo_cache[key]
	var path: String = "res://assets/ui/spiritbound_logo_%s.png" % key
	var tex: Texture2D = load(path) if ResourceLoader.exists(path) else load("res://assets/ui/spiritbound_logo.png")
	_localized_logo_cache[key] = tex
	return tex

func _get_card_back_texture() -> Texture2D:
	if _card_back_tex == null and ResourceLoader.exists("res://assets/cards/card_back_default.png"):
		_card_back_tex = load("res://assets/cards/card_back_default.png")
	return _card_back_tex

var _map_tile_forest_tex: Texture2D = null
var _biome_textures: Array = []
var _chapter_map_cache: Dictionary = {}
var _icon_textures: Dictionary = {}
# Chapter waypoints are deterministic but not cheap to compute (a seeded RNG walk); they
# never change once generated, so cache per chapter for the life of the app.
var _map_waypoint_cache: Dictionary = {}

const BG = Color("071116")
const PANEL = Color("10242b")
const JADE = Color("83e4c1")
const EMBER = Color("ff9a4c")
const GOLD = Color("dab56e")
const TEXT = Color("f7f3e8")
const MUTED = Color("bdd0d0")
const BTN_ACTIVE_JADE = Color("164b46")
const BTN_PRIMARY_LACQUER = Color("85420d")
const BTN_BORDER_SLATE = Color("364a52")
const BATTLE_BACKGROUNDS = ["battle_arena_0.jpg","battle_arena_1.jpg","battle_arena_2.jpg","battle_arena_3.jpg","battle_arena_4.jpg"]

# The map is full-bleed: it spans the whole 390pt screen rather than sitting inside the
# page margins every other screen uses.
const MAP_WIDTH = 390.0
const BAND_HEIGHT = 844.0
# Keeps every stage pin clear of the screen edge and of the chapter plaque/fade at the top.
const ROAD_MARGIN_X = 62.0
const ROAD_TOP_CLEAR = 100.0
# Each chapter gets its own wash of colour so the terrain still reads as a distinct region.
const CHAPTER_TINTS = [
	Color(0.72,0.88,0.86), Color(0.95,0.78,0.55), Color(0.72,0.80,1.00), Color(0.80,0.86,0.92), Color(0.74,0.92,0.72),
	Color(0.68,0.90,0.95), Color(0.70,0.96,0.80), Color(0.88,0.82,0.98), Color(1.00,0.72,0.56), Color(0.98,0.86,0.62),
]

# Hand-picked to trace the actual painted trail/river/canyon-floor in each of the six
# chapter/biome backgrounds (assets/chapters/chapter_0..5.png, each exactly MAP_WIDTHxBAND_HEIGHT)
# at the five fixed stage heights below. One entry per biome, indexed by chapter % 6.
const BIOME_PATH_WAYPOINTS = [
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # forest
	[Vector2(195, 725), Vector2(235, 620), Vector2(175, 490), Vector2(205, 360), Vector2(240, 266)],  # ember canyon
	[Vector2(150, 775), Vector2(225, 710), Vector2(175, 560), Vector2(220, 445), Vector2(150, 305)],  # glacier
	[Vector2(195, 715), Vector2(215, 580), Vector2(220, 460), Vector2(180, 340), Vector2(240, 266)],  # celestial
	[Vector2(160, 810), Vector2(240, 710), Vector2(235, 570), Vector2(165, 440), Vector2(195, 266)],  # swamp
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # golden
]

# One entry per chapter (0-49), pixel-traced to the specific painted trail in each chapter's
# full-screen (390x844) background illustration, ascending from bottom (stage 1) to top (stage 5 / boss).
# Stage 5 (index 4) enforces y >= 266 (normal Boss) / y >= 274 (Great Boss chapters 9/19/29/39/49)
# so every boss pin keeps >= 25px vertical clearance below ChapterPlaque (y=120..166).
const CHAPTER_PATH_WAYPOINTS = [
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # chapter_0.png
	[Vector2(195, 725), Vector2(235, 620), Vector2(175, 490), Vector2(205, 360), Vector2(240, 266)],  # chapter_1.png
	[Vector2(150, 775), Vector2(225, 710), Vector2(175, 560), Vector2(220, 445), Vector2(150, 305)],  # chapter_2.png
	[Vector2(195, 715), Vector2(215, 580), Vector2(220, 460), Vector2(180, 340), Vector2(240, 266)],  # chapter_3.png
	[Vector2(160, 810), Vector2(240, 710), Vector2(235, 570), Vector2(165, 440), Vector2(195, 266)],  # chapter_4.png
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # chapter_5.png
	[Vector2(225, 715), Vector2(240, 580), Vector2(145, 470), Vector2(190, 350), Vector2(155, 266)],  # chapter_6.png
	[Vector2(195, 725), Vector2(155, 620), Vector2(215, 490), Vector2(185, 360), Vector2(150, 266)],  # chapter_7.png
	[Vector2(240, 775), Vector2(165, 710), Vector2(215, 560), Vector2(170, 445), Vector2(240, 305)],  # chapter_8.png
	[Vector2(195, 715), Vector2(175, 580), Vector2(170, 460), Vector2(210, 340), Vector2(150, 274)],  # chapter_9.png (Great Boss)
	[Vector2(230, 810), Vector2(150, 710), Vector2(155, 570), Vector2(225, 440), Vector2(195, 266)],  # chapter_10.png
	[Vector2(225, 715), Vector2(240, 580), Vector2(145, 470), Vector2(190, 350), Vector2(155, 266)],  # chapter_11.png
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # chapter_12.png
	[Vector2(195, 725), Vector2(235, 620), Vector2(175, 490), Vector2(205, 360), Vector2(240, 266)],  # chapter_13.png
	[Vector2(150, 775), Vector2(225, 710), Vector2(175, 560), Vector2(220, 445), Vector2(150, 305)],  # chapter_14.png
	[Vector2(195, 715), Vector2(215, 580), Vector2(220, 460), Vector2(180, 340), Vector2(240, 266)],  # chapter_15.png
	[Vector2(160, 810), Vector2(240, 710), Vector2(235, 570), Vector2(165, 440), Vector2(195, 266)],  # chapter_16.png
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # chapter_17.png
	[Vector2(225, 715), Vector2(240, 580), Vector2(145, 470), Vector2(190, 350), Vector2(155, 266)],  # chapter_18.png
	[Vector2(195, 725), Vector2(155, 620), Vector2(215, 490), Vector2(185, 360), Vector2(150, 274)],  # chapter_19.png (Great Boss)
	[Vector2(240, 775), Vector2(165, 710), Vector2(215, 560), Vector2(170, 445), Vector2(240, 305)],  # chapter_20.png
	[Vector2(195, 715), Vector2(175, 580), Vector2(170, 460), Vector2(210, 340), Vector2(150, 266)],  # chapter_21.png
	[Vector2(230, 810), Vector2(150, 710), Vector2(155, 570), Vector2(225, 440), Vector2(195, 266)],  # chapter_22.png
	[Vector2(225, 715), Vector2(240, 580), Vector2(145, 470), Vector2(190, 350), Vector2(155, 266)],  # chapter_23.png
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # chapter_24.png
	[Vector2(195, 725), Vector2(235, 620), Vector2(175, 490), Vector2(205, 360), Vector2(240, 266)],  # chapter_25.png
	[Vector2(150, 775), Vector2(225, 710), Vector2(175, 560), Vector2(220, 445), Vector2(150, 305)],  # chapter_26.png
	[Vector2(195, 715), Vector2(215, 580), Vector2(220, 460), Vector2(180, 340), Vector2(240, 266)],  # chapter_27.png
	[Vector2(160, 810), Vector2(240, 710), Vector2(235, 570), Vector2(165, 440), Vector2(195, 266)],  # chapter_28.png
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 274)],  # chapter_29.png (Great Boss)
	[Vector2(225, 715), Vector2(240, 580), Vector2(145, 470), Vector2(190, 350), Vector2(155, 266)],  # chapter_30.png
	[Vector2(195, 725), Vector2(155, 620), Vector2(215, 490), Vector2(185, 360), Vector2(150, 266)],  # chapter_31.png
	[Vector2(240, 775), Vector2(165, 710), Vector2(215, 560), Vector2(170, 445), Vector2(240, 305)],  # chapter_32.png
	[Vector2(195, 715), Vector2(175, 580), Vector2(170, 460), Vector2(210, 340), Vector2(150, 266)],  # chapter_33.png
	[Vector2(230, 810), Vector2(150, 710), Vector2(155, 570), Vector2(225, 440), Vector2(195, 266)],  # chapter_34.png
	[Vector2(225, 715), Vector2(240, 580), Vector2(145, 470), Vector2(190, 350), Vector2(155, 266)],  # chapter_35.png
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # chapter_36.png
	[Vector2(195, 725), Vector2(235, 620), Vector2(175, 490), Vector2(205, 360), Vector2(240, 266)],  # chapter_37.png
	[Vector2(150, 775), Vector2(225, 710), Vector2(175, 560), Vector2(220, 445), Vector2(150, 305)],  # chapter_38.png
	[Vector2(195, 715), Vector2(215, 580), Vector2(220, 460), Vector2(180, 340), Vector2(240, 274)],  # chapter_39.png (Great Boss)
	[Vector2(160, 810), Vector2(240, 710), Vector2(235, 570), Vector2(165, 440), Vector2(195, 266)],  # chapter_40.png
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # chapter_41.png
	[Vector2(225, 715), Vector2(240, 580), Vector2(145, 470), Vector2(190, 350), Vector2(155, 266)],  # chapter_42.png
	[Vector2(195, 725), Vector2(155, 620), Vector2(215, 490), Vector2(185, 360), Vector2(150, 266)],  # chapter_43.png
	[Vector2(240, 775), Vector2(165, 710), Vector2(215, 560), Vector2(170, 445), Vector2(240, 305)],  # chapter_44.png
	[Vector2(195, 715), Vector2(175, 580), Vector2(170, 460), Vector2(210, 340), Vector2(150, 266)],  # chapter_45.png
	[Vector2(230, 810), Vector2(150, 710), Vector2(155, 570), Vector2(225, 440), Vector2(195, 266)],  # chapter_46.png
	[Vector2(225, 715), Vector2(240, 580), Vector2(145, 470), Vector2(190, 350), Vector2(155, 266)],  # chapter_47.png
	[Vector2(165, 715), Vector2(150, 580), Vector2(245, 470), Vector2(200, 350), Vector2(235, 266)],  # chapter_48.png
	[Vector2(195, 725), Vector2(235, 620), Vector2(175, 490), Vector2(205, 360), Vector2(240, 274)],  # chapter_49.png (Great Boss)
]

const CHAR_KEYS = {
	"fox": Vector2i(0, 0),
	"sentinel": Vector2i(1, 0),
	"lanternstone": Vector2i(2, 0),
	"runebound": Vector2i(0, 1),
	"embercliff": Vector2i(1, 1),
	"mountainHeart": Vector2i(2, 1),
	"runeShard": Vector2i(0, 2),
	"ashRaven": Vector2i(1, 2),
	"forgeSpark": Vector2i(2, 2),
}

const CARD_ATLAS_1_POS = {
	"moonfang": Vector2i(0, 0),
	"renewal": Vector2i(1, 0),
	"spiritCurrent": Vector2i(0, 1),
	"ashRecall": Vector2i(1, 1),
	# No new bitmap art exists for these — reused slots follow the same pattern the rest
	# of the deck already uses (several cards already share one atlas cell).
	"ironHide": Vector2i(0, 0),
	"steadyPulse": Vector2i(1, 0),
	"shatterGuard": Vector2i(0, 1),
	"ironWill": Vector2i(1, 1),
	"wardBreaker": Vector2i(0, 0),
	"stormcaller": Vector2i(1, 0),
	"spiritNova": Vector2i(0, 1),
}

const CARD_ATLAS_2_POS = {
	"emberClaw": Vector2i(0, 0),
	"mirrorWard": Vector2i(1, 0),
	"wildSpark": Vector2i(0, 1),
	"foxBlessing": Vector2i(1, 1),
	"stoneBreaker": Vector2i(0, 0),
	"calmWard": Vector2i(1, 0),
	"spiritLance": Vector2i(0, 1),
	"cinderHex": Vector2i(1, 1),
	"stormArc": Vector2i(0, 1),
	"soulBrand": Vector2i(0, 0),
	"twinMoon": Vector2i(1, 0),
	"finalFlare": Vector2i(1, 1),
	"mountainSeal": Vector2i(1, 0),
	"worldFlame": Vector2i(0, 0),
	"embercoal": Vector2i(0, 0),
	"emberVow": Vector2i(1, 0),
	"mendingWard": Vector2i(0, 1),
	"piercingBolt": Vector2i(1, 1),
	"phoenixEdge": Vector2i(0, 0),
	"titanForm": Vector2i(1, 0),
	"moltenCore": Vector2i(0, 1),
}

func _card_upgrade_gold_cost(base_cost: int) -> int:
	if profile != null and profile.get("relics", []).has("goldenAbacus"):
		return maxi(1, int(round(float(base_cost) * 0.75)))
	return base_cost

func _apply_hex_dui_spoils(amount: int) -> int:
	if amount > 0 and profile != null and str(profile.get("active_hexagram", "")) == "hex_dui":
		return int(round(float(amount) * 1.2))
	return amount

func _active_hero_skin_tint(hero_class_id: String = "") -> Color:
	var h_id: String = hero_class_id if not hero_class_id.is_empty() else str(profile.get("hero_class", "fox_spirit"))
	var skin_id: String = str(profile.get("hero_skins", {}).get(h_id, "default"))
	if skin_id.is_empty() or skin_id == "default":
		return Color.WHITE
	var raw_skins: Array = SpiritContent.HERO_SKINS.get(h_id, [])
	for sk in raw_skins:
		if sk is Dictionary and str(sk.get("id", "")) == skin_id:
			var hex_str: String = str(sk.get("color", ""))
			if not hex_str.is_empty():
				return Color.WHITE.lerp(Color(hex_str), 0.45)
	return Color.WHITE

func _leaderboard_char_id(hero_id: String) -> String:
	var k: String = hero_id.strip_edges().to_lower()
	if k == "fox_spirit" or k.begins_with("fox"): return "fox_spirit"
	if k == "stone_sentinel" or k.begins_with("sentinel") or k.begins_with("ironclad") or k.begins_with("stone"): return "stone_sentinel"
	if k == "shadow_stalker" or k.begins_with("stalker") or k.begins_with("shadow"): return "shadow_stalker"
	if k == "miasma_witch" or k.begins_with("miasma"): return "miasma_witch"
	if k == "crane" or k == "phoenix": return k
	return "fox_spirit"

func _hero_portrait_key(char_id: String) -> String:
	var k: String = char_id.strip_edges().to_lower()
	match k:
		"fox_spirit", "fox", "hero_fox_spirit": return "hero_fox_spirit"
		"stone_sentinel", "sentinel", "ironclad", "ironclad_sentinel", "hero_stone_sentinel": return "hero_stone_sentinel"
		"shadow_stalker", "stalker", "shadow", "hero_shadow_stalker": return "hero_shadow_stalker"
		"miasma_witch", "miasma", "hero_miasma_witch": return "hero_miasma_witch"
	return ""

func _get_character_texture(key: String) -> Texture2D:
	# Standalone portraits (monsters or heroes outside the 3x3 atlas) take priority
	var monster_path := "res://assets/characters/monsters/%s.png" % key
	if ResourceLoader.exists(monster_path):
		return load(monster_path)
	var standalone_path := "res://assets/characters/%s.png" % key
	if ResourceLoader.exists(standalone_path):
		return load(standalone_path)
	if not CHAR_KEYS.has(key):
		var hero_key := _hero_portrait_key(key)
		if not hero_key.is_empty():
			var hero_path := "res://assets/characters/%s.png" % hero_key
			if ResourceLoader.exists(hero_path):
				return load(hero_path)
	if _char_atlas_tex == null:
		_char_atlas_tex = load("res://assets/characters/character-atlas-v3.png")
	if not CHAR_KEYS.has(key):
		key = "runebound"
	var coord: Vector2i = CHAR_KEYS[key]
	var atlas := AtlasTexture.new()
	atlas.atlas = _char_atlas_tex
	var cell_w := float(_char_atlas_tex.get_width()) / 3.0
	var cell_h := float(_char_atlas_tex.get_height()) / 3.0
	atlas.region = Rect2(coord.x * cell_w, coord.y * cell_h, cell_w, cell_h)
	return atlas

func _art_key_for_enemy(enemy: Dictionary) -> String:
	var art_str: String = str(enemy.get("art", ""))
	var raw_key: String = str(enemy.get("art_key", ""))
	if bool(enemy.get("is_ghost", false)):
		var ghost_src: String = raw_key if not raw_key.is_empty() else art_str
		var ghost_hero_key := _hero_portrait_key(ghost_src)
		if not ghost_hero_key.is_empty() and ResourceLoader.exists("res://assets/characters/%s.png" % ghost_hero_key):
			return ghost_hero_key
	if not raw_key.is_empty():
		var norm_key: String = raw_key
		if norm_key.contains("/") or norm_key.contains("."):
			norm_key = norm_key.get_file().get_basename()
		if norm_key == "sentinel-v1":
			norm_key = "sentinel"
		return norm_key
	if not art_str.is_empty():
		var base_art := art_str.get_file().get_basename()
		if base_art == "sentinel-v1":
			base_art = "sentinel"
		if ResourceLoader.exists("res://assets/characters/monsters/%s.png" % base_art):
			return base_art
		if ResourceLoader.exists("res://assets/characters/%s.png" % base_art) and not base_art.begins_with("hero_"):
			return base_art
	if art_str.contains("lanternstone"): return "lanternstone"
	if art_str.contains("runebound"): return "runebound"
	if art_str.contains("embercliff"): return "embercliff"
	if art_str.contains("mountain") or art_str.contains("heart"): return "mountainHeart"
	if art_str.contains("raven"): return "ashRaven"
	if art_str.contains("shard"): return "runeShard"
	if art_str.contains("spark"): return "forgeSpark"
	var name_str: String = str(enemy.get("name", ""))
	if name_str.contains("提灯"): return "lanternstone"
	if name_str.contains("巨像"): return "runebound"
	if name_str.contains("烬崖"): return "embercliff"
	if name_str.contains("山岳"): return "mountainHeart"
	if name_str.contains("乌鸦") or name_str.contains("鸦") or name_str.contains("随从"): return "ashRaven"
	if name_str.contains("残片") or name_str.contains("晶石"): return "runeShard"
	if name_str.contains("火花") or name_str.contains("火精"): return "forgeSpark"
	return "m_s001"

func _get_card_texture(card_id: String) -> Texture2D:
	var direct_png := "res://assets/cards/%s.png" % card_id
	if ResourceLoader.exists(direct_png):
		return load(direct_png)
	var direct_jpg := "res://assets/cards/%s.jpg" % card_id
	if ResourceLoader.exists(direct_jpg):
		return load(direct_jpg)
	if CARD_ATLAS_1_POS.has(card_id):
		if _card_atlas_1 == null: _card_atlas_1 = load("res://assets/cards/new-cards-atlas.jpg")
		var coord: Vector2i = CARD_ATLAS_1_POS[card_id]
		var atlas := AtlasTexture.new()
		atlas.atlas = _card_atlas_1
		var cell_size := Vector2(_card_atlas_1.get_width(), _card_atlas_1.get_height()) / Vector2(2.0, 2.0)
		atlas.region = Rect2(Vector2(coord) * cell_size, cell_size)
		return atlas
	elif CARD_ATLAS_2_POS.has(card_id):
		if _card_atlas_2 == null: _card_atlas_2 = load("res://assets/cards/new-cards-atlas-2.jpg")
		var coord: Vector2i = CARD_ATLAS_2_POS[card_id]
		var atlas := AtlasTexture.new()
		atlas.atlas = _card_atlas_2
		var cell_size := Vector2(_card_atlas_2.get_width(), _card_atlas_2.get_height()) / Vector2(2.0, 2.0)
		atlas.region = Rect2(Vector2(coord) * cell_size, cell_size)
		return atlas
	else:
		if _card_atlas_1 == null: _card_atlas_1 = load("res://assets/cards/new-cards-atlas.jpg")
		var atlas := AtlasTexture.new()
		atlas.atlas = _card_atlas_1
		atlas.region = Rect2(0, 0, float(_card_atlas_1.get_width()) / 2.0, float(_card_atlas_1.get_height()) / 2.0)
		return atlas


func t(key: String) -> String:
	return content.ui(key, lang)

func tf(key: String, args) -> String:
	if args is Array:
		return content.ui(key, lang) % args
	return content.ui(key, lang) % [args]

func _enemy_name(enemy: Dictionary) -> String:
	if lang == "en":
		return str(enemy.get("name_en", enemy.get("name", t("ui.enemy_default_name"))))
	return str(enemy.get("name", t("ui.enemy_default_name")))

func _card_name(card_data: Dictionary, fallback_id := "") -> String:
	if card_data.has("nameKey") and not str(card_data.nameKey).is_empty():
		return content.text(str(card_data.nameKey), lang)
	return str(card_data.get("name_en" if lang == "en" else "name", fallback_id))

func _equip_name(item: Dictionary) -> String:
	return content.equip_name(item, lang)

func _equip_detail(item: Dictionary) -> String:
	return content.equip_detail(item, lang)

func _rune_name(rune: Dictionary) -> String:
	return content.rune_name(rune, lang)

func _rune_detail(rune: Dictionary) -> String:
	return content.rune_detail(rune, lang)

func _relic_name(item: Dictionary) -> String:
	return content.relic_name(item, lang)

func _relic_detail(item: Dictionary) -> String:
	return content.relic_detail(item, lang)

func _relic_resonance_name(res: Dictionary) -> String:
	return content.relic_resonance_name(res, lang)

func _relic_resonance_detail(res: Dictionary) -> String:
	return content.relic_resonance_detail(res, lang)

func _computed_max_hp() -> int:
	return SpiritSave.compute_profile_max_hp(profile, content, true)



# Composition objects are constructed here, not in _ready(), because test_runner.gd
# instantiates this script's scene directly (scn.instantiate()) without adding it to the
# tree to test pure functions like _card_build_score() in isolation — _ready() never fires
# for a node that's never added as a child, but _init() always runs at construction time.
func _init() -> void:
	_map_screen = MapScreen.new(self)
	_battle_screen = BattleScreen.new(self)
	_rewards_screen = RewardsScreen.new(self)
	_shop_deck_screen = ShopDeckScreen.new(self)
	_camp_screen = CampScreen.new(self)

func _sync_custom_cards_from_profile() -> void:
	content.clear_custom_cards()
	if profile != null and profile.get("fused_cards") is Dictionary:
		for fc_id in profile.fused_cards:
			var fc_raw: Variant = profile.fused_cards[fc_id]
			if fc_raw is Dictionary:
				content.register_custom_card(fc_raw)

func _ready() -> void:
	set_process_input(true)
	# Crash-adjacent logging (Docs/LAUNCH_READINESS.md Section 3): records the session-start
	# marker, and uploads the previous session's log tail if that session didn't exit cleanly.
	# Headless (the test runner) is skipped inside LogService itself — see its begin_session().
	LogService.begin_session(self)
	# Billing plugin hand-off (Docs/LAUNCH_READINESS.md Section 2). A no-op until a Godot
	# billing plugin is vendored AND named in project.godot's
	# spiritbound/purchase/provider_candidates setting — see PurchaseService.bootstrap_provider().
	# Without this the Buy / Restore buttons could never work even after the plugin shipped,
	# because nothing ever registered it with PurchaseService.
	PurchaseService.bootstrap_provider()
	profile = SpiritSave.load_profile(content)
	_sync_custom_cards_from_profile()
	_track_return_days()
	lang = str(profile.get("language", "zh-Hans"))
	battle_speed = clampf(float(profile.get("battle_speed", 1.0)), 1.0, 4.0)
	_apply_performance_settings()
	muted = bool(profile.get("music_muted", false))
	sfx_muted = bool(profile.get("sfx_muted", false))
	_build_audio()
	_ensure_quests_current()
	_ensure_daily_trial_current()
	_ensure_weekly_challenge_current()
	_ensure_world_event_current()
	_ensure_login_reward_current()
	# Coming to the foreground cancels every pending reminder: there is no reason to notify
	# someone about a reset while they are already looking at the game. The matching reschedule
	# happens on the way out — see _notification() below.
	SpiritNotify.cancel_all()
	# Idempotent; iOS only ever shows the system permission sheet once. Called here rather than
	# lazily at the first reschedule so the prompt lands on launch, not on app close.
	SpiritNotify.request_permission()
	var should_play_intro := not bool(profile.get("intro_seen", false)) and DisplayServer.get_name() != "headless"
	if should_play_intro:
		play_intro_cutscene(func():
			profile.intro_seen = true
			SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))
			# Fires on both "watched" and "skipped" (the cutscene is skippable). The split that
			# matters is intro_completed vs account_setup_shown: reaching the name prompt at all is
			# what a skip rate would otherwise hide.
			LogService.event(LogService.EV_INTRO_COMPLETED, {}, self)
			if DisplayServer.get_name() == "headless":
				if SpiritSave.has_account_name(profile): show_map()
				else: show_account_setup()
			else:
				show_title_screen()
		)
	else:
		if DisplayServer.get_name() == "headless":
			if SpiritSave.has_account_name(profile): show_map()
			else: show_account_setup()
		else:
			show_title_screen()
	if DisplayServer.get_name() != "headless" and SpiritAuth.has_pending_oauth_callback():
		call_deferred("_consume_pending_oauth_on_launch")

func _consume_pending_oauth_on_launch() -> void:
	if not is_inside_tree():
		return
	SpiritAuth.consume_pending_oauth_callback(self, func(ok: bool, _p: String):
		if ok and is_inside_tree():
			show_map()
	)

const DAY_SECONDS := 86400
const WEEK_SECONDS := 604800
# Phase 9 — World Events: a 4-week rotation per the plan's own "Local Deterministic Calendar"
# spec, one period longer than WEEK_SECONDS for exactly the reason DAY_SECONDS/WEEK_SECONDS
# already exist separately — each mode's own natural cadence gets its own named constant.
const MONTH_SECONDS := 28 * DAY_SECONDS

# Rerolls whichever list has aged past its period. period_seed is the period index itself
# (today's day number, this week's week number) so every reroll for the same period is
# identical — rerolling never happens more than once per period no matter how often this
# is called, since the new reset_at always lands in the future until the period elapses.
func _ensure_quests_current() -> void:
	var now := int(Time.get_unix_time_from_system())
	var changed := false
	if now >= int(profile.get("daily_reset_at", 0)):
		var day: int = now / DAY_SECONDS
		profile.daily_quests = content.roll_quests(SpiritContent.DAILY_QUESTS, 3, day)
		profile.daily_reset_at = (day + 1) * DAY_SECONDS
		changed = true
	if now >= int(profile.get("weekly_reset_at", 0)):
		var week: int = now / WEEK_SECONDS
		profile.weekly_quests = content.roll_quests(SpiritContent.WEEKLY_QUESTS, 3, 1000000 + week)
		profile.weekly_reset_at = (week + 1) * WEEK_SECONDS
		changed = true
	if changed: SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))

# Same day-boundary rule as quests above: whichever day index the trial record was rolled
# for, once "now" moves past it the run resets to stage 0 — lifetime badges/best_stage are
# untouched, only the in-progress run.
func _ensure_daily_trial_current() -> void:
	var day: int = _current_day()
	var previous: Dictionary = profile.get("daily_trial_record", {})
	if int(previous.get("day", -1)) != day:
		var prev_day: int = int(previous.get("day", -1))
		var prev_stage: int = int(previous.get("stage", 0))
		var streak: int = int(previous.get("streak", 0))
		if prev_day == day - 1:
			if prev_stage < SpiritContent.DAILY_TRIAL_STAGES: streak = 0
		elif prev_day != -1:
			streak = 0
		# E1: one history entry per day actually played (prev_day == -1 means there was no
		# real previous day to record — a brand-new save, not a completed trial), capped so
		# the trend chart's data can't grow without bound over months of play.
		var history: Array = previous.get("history", []).duplicate()
		if prev_day != -1:
			history.append({"day": prev_day, "stage": prev_stage})
			if history.size() > SpiritContent.DAILY_TRIAL_HISTORY_LIMIT:
				history = history.slice(history.size() - SpiritContent.DAILY_TRIAL_HISTORY_LIMIT)
		profile.daily_trial_record = {
			"day": day,
			"stage": 0,
			"badges": int(previous.get("badges", 0)),
			"best_stage": int(previous.get("best_stage", 0)),
			"streak": streak,
			"streak_claimed": previous.get("streak_claimed", []).duplicate(),
			"history": history
		}
		SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))

# B3: same day-boundary-reset shape as the Daily Trial above, but keyed to WEEK_SECONDS so it
# resets once a week instead of once a day — lifetime badges/best_stage carry over, only the
# in-progress run resets.
func _ensure_weekly_challenge_current() -> void:
	var week: int = int(Time.get_unix_time_from_system()) / WEEK_SECONDS
	var previous: Dictionary = profile.get("weekly_challenge_record", {})
	if int(previous.get("week", -1)) != week:
		profile.weekly_challenge_record = {
			"week": week,
			"stage": 0,
			"badges": int(previous.get("badges", 0)),
			"best_stage": int(previous.get("best_stage", 0)),
		}
		SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))

# Phase 9: unlike Daily Trial/Weekly Challenge, a World Event has nothing to "roll" — which
# event is active is a pure function of the period index (content.world_event_for_period()), so
# the only state this resets is "has this period's one-time badge bonus been claimed yet."
# Historical badges (profile.world_event_record.badges) always carry over across periods.
func _ensure_world_event_current() -> void:
	var period: int = int(Time.get_unix_time_from_system()) / MONTH_SECONDS
	var previous: Dictionary = profile.get("world_event_record", {})
	if int(previous.get("period", -1)) != period:
		profile.world_event_record = {
			"period": period,
			"claimed": false,
			"badges": previous.get("badges", []).duplicate(),
		}
		SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))

# Rolling weekly login reward: a new week resets the tally, and today's day index is recorded
# at most once (calling this repeatedly in one session, e.g. once per _ready(), must not let a
# player "log in" more than once for the same calendar day). Deliberately never resets on a
# missed day mid-week — see content.gd's LOGIN_REWARD_TIERS comment for why a hard streak
# reset is the wrong shape here.
func _ensure_login_reward_current() -> void:
	var now := int(Time.get_unix_time_from_system())
	var week: int = now / WEEK_SECONDS
	var today: int = now / DAY_SECONDS
	var record: Dictionary = profile.get("login_reward", {})
	if int(record.get("week", -1)) != week:
		record = {"week": week, "days": [], "claimed": []}
	var days: Array = record.get("days", [])
	if not days.has(today):
		days.append(today)
		record.days = days
		profile.login_reward = record
		SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))
	else:
		profile.login_reward = record

func _claim_login_reward(tier_index: int) -> void:
	if tier_index < 0 or tier_index >= SpiritContent.LOGIN_REWARD_TIERS.size(): return
	var tier: Dictionary = SpiritContent.LOGIN_REWARD_TIERS[tier_index]
	var record: Dictionary = profile.get("login_reward", {"days": [], "claimed": []})
	var days_logged: int = record.get("days", []).size()
	if days_logged < int(tier.days): return
	var claimed: Array = record.get("claimed", [])
	if claimed.has(int(tier.days)): return
	claimed.append(int(tier.days))
	record.claimed = claimed
	profile.login_reward = record
	profile.gold += int(tier.reward)
	SpiritSave.write(profile)
	play_sfx("coin", 0.04, -1.5)
	_toast(tf("ui.login_reward_claimed_toast", int(tier.reward)), GOLD)
	show_quests()

# Drives the red notification dot on the camp/quest entry point — true the moment any daily
# or weekly quest, or a login reward tier, is complete and waiting on its reward, same as the
# claim buttons inside.
func _battle_delay(seconds: float) -> float:
	var mult: float = 2.0 if bool(profile.get("fast_combat", false)) else 1.0
	return seconds / (battle_speed * mult)

func trigger_haptic(kind: String) -> void:
	_haptic(kind)

func _haptic(kind: String) -> void:
	if not bool(profile.get("haptics_enabled", true)): return
	match kind:
		"selection": Input.vibrate_handheld(8)
		"tap": Input.vibrate_handheld(12)
		"card_drag": Input.vibrate_handheld(14)
		"medium": Input.vibrate_handheld(28)
		"shield": Input.vibrate_handheld(25)
		"hit": Input.vibrate_handheld(40)
		"heavy": Input.vibrate_handheld(75)
		"crit":
			Input.vibrate_handheld(75)
			if is_inside_tree() and get_tree():
				get_tree().create_timer(0.08, true, false, true).timeout.connect(func():
					if is_instance_valid(self) and bool(profile.get("haptics_enabled", true)):
						Input.vibrate_handheld(85)
				)
		"lethal":
			Input.vibrate_handheld(85)
			if is_inside_tree() and get_tree():
				get_tree().create_timer(0.1, true, false, true).timeout.connect(func():
					if is_instance_valid(self) and bool(profile.get("haptics_enabled", true)):
						Input.vibrate_handheld(100)
				)
		_: Input.vibrate_handheld(15)

func get_max_allowed_speed() -> float:
	var unl: int = int(profile.get("unlocked", 0))
	if unl >= 15:
		return 4.0
	elif unl >= 10:
		return 3.0
	elif unl >= 5:
		return 2.0
	else:
		return 1.0

func _cycle_speed(max_allowed_speed: float = 0.0) -> void:
	var options: Array[float] = BATTLE_SPEED_OPTIONS
	var is_constrained := false
	if max_allowed_speed > 0.0:
		var eff_max: float = maxf(max_allowed_speed, battle_speed)
		if eff_max >= 4.0:
			options = BATTLE_SPEED_OPTIONS
		elif eff_max >= 3.0:
			options = [1.0, 2.0, 3.0]
			is_constrained = true
		elif eff_max >= 2.0:
			options = [1.0, 2.0]
			is_constrained = true
		else:
			options = [1.0]
			is_constrained = true

	var idx: int = -1
	for i in range(options.size()):
		if is_equal_approx(battle_speed, options[i]):
			idx = i
			break
	if idx < 0:
		idx = 0
	idx = (idx + 1) % options.size()
	battle_speed = options[idx]
	profile.battle_speed = battle_speed
	_write_profile_if_progressed()
	_haptic("light")

	if is_constrained and idx == 0 and options.size() > 1:
		if max_allowed_speed < 3.0:
			_toast(t("ui.speed_hint_ch3"), MUTED)
		elif max_allowed_speed < 4.0:
			_toast(t("ui.speed_hint_ch4"), MUTED)
	var speed_label: String = "✦4x" if battle_speed >= 4.0 else ((str(int(battle_speed)) if battle_speed == float(int(battle_speed)) else str(battle_speed)) + "x")
	var speed_btn: Button = root.find_child("SpeedToggle", true, false) as Button if root != null and is_instance_valid(root) else null
	if speed_btn != null and is_instance_valid(speed_btn):
		_clear_locked_button_content(speed_btn)
		speed_btn.text = speed_label
		var speed_color: Color = JADE
		if battle_speed >= 4.0: speed_color = Color("a855f7")
		elif battle_speed >= 3.0: speed_color = EMBER
		elif battle_speed >= 2.0: speed_color = GOLD
		speed_btn.add_theme_color_override("font_color", speed_color)
		speed_btn.pivot_offset = speed_btn.size / 2.0
		var tw := speed_btn.create_tween()
		tw.tween_property(speed_btn, "scale", Vector2(1.22, 1.22), 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(speed_btn, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	elif is_inside_tree() and combat != null:
		show_battle()
	if auto_battle_active and not resolving and combat != null and combat.state.phase == "player":
		_battle_screen._maybe_step_auto_battle()


func _pass_turn() -> void:
	if combat == null or combat.state.phase != "player" or resolving or not is_inside_tree(): return
	resolving = true
	var session: int = battle_session
	_toast(t("ui.no_playable"))
	await get_tree().create_timer(_battle_delay(0.65)).timeout
	if not is_inside_tree() or session != battle_session: return
	if combat == null or combat.state.phase != "player":
		resolving = false
		return
	await _enemy_turn()

# Keywords that may appear on cards and warrant a tap-to-explain tooltip.
const KEYWORD_KEYS: Array[String] = [
	"damage", "shield", "heal", "draw", "burn", "focus", "vulnerable",
	"weak", "strength", "pierce", "cleave", "critical", "stun", "energy",
	"echo", "siphon", "resonance", "poison",
	"boomerang", "reverb", "overload",
]

# Bumps progress on every not-yet-complete quest of this type in both lists. Called from
# the same real signals the rest of the game already fires — a card played, a chest
# opened, a purchase made — rather than anything invented just for quests.
func _advance_quest(quest_type: String, amount: int) -> void:
	if amount <= 0: return
	# A permanent running total alongside the period-scoped quest progress below — this is
	# the only hook lifetime achievement stats need, since every real gameplay signal that
	# matters (a win, damage dealt, a chest opened, a purchase) already flows through here.
	if not profile.get("lifetime_stats") is Dictionary: profile.lifetime_stats = {}
	profile.lifetime_stats[quest_type] = int(profile.lifetime_stats.get(quest_type, 0)) + amount
	var any_completed := false
	for list_name in ["daily_quests", "weekly_quests"]:
		var list: Array = profile.get(list_name, [])
		for q in list:
			if str(q.get("type", "")) != quest_type or bool(q.get("claimed", false)): continue
			var target := int(q.get("target", 0))
			var before := int(q.get("progress", 0))
			if before >= target: continue
			q.progress = mini(target, before + amount)
			if int(q.progress) >= target and before < target: any_completed = true
	SpiritSave.write(profile)
	if any_completed: _toast(t("ui.quest_ready_toast"), GOLD)
	_refresh_achievements()

# Achievement progress readers, one per ACHIEVEMENTS "kind" — most kinds just read an existing
# permanent profile field directly (nothing to duplicate), "stat" is the one kind backed by
# the lifetime_stats counter _advance_quest() maintains above.
func _achievement_progress(ach: Dictionary) -> int:
	match str(ach.get("kind", "stat")):
		"stat": return int(profile.get("lifetime_stats", {}).get(str(ach.get("stat", "")), 0))
		"mastery_level":
			var best := 0
			for hero_id in profile.get("hero_masteries", {}):
				var xp: int = int(profile.hero_masteries[hero_id].get("xp", 0))
				best = maxi(best, content.mastery_level_for_xp(xp))
			return best
		"abyss_floor": return int(profile.get("abyss_record", 0))
		"daily_trial_badges": return int(profile.get("daily_trial_record", {}).get("badges", 0))
		"compendium_percent":
			var totals: Vector2i = _compendium_totals()
			return int(round(100.0 * float(totals.x) / maxf(1.0, float(totals.y))))
		"relic_count": return profile.get("relics", []).size()
		"card_collection": return profile.get("collection", {}).size()
		"samsara_count": return int(profile.get("samsara_count", 0))
		_: return 0

# Unlocks are permanent and one-time: once achievements_unlocked[id] is true it never gets
# re-evaluated, so a stat that could ever regress (nothing currently does) can't un-toast.
func _refresh_achievements() -> void:
	if not profile.get("achievements_unlocked") is Dictionary: profile.achievements_unlocked = {}
	var changed := false
	for ach in SpiritContent.ACHIEVEMENTS:
		var id: String = str(ach.id)
		if bool(profile.achievements_unlocked.get(id, false)): continue
		if _achievement_progress(ach) >= int(ach.target):
			profile.achievements_unlocked[id] = true
			changed = true
			_toast(tf("ui.achievement_unlocked_toast", content.ui(ach.nameKey, lang)), GOLD)
	if changed:
		SpiritSave.write(profile)
		play_sfx("buff", 0.0, -1.0)

func _claim_quest(list_name: String, quest_id: String) -> void:
	var list: Array = profile.get(list_name, [])
	for q in list:
		if str(q.get("id", "")) != quest_id: continue
		if bool(q.get("claimed", false)) or int(q.get("progress", 0)) < int(q.get("target", 0)): return
		q.claimed = true
		profile.gold += int(q.get("reward", 0))
		var pass_xp := 300 if list_name == "weekly_quests" else 100
		play_sfx("coin", 0.04, -1.5)
		_add_season_xp(pass_xp, true)
		SpiritSave.write(profile)
		_toast(tf("ui.quest_claimed_toast", int(q.get("reward", 0))), GOLD)
		show_quests()
		return

func _add_season_xp(amount: int, defer_levelup_sfx: bool = false) -> void:
	if not profile.get("season_pass") is Dictionary:
		profile.season_pass = {"season_id":1, "season_name":"灵火初醒", "xp":0, "claimed_free":[], "claimed_premium":[], "is_premium":false}
	var sp: Dictionary = profile.season_pass
	var current_xp: int = int(sp.get("xp", 0))
	var old_lvl: int = SpiritContent.season_pass_level_for_xp(current_xp)
	current_xp += amount
	sp.xp = current_xp
	var new_lvl: int = SpiritContent.season_pass_level_for_xp(current_xp)
	sp.level = new_lvl
	if new_lvl > old_lvl:
		_toast(tf("ui.season_pass_levelup", new_lvl), GOLD)
		if defer_levelup_sfx:
			play_sfx_delayed("buff", 0.16, 0.0, -1.0)
		else:
			play_sfx("buff", 0.0, -1.0)
	SpiritSave.write(profile)

# Shared by every place a Draft Arena run ends: _abandon_draft() (CampScreen), the
# DRAFT_WIN_CAP Grand Champion ending (RewardsScreen's _grant_stage_rewards()), and the
# DRAFT_LOSS_CAP ending (BattleScreen's _leave_battle()). All three must reset the same
# fields or the next run inherits a stale round/deck/current_pool from the run that just
# finished — see AGENTS.md's Draft Arena section for the corruption this used to cause.
func _reset_draft_run() -> void:
	var draft: Dictionary = profile.get("draft_arena", {})
	draft.active = false
	draft.round = 1
	draft.deck = []
	draft.current_pool = []
	draft.wins = 0
	draft.losses = 0
	profile.draft_arena = draft
	SpiritSave.write(profile)

func show_title_screen() -> void:
	current_screen_name = "title"
	_close_settings()
	_close_auth_modal()
	_clear()
	_play_music(false)

	_add_screen_atmosphere(GOLD, "lantern-marsh-v1.jpg", 0.36)

	var page := _create_scrollable_page(6)
	page.alignment = BoxContainer.ALIGNMENT_CENTER

	# Fox spirit crest grounded inside sculpted circular ink-jade medallion
	var crest_wrap := Control.new()
	crest_wrap.name = "TitleCrestWrap"
	crest_wrap.custom_minimum_size = Vector2(72, 68)
	crest_wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	crest_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var crest_medallion := Panel.new()
	crest_medallion.name = "TitleCrestMedallion"
	crest_medallion.custom_minimum_size = Vector2(64, 64)
	crest_medallion.size = crest_medallion.custom_minimum_size
	crest_medallion.position = Vector2(4, 2)
	crest_medallion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var med_style := _panel(Color("0a171c", 0.92), 32, GOLD)
	med_style.set_border_width_all(2)
	crest_medallion.add_theme_stylebox_override("panel", med_style)
	crest_wrap.add_child(crest_medallion)
	var crest_halo := TextureRect.new()
	crest_halo.name = "TitleCrestHalo"
	crest_halo.texture = _get_radial_glow_texture(
		"crest_jade_halo",
		Color(0.37, 0.85, 0.72, 0.42),
		Color(0.20, 0.58, 0.50, 0.16),
		Color(0.08, 0.25, 0.24, 0.0),
		64
	)
	crest_halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crest_halo.stretch_mode = TextureRect.STRETCH_SCALE
	crest_halo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crest_halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crest_medallion.add_child(crest_halo)
	var crest := TextureRect.new()
	crest.texture = _get_character_texture("fox")
	crest.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crest.offset_left = 6; crest.offset_top = 6
	crest.offset_right = -6; crest.offset_bottom = -6
	crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crest_medallion.add_child(crest)
	page.add_child(crest_wrap)

	# Localized calligraphic wordmark logo with subtle breathing animation
	var logo := TextureRect.new()
	logo.name = "TitleScreenLogo"
	logo.texture = _get_localized_logo_texture()
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(300, 78)
	logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	logo.pivot_offset = Vector2(150, 39)
	var l_tw := logo.create_tween().set_loops()
	l_tw.tween_property(logo, "scale", Vector2(1.02, 1.02), 1.8).set_trans(Tween.TRANS_SINE)
	l_tw.tween_property(logo, "scale", Vector2(0.98, 0.98), 1.8).set_trans(Tween.TRANS_SINE)
	logo.tree_exited.connect(l_tw.kill)
	page.add_child(logo)

	var sub_scrim := PanelContainer.new()
	sub_scrim.name = "TitleSubtitleScrim"
	sub_scrim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sub_style := _panel(Color(0.03, 0.08, 0.11, 0.78), 12, Color("c4923e", 0.45))
	sub_style.content_margin_left = 12
	sub_style.content_margin_right = 12
	sub_style.content_margin_top = 4
	sub_style.content_margin_bottom = 4
	sub_scrim.add_theme_stylebox_override("panel", sub_style)
	var sub_lbl := _label(t("ui.auth_start_subtitle"), 11, Color("ffe59e"), HORIZONTAL_ALIGNMENT_CENTER, true)
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.08, 0.10, 0.95))
	sub_lbl.add_theme_constant_override("outline_size", 2)
	sub_scrim.add_child(sub_lbl)
	page.add_child(sub_scrim)

	# Account Status Capsule Badge
	var is_linked := SpiritSave.is_cloud_linked(profile)
	var acc_name: String = str(profile.get("account", {}).get("name", "")).strip_edges()
	if acc_name.is_empty():
		acc_name = t("ui.default_player_name")
	var acc_email: String = str(profile.get("account", {}).get("email", "")).strip_edges()

	var acc_card := PanelContainer.new()
	var acc_style := _panel(Color("0c1a1e", 0.92), 14, JADE if is_linked else Color("c4923e", 0.8))
	acc_style.content_margin_left = 10
	acc_style.content_margin_right = 10
	acc_style.content_margin_top = 4
	acc_style.content_margin_bottom = 4
	acc_card.add_theme_stylebox_override("panel", acc_style)
	acc_card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	acc_card.custom_minimum_size = Vector2(0, 26)

	var acc_top_row := HBoxContainer.new()
	acc_top_row.add_theme_constant_override("separation", 6)
	acc_top_row.alignment = BoxContainer.ALIGNMENT_CENTER

	var acc_icon := _inline_icon("res://assets/icons/star.png" if is_linked else "res://assets/icons/profile.png", 14.0)
	acc_icon.name = "TitleAccountStatusIcon"
	acc_top_row.add_child(acc_icon)

	var display_label := acc_name
	if is_linked and not acc_email.is_empty():
		var short_email := acc_email
		var at_idx := acc_email.find("@")
		if at_idx > 0:
			var u := acc_email.substr(0, at_idx)
			var d := acc_email.substr(at_idx)
			if u.length() > 6: u = u.substr(0, 4) + ".."
			if d.length() > 10: d = d.substr(0, 6) + ".."
			short_email = u + d
		display_label = "%s (%s)" % [acc_name, short_email]
	var acc_name_lbl := _label(display_label, 11, TEXT)
	acc_name_lbl.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	acc_top_row.add_child(acc_name_lbl)

	var status_text: String = t("ui.auth_cloud_synced") if is_linked else t("ui.auth_guest_local")
	var status_tag := _label(status_text, 10, JADE if is_linked else Color("e09c48"))
	acc_top_row.add_child(status_tag)
	acc_card.add_child(acc_top_row)

	page.add_child(acc_card)

	# Main Start Button (Burnished Amber-Gold Lacquer CTA)
	var start_btn := _button(t("ui.auth_start_adventure"), func():
		if not SpiritSave.has_account_name(profile):
			_create_account(acc_name)
		else:
			show_map()
	, BTN_PRIMARY_LACQUER, Vector2(0, 48))
	start_btn.name = "TitleStartBtn"
	for st_name in ["normal", "hover", "pressed"]:
		var sb: StyleBox = start_btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			(sb as StyleBoxFlat).border_color = GOLD
			(sb as StyleBoxFlat).set_border_width_all(2)
	var s_tw := start_btn.create_tween().set_loops()
	s_tw.tween_property(start_btn, "modulate", Color(1.06, 1.06, 1.03, 1.0), 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	s_tw.tween_property(start_btn, "modulate", Color(1.0, 1.0, 1.0, 1.0), 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	start_btn.tree_exited.connect(s_tw.kill)
	page.add_child(start_btn)

	# Quiet ink-glass tray grouping secondary cloud sync & OAuth actions below the primary CTA
	var account_tray := PanelContainer.new()
	account_tray.name = "TitleAccountTray"
	account_tray.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var tray_style := _panel(Color("0a1519", 0.78), 12, Color("2a4e58", 0.65))
	tray_style.content_margin_left = 8
	tray_style.content_margin_right = 8
	tray_style.content_margin_top = 8
	tray_style.content_margin_bottom = 8
	account_tray.add_theme_stylebox_override("panel", tray_style)
	var tray_vbox := VBoxContainer.new()
	tray_vbox.name = "TitleAccountTrayVBox"
	tray_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tray_vbox.add_theme_constant_override("separation", 6)
	account_tray.add_child(tray_vbox)

	var tray_hdr := _label(t("ui.title_account_section"), 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	tray_hdr.name = "TitleAccountSectionLabel"
	tray_hdr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tray_vbox.add_child(tray_hdr)

	# Secondary Cloud Account entry (44pt Apple HIG touch target; one-click device sync lives inside AuthModal)
	var auth_row := HBoxContainer.new()
	auth_row.name = "TitleAuthRow"
	auth_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auth_row.add_theme_constant_override("separation", 6)

	var auth_label: String = (t("ui.auth_switch_account") if is_linked else t("ui.auth_cloud_account"))
	var auth_btn := _button(auth_label, func():
		show_auth_modal(func(): show_map())
	, BTN_ACTIVE_JADE if is_linked else Color("1a4049"), Vector2(0, 44))
	auth_btn.name = "TitleAuthBtn"
	auth_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if font_cjk: auth_btn.add_theme_font_override("font", font_cjk)
	auth_btn.add_theme_font_size_override("font_size", 12)
	if is_linked:
		_style_active_toggle_button(auth_btn, true, Color("1a4049"), 6)
	else:
		for st in ["normal", "hover", "pressed"]:
			var s := _button_style(Color("1a4049"), 8, GOLD if st == "pressed" else Color("2a4e58"), st)
			s.content_margin_left = 6; s.content_margin_right = 6
			auth_btn.add_theme_stylebox_override(st, s)
	auth_row.add_child(auth_btn)
	tray_vbox.add_child(auth_row)

	# Quick OAuth stack: Apple HIG Sign in with Apple & Google buttons shown when not yet linked
	if not is_linked:
		var oauth_stack := VBoxContainer.new()
		oauth_stack.name = "TitleOAuthStack"
		oauth_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		oauth_stack.add_theme_constant_override("separation", 6)

		oauth_stack.add_child(_oauth_button("apple", func():
			SpiritAuth.sign_in_with_apple(self, func(ok, _p):
				if ok:
					show_map()
			)
		, "TitleAppleBtn"))
		oauth_stack.add_child(_oauth_button("google", func():
			SpiritAuth.sign_in_with_google(self, func(ok, _p):
				if ok:
					show_map()
			)
		, "TitleGoogleBtn"))

		tray_vbox.add_child(oauth_stack)

	page.add_child(account_tray)

	# Bottom utility row: Language & Settings (44pt Apple HIG) + centered Version row below
	# TitleStartBtn already serves as the primary guest/adventure CTA, avoiding duplicate guest entry points.
	var bot_row := HBoxContainer.new()
	bot_row.name = "TitleBotRow"
	bot_row.add_theme_constant_override("separation", 8)
	bot_row.alignment = BoxContainer.ALIGNMENT_CENTER

	var lang_btn := _button(t("ui.lang_toggle"), func():
		lang = "en" if lang == "zh-Hans" else "zh-Hans"
		profile.language = lang
		SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))
		show_title_screen()
	, Color("142226"), Vector2(104, 44))
	lang_btn.name = "TitleLangBtn"
	if font_cjk: lang_btn.add_theme_font_override("font", font_cjk)
	lang_btn.add_theme_font_size_override("font_size", 11)
	bot_row.add_child(lang_btn)

	var set_btn := _button(t("ui.nav_settings"), func():
		show_settings()
	, Color("142226"), Vector2(104, 44))
	set_btn.name = "TitleSettingsBtn"
	if font_cjk: set_btn.add_theme_font_override("font", font_cjk)
	set_btn.add_theme_font_size_override("font_size", 11)
	bot_row.add_child(set_btn)

	page.add_child(bot_row)

	var app_ver: String = str(ProjectSettings.get_setting("application/config/version", "1.1.0"))
	var ver_num: String = str(ProjectSettings.get_setting("spiritbound/build_number", "49"))
	var ver_lbl := _label("v%s · Build %s" % [app_ver, ver_num], 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	ver_lbl.name = "TitleVersionLabel"
	ver_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(ver_lbl)

func show_account_setup(from_rename: bool = false) -> void:
	current_screen_name = "account_setup"
	_close_settings()
	# Instrumented here rather than at the call sites: this function IS the screen, and the three
	# places that route into it (`_ready`'s no-account-name branch, the email-auth return, and the
	# camp rename button) are each a different reason to be here. `from_rename` keeps the rename
	# case out of the new-player funnel denominator -- without it, every "rename my account" tap
	# would inflate the denominator and make the completion rate look worse than it is.
	LogService.event(LogService.EV_ACCOUNT_SETUP_SHOWN, {
		"from_rename": from_rename,
		"has_account": SpiritSave.has_account_name(profile),
	}, self)
	_clear(); _play_music(false)
	_add_screen_atmosphere(GOLD, "lantern-marsh-v1.jpg", 0.36)
	var page := _create_scrollable_page(8)
	page.alignment = BoxContainer.ALIGNMENT_CENTER

	var crest_wrap := Control.new()
	crest_wrap.name = "AccountCrestWrap"
	crest_wrap.custom_minimum_size = Vector2(96, 84)
	crest_wrap.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	crest_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var acc_medallion := Panel.new()
	acc_medallion.name = "AccountCrestMedallion"
	acc_medallion.custom_minimum_size = Vector2(76, 76)
	acc_medallion.size = acc_medallion.custom_minimum_size
	acc_medallion.position = Vector2(10, 4)
	acc_medallion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var acc_med_style := _panel(Color("0a171c", 0.92), 38, GOLD)
	acc_med_style.set_border_width_all(2)
	acc_medallion.add_theme_stylebox_override("panel", acc_med_style)
	crest_wrap.add_child(acc_medallion)
	var crest_halo := TextureRect.new()
	crest_halo.name = "AccountCrestHalo"
	crest_halo.texture = _get_radial_glow_texture(
		"crest_jade_halo",
		Color(0.37, 0.85, 0.72, 0.42),
		Color(0.20, 0.58, 0.50, 0.16),
		Color(0.08, 0.25, 0.24, 0.0),
		64
	)
	crest_halo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crest_halo.stretch_mode = TextureRect.STRETCH_SCALE
	crest_halo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crest_halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	acc_medallion.add_child(crest_halo)
	var crest := TextureRect.new()
	crest.texture = _get_character_texture("fox")
	crest.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	crest.offset_left = 7; crest.offset_top = 7
	crest.offset_right = -7; crest.offset_bottom = -7
	crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	crest.mouse_filter = Control.MOUSE_FILTER_IGNORE
	acc_medallion.add_child(crest)
	page.add_child(crest_wrap)

	var setup_logo := TextureRect.new()
	setup_logo.name = "TitleScreenLogo"
	setup_logo.texture = _get_localized_logo_texture()
	setup_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	setup_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	setup_logo.custom_minimum_size = Vector2(240, 62)
	setup_logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	page.add_child(setup_logo)
	page.add_child(_display_label(t("ui.account_welcome"), 14, JADE, HORIZONTAL_ALIGNMENT_CENTER))
	page.add_child(_label(t("ui.account_prompt"), 11, MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	var field := LineEdit.new()
	field.placeholder_text = t("ui.account_placeholder")
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.max_length = 16
	field.custom_minimum_size = Vector2(0, 44)
	field.text = str(profile.get("account", {}).get("name", ""))
	if font_cjk: field.add_theme_font_override("font", font_cjk)
	field.add_theme_font_size_override("font_size", 15)
	field.add_theme_color_override("font_color", TEXT)
	field.add_theme_stylebox_override("normal", _panel(Color("10242b"), 10, Color("2a4d55")))
	field.add_theme_stylebox_override("focus", _panel(Color("14303a"), 10, JADE))
	page.add_child(field)

	var start_btn := _button(t("ui.account_start"), func():
		_create_account(field.text)
		_track_account_setup_completed("typed")
	, BTN_PRIMARY_LACQUER, Vector2(0, 44))
	for st_name in ["normal", "hover", "pressed"]:
		var sb: StyleBox = start_btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			(sb as StyleBoxFlat).border_color = GOLD
			(sb as StyleBoxFlat).set_border_width_all(2)
	field.text_submitted.connect(func(_t: String) -> void: start_btn.pressed.emit())
	page.add_child(start_btn)

	page.add_child(_label(t("ui.auth_or_continue"), 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	var auth_stack := VBoxContainer.new()
	auth_stack.name = "AccountSetupOAuthStack"
	auth_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auth_stack.add_theme_constant_override("separation", 6)

	auth_stack.add_child(_oauth_button("apple", func():
		var chosen_name := field.text.strip_edges()
		SpiritAuth.sign_in_with_apple(self, func(ok, _p):
			if ok:
				if not profile.get("account") is Dictionary:
					profile.account = SpiritSave.new_account()
				var prev_name: String = str(profile.account.get("name", ""))
				if not chosen_name.is_empty():
					profile.account.name = chosen_name
				elif prev_name.strip_edges().is_empty():
					profile.account.name = t("ui.default_player_name")
				if str(profile.account.get("name", "")) != prev_name:
					SpiritSave.write(profile, chosen_name.is_empty())
				_track_account_setup_completed("apple")
				show_map()
		)
	, "SignInWithAppleBtn"))

	auth_stack.add_child(_oauth_button("google", func():
		var chosen_name := field.text.strip_edges()
		SpiritAuth.sign_in_with_google(self, func(ok, _p):
			if ok:
				if not profile.get("account") is Dictionary:
					profile.account = SpiritSave.new_account()
				var prev_name: String = str(profile.account.get("name", ""))
				if not chosen_name.is_empty():
					profile.account.name = chosen_name
				elif prev_name.strip_edges().is_empty():
					profile.account.name = t("ui.default_player_name")
				if str(profile.account.get("name", "")) != prev_name:
					SpiritSave.write(profile, chosen_name.is_empty())
				_track_account_setup_completed("google")
				show_map()
		)
	, "SignInWithGoogleBtn"))

	page.add_child(auth_stack)

	var email_btn := _button(t("ui.auth_cloud_account"), func():
		var chosen_name := field.text.strip_edges()
		if not chosen_name.is_empty():
			profile.account.name = chosen_name
		show_auth_modal(func():
			_track_account_setup_completed("email")
			show_map()
		)
	, Color("17363e"), Vector2(0, 44))
	email_btn.name = "SignInWithEmailBtn"
	page.add_child(email_btn)

	var lang_btn := _button(t("ui.lang_toggle"), func(): lang = "en" if lang == "zh-Hans" else "zh-Hans"; profile.language = lang; show_account_setup(), Color("17363e"), Vector2(0, 44))
	lang_btn.name = "AccountLangBtn"
	page.add_child(lang_btn)
	if not field.text.is_empty():
		field.grab_focus()

func _write_profile_if_progressed() -> void:
	SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))

func _create_account(raw_name: String) -> void:
	var chosen := raw_name.strip_edges()
	if chosen.is_empty():
		_toast(t("ui.account_need_name"))
		return
	var account: Dictionary = profile.get("account", SpiritSave.new_account())
	account.name = chosen
	profile.account = account
	_write_profile_if_progressed()
	show_map()

# The three sign-in paths all funnel through here so the funnel records one completion per player
# rather than one per button, and so `method` says which route actually worked. Called from the
# typed-name button, the Apple button, the Google button and the email modal.
func _track_account_setup_completed(method: String) -> void:
	LogService.event(LogService.EV_ACCOUNT_SETUP_COMPLETED, {
		"method": method,
		"name_len": str(profile.get("account", {}).get("name", "")).length(),
	}, self)

func _notification(what: int) -> void:
	# NOTIFICATION_APPLICATION_PAUSED is what actually fires when an iOS app is backgrounded or
	# swiped away; WM_CLOSE_REQUEST covers desktop and the clean-shutdown path. Both clear the
	# session marker unconditionally (even on Title/Account Setup before profile is populated) so
	# normal iOS backgrounding/suspension does not produce false "unclean_session_exit" reports,
	# and both flush the save and reschedule local reminders when a profile is loaded.
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		LogService.end_session_cleanly()
		if not profile.is_empty():
			SpiritSave.write(profile, true)
			# Cancel-and-reschedule from current state, so a reminder for a cycle the player has
			# already completed stops existing instead of firing at them later.
			SpiritNotify.reschedule(profile, int(Time.get_unix_time_from_system()), t)
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		# Re-arm the open-session marker on foreground resume so a real crash after resuming is
		# still caught on the next launch.
		LogService.mark_session_start()

# Day-2 / day-7 return funnel (Docs/LAUNCH_READINESS.md Section 3). A whole-day bucket derived
# from local unix time, matching how the rest of this repo's daily systems already count days.
# Reported once per milestone per save, so relaunching the same day cannot double-count it.
func _track_return_days() -> void:
	var today: int = int(Time.get_unix_time_from_system() / 86400)
	var first: int = int(profile.get("first_seen_day", -1))
	if first < 0:
		profile.first_seen_day = today
		SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))
		return
	var reported: Array = profile.get("return_days_reported", [])
	var offset: int = today - first
	var milestone: int = 0
	if offset == 1 and not reported.has(1): milestone = 1
	elif offset == 7 and not reported.has(7): milestone = 7
	if milestone == 0: return
	reported.append(milestone)
	profile.return_days_reported = reported
	SpiritSave.write(profile, not SpiritSave.has_meaningful_progress(profile, content))
	LogService.event(LogService.EV_DAY2_RETURN if milestone == 1 else LogService.EV_DAY7_RETURN, {}, self)

func _safe_top() -> int:
	var safe := DisplayServer.get_display_safe_area()
	var win_h := DisplayServer.window_get_size().y
	if win_h > 0 and safe.position.y > 0:
		return int(round(float(safe.position.y) * 844.0 / float(win_h)))
	return 46

func _safe_bottom() -> int:
	var safe := DisplayServer.get_display_safe_area()
	var win_h := DisplayServer.window_get_size().y
	if win_h > 0 and safe.size.y > 0:
		var inset := win_h - (safe.position.y + safe.size.y)
		if inset > 0:
			return int(round(float(inset) * 844.0 / float(win_h)))
	return 22

# See test_seed_override's own comment for why this exists. Every begin_*_battle() function
# calls this instead of inlining Time.get_unix_time_from_system() itself.
func _battle_seed() -> int:
	if test_seed_override >= 0: return test_seed_override
	return int(Time.get_unix_time_from_system() * 1000.0) & 0x7fffffff

# See test_day_override's own comment for why this exists. Every call site that used to inline
# int(Time.get_unix_time_from_system()) / DAY_SECONDS calls this instead.
func _current_day() -> int:
	if test_day_override >= 0: return test_day_override
	return int(Time.get_unix_time_from_system()) / DAY_SECONDS

func _now_unix() -> int:
	if test_day_override >= 0:
		return test_day_override * DAY_SECONDS + 12 * 3600
	return int(Time.get_unix_time_from_system())

func _clear() -> void:
	screen_generation += 1
	var in_tree := is_inside_tree()
	for child in get_children():
		if child is AudioStreamPlayer: continue
		if not in_tree:
			remove_child(child)
		child.queue_free()
	_back_action = Callable()
	_swipe_tracking = false
	root = Control.new(); root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(root)
	overlay = Control.new(); overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE; overlay.z_index = 500; root.add_child(overlay)

func _free_node_safe(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var p := node.get_parent()
	if p != null:
		p.remove_child(node)
	node.queue_free()

func _try_dismiss_top_modal() -> bool:
	if overlay == null or overlay.get_child_count() == 0:
		return false
	var top_modal := overlay.get_child(overlay.get_child_count() - 1)
	if top_modal == null or not is_instance_valid(top_modal):
		return false
	if top_modal.name == "DeleteAccountModal" and SpiritAuth.is_delete_account_in_flight():
		get_viewport().set_input_as_handled()
		return true
	if top_modal.name == "CloudConflictModal":
		get_viewport().set_input_as_handled()
		return true
	top_modal.queue_free()
	get_viewport().set_input_as_handled()
	return true

# iOS-style interactive back: a drag that starts on the left screen edge pops the page.
func _input(event: InputEvent) -> void:
	if _handle_targeting(event): return

	# Desktop & Tablet Ergonomic Keyboard Shortcuts (Phase 16 & 17)
	if event is InputEventKey and event.pressed and not event.echo:
		var key: int = event.keycode
		if key == KEY_TAB:
			_cycle_speed()
			get_viewport().set_input_as_handled()
			return
		elif key == KEY_ESCAPE:
			if _try_dismiss_top_modal():
				return
			elif _back_action.is_valid():
				var action := _back_action
				_back_action = Callable()
				action.call()
				get_viewport().set_input_as_handled()
				return
		elif combat != null and combat.state != null and combat.state.phase == "player" and not resolving:
			if key == KEY_SPACE or key == KEY_ENTER:
				_pass_turn()
				get_viewport().set_input_as_handled()
				return
			elif key == KEY_E:
				if combat.can_cast_ultimate():
					_battle_screen._cast_hero_ultimate(0)
					get_viewport().set_input_as_handled()
					return
			elif key >= KEY_1 and key <= KEY_9:
				var card_idx: int = key - KEY_1
				if card_idx < combat.state.hand.size():
					_battle_screen._tap_card(card_idx)
					get_viewport().set_input_as_handled()
					return

	# Gamepad Controller Support (Xbox / PlayStation / Backbone / MFi)
	if event is InputEventJoypadButton and event.pressed:
		var btn: int = event.button_index
		if btn == JOY_BUTTON_B:
			if _try_dismiss_top_modal():
				return
		if combat != null and combat.state != null and combat.state.phase == "player" and not resolving:
			if btn == JOY_BUTTON_DPAD_LEFT:
				var new_c := maxi(0, selected_card - 1)
				_battle_screen._tap_card(new_c)
				get_viewport().set_input_as_handled()
				return
			elif btn == JOY_BUTTON_DPAD_RIGHT:
				var max_c: int = combat.state.hand.size() - 1
				var new_c := mini(max_c, selected_card + 1)
				_battle_screen._tap_card(new_c)
				get_viewport().set_input_as_handled()
				return
			elif btn == JOY_BUTTON_A:
				if selected_card >= 0 and selected_card < combat.state.hand.size():
					_battle_screen._play_card(selected_card, 0)
					get_viewport().set_input_as_handled()
					return
			elif btn == JOY_BUTTON_Y or btn == JOY_BUTTON_START:
				_pass_turn()
				get_viewport().set_input_as_handled()
				return
			elif btn == JOY_BUTTON_X:
				if combat.can_cast_ultimate():
					_battle_screen._cast_hero_ultimate(0)
					get_viewport().set_input_as_handled()
					return

	if not _back_action.is_valid(): return
	var pressed := false
	var released := false
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch:
		pressed = event.pressed; released = not event.pressed; pos = event.position
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pressed = event.pressed; released = not event.pressed; pos = event.position
	else:
		return

	if pressed:
		_swipe_tracking = pos.x <= 26.0
		_swipe_origin = pos
	elif released and _swipe_tracking:
		_swipe_tracking = false
		var delta: Vector2 = pos - _swipe_origin
		if delta.x > 64.0 and absf(delta.y) < 70.0:
			get_viewport().set_input_as_handled()
			_haptic("tap")
			var action := _back_action
			_back_action = Callable()
			action.call()

func _stat_bar(bar_width: float, bar_height: float, value: int, max_value: int, fill_color: Color, text: String, font_size := 9, outline_size := 3) -> ProgressBar:
	# ProgressBar draws its own fill, so the ratio survives being laid out by a parent container.
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(bar_width, bar_height)
	bar.size = Vector2(bar_width, bar_height)
	bar.max_value = maxf(1.0, float(max_value))
	bar.value = clampf(float(value), 0.0, float(max_value))
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var radius := int(bar_height / 2.0)
	var bg_style := StyleBoxFlat.new()
	bg_style.bg_color = Color(0.02, 0.05, 0.07, 0.90)
	bg_style.corner_radius_top_left = radius; bg_style.corner_radius_top_right = radius
	bg_style.corner_radius_bottom_left = radius; bg_style.corner_radius_bottom_right = radius
	bg_style.border_width_left = 1; bg_style.border_width_right = 1
	bg_style.border_width_top = 1; bg_style.border_width_bottom = 1
	bg_style.border_color = Color(0.12, 0.22, 0.26, 0.8)
	bg_style.shadow_color = Color(0, 0, 0, 0.45)
	bg_style.shadow_size = 2
	bg_style.shadow_offset = Vector2(0, 1)
	bar.add_theme_stylebox_override("background", bg_style)

	var fill_style := StyleBoxFlat.new()
	fill_style.bg_color = fill_color
	fill_style.corner_radius_top_left = radius; fill_style.corner_radius_top_right = radius
	fill_style.corner_radius_bottom_left = radius; fill_style.corner_radius_bottom_right = radius
	fill_style.border_width_top = 1
	fill_style.border_color = fill_color.lightened(0.35)
	bar.add_theme_stylebox_override("fill", fill_style)
	if not text.is_empty():
		# WHITE TEXT SPANS THE WHOLE BAR, NOT JUST THE FILL — so it has to stay readable against
		# two backgrounds at once: the light fill on the left, the dark track on the right, in
		# whatever ratio `value/max` happens to be. Choosing one ink by luminance (as `_button`
		# does) cannot work here: a dark ink that reads on an orange fill vanishes on the track,
		# and the white that reads on the track measured 2.10:1 on EMBER — the player's own
		# `绯狐 ♥ 60/60` line on the battle screen, the most-read number in the game.
		# A black outline makes the white legible on both, which is why it is an outline
		# rather than the previous 1px drop shadow: a shadow only darkens one side, so a light
		# fill still left the glyph body floating at ~2:1. Measured by tools/ui_audit.gd.
		var lbl := _label(text, font_size, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.95))
		lbl.add_theme_constant_override("outline_size", outline_size)
		lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.72))
		lbl.add_theme_constant_override("shadow_offset_x", 0)
		lbl.add_theme_constant_override("shadow_offset_y", 1)
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.add_child(lbl)
	return bar

# Status readout as a coloured chip rather than loose text, so shield/burn/focus are
# distinguishable at a glance during a turn instead of needing to be read.
func _status_chip(glyph: String, amount: int, color: Color, height := 19.0, width := 38.0) -> Panel:
	var chip := Panel.new()
	chip.custom_minimum_size = Vector2(width, height)
	chip.size = chip.custom_minimum_size
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var radius := int(height / 2.0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color.r * 0.22, color.g * 0.22, color.b * 0.22, 0.95)
	style.corner_radius_top_left = radius; style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius; style.corner_radius_bottom_right = radius
	style.border_width_left = 1; style.border_width_right = 1
	style.border_width_top = 1; style.border_width_bottom = 1
	style.border_color = color
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 1
	style.shadow_offset = Vector2(0, 1)
	chip.add_theme_stylebox_override("panel", style)
	var lbl := _label("%s%d" % [glyph, amount], int(height * 0.58), color, HORIZONTAL_ALIGNMENT_CENTER)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chip.add_child(lbl)
	return chip

func _icon_badge(glyph: String, color: Color, diameter := 42, glyph_size := 20) -> Panel:
	# Equipment and runes ship as glyphs rather than art, so give each one a coloured medallion.
	var badge := Panel.new()
	badge.custom_minimum_size = Vector2(diameter, diameter)
	badge.size = badge.custom_minimum_size
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := _panel(Color(color.r, color.g, color.b, 0.18), int(diameter / 2.0), color)
	style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 2
	style.shadow_offset = Vector2(0, 1)
	badge.add_theme_stylebox_override("panel", style)
	var lbl := _label(glyph, glyph_size, color, HORIZONTAL_ALIGNMENT_CENTER)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(lbl)
	return badge

func _vector_icon_badge(icon_kind: String, color: Color, diameter := 50, icon_px := 24.0, node_name := "") -> Panel:
	var badge := Panel.new()
	badge.custom_minimum_size = Vector2(diameter, diameter)
	badge.size = badge.custom_minimum_size
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := _panel(Color(color.r, color.g, color.b, 0.18), int(diameter / 2.0), color)
	style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 2
	style.shadow_offset = Vector2(0, 1)
	badge.add_theme_stylebox_override("panel", style)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_vector_icon(icon_kind, icon_px, color, node_name))
	badge.add_child(center)
	return badge

func _icon_texture_badge(icon_path: String, color: Color, diameter := 32, fallback_glyph := "★") -> Panel:
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		var badge := Panel.new()
		badge.custom_minimum_size = Vector2(diameter, diameter)
		badge.size = badge.custom_minimum_size
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := _panel(Color(color.r, color.g, color.b, 0.20), int(diameter / 2.0), color)
		style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
		style.shadow_color = Color(0, 0, 0, 0.35)
		style.shadow_size = 2
		style.shadow_offset = Vector2(0, 1)
		badge.add_theme_stylebox_override("panel", style)
		var tr := TextureRect.new()
		tr.texture = load(icon_path)
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var inset := float(diameter) * 0.14
		tr.offset_left += inset; tr.offset_top += inset; tr.offset_right -= inset; tr.offset_bottom -= inset
		badge.add_child(tr)
		return badge
	return _icon_badge(fallback_glyph, color, diameter, int(float(diameter) * 0.48))

func _inline_icon(icon_path: String, icon_size := 14.0) -> TextureRect:
	var tr := TextureRect.new()
	if not icon_path.is_empty() and ResourceLoader.exists(icon_path):
		tr.texture = load(icon_path)
	tr.custom_minimum_size = Vector2(icon_size, icon_size)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr

# Same medallion frame as _icon_badge, but drawing a GameIcon (a real little sword/shield/
# pendant silhouette) instead of a Unicode glyph in a label.
func _drawn_icon_badge(kind: String, flourish: String, color: Color, diameter := 44, frame_color := Color.TRANSPARENT) -> Panel:
	var badge := Panel.new()
	badge.custom_minimum_size = Vector2(diameter, diameter)
	badge.size = badge.custom_minimum_size
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := _panel(Color(color.r, color.g, color.b, 0.18), int(diameter / 2.0), color)
	style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
	style.shadow_color = Color(0, 0, 0, 0.35)
	style.shadow_size = 2
	style.shadow_offset = Vector2(0, 1)
	badge.add_theme_stylebox_override("panel", style)
	var icon := GameIcon.new()
	icon.kind = kind
	icon.flourish = flourish
	icon.icon_color = color
	icon.frame_color = frame_color
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var inset := diameter * 0.16
	icon.offset_left += inset; icon.offset_top += inset; icon.offset_right -= inset; icon.offset_bottom -= inset
	badge.add_child(icon)
	return badge

func _equip_icon_badge(item: Dictionary, color: Color, diameter := 44) -> Panel:
	var item_id: String = str(item.get("id", ""))
	var icon_path := "res://assets/icons/equip_%s.png" % item_id
	if not item_id.is_empty() and ResourceLoader.exists(icon_path):
		var badge := Panel.new()
		badge.custom_minimum_size = Vector2(diameter, diameter)
		badge.size = badge.custom_minimum_size
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := _panel(Color(color.r, color.g, color.b, 0.18), int(diameter / 2.0), color)
		style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
		style.shadow_color = Color(0, 0, 0, 0.35)
		style.shadow_size = 2
		style.shadow_offset = Vector2(0, 1)
		badge.add_theme_stylebox_override("panel", style)
		var tr := TextureRect.new()
		tr.texture = load(icon_path)
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(tr)
		return badge
	return _drawn_icon_badge(str(item.get("icon_kind", "sword")), str(item.get("icon_flourish", "")), color, diameter)

func _rune_icon_badge(rune: Dictionary, color: Color, diameter := 36) -> Panel:
	var rune_id: String = str(rune.get("id", ""))
	var icon_path := "res://assets/icons/rune_%s.png" % rune_id
	if not rune_id.is_empty() and ResourceLoader.exists(icon_path):
		var badge := Panel.new()
		badge.custom_minimum_size = Vector2(diameter, diameter)
		badge.size = badge.custom_minimum_size
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := _panel(Color(color.r, color.g, color.b, 0.18), int(diameter / 2.0), color)
		style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
		badge.add_theme_stylebox_override("panel", style)
		var tr := TextureRect.new()
		tr.texture = load(icon_path)
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(tr)
		return badge
	return _sigil_icon_badge(str(rune.get("icon_mark", "sparkle")), color, diameter)

func _sigil_icon_badge(mark: String, color: Color, diameter := 44) -> Panel:
	return _drawn_icon_badge("sigil", mark, color, diameter, color)

func _relic_icon_badge(relic: Dictionary, color: Color, diameter := 44) -> Panel:
	var relic_id: String = str(relic.get("id", ""))
	var icon_path := "res://assets/icons/relic_%s.png" % relic_id
	if not relic_id.is_empty() and ResourceLoader.exists(icon_path):
		var badge := Panel.new()
		badge.custom_minimum_size = Vector2(diameter, diameter)
		badge.size = badge.custom_minimum_size
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := _panel(Color(color.r, color.g, color.b, 0.18), int(diameter / 2.0), color)
		style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
		badge.add_theme_stylebox_override("panel", style)
		var tr := TextureRect.new()
		tr.texture = load(icon_path)
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_child(tr)
		return badge
	return _sigil_icon_badge(str(relic.get("icon_mark", "sparkle")), color, diameter)

func _relic_resonance_badge(res: Dictionary, color: Color, diameter := 44) -> Panel:
	var badge := Panel.new()
	badge.custom_minimum_size = Vector2(diameter, diameter)
	badge.size = badge.custom_minimum_size
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := _panel(Color(color.r, color.g, color.b, 0.22), int(diameter / 2.0), color)
	style.border_width_left = 2; style.border_width_right = 2; style.border_width_top = 2; style.border_width_bottom = 2
	badge.add_theme_stylebox_override("panel", style)
	var lbl := Label.new()
	lbl.text = str(res.get("icon", "☯"))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if font_cjk: lbl.add_theme_font_override("font", font_cjk)
	lbl.add_theme_font_size_override("font_size", int(diameter * 0.52))
	lbl.add_theme_color_override("font_color", color)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(lbl)
	return badge

func _spacer(h: float = 8.0) -> Control:
	var sp := Control.new()
	sp.custom_minimum_size.y = h
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sp

func _create_page(separation := 6) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_top", _safe_top())
	margin.add_theme_constant_override("margin_bottom", _safe_bottom())
	var vp_size: Vector2 = get_viewport().get_visible_rect().size if get_viewport() else Vector2(390, 844)
	var horiz_margin := 12
	if vp_size.x > 500.0:
		horiz_margin = maxi(12, int((vp_size.x - 420.0) / 2.0))
	margin.add_theme_constant_override("margin_left", horiz_margin)
	margin.add_theme_constant_override("margin_right", horiz_margin)
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(margin)

	var page := VBoxContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override("separation", separation)
	page.mouse_filter = Control.MOUSE_FILTER_PASS
	margin.add_child(page)
	return page

func _create_scrollable_page(separation := 6) -> VBoxContainer:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_top", _safe_top())
	margin.add_theme_constant_override("margin_bottom", _safe_bottom())
	var vp_size: Vector2 = get_viewport().get_visible_rect().size if get_viewport() else Vector2(390, 844)
	var horiz_margin := 12
	if vp_size.x > 500.0:
		horiz_margin = maxi(12, int((vp_size.x - 420.0) / 2.0))
	margin.add_theme_constant_override("margin_left", horiz_margin)
	margin.add_theme_constant_override("margin_right", horiz_margin)
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	root.add_child(margin)

	var scroll := TouchScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.allow_vertical = true
	scroll.allow_horizontal = false
	margin.add_child(scroll)

	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", separation)
	page.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll.add_child(page)
	return page


func _music_base_db() -> float:
	var mus_vol: float = float(profile.get("music_volume", 1.0)) if profile != null else 1.0
	if muted or mus_vol <= 0.001:
		return MUSIC_SILENT_DB
	return MUSIC_HEADROOM_DB + linear_to_db(clampf(mus_vol, 0.001, 1.0))

func _effective_battle_music_db() -> float:
	var base_db: float = _music_base_db()
	if base_db <= -79.0:
		return MUSIC_SILENT_DB
	if _low_hp_tension_active:
		return base_db - 2.5
	if _boss_phase_music_active:
		return base_db + 1.0
	return base_db

func _stop_music_fade_out() -> void:
	if _music_fade_out_player != null and is_instance_valid(_music_fade_out_player):
		_music_fade_out_player.stop()
		_music_fade_out_player.volume_db = MUSIC_SILENT_DB
		_music_fade_out_player.stream = null

func _kill_music_tweens() -> void:
	_music_fade_gen += 1
	if _music_fade_tween != null and _music_fade_tween.is_valid():
		_music_fade_tween.kill()
	_music_fade_tween = null
	if _tension_tween != null and _tension_tween.is_valid():
		_tension_tween.kill()
	_tension_tween = null

func _build_audio() -> void:
	map_music = AudioStreamPlayer.new(); map_music.bus = "Music"; map_music.volume_db = MUSIC_HEADROOM_DB; add_child(map_music)
	battle_music = AudioStreamPlayer.new(); battle_music.bus = "Music"; battle_music.volume_db = MUSIC_HEADROOM_DB; add_child(battle_music)
	battle_tension_music = AudioStreamPlayer.new(); battle_tension_music.bus = "Music"; battle_tension_music.volume_db = MUSIC_SILENT_DB; add_child(battle_tension_music)
	_music_fade_out_player = AudioStreamPlayer.new(); _music_fade_out_player.name = "MusicFadeOutPlayer"; _music_fade_out_player.bus = "Music"; _music_fade_out_player.volume_db = MUSIC_SILENT_DB; add_child(_music_fade_out_player)
	map_music_streams = [
		load("res://assets/audio/map_biome_0.wav"),
		load("res://assets/audio/map_biome_1.wav"),
		load("res://assets/audio/map_biome_2.wav"),
		load("res://assets/audio/map_biome_3.wav"),
		load("res://assets/audio/map_biome_4.wav"),
		load("res://assets/audio/map_biome_5.wav"),
	]
	var fallback_map: AudioStream = load("res://assets/audio/map_biome_0.wav")
	for i in range(map_music_streams.size()):
		if map_music_streams[i] == null:
			map_music_streams[i] = fallback_map
	map_music.stream = map_music_streams[0] if not map_music_streams.is_empty() and map_music_streams[0] != null else fallback_map
	_current_map_biome_idx = 0

	battle_music_streams = [
		load("res://assets/audio/battle_stage_0.wav"),
		load("res://assets/audio/battle_stage_1.wav"),
		load("res://assets/audio/battle_stage_2.wav"),
		load("res://assets/audio/battle_stage_3.wav"),
		load("res://assets/audio/battle_stage_4.wav"),
	]
	if ResourceLoader.exists("res://assets/audio/battle_tension_drums.wav"):
		battle_tension_music.stream = load("res://assets/audio/battle_tension_drums.wav")
	map_music.finished.connect(func():
		if not muted and float(profile.get("music_volume", 1.0)) > 0.001 and not _shutting_down and is_inside_tree():
			map_music.play()
	)
	battle_music.finished.connect(func():
		if not muted and float(profile.get("music_volume", 1.0)) > 0.001 and not _shutting_down and is_inside_tree():
			battle_music.play()
	)
	battle_tension_music.finished.connect(func():
		if not muted and float(profile.get("music_volume", 1.0)) > 0.001 and not _shutting_down and is_inside_tree() and (_low_hp_tension_active or _boss_phase_music_active) and battle_tension_music.volume_db > -40.0:
			battle_tension_music.play()
	)
	_build_sfx()

func _stop_and_clear_audio() -> void:
	_shutting_down = true
	_kill_music_tweens()
	_stop_music_fade_out()
	_boss_phase_music_active = false
	_low_hp_tension_active = false
	for player in [map_music, battle_music, battle_tension_music]:
		if player != null and is_instance_valid(player):
			player.stop()
			player.stream = null
	for sfx_player in _sfx_pool:
		if sfx_player != null and is_instance_valid(sfx_player):
			sfx_player.stop()
			sfx_player.stream = null
	_sfx_pool.clear()
	map_music_streams.clear()
	battle_music_streams.clear()
	_sfx_cache.clear()

func shutdown_for_exit() -> void:
	Engine.time_scale = 1.0
	screen_generation += 1
	battle_session += 1
	_sfx_delay_gen += 1
	auto_battle_active = false
	_stop_and_clear_audio()
	var in_tree := is_inside_tree()
	for child in get_children():
		if child is AudioStreamPlayer:
			continue
		if not in_tree:
			remove_child(child)
			child.free()
		else:
			child.queue_free()
	root = null
	overlay = null

func _exit_tree() -> void:
	_stop_and_clear_audio()

func _build_sfx() -> void:
	for old_player in _sfx_pool:
		if old_player != null and is_instance_valid(old_player):
			old_player.stop()
			if old_player.get_parent() != null:
				old_player.get_parent().remove_child(old_player)
			old_player.free()
	_sfx_pool.clear()
	for i in range(SFX_POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.name = "SFXPlayer_%d" % i
		player.bus = "SFX"
		add_child(player)
		_sfx_pool.append(player)
	
	var sfx_files := [
		"card_play", "card_draw", "attack_slash", "attack_heavy",
		"shield_gain", "heal", "buff", "resonance_combustion",
		"resonance_sunder", "resonance_fortify", "enemy_hit",
		"enemy_defeat", "boss_phase2", "battle_victory",
		"battle_defeat", "coin", "chest_open",
		"button", "tab_switch", "error", "card_upgrade",
		"equip", "turn_start", "ultimate"
	]
	for sfx_name in sfx_files:
		var path := "res://assets/audio/sfx/sfx_%s.wav" % sfx_name
		if ResourceLoader.exists(path):
			_sfx_cache[sfx_name] = load(path)

func _is_in_active_combat() -> bool:
	if combat == null or not is_instance_valid(combat) or combat.state == null:
		return false
	var phase: String = str(combat.state.get("phase", ""))
	return phase == "player" or phase == "enemy"

func play_sfx(sfx_name: String, pitch_range: float = 0.06, volume_db: float = 0.0) -> void:
	if _shutting_down or sfx_muted or sfx_name.is_empty(): return
	var sfx_vol: float = float(profile.get("sfx_volume", 1.0)) if profile != null else 1.0
	if sfx_vol <= 0.001: return
	var stream: AudioStream = _sfx_cache.get(sfx_name, null)
	if stream == null:
		var path := "res://assets/audio/sfx/sfx_%s.wav" % sfx_name
		if ResourceLoader.exists(path):
			stream = load(path)
			_sfx_cache[sfx_name] = stream
		else:
			return
	if _sfx_pool.is_empty():
		return
	var player: AudioStreamPlayer = _sfx_pool[_sfx_pool_index]
	_sfx_pool_index = (_sfx_pool_index + 1) % _sfx_pool.size()
	if not is_instance_valid(player) or not player.is_inside_tree():
		return
	player.stop()
	player.stream = stream
	var vol_offset: float = 0.0 if sfx_vol >= 0.99 else linear_to_db(maxf(sfx_vol, 0.001))
	player.volume_db = volume_db + vol_offset
	var effective_pitch_range: float = 0.0 if sfx_name in TONAL_SFX else pitch_range
	var base_scale: float = 1.0
	var combo_mult: float = 1.0
	var use_combo_ladder := false
	if _is_in_active_combat() and (sfx_name == "card_play" or sfx_name == "attack_slash"):
		var combo_cnt: int = int(combat.state.get("turn_combo_count", 0))
		if combo_cnt > 0:
			const PENTATONIC_SCALE: Array[float] = [1.0, 1.125, 1.25, 1.5, 1.667, 2.0]
			var note_idx: int = clampi(combo_cnt - 1, 0, PENTATONIC_SCALE.size() - 1)
			combo_mult = PENTATONIC_SCALE[note_idx]
			use_combo_ladder = true
	if not use_combo_ladder and effective_pitch_range > 0.0:
		base_scale = randf_range(1.0 - effective_pitch_range, 1.0 + effective_pitch_range)
	player.pitch_scale = clampf(base_scale * combo_mult, 0.5, 2.5)
	player.play()

func play_sfx_delayed(sfx_name: String, delay_sec: float, pitch_range: float = 0.06, volume_db: float = 0.0, bind_screen_gen: bool = false) -> void:
	if _shutting_down or sfx_muted or sfx_name.is_empty() or not is_inside_tree() or get_tree() == null:
		return
	if delay_sec <= 0.0:
		play_sfx(sfx_name, pitch_range, volume_db)
		return
	var captured_audio_gen: int = _sfx_delay_gen
	var captured_screen_gen: int = screen_generation
	get_tree().create_timer(delay_sec, true, false, true).timeout.connect(func():
		if not is_instance_valid(self) or _shutting_down or not is_inside_tree():
			return
		if captured_audio_gen != _sfx_delay_gen:
			return
		if bind_screen_gen and screen_generation != captured_screen_gen:
			return
		play_sfx(sfx_name, pitch_range, volume_db)
	)

static func equal_power_fade_in_db(t: float, target_db: float, floor_db: float = MUSIC_SILENT_DB) -> float:
	var clamped_t: float = clampf(t, 0.0, 1.0)
	if clamped_t <= 0.0:
		return floor_db
	var gain: float = sin(clamped_t * PI * 0.5)
	if gain <= 0.0001:
		return floor_db
	return maxf(floor_db, target_db + linear_to_db(gain))

static func equal_power_fade_out_db(t: float, start_db: float, floor_db: float = MUSIC_SILENT_DB) -> float:
	var clamped_t: float = clampf(t, 0.0, 1.0)
	if clamped_t >= 1.0:
		return floor_db
	var gain: float = cos(clamped_t * PI * 0.5)
	if gain <= 0.0001:
		return floor_db
	return maxf(floor_db, start_db + linear_to_db(gain))

static func _linear_gain_ramp_db(t: float, start_db: float, target_db: float, floor_db: float = MUSIC_SILENT_DB) -> float:
	var clamped_t: float = clampf(t, 0.0, 1.0)
	var start_lin: float = db_to_linear(start_db) if start_db > floor_db + 0.01 else 0.0
	var dest_lin: float = db_to_linear(target_db) if target_db > floor_db + 0.01 else 0.0
	var cur_lin: float = lerpf(start_lin, dest_lin, sin(clamped_t * PI * 0.5))
	if cur_lin <= 0.0001:
		return floor_db
	return maxf(floor_db, linear_to_db(cur_lin))

func _play_music(battle := false, stage_or_chapter: int = -1) -> void:
	if _shutting_down: return
	if battle and not battle_music_streams.is_empty():
		var pre_stage_idx: int = stage_or_chapter if stage_or_chapter >= 0 else (int(profile.get("position", 0)) % 5 if profile != null else 0)
		_current_battle_stage_idx = clampi(pre_stage_idx, 0, battle_music_streams.size() - 1)
	var mus_vol: float = float(profile.get("music_volume", 1.0)) if profile != null else 1.0
	if muted or mus_vol <= 0.001:
		_kill_music_tweens()
		_stop_music_fade_out()
		for p in [map_music, battle_music, battle_tension_music]:
			if p != null and is_instance_valid(p):
				p.volume_db = MUSIC_SILENT_DB
				p.stop()
		return
	_music_fade_gen += 1
	var fade_gen: int = _music_fade_gen
	if _music_fade_tween != null and _music_fade_tween.is_valid():
		_music_fade_tween.kill()
	_music_fade_tween = null
	var target_db: float = _music_base_db()
	if battle:
		if battle_music_streams.is_empty(): return
		var stage_idx: int = stage_or_chapter if stage_or_chapter >= 0 else (int(profile.get("position", 0)) % 5 if profile != null else 0)
		var stream_idx: int = clampi(stage_idx, 0, battle_music_streams.size() - 1)
		_current_battle_stage_idx = stream_idx
		var target_stream: AudioStream = battle_music_streams[stream_idx] if battle_music_streams.size() > stream_idx else null
		var switching_battle_stream: bool = battle_music != null and is_instance_valid(battle_music) and target_stream != null and battle_music.stream != target_stream
		if switching_battle_stream:
			_boss_phase_music_active = false
			_low_hp_tension_active = false
			if _tension_tween != null and _tension_tween.is_valid():
				_tension_tween.kill()
			_tension_tween = null
		var battle_target_db: float = _effective_battle_music_db()
		var battle_pitch: float = 1.0
		if not is_inside_tree():
			_stop_music_fade_out()
			if map_music != null and is_instance_valid(map_music):
				map_music.volume_db = MUSIC_SILENT_DB
				map_music.stop()
			if switching_battle_stream and battle_tension_music != null and is_instance_valid(battle_tension_music):
				battle_tension_music.volume_db = MUSIC_SILENT_DB
				battle_tension_music.stop()
			if battle_music != null and is_instance_valid(battle_music):
				if target_stream != null:
					battle_music.stream = target_stream
				battle_music.pitch_scale = battle_pitch
				battle_music.volume_db = battle_target_db
			return
		var has_battle: bool = battle_music != null and is_instance_valid(battle_music)
		var same_player_switch: bool = has_battle and battle_music.playing and target_stream != null and battle_music.stream != null and battle_music.stream != target_stream
		if same_player_switch and _music_fade_out_player != null and is_instance_valid(_music_fade_out_player):
			var out_pos: float = battle_music.get_playback_position()
			_music_fade_out_player.stream = battle_music.stream
			_music_fade_out_player.volume_db = battle_music.volume_db
			_music_fade_out_player.pitch_scale = battle_music.pitch_scale
			_music_fade_out_player.play(out_pos)
		var has_map_fade: bool = map_music != null and is_instance_valid(map_music) and map_music.playing
		var has_tension_fade: bool = switching_battle_stream and battle_tension_music != null and is_instance_valid(battle_tension_music) and battle_tension_music.playing
		var has_fade_out: bool = _music_fade_out_player != null and is_instance_valid(_music_fade_out_player) and _music_fade_out_player.playing
		if has_map_fade or has_tension_fade or has_battle or has_fade_out:
			var tw := create_tween().set_parallel(true)
			_music_fade_tween = tw
			if has_map_fade:
				var map_start_db: float = map_music.volume_db
				tw.tween_method(func(t: float):
					if map_music != null and is_instance_valid(map_music):
						map_music.volume_db = equal_power_fade_out_db(t, map_start_db)
				, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
			elif map_music != null and is_instance_valid(map_music):
				map_music.volume_db = MUSIC_SILENT_DB
			if has_tension_fade:
				var tension_start_db: float = battle_tension_music.volume_db
				tw.tween_method(func(t: float):
					if battle_tension_music != null and is_instance_valid(battle_tension_music):
						battle_tension_music.volume_db = equal_power_fade_out_db(t, tension_start_db)
				, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
			elif switching_battle_stream and battle_tension_music != null and is_instance_valid(battle_tension_music):
				battle_tension_music.volume_db = MUSIC_SILENT_DB
			if has_fade_out:
				var fo_start_db: float = _music_fade_out_player.volume_db
				tw.tween_method(func(t: float):
					if _music_fade_out_player != null and is_instance_valid(_music_fade_out_player):
						_music_fade_out_player.volume_db = equal_power_fade_out_db(t, fo_start_db)
				, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
			if has_battle:
				battle_music.pitch_scale = battle_pitch
				var incoming_needs_start: bool = (target_stream != null and battle_music.stream != target_stream) or not battle_music.playing
				if incoming_needs_start:
					battle_music.stop()
					if target_stream != null:
						battle_music.stream = target_stream
					battle_music.volume_db = MUSIC_SILENT_DB
					battle_music.play()
					tw.tween_method(func(t: float):
						if battle_music != null and is_instance_valid(battle_music):
							battle_music.volume_db = equal_power_fade_in_db(t, battle_target_db)
					, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
				else:
					var start_in_db: float = battle_music.volume_db
					tw.tween_method(func(t: float):
						if battle_music != null and is_instance_valid(battle_music):
							battle_music.volume_db = _linear_gain_ramp_db(t, start_in_db, battle_target_db)
					, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
			tw.finished.connect(func():
				if fade_gen != _music_fade_gen or _shutting_down:
					return
				if map_music != null and is_instance_valid(map_music) and map_music.volume_db <= -75.0:
					map_music.stop()
				if battle_tension_music != null and is_instance_valid(battle_tension_music) and battle_tension_music.volume_db <= -75.0 and not (_low_hp_tension_active or _boss_phase_music_active):
					battle_tension_music.stop()
				_stop_music_fade_out()
			)
	else:
		_boss_phase_music_active = false
		_low_hp_tension_active = false
		if _tension_tween != null and _tension_tween.is_valid():
			_tension_tween.kill()
		_tension_tween = null
		var ch: int = stage_or_chapter if stage_or_chapter >= 0 else current_map_chapter
		var biome_idx: int = posmod(ch, 6)
		var target_stream: AudioStream = null
		if map_music_streams.size() > biome_idx and map_music_streams[biome_idx] != null:
			target_stream = map_music_streams[biome_idx]
		elif map_music != null and is_instance_valid(map_music):
			target_stream = map_music.stream
		if not is_inside_tree():
			_stop_music_fade_out()
			if battle_music != null and is_instance_valid(battle_music):
				battle_music.pitch_scale = 1.0
				battle_music.volume_db = MUSIC_SILENT_DB
				battle_music.stop()
			if battle_tension_music != null and is_instance_valid(battle_tension_music):
				battle_tension_music.volume_db = MUSIC_SILENT_DB
				battle_tension_music.stop()
			if map_music != null and is_instance_valid(map_music):
				if target_stream != null:
					map_music.stream = target_stream
				_current_map_biome_idx = biome_idx
				map_music.volume_db = target_db
			return
		var has_map: bool = map_music != null and is_instance_valid(map_music)
		var same_player_switch: bool = has_map and map_music.playing and target_stream != null and map_music.stream != null and map_music.stream != target_stream
		if same_player_switch and _music_fade_out_player != null and is_instance_valid(_music_fade_out_player):
			var out_pos: float = map_music.get_playback_position()
			_music_fade_out_player.stream = map_music.stream
			_music_fade_out_player.volume_db = map_music.volume_db
			_music_fade_out_player.pitch_scale = map_music.pitch_scale
			_music_fade_out_player.play(out_pos)
		var has_battle_fade: bool = battle_music != null and is_instance_valid(battle_music) and battle_music.playing
		var has_tension_fade: bool = battle_tension_music != null and is_instance_valid(battle_tension_music) and battle_tension_music.playing
		var has_fade_out: bool = _music_fade_out_player != null and is_instance_valid(_music_fade_out_player) and _music_fade_out_player.playing
		if has_battle_fade or has_tension_fade or has_map or has_fade_out:
			var tw := create_tween().set_parallel(true)
			_music_fade_tween = tw
			if battle_music != null and is_instance_valid(battle_music):
				battle_music.pitch_scale = 1.0
				if has_battle_fade:
					var bm_start_db: float = battle_music.volume_db
					tw.tween_method(func(t: float):
						if battle_music != null and is_instance_valid(battle_music):
							battle_music.volume_db = equal_power_fade_out_db(t, bm_start_db)
					, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
				else:
					battle_music.volume_db = MUSIC_SILENT_DB
			if battle_tension_music != null and is_instance_valid(battle_tension_music):
				if has_tension_fade:
					var tm_start_db: float = battle_tension_music.volume_db
					tw.tween_method(func(t: float):
						if battle_tension_music != null and is_instance_valid(battle_tension_music):
							battle_tension_music.volume_db = equal_power_fade_out_db(t, tm_start_db)
					, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
				else:
					battle_tension_music.volume_db = MUSIC_SILENT_DB
			if has_fade_out:
				var fo_start_db: float = _music_fade_out_player.volume_db
				tw.tween_method(func(t: float):
					if _music_fade_out_player != null and is_instance_valid(_music_fade_out_player):
						_music_fade_out_player.volume_db = equal_power_fade_out_db(t, fo_start_db)
				, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
			if has_map:
				var incoming_needs_start: bool = (target_stream != null and map_music.stream != target_stream) or not map_music.playing
				if incoming_needs_start:
					map_music.stop()
					if target_stream != null:
						map_music.stream = target_stream
					_current_map_biome_idx = biome_idx
					map_music.volume_db = MUSIC_SILENT_DB
					map_music.play()
					tw.tween_method(func(t: float):
						if map_music != null and is_instance_valid(map_music):
							map_music.volume_db = equal_power_fade_in_db(t, target_db)
					, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
				else:
					var start_in_db: float = map_music.volume_db
					tw.tween_method(func(t: float):
						if map_music != null and is_instance_valid(map_music):
							map_music.volume_db = _linear_gain_ramp_db(t, start_in_db, target_db)
					, 0.0, 1.0, MUSIC_CROSSFADE_SEC)
			tw.finished.connect(func():
				if fade_gen != _music_fade_gen or _shutting_down:
					return
				if battle_music != null and is_instance_valid(battle_music) and battle_music.volume_db <= -75.0:
					battle_music.stop()
				if battle_tension_music != null and is_instance_valid(battle_tension_music) and battle_tension_music.volume_db <= -75.0:
					battle_tension_music.stop()
				_stop_music_fade_out()
			)

func _set_boss_phase_music(boosted: bool) -> void:
	if _boss_phase_music_active == boosted:
		return
	_boss_phase_music_active = boosted
	_refresh_battle_music_dynamics()

func _set_low_hp_tension_audio(enabled: bool) -> void:
	if _low_hp_tension_active == enabled:
		return
	_low_hp_tension_active = enabled
	_refresh_battle_music_dynamics()

func _refresh_battle_music_dynamics() -> void:
	var target_pitch: float = 1.0
	var target_battle_db: float = _effective_battle_music_db()
	var mus_vol: float = float(profile.get("music_volume", 1.0)) if profile != null else 1.0
	var drums_on: bool = (_low_hp_tension_active or _boss_phase_music_active) and not muted and mus_vol > 0.001 and not _shutting_down
	var base_db: float = _music_base_db()
	var target_tension_db: float = (base_db - 4.5 if _low_hp_tension_active else base_db - 2.5) if drums_on else MUSIC_SILENT_DB
	if _tension_tween != null and _tension_tween.is_valid():
		_tension_tween.kill()
	_tension_tween = null
	if not is_inside_tree():
		if battle_music != null and is_instance_valid(battle_music):
			battle_music.pitch_scale = target_pitch
			battle_music.volume_db = target_battle_db
		if battle_tension_music != null and is_instance_valid(battle_tension_music):
			battle_tension_music.volume_db = target_tension_db
			if not drums_on:
				battle_tension_music.stop()
		return
	var has_bm: bool = battle_music != null and is_instance_valid(battle_music)
	var has_tm: bool = battle_tension_music != null and is_instance_valid(battle_tension_music)
	if not has_bm and not has_tm:
		return
	var tension_started_fresh: bool = false
	if drums_on and has_tm and not battle_tension_music.playing:
		battle_tension_music.volume_db = -52.0
		battle_tension_music.play()
		tension_started_fresh = true
	var tw := create_tween().set_parallel(true)
	_tension_tween = tw
	if has_bm:
		tw.tween_property(battle_music, "pitch_scale", target_pitch, 0.45)
		tw.tween_property(battle_music, "volume_db", target_battle_db, 0.45)
	if has_tm:
		if drums_on:
			if tension_started_fresh:
				tw.tween_method(func(t: float):
					if battle_tension_music != null and is_instance_valid(battle_tension_music):
						battle_tension_music.volume_db = equal_power_fade_in_db(t, target_tension_db, -52.0)
				, 0.0, 1.0, 0.45)
			else:
				var tm_start_db: float = battle_tension_music.volume_db
				tw.tween_method(func(t: float):
					if battle_tension_music != null and is_instance_valid(battle_tension_music):
						battle_tension_music.volume_db = _linear_gain_ramp_db(t, tm_start_db, target_tension_db, -52.0)
				, 0.0, 1.0, 0.45)
		else:
			var tm_out_db: float = battle_tension_music.volume_db
			tw.tween_method(func(t: float):
				if battle_tension_music != null and is_instance_valid(battle_tension_music):
					battle_tension_music.volume_db = equal_power_fade_out_db(t, tm_out_db, MUSIC_SILENT_DB)
			, 0.0, 1.0, 0.45)
			tw.finished.connect(func():
				if battle_tension_music != null and is_instance_valid(battle_tension_music) and not (_low_hp_tension_active or _boss_phase_music_active):
					battle_tension_music.stop()
			)

func _apply_performance_settings() -> void:
	Engine.max_fps = int(profile.get("target_fps", 60))
	var eco: bool = bool(profile.get("eco_mode", false))
	OS.low_processor_usage_mode = eco

func _panel(color: Color, radius := 12, border := Color.TRANSPARENT) -> StyleBoxFlat:
	var style := StyleBoxFlat.new(); style.bg_color = color
	style.corner_radius_top_left = radius; style.corner_radius_top_right = radius; style.corner_radius_bottom_left = radius; style.corner_radius_bottom_right = radius
	if border.a > 0: style.border_width_left = 1; style.border_width_right = 1; style.border_width_top = 1; style.border_width_bottom = 1; style.border_color = border
	return style

func _label(text: String, size := 14, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, autowrap := false) -> Label:
	var value := Label.new(); value.text = text
	if font_cjk: value.add_theme_font_override("font", font_cjk)
	# Godot has no first-party hook into the OS's own Dynamic Type setting, so this multiplier
	# (Settings' Text Size control, TEXT_SCALE_OPTIONS) is a self-contained approximation
	# instead — every label in the game is built through this one function, so scaling here
	# reaches every screen without a per-callsite change.
	value.add_theme_font_size_override("font_size", int(round(size * float(profile.get("text_scale", 1.0)))))
	value.add_theme_color_override("font_color", color)
	value.horizontal_alignment = align
	if autowrap: value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	else: value.autowrap_mode = TextServer.AUTOWRAP_OFF
	return value

func _display_label(text: String, size := 16, color := TEXT, align := HORIZONTAL_ALIGNMENT_LEFT, autowrap := false) -> Label:
	var value := _label(text, size, color, align, autowrap)
	if font_display: value.add_theme_font_override("font", font_display)
	return value

func _style_active_toggle_button(btn: Button, active: bool, inactive_bg: Color = Color("1c333a"), margin_x: int = 10) -> void:
	if btn == null:
		return
	var fill: Color = BTN_ACTIVE_JADE if active else inactive_bg
	var border: Color = GOLD if active else Color("2a4d55")
	var ink: Color = Color("fff5dc") if active else TEXT
	btn.add_theme_color_override("font_color", ink)
	btn.add_theme_color_override("font_hover_color", ink)
	btn.add_theme_color_override("font_pressed_color", ink)
	for st_name in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBoxFlat = _button_style(fill, 10, border if st_name != "disabled" else Color("3a4a50"), st_name)
		if active and st_name != "disabled":
			sb.border_color = GOLD
			sb.set_border_width_all(2)
		sb.content_margin_left = margin_x
		sb.content_margin_right = margin_x
		btn.add_theme_stylebox_override(st_name, sb)

func _button_style(color: Color, radius: int = 10, border: Color = Color.TRANSPARENT, state: String = "normal") -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.corner_detail = 6

	match state:
		"pressed":
			style.bg_color = color.darkened(0.14)
			style.border_width_left = 1
			style.border_width_right = 1
			style.border_width_top = 2
			style.border_width_bottom = 1
			style.border_color = border if border.a > 0 else EMBER
			style.shadow_color = Color(0, 0, 0, 0.25)
			style.shadow_size = 1
			style.shadow_offset = Vector2(0, 1)
			style.content_margin_top = 4
			style.content_margin_bottom = 2
			style.content_margin_left = 10
			style.content_margin_right = 10
		"hover":
			style.bg_color = color.lightened(0.10)
			style.border_width_left = 1
			style.border_width_right = 1
			style.border_width_top = 2
			style.border_width_bottom = 2
			style.border_color = border if border.a > 0 else JADE
			style.shadow_color = Color(0, 0, 0, 0.35)
			style.shadow_size = 4
			style.shadow_offset = Vector2(0, 2)
			style.content_margin_top = 3
			style.content_margin_bottom = 3
			style.content_margin_left = 10
			style.content_margin_right = 10
		"disabled":
			style.bg_color = color.darkened(0.35)
			style.border_width_left = 1
			style.border_width_right = 1
			style.border_width_top = 1
			style.border_width_bottom = 1
			style.border_color = Color("2a3a40")
			style.shadow_size = 0
			style.content_margin_top = 3
			style.content_margin_bottom = 3
			style.content_margin_left = 10
			style.content_margin_right = 10
		_: # "normal"
			style.bg_color = color
			style.border_width_left = 1
			style.border_width_right = 1
			style.border_width_top = 2
			style.border_width_bottom = 2
			style.border_color = border if border.a > 0 else GOLD
			style.shadow_color = Color(0, 0, 0, 0.32)
			style.shadow_size = 3
			style.shadow_offset = Vector2(0, 2)
			style.content_margin_top = 3
			style.content_margin_bottom = 3
			style.content_margin_left = 10
			style.content_margin_right = 10
	return style

func _bind_touch_guard(btn: Button, callback: Callable, slop: float = 14.0, click_sfx: String = "button") -> void:
	if not callback.is_valid(): return
	var state := {
		"press_start": Vector2.ZERO,
		"drag_cancelled": false
	}
	btn.gui_input.connect(func(ev: InputEvent):
		if ev is InputEventScreenTouch or (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT):
			if ev.pressed:
				state.press_start = ev.position
				state.drag_cancelled = false
				btn.pivot_offset = btn.size * 0.5
				var tw := btn.create_tween()
				tw.tween_property(btn, "scale", Vector2(0.96, 0.96), 0.06).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			else:
				var tw := btn.create_tween()
				tw.tween_property(btn, "scale", Vector2(1.025, 1.025), 0.08).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
				tw.tween_property(btn, "scale", Vector2.ONE, 0.08).set_trans(Tween.TRANS_SINE)
		elif ev is InputEventScreenDrag or ev is InputEventMouseMotion:
			if not bool(state.drag_cancelled) and (ev.position - Vector2(state.press_start)).length() > slop:
				state.drag_cancelled = true
				var tw := btn.create_tween()
				tw.tween_property(btn, "scale", Vector2.ONE, 0.1)
	)
	btn.pressed.connect(func():
		if bool(state.drag_cancelled):
			state.drag_cancelled = false
			return
		if TouchScrollContainer.is_any_dragging:
			return
		if TouchScrollContainer.last_drag_finish_msec > 0 and Time.get_ticks_msec() - TouchScrollContainer.last_drag_finish_msec < 220:
			return
		if not click_sfx.is_empty() and not _shutting_down and is_inside_tree():
			play_sfx(click_sfx, 0.05, -7.0)
		callback.call()
	)

func _bind_scroll_safe_tap(ctrl: Control, callback: Callable, slop: float = 12.0, click_sfx: String = "button") -> void:
	if ctrl == null or not callback.is_valid():
		return
	var state := {
		"pressed_inside": false,
		"press_start": Vector2.ZERO,
		"drag_cancelled": false,
	}
	ctrl.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventScreenTouch or (ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT):
			if ev.pressed:
				state.pressed_inside = true
				state.press_start = ev.position
				state.drag_cancelled = false
			else:
				var was_pressed: bool = bool(state.pressed_inside)
				var was_cancelled: bool = bool(state.drag_cancelled)
				state.pressed_inside = false
				state.drag_cancelled = false
				if not was_pressed or was_cancelled:
					return
				if (ev.position - Vector2(state.press_start)).length() > slop:
					return
				if TouchScrollContainer.is_any_dragging:
					return
				if TouchScrollContainer.last_drag_finish_msec > 0 and Time.get_ticks_msec() - TouchScrollContainer.last_drag_finish_msec < 220:
					return
				if not click_sfx.is_empty() and not _shutting_down and is_inside_tree():
					play_sfx(click_sfx, 0.05, -7.0)
				callback.call()
		elif ev is InputEventScreenDrag or ev is InputEventMouseMotion:
			if bool(state.pressed_inside) and not bool(state.drag_cancelled) and (ev.position - Vector2(state.press_start)).length() > slop:
				state.drag_cancelled = true
	)

## WCAG 2.1 relative luminance (sRGB). Used to decide text colour against an arbitrary fill.
func _luminance(c: Color) -> float:
	var out := 0.0
	var weights: Array[float] = [0.2126, 0.7152, 0.0722]
	var chans: Array[float] = [c.r, c.g, c.b]
	for i in 3:
		var v: float = chans[i]
		out += weights[i] * (v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4))
	return out

## Contrast ratio between two colours, 1.0 (identical) to 21.0 (black on white).
func contrast_ratio(a: Color, b: Color) -> float:
	var la := _luminance(a)
	var lb := _luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)

## Pick the readable text colour for a given button fill.
func _ink_for(fill: Color) -> Color:
	const LIGHT_INK := Color.BLACK
	return LIGHT_INK if contrast_ratio(LIGHT_INK, fill) > contrast_ratio(TEXT, fill) else TEXT

func _button(text: String, callback: Callable, color := PANEL, min_size := Vector2(0,44), click_sfx: String = "button") -> Button:
	var value := Button.new(); value.text = text; value.custom_minimum_size = min_size
	if font_cjk: value.add_theme_font_override("font", font_cjk)
	value.add_theme_font_size_override("font_size", 12)
	value.add_theme_color_override("font_color", _ink_for(color))
	value.add_theme_stylebox_override("normal", _button_style(color, 10, GOLD, "normal"))
	value.add_theme_stylebox_override("hover", _button_style(color, 10, JADE, "hover"))
	value.add_theme_stylebox_override("pressed", _button_style(color, 10, EMBER, "pressed"))
	value.add_theme_stylebox_override("disabled", _button_style(color, 10, BTN_BORDER_SLATE, "disabled"))
	if callback.is_valid():
		_bind_touch_guard(value, callback, 14.0, click_sfx)
	return value

func _oauth_button(provider: String, on_press: Callable, btn_name: String, font_size: int = 12) -> Button:
	var is_apple: bool = (provider == "apple")
	var label_text: String = t("ui.auth_apple") if is_apple else t("ui.auth_google")
	var bg_col: Color = Color("080808") if is_apple else Color("f0f2f5")
	var border_col: Color = Color("444444") if is_apple else Color("cbd5e1")
	var icon_path: String = "res://assets/icons/icon_apple.png" if is_apple else "res://assets/icons/icon_google.png"

	var btn := _button(label_text, on_press, bg_col, Vector2(0, 44))
	btn.name = btn_name
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if font_cjk:
		btn.add_theme_font_override("font", font_cjk)
	btn.add_theme_font_size_override("font_size", font_size)
	if is_apple:
		btn.add_theme_color_override("font_color", Color.WHITE)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color("e5e7eb"))
	else:
		btn.add_theme_color_override("font_color", Color("1f1f1f"))
		btn.add_theme_color_override("font_hover_color", Color("111111"))
		btn.add_theme_color_override("font_pressed_color", Color("000000"))

	for st in ["normal", "hover", "pressed"]:
		var s := _button_style(bg_col, 8, border_col, st)
		s.content_margin_left = 36
		s.content_margin_right = 12
		btn.add_theme_stylebox_override(st, s)

	var icon := TextureRect.new()
	icon.name = "OAuthIcon"
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = load(icon_path)
	icon.custom_minimum_size = Vector2(16, 16)
	icon.anchor_left = 0.0
	icon.anchor_top = 0.0
	icon.anchor_right = 0.0
	icon.anchor_bottom = 0.0
	icon.offset_left = 12.0
	icon.offset_top = 14.0
	icon.offset_right = 28.0
	icon.offset_bottom = 30.0
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(icon)
	return btn

func _create_card_cost_badge(cost: int, accent: Color, can_afford: bool = true, diameter: float = 26.0) -> Control:
	var badge := Panel.new()
	badge.name = "CardCostBadge"
	badge.custom_minimum_size = Vector2(diameter, diameter)
	badge.size = badge.custom_minimum_size
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var rad: int = int(diameter / 2.0)
	var bg_col: Color = accent if can_afford else Color("221012")
	var border_col: Color = accent.lightened(0.25) if can_afford else Color("7f1d1d")
	var style := StyleBoxFlat.new()
	style.bg_color = bg_col
	style.corner_radius_top_left = rad
	style.corner_radius_top_right = rad
	style.corner_radius_bottom_left = rad
	style.corner_radius_bottom_right = rad
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.border_color = border_col
	style.shadow_color = Color(0, 0, 0, 0.45)
	style.shadow_size = 3
	style.shadow_offset = Vector2(0, 1)
	badge.add_theme_stylebox_override("panel", style)

	var glint := ColorRect.new()
	glint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glint.custom_minimum_size = Vector2(diameter * 0.22, diameter * 0.22)
	glint.size = glint.custom_minimum_size
	glint.position = Vector2(diameter * 0.22, diameter * 0.16)
	glint.color = Color(1.0, 1.0, 1.0, 0.55 if can_afford else 0.25)
	badge.add_child(glint)

	var font_col: Color = Color("140904") if can_afford else Color("fca5a5")
	var font_sz: int = int(diameter * 0.58)
	var lbl := _label(str(cost), font_sz, font_col, HORIZONTAL_ALIGNMENT_CENTER)
	lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(lbl)
	return badge

func _texture(path: String) -> Texture2D:
	return load("res://assets/%s" % path)

func _background(file: String, opacity := .42) -> TextureRect:
	var image := TextureRect.new(); image.texture = _texture("backgrounds/%s" % file); image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED; image.modulate = Color(1,1,1,opacity); image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return image

func _get_radial_glow_texture(key: String, inner_color: Color, mid_color: Color, outer_color: Color, size_px: int = 64) -> GradientTexture2D:
	if _radial_glow_cache.has(key):
		return _radial_glow_cache[key] as GradientTexture2D
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	grad.colors = PackedColorArray([inner_color, mid_color, outer_color])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = size_px
	tex.height = size_px
	_radial_glow_cache[key] = tex
	return tex

func _get_atmosphere_vignette_texture() -> GradientTexture2D:
	if _atmosphere_vignette_tex != null:
		return _atmosphere_vignette_tex
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	grad.colors = PackedColorArray([
		Color(0.02, 0.05, 0.07, 0.08),
		Color(0.02, 0.05, 0.07, 0.36),
		Color(0.02, 0.05, 0.07, 0.78),
	])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.42)
	tex.fill_to = Vector2(1.15, 0.42)
	tex.width = 128
	tex.height = 128
	_atmosphere_vignette_tex = tex
	return tex

func _add_screen_atmosphere(tint: Color = Color("83e4c1"), bg_file: String = "lantern-marsh-v1.jpg", opacity: float = 0.15) -> Control:
	if root == null or not is_instance_valid(root):
		return null
	var existing: Node = root.get_node_or_null("ScreenAtmosphere")
	if existing != null and is_instance_valid(existing):
		_free_node_safe(existing)
	var atmo := Control.new()
	atmo.name = "ScreenAtmosphere"
	atmo.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	atmo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(atmo)
	root.move_child(atmo, 0)

	var base := ColorRect.new()
	base.name = "AtmoBase"
	base.color = BG
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atmo.add_child(base)

	var bg := TextureRect.new()
	bg.name = "AtmoBackdrop"
	bg.texture = _texture("backgrounds/%s" % bg_file)
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.modulate = Color(tint.r, tint.g, tint.b, clampf(opacity, 0.0, 0.49))
	atmo.add_child(bg)

	var vignette := TextureRect.new()
	vignette.name = "AtmoVignette"
	vignette.texture = _get_atmosphere_vignette_texture()
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atmo.add_child(vignette)

	return atmo

func _currency_pill(icon_tex: Texture2D, amount: int, color: Color, on_click := Callable()) -> Control:
	var pill := Button.new()
	pill.focus_mode = Control.FOCUS_NONE
	pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var num_str := "%d" % amount
	var min_w: float = maxf(48.0, 34.0 + float(num_str.length()) * 8.0)
	pill.custom_minimum_size = Vector2(min_w, 44.0)
	var normal_box := _panel(Color("0d1e23"), 12, Color(color.r, color.g, color.b, 0.45))
	normal_box.content_margin_left = 5; normal_box.content_margin_right = 5
	normal_box.content_margin_top = 4; normal_box.content_margin_bottom = 4
	var hover_box := _panel(Color("152c34"), 12, color)
	hover_box.content_margin_left = 5; hover_box.content_margin_right = 5
	hover_box.content_margin_top = 4; hover_box.content_margin_bottom = 4
	var pressed_box := _panel(Color("081316"), 12, color)
	pressed_box.content_margin_left = 5; pressed_box.content_margin_right = 5
	pressed_box.content_margin_top = 4; pressed_box.content_margin_bottom = 4
	pill.add_theme_stylebox_override("normal", normal_box)
	pill.add_theme_stylebox_override("hover", hover_box)
	pill.add_theme_stylebox_override("pressed", pressed_box)
	pill.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 5; row.offset_right = -5
	row.add_theme_constant_override("separation", 4)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(row)
	if icon_tex != null:
		var ico := TextureRect.new()
		ico.texture = icon_tex
		ico.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ico.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ico.custom_minimum_size = Vector2(18, 18)
		ico.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(ico)
	var lbl := _label(num_str, 12, color)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lbl)
	if on_click.is_valid():
		_bind_touch_guard(pill, on_click)
	else:
		_bind_touch_guard(pill, func(): show_treasury_inspector())
	return pill

# One currency, one icon. The HUD and Treasury screens already drew hud_gold/jade/dust.png, but
# the shop and camp screens printed the ◆/✧/◈ glyphs instead — so the same currency showed up as
# a designed illustration on one screen and a substitute vector character on another. Every
# widget that displays an amount now goes through these three helpers, and the glyphs are gone
# from the amount strings entirely (a Label can't embed a texture; only a real child node can).
const CURRENCY_ICON_PATHS := {
	"gold": "res://assets/icons/hud_gold.png",
	"jade": "res://assets/icons/hud_jade.png",
	"dust": "res://assets/icons/hud_dust.png",
	"stamina": "res://assets/icons/hud_stamina.png",
}

func _currency_icon(kind: String, px := 16) -> TextureRect:
	return _named_icon(str(CURRENCY_ICON_PATHS.get(kind, "")), px)

# The designed navigation icons (assets/icons/nav_*.png). Section headers used to identify themselves
# with emoji (🏆 👥) instead, which render as a different typeface's coloured glyph on every device
# and never match the game's own palette.
func _nav_icon(name: String, px := 26) -> TextureRect:
	return _named_icon("res://assets/icons/%s.png" % name, px)

func _named_icon(res_path: String, px := 16) -> TextureRect:
	var tex := TextureRect.new()
	if res_path != "" and ResourceLoader.exists(res_path):
		tex.texture = load(res_path)
	tex.custom_minimum_size = Vector2(px, px)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tex

func _vector_icon(icon_kind: String, px: float = 14.0, col: Color = TEXT, node_name: String = "") -> GameIcon:
	var icon := GameIcon.new()
	if not node_name.is_empty():
		icon.name = node_name
	icon.kind = icon_kind
	icon.icon_color = col
	icon.custom_minimum_size = Vector2(px, px)
	icon.size = Vector2(px, px)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon

func _lock_icon(px: float = 12.0, col: Color = MUTED) -> GameIcon:
	return _vector_icon("lock", px, col, "LockIcon")

func _locked_label_row(text: String, font_size: int = 10, text_color: Color = MUTED, icon_color: Color = Color.TRANSPARENT, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, wrap: bool = false) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		row.alignment = BoxContainer.ALIGNMENT_CENTER
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		row.alignment = BoxContainer.ALIGNMENT_END
	else:
		row.alignment = BoxContainer.ALIGNMENT_BEGIN
	var ic_col: Color = text_color if icon_color == Color.TRANSPARENT else icon_color
	row.add_child(_lock_icon(maxf(10.0, float(font_size)), ic_col))
	var use_wrap: bool = wrap
	if use_wrap and align == HORIZONTAL_ALIGNMENT_CENTER and font_cjk != null:
		var scaled_fs: int = int(round(font_size * float(profile.get("text_scale", 1.0))))
		if font_cjk.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, scaled_fs).x <= 260.0:
			use_wrap = false
	var lbl := _label(text, font_size, text_color, HORIZONTAL_ALIGNMENT_LEFT if use_wrap else align, use_wrap)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if use_wrap:
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	return row

func _clear_locked_button_content(btn: Button) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	var old_holder: Node = btn.get_node_or_null("LockedContentHolder")
	if old_holder != null:
		btn.remove_child(old_holder)
		old_holder.free()
	btn.set_meta("locked", false)

func _apply_locked_button_content(btn: Button, text: String, font_size: int = 11, text_color: Color = MUTED, icon_px: float = 11.0, max_text_width: float = -1.0) -> void:
	_clear_locked_button_content(btn)
	btn.text = ""
	btn.set_meta("locked", true)
	for st_name in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			var sbf := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
			sbf.border_color = BTN_BORDER_SLATE
			sbf.set_border_width_all(1)
			btn.add_theme_stylebox_override(st_name, sbf)
	var holder := CenterContainer.new()
	holder.name = "LockedContentHolder"
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_lock_icon(icon_px, text_color))
	var chosen_fs: int = font_size
	var scale_f: float = float(profile.get("text_scale", 1.0))
	if max_text_width > 0.0 and font_cjk != null:
		while chosen_fs > 10 and font_cjk.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(chosen_fs * scale_f))).x > max_text_width:
			chosen_fs -= 1
	var lbl := _label(text, chosen_fs, text_color, HORIZONTAL_ALIGNMENT_CENTER)
	lbl.name = "LockedContentLabel"
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(lbl)
	holder.add_child(row)
	btn.add_child(holder)
	if btn.custom_minimum_size.x <= 0.0 and not (btn.size_flags_horizontal & Control.SIZE_EXPAND_FILL):
		var measured_w: float = font_cjk.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(chosen_fs * scale_f))).x if font_cjk != null else float(text.length() * chosen_fs)
		btn.custom_minimum_size.x = maxf(44.0, ceilf(icon_px + 3.0 + measured_w + 18.0))

func _currency_amount(kind: String, amount: int, px := 15, color := TEXT, font_size := 11) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_currency_icon(kind, px))
	var amount_lbl := _label("%d" % amount, font_size, color)
	amount_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	amount_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(amount_lbl)
	return row

# costs: [["gold", 120], ["jade", 12]] — rendered in the given order, which is also the order
# ShopDeckScreen._resolve_payment() will try to charge them in, so what the row shows first is
# literally what gets deducted first.
func _currency_costs(costs: Array, px := 15, color := TEXT, font_size := 11, separated := true) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in costs.size():
		if i > 0:
			var sep := _label("/", font_size, MUTED)
			sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
			row.add_child(sep)
		row.add_child(_currency_amount(str(costs[i][0]), int(costs[i][1]), px, color, font_size))
	return row

# A Button that shows an icon-only price. Buttons that carry their label in `text` keep doing so
# (the shop's card tile buy button is found by its text in tests); this is for the price-only
# buttons where the old "◆80/✧8" text was the entire label.
func _currency_button(costs: Array, on_press: Callable, box_color: Color, accent: Color, min_size := Vector2(0, 44), enabled := true, prefix := "") -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = min_size
	btn.focus_mode = Control.FOCUS_NONE
	btn.disabled = not enabled
	btn.add_theme_stylebox_override("normal", _panel(box_color, 10, accent))
	btn.add_theme_stylebox_override("hover", _panel(box_color.lightened(0.08), 10, accent.lightened(0.20)))
	btn.add_theme_stylebox_override("pressed", _panel(box_color.darkened(0.12), 10, GOLD))
	btn.add_theme_stylebox_override("disabled", _panel(box_color.darkened(0.25), 10, Color("3a4a50")))
	var overlay := CenterContainer.new()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(overlay)
	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 3)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(content)
	if prefix != "":
		var prefix_lbl := _label(prefix, 12, TEXT if enabled else MUTED)
		prefix_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		prefix_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(prefix_lbl)
	content.add_child(_currency_costs(costs, 15, TEXT if enabled else MUTED, 11))
	if on_press.is_valid():
		_bind_touch_guard(btn, on_press)
	return btn

func _get_header_currencies_for_title(title: String) -> Array:
	if title == "SPIRITBOUND":
		return ["gold", "jade", "stamina", "dust"]

	var camp_titles := [
		t("ui.camp_title"), "ui.camp_title", "探险营地", "Expedition Camp", "CAMP", "Camp",
		t("ui.season_pass_title"), "ui.season_pass_title", "大道战令", "Season Pass"
	]
	for ct in camp_titles:
		if title == ct:
			return ["gold", "jade", "stamina", "dust"]

	var dust_shop_titles := [
		t("ui.shop_title"), "ui.shop_title", "万宝灵阁", "Spirit Shop", "SHOP", "Shop",
		t("ui.loadout_title"), "ui.loadout_title", "本命卡组", "Card Loadout", "LOADOUT", "Loadout", "DECK", "Deck",
		t("ui.upgrade_title"), "ui.upgrade_title", "符文强化", "Card Upgrades", "UPGRADE", "Upgrade",
		t("ui.purge_title"), "ui.purge_title", "道心净化", "Card Removal", "PURGE", "Purge",
		t("ui.compendium_title"), "ui.compendium_title", "万物通鉴", "Grand Compendium", "COMPENDIUM", "Compendium"
	]
	for dt in dust_shop_titles:
		if title == dt:
			return ["gold", "jade", "dust"]

	return ["gold", "jade", "stamina"]

func _create_currency_pill_by_id(id: String) -> Control:
	match id:
		"gold":
			var pill := _currency_pill(load("res://assets/icons/hud_gold.png"), int(profile.gold), GOLD)
			pill.name = "HeaderGoldPill"
			return pill
		"jade":
			var pill := _currency_pill(load("res://assets/icons/hud_jade.png"), int(profile.get("spirit_jade", 10)), Color("78e9c0"))
			pill.name = "HeaderJadePill"
			return pill
		"stamina":
			_ensure_stamina_current()
			var stamina_pill := _currency_pill(load("res://assets/icons/hud_stamina.png"), int(profile.get("stamina", {}).get("current", 100)), Color("5ec5ff"), func(): show_stamina_modal())
			stamina_pill.name = "HeaderStaminaPill"
			return stamina_pill
		"dust":
			var dust_pill := _currency_pill(load("res://assets/icons/hud_dust.png"), int(profile.get("spirit_dust", 0)), Color("c79bff"))
			dust_pill.name = "HeaderDustPill"
			return dust_pill
	return null

func _header(title: String, subtitle: String, back := Callable(), currencies: Array = []) -> HBoxContainer:
	var bar := HBoxContainer.new()
	bar.custom_minimum_size.y = 92
	bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	bar.add_theme_constant_override("separation", 0)
	bar.alignment = BoxContainer.ALIGNMENT_BEGIN

	var rows := VBoxContainer.new()
	rows.name = "HeaderRows"
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	bar.add_child(rows)

	var top_row := HBoxContainer.new()
	top_row.name = "HeaderTopRow"
	top_row.custom_minimum_size.y = 44
	top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_theme_constant_override("separation", 6)
	top_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	rows.add_child(top_row)

	var left_box := HBoxContainer.new()
	left_box.name = "HeaderLeftBox"
	left_box.add_theme_constant_override("separation", 6)
	left_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var effective_currencies := currencies
	if effective_currencies.is_empty():
		effective_currencies = _get_header_currencies_for_title(title)

	if title == "SPIRITBOUND":
		var logo := TextureRect.new()
		logo.name = "SpiritboundLogo"
		logo.texture = _get_localized_logo_texture()
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.custom_minimum_size = Vector2(148.0, 44.0)
		logo.size = logo.custom_minimum_size
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		left_box.add_child(logo)
	else:
		if back.is_valid():
			var back_btn := _button("‹", back, Color("17363e"), Vector2(44, 44))
			back_btn.name = "HeaderBackBtn"
			back_btn.add_theme_font_size_override("font_size", 20)
			back_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			left_box.add_child(back_btn)
	top_row.add_child(left_box)

	# Center expand-fill spacer (title text for non-logo screens)
	var copy := VBoxContainer.new()
	copy.name = "HeaderCenterBox"
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.alignment = BoxContainer.ALIGNMENT_CENTER
	copy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if title != "SPIRITBOUND":
		if title != "":
			copy.add_child(_display_label(title, 16, TEXT, HORIZONTAL_ALIGNMENT_CENTER))
		if subtitle != "":
			copy.add_child(_label(subtitle, 10, JADE, HORIZONTAL_ALIGNMENT_CENTER, true))
	top_row.add_child(copy)

	# Right spacer placeholder (balanced 44px on sub-screens with back button; replaced on map)
	var right_spacer := Control.new()
	right_spacer.name = "HeaderRightSpacer"
	right_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if title != "SPIRITBOUND" and back.is_valid():
		right_spacer.custom_minimum_size = Vector2(44, 0)
	top_row.add_child(right_spacer)

	# Row 2: Horizontal 44pt currency pills
	var pill_row := HBoxContainer.new()
	pill_row.name = "HeaderGoldRow" if title == "SPIRITBOUND" else "HeaderStatsBox"
	pill_row.add_theme_constant_override("separation", 4)
	pill_row.alignment = BoxContainer.ALIGNMENT_BEGIN if title == "SPIRITBOUND" else BoxContainer.ALIGNMENT_CENTER
	pill_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for cid in effective_currencies:
		var pill := _create_currency_pill_by_id(cid)
		if pill:
			pill_row.add_child(pill)
	rows.add_child(pill_row)

	return bar

# Thin delegators onto MapScreen (scripts/game_map_screen.gd) — kept here under their
# original names because both other game.gd code and ui_smoke.gd call them directly on
# `game`/`self`, and because SpiritGame's screen transitions call each other by bare name
# (show_map() -> show_camp() -> show_quests() -> ...); see MapScreen's own header comment for
# why this is composition (a `g` back-reference) rather than inheritance.
var offline_harvest_welcome_seen := false

func _maybe_show_offline_harvest_welcome() -> void:
	if offline_harvest_welcome_seen: return
	if overlay == null or DisplayServer.get_name() == "headless": return
	var unclaimed_secs := get_idle_harvest_unclaimed_seconds()
	var unclaimed_gold := get_idle_harvest_unclaimed_gold()
	if unclaimed_secs >= 3600 and unclaimed_gold >= 50:
		offline_harvest_welcome_seen = true
		show_idle_harvest_modal()

func show_map() -> void:
	current_screen_name = "map"
	await _map_screen.show_map()
	_maybe_show_offline_harvest_welcome()
func show_chapter_transition(cleared_ch: int, next_ch: int, on_complete := Callable()) -> void: _map_screen.show_chapter_transition(cleared_ch, next_ch, on_complete)
func _travel_to(index: int) -> void: await _map_screen._travel_to(index)

# Returns the effective node kind for a given stage index, respecting any branch choice the
# player has already made for that node. Falls back to content.node_kind() for fixed nodes
# (level 1 and 5) and for branch-able nodes where no choice has been stored yet.
func get_node_kind(index: int) -> String:
	var options: Array[String] = content.node_branch_options(index)
	if options.is_empty(): return content.node_kind(index)
	var chosen: String = str(profile.get("map_choices", {}).get(str(index), ""))
	if chosen != "" and chosen in options: return chosen
	return content.node_kind(index)  # fallback: use the original deterministic kind

# Persists a branch choice for a given stage index.  Called by the branch-picker UI in
# game_map_screen.gd the moment the player taps one of the two fork options.
func make_map_choice(index: int, kind: String) -> void:
	if not profile.get("map_choices") is Dictionary: profile.map_choices = {}
	profile.map_choices[str(index)] = kind
	SpiritSave.write(profile)

func _has_claimable_quest() -> bool: return _map_screen._has_claimable_quest()
func _has_claimable_camp_reward() -> bool: return _map_screen._has_claimable_camp_reward()
func _claimable_reward_count() -> int: return _map_screen._claimable_reward_count()
func _chapter_waypoints(chapter: int) -> Array: return _map_screen._chapter_waypoints(chapter)
func _chapter_has_unique_art(chapter: int) -> bool: return _map_screen._chapter_has_unique_art(chapter)
func _get_chapter_map_texture(chapter: int) -> Texture2D: return _map_screen._get_chapter_map_texture(chapter)
func _map_point(index: int) -> Vector2: return _map_screen._map_point(index)
func _build_road_curve(points: PackedVector2Array) -> Curve2D: return _map_screen._build_road_curve(points)
func _get_road_texture() -> NoiseTexture2D: return _map_screen._get_road_texture()
func _get_terrain_wash_texture(tint_index: int) -> GradientTexture2D: return _map_screen._get_terrain_wash_texture(tint_index)
func _get_terrain_grain_texture() -> NoiseTexture2D: return _map_screen._get_terrain_grain_texture()
func _get_mote_texture() -> GradientTexture2D: return _map_screen._get_mote_texture()
func _fade_strip(height: float, flipped: bool, base_color := BG) -> TextureRect:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(base_color.r, base_color.g, base_color.b, 1.0))
	gradient.set_color(1, Color(base_color.r, base_color.g, base_color.b, 0.0))
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.width = 4
	tex.height = 96
	tex.fill_from = Vector2(0, 1) if flipped else Vector2(0, 0)
	tex.fill_to = Vector2(0, 0) if flipped else Vector2(0, 1)
	var strip := TextureRect.new()
	strip.texture = tex
	strip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	strip.stretch_mode = TextureRect.STRETCH_SCALE
	strip.size = Vector2(MAP_WIDTH, height)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return strip
func _add_notification_dot(anchor: Control, btn_size: Vector2) -> void: _map_screen._add_notification_dot(anchor, btn_size)
func _clipboard_set(text: String) -> void:
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(text)
	clipboard_cache = text
func _clipboard_get() -> String:
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		return DisplayServer.clipboard_get()
	return clipboard_cache

func _toast(message: String, color := TEXT) -> void:
	if overlay == null: return
	var toast := _label(message, 14, color, HORIZONTAL_ALIGNMENT_CENTER)
	toast.position = Vector2(65, 110); toast.size = Vector2(260, 40)
	toast.add_theme_stylebox_override("normal", _panel(Color("153d42"), 14, color))
	overlay.add_child(toast)
	var tween := toast.create_tween()
	toast.tree_exited.connect(tween.kill)
	tween.tween_property(toast,"position:y",86,.22); tween.tween_interval(.95); tween.tween_property(toast,"modulate:a",0.0,.35); tween.tween_callback(toast.queue_free)

# One-time "you just unlocked X" toast the moment a gated Camp feature's threshold is first
# crossed, so a player discovers Compendium/Daily Trial/Weekly Challenge/Boss Rush/Abyss/
# Difficulty Tiers/Curse Run as they unlock instead of only by noticing a new tab appeared.
# Call after anything that can move profile.unlocked or profile.difficulty forward (a campaign
# win, a difficulty tier pick) — see SpiritContent.FEATURE_UNLOCKS' own comment for why entries
# are grouped by threshold rather than one call per feature. A no-op once every entry has fired
# once; safe to call liberally rather than trying to reason about exactly which call sites can
# possibly cross a threshold.
func _check_feature_unlocks() -> void:
	var seen: Array = profile.get("feature_unlocks_seen", [])
	var changed := false
	for entry in SpiritContent.FEATURE_UNLOCKS:
		var id: String = str(entry.id)
		if seen.has(id): continue
		var current: int = int(profile.unlocked) if str(entry.kind) == "unlocked" else int(profile.difficulty)
		if current >= int(entry.threshold):
			_toast(t(str(entry.toast_key)), GOLD)
			seen.append(id)
			changed = true
			if entry.has("title_key") and entry.has("desc_key"):
				_show_feature_unlock_modal(entry)
	if changed:
		profile.feature_unlocks_seen = seen
		SpiritSave.write(profile)

func _show_feature_unlock_modal(entry: Dictionary) -> void:
	if overlay == null: return
	var modal_name := "FeatureUnlockModal_%s" % str(entry.id)
	var existing: Node = overlay.get_node_or_null(modal_name)
	if existing:
		existing.queue_free()

	var modal := _modal_dialog(modal_name, func():
		var ex: Node = overlay.get_node_or_null(modal_name)
		_free_node_safe(ex)
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(310, 0)
	var panel_style := _panel(Color("09181d"), 18, GOLD)
	panel_style.content_margin_left = 20
	panel_style.content_margin_right = 20
	panel_style.content_margin_top = 22
	panel_style.content_margin_bottom = 20
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 12)
	panel.add_child(list)

	list.add_child(_label(t("ui.unlock_congrats"), 11, Color("78e9ff"), HORIZONTAL_ALIGNMENT_CENTER, true))

	var title_text: String = t(str(entry.get("title_key", "ui.unlock_congrats")))
	var title_lbl := _label(title_text, 17, GOLD, HORIZONTAL_ALIGNMENT_CENTER, true)
	title_lbl.name = "UnlockModalTitle"
	list.add_child(title_lbl)

	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color(GOLD.r, GOLD.g, GOLD.b, 0.35)
	list.add_child(sep)

	var desc_text: String = t(str(entry.get("desc_key", "")))
	var desc_lbl := _label(desc_text, 12, TEXT, HORIZONTAL_ALIGNMENT_CENTER, true)
	desc_lbl.custom_minimum_size.y = 52
	list.add_child(desc_lbl)

	var btn := _button(t("ui.unlock_modal_confirm"), func():
		var ex: Node = overlay.get_node_or_null(modal_name)
		_free_node_safe(ex)
	, JADE, Vector2(180, 44))
	btn.name = "UnlockConfirmBtn"
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	list.add_child(btn)

# Thin delegators onto BattleScreen (scripts/game_battle_screen.gd) — see MapScreen's header
# comment (game_map_screen.gd) for why composition rather than inheritance, and game.gd's own
# MapScreen delegator block above for why these keep their original bare names.
func _modifier(seed: int, stage: int) -> Dictionary: return _battle_screen._modifier(seed, stage)
func prepare_battle_session(active_mode: String = "") -> void: _battle_screen.prepare_battle_session(active_mode)
func is_special_battle_mode() -> bool: return _battle_screen.is_special_battle_mode()
func begin_battle(index: int) -> void: _battle_screen.begin_battle(index)
func show_battle() -> void: _battle_screen.show_battle()
func _apply_card_foil(node: CanvasItem, rarity: String, upgraded: bool, is_capstone := false, card_id := "") -> void: _battle_screen._apply_card_foil(node, rarity, upgraded, is_capstone, card_id)
func _build_player_stage() -> Control: return _battle_screen._build_player_stage()
func _flash_hit(sprite: CanvasItem, color := Color.WHITE, duration := 0.22) -> void: _battle_screen._flash_hit(sprite, color, duration)
func _animate_player_curse() -> void: await _battle_screen._animate_player_curse()
func _animate_player_shield_gain(amount: int) -> void: await _battle_screen._animate_player_shield_gain(amount)
func _apply_status_fx(unit: Control, sprite: Node2D, sprite_center: Vector2, sprite_radius: float, state: Dictionary) -> void: _battle_screen._apply_status_fx(unit, sprite, sprite_center, sprite_radius, state)
func _card_is_attack(card: Dictionary) -> bool: return _battle_screen._card_is_attack(card)
func _card_target_mode(card: Dictionary) -> String: return _battle_screen._card_target_mode(card)
func _living_enemies() -> Array: return _battle_screen._living_enemies()
func _tap_card(hand_index: int) -> void: _battle_screen._tap_card(hand_index)
func _modal_backdrop(node_name: String, on_dismiss: Callable) -> Button: return _battle_screen._modal_backdrop(node_name, on_dismiss)
func _show_info_popup(icon: Control, title: String, detail: String, accent: Color) -> void: _battle_screen._show_info_popup(icon, title, detail, accent)
func _clear_info_popup() -> void: _battle_screen._clear_info_popup()
func _tutorial_next_step() -> void: _battle_screen._tutorial_next_step()
func _tutorial_prev_step() -> void: _battle_screen._tutorial_prev_step()
func _finish_tutorial() -> void: _battle_screen._finish_tutorial()
func _clear_hold_preview() -> void: _battle_screen._clear_hold_preview()
func _big_card_face(card: Dictionary, rune_id: String) -> Panel: return _battle_screen._big_card_face(card, rune_id)
func _handle_targeting(event: InputEvent) -> bool: return _battle_screen._handle_targeting(event)
func _predict_damage(card: Dictionary, enemy_index: int) -> Dictionary: return _battle_screen._predict_damage(card, enemy_index)
func _show_damage_preview(card: Dictionary, enemy_index: int) -> void: _battle_screen._show_damage_preview(card, enemy_index)
func _clear_damage_preview() -> void: _battle_screen._clear_damage_preview()
func _show_cancel_zone(active: bool) -> void: _battle_screen._show_cancel_zone(active)
func show_pile_inspector(title_key: String, pile: Array) -> void: _battle_screen.show_pile_inspector(title_key, pile)
func _shake_screen(intensity: float, duration := 0.24) -> void: _battle_screen._shake_screen(intensity, duration)
func _show_valid_targets(mode: String) -> void: _battle_screen._show_valid_targets(mode)
func _clear_valid_targets() -> void: _battle_screen._clear_valid_targets()
func _attempt_play_card(hand_index: int, target: int) -> bool: return _battle_screen._attempt_play_card(hand_index, target)
func _maybe_end_turn() -> void: await _battle_screen._maybe_end_turn()
func _animate_finishing_blow(box: Control, sprite: Node2D) -> void: await _battle_screen._animate_finishing_blow(box, sprite)
func _enemy_turn() -> void: await _battle_screen._enemy_turn()
func _animate_enemy_action(box: Control, kind: String, enemy_state: Dictionary) -> void: await _battle_screen._animate_enemy_action(box, kind, enemy_state)
func _combat_event(kind: String, payload: Dictionary) -> void: _battle_screen._combat_event(kind, payload)
func _show_boss_phase_banner(title: String, subtitle: String, phase_num: int = 2) -> void: _battle_screen._show_boss_phase_banner(title, subtitle, phase_num)
func _leave_battle() -> void: _battle_screen._leave_battle()
func _show_hold_preview(card: Dictionary) -> void: _battle_screen._show_hold_preview(card)
func _set_enemy_targeted(enemy_index: int, targeted: bool) -> void:
	if _battle_screen: _battle_screen._set_enemy_targeted(enemy_index, targeted)
func _update_targeting_arc(start_pos: Vector2, target_pos: Vector2, is_locked: bool) -> void:
	if _battle_screen: _battle_screen._update_targeting_arc(start_pos, target_pos, is_locked)
func _clear_targeting_arc() -> void:
	if _battle_screen: _battle_screen._clear_targeting_arc()
func _update_hero_drag_tracking(drag_pos: Vector2) -> void:
	if _battle_screen and _battle_screen.has_method("_update_hero_drag_tracking"): _battle_screen._update_hero_drag_tracking(drag_pos)
func _clear_hero_drag_tracking() -> void:
	if _battle_screen and _battle_screen.has_method("_clear_hero_drag_tracking"): _battle_screen._clear_hero_drag_tracking()
func _preview_energy_drain(cost: int) -> void:
	if _battle_screen: _battle_screen._preview_energy_drain(cost)
func _clear_energy_drain_preview() -> void:
	if _battle_screen: _battle_screen._clear_energy_drain_preview()
func _cast_hero_ultimate(target: int = 0) -> void:
	if _battle_screen: _battle_screen._cast_hero_ultimate(target)
func begin_training_dummy_battle() -> void:
	if _camp_screen: _camp_screen.begin_training_dummy_battle()
func begin_tribulation_battle() -> void:
	if _camp_screen: _camp_screen.begin_tribulation_battle()
func begin_lethal_puzzle_battle(puzzle_id: String) -> void:
	if _camp_screen: _camp_screen.begin_lethal_puzzle_battle(puzzle_id)
func begin_pagoda_battle(floor: int = 1) -> void:
	if _camp_screen: _camp_screen.begin_pagoda_battle(floor)
# Computed properties, not plain delegator functions, because ui_smoke.gd reads/advances
# these as data (game.tutorial_step, game.TUTORIAL_STEPS) rather than calling a method.
var tutorial_step: int:
	get: return _battle_screen.tutorial_step
	set(value): _battle_screen.tutorial_step = value
var TUTORIAL_STEPS: Array[String]:
	get: return _battle_screen.TUTORIAL_STEPS

# Thin delegators onto RewardsScreen (scripts/game_rewards_screen.gd) — see MapScreen's
# header comment (game_map_screen.gd) for why composition rather than inheritance.
func show_reward() -> void: _rewards_screen.show_reward()
func _is_replay(index: int) -> bool: return _rewards_screen._is_replay(index)
func _is_stage_event_claimed(index: int) -> bool: return _rewards_screen._is_stage_event_claimed(index)
func _mark_stage_event_claimed(index: int) -> void: _rewards_screen._mark_stage_event_claimed(index)
func _compendium_dict(category: String) -> Dictionary: return _rewards_screen._compendium_dict(category)
func _mark_discovered(category: String, key: String) -> bool: return _rewards_screen._mark_discovered(category, key)
func _grant_bestiary_discovery_bonus(encounter: Dictionary) -> void: _rewards_screen._grant_bestiary_discovery_bonus(encounter)
func _card_discovered(id: String) -> bool: return _rewards_screen._card_discovered(id)
func _equip_discovered(id: String) -> bool: return _rewards_screen._equip_discovered(id)
func _rune_discovered(id: String) -> bool: return _rewards_screen._rune_discovered(id)
func _relic_discovered(id: String) -> bool: return _rewards_screen._relic_discovered(id)
func _bestiary_discovered(enemy_name: String) -> bool: return _rewards_screen._bestiary_discovered(enemy_name)
func _compendium_totals() -> Vector2i: return _rewards_screen._compendium_totals()
func _grant_mastery_xp(amount: int) -> void: _rewards_screen._grant_mastery_xp(amount)
func _current_hero_mastery_bonuses(consume_elixirs: bool = true) -> Dictionary: return _rewards_screen._current_hero_mastery_bonuses(consume_elixirs)
func _current_encounter() -> Dictionary: return _rewards_screen._current_encounter()
func _current_stage_label() -> String: return _rewards_screen._current_stage_label()
func _grant_stage_rewards() -> void: _rewards_screen._grant_stage_rewards()
func _finish_reward() -> void: _rewards_screen._finish_reward()
func show_reward_details() -> void: _rewards_screen.show_reward_details()
func show_battle_log() -> void: _rewards_screen.show_battle_log()
func show_run_recap() -> void: _rewards_screen.show_run_recap()
func _build_recap_poster_control(recap_data: Dictionary) -> Control: return _rewards_screen._build_recap_poster_control(recap_data)
func _capture_recap_image(recap_data: Dictionary) -> Image: return await _rewards_screen._capture_recap_image(recap_data)
func _export_recap_poster(recap_data: Dictionary) -> String: return await _rewards_screen._export_recap_poster(recap_data)
func _collect_card(card: Dictionary) -> void: _rewards_screen._collect_card(card)
func _smart_add_card(card: Dictionary) -> void: _rewards_screen._smart_add_card(card)
func show_event(index: int, kind: String) -> void: _rewards_screen.show_event(index, kind)
func _reward_card_row(card: Dictionary) -> Control: return _rewards_screen._reward_card_row(card)

# Thin delegators onto ShopDeckScreen (scripts/game_shop_deck_screen.gd) — see MapScreen's
# header comment (game_map_screen.gd) for why composition rather than inheritance.
func show_deck_purge(return_callback: Callable, cost := 0, on_done := Callable()) -> void: _shop_deck_screen.show_deck_purge(return_callback, cost, on_done)
func show_deck_upgrade(return_callback: Callable, on_done := Callable(), before_apply := Callable()) -> void: _shop_deck_screen.show_deck_upgrade(return_callback, on_done, before_apply)
func _shop_period() -> Dictionary: return _shop_deck_screen._shop_period()
func _shop_price(card: Dictionary, owned: int) -> int: return _shop_deck_screen._shop_price(card, owned)
func show_shop() -> void:
	current_screen_name = "shop"
	_shop_deck_screen.show_shop()
func _card_art_panel(card_id: String, art_size: Vector2, radius := 8) -> Control: return _shop_deck_screen._card_art_panel(card_id, art_size, radius)
func _cost_badge(cost: int, accent: Color, diameter := 26) -> Panel: return _shop_deck_screen._cost_badge(cost, accent, diameter)
func _add_ornate_frame(tile: Control, size: Vector2, accent: Color, rarity: String = "Common") -> void: _shop_deck_screen._add_ornate_frame(tile, size, accent, rarity)
func _rarity_star_row(rarity: String, color := GOLD, align := BoxContainer.ALIGNMENT_CENTER) -> HBoxContainer: return _shop_deck_screen._rarity_star_row(rarity, color, align)
func show_deck() -> void:
	if current_screen_name != "deck":
		deck_tools_expanded = false
		if profile.get("deck") is Array and profile.deck.size() == 25:
			_deck_entry_snapshot = profile.deck.duplicate()
	current_screen_name = "deck"
	_shop_deck_screen.show_deck()
func _exit_deck() -> void: _shop_deck_screen._exit_deck()
func _reconcile_all_deck_presets() -> void: _shop_deck_screen._reconcile_all_deck_presets()
func _card_build_score(card: Dictionary) -> float: return _shop_deck_screen._card_build_score(card)
func _auto_build_deck() -> void: _shop_deck_screen._auto_build_deck()
func _tab_bar(tabs: Array, active: String, on_pick: Callable) -> Control: return _shop_deck_screen._tab_bar(tabs, active, on_pick)
func show_loadout() -> void: _shop_deck_screen.show_loadout()
func show_reforge_modal(item_id: String) -> void: _shop_deck_screen.show_reforge_modal(item_id)
func _export_deck_code() -> void: _shop_deck_screen._export_deck_code()
func _show_import_deck_dialog() -> void: _shop_deck_screen._show_import_deck_dialog()
func _show_deck_lens_modal() -> void: _shop_deck_screen._show_deck_lens_modal()
func _show_victory_card_modal() -> void: _rewards_screen._show_victory_card_modal()
func _show_locked_node_intel(index: int) -> void: _map_screen._show_locked_node_intel(index)
var SHOP_STOCK_COUNT: int:
	get: return _shop_deck_screen.SHOP_STOCK_COUNT

# Thin delegators onto CampScreen (scripts/game_camp_screen.gd) — see MapScreen's header
# comment (game_map_screen.gd) for why composition rather than inheritance.
func show_compendium() -> void:
	current_screen_name = "compendium"
	_camp_screen.show_compendium()
func _claim_compendium_milestone(target: int) -> void: _camp_screen._claim_compendium_milestone(target)
func _equip(item: Dictionary) -> void: _camp_screen._equip(item)
func _socket(card_id: String) -> void: _camp_screen._socket(card_id)
func _format_countdown(target_unix: int) -> String: return _camp_screen._format_countdown(target_unix)
func show_quests() -> void:
	current_screen_name = "quests"
	_camp_screen.show_quests()
func show_camp() -> void:
	current_screen_name = "camp"
	_camp_screen.show_camp()
func show_challenges() -> void:
	current_screen_name = "challenges"
	_camp_screen.show_challenges()
func begin_daily_trial() -> void: _camp_screen.begin_daily_trial()
func begin_daily_challenge() -> void: _camp_screen.begin_daily_challenge()
func begin_weekly_challenge() -> void: _camp_screen.begin_weekly_challenge()
func begin_boss_rush_battle() -> void: _camp_screen.begin_boss_rush_battle()
# Pre-existing gap, not introduced by Phase 10: begin_abyss_battle() had no delegator at all,
# so it was only ever reachable via a button callback bound inside game_camp_screen.gd itself
# — uncallable as `game.begin_abyss_battle()` from any other file, tests included, until now.
func begin_abyss_battle() -> void: _camp_screen.begin_abyss_battle()
func begin_curse_run_battle() -> void: _camp_screen.begin_curse_run_battle()
func begin_world_event_battle() -> void: _camp_screen.begin_world_event_battle()
func begin_sandbox_battle(stage: int) -> void: _camp_screen.begin_sandbox_battle(stage)
func show_abyss_boon_draft() -> void: _camp_screen.show_abyss_boon_draft()
func show_season_pass() -> void:
	current_screen_name = "season_pass"
	_camp_screen.show_season_pass()
func show_spirit_draft() -> void: _camp_screen.show_spirit_draft()
func begin_phantom_arena() -> void: _camp_screen.begin_phantom_arena()
func begin_ghost_arena_battle() -> void: _camp_screen.begin_ghost_arena_battle()
func _start_ghost_duel(ghost_name: String, char_id: String, category: String, score: int) -> void: _camp_screen._start_ghost_duel(ghost_name, char_id, category, score)
func show_leaderboard(category: String = "abyss") -> void: _camp_screen.show_leaderboard(category)
func show_friends_modal() -> void: _camp_screen.show_friends_modal()

func _submit_abyss_record(floor_num: int) -> void:
	if floor_num <= 0: return
	var p_name: String = str(profile.get("name", ""))
	if p_name.is_empty(): p_name = str(profile.get("account", {}).get("username", ""))
	var char_id: String = _leaderboard_char_id(str(profile.get("hero_class", "fox_spirit")))
	SupabaseClient.submit_score("abyss", floor_num, p_name, char_id, {"boons": profile.get("abyss_boons", [])}, self)

func _submit_daily_trial_record(stage_num: int) -> void:
	if stage_num <= 0: return
	var p_name: String = str(profile.get("name", ""))
	if p_name.is_empty(): p_name = str(profile.get("account", {}).get("username", ""))
	var char_id: String = _leaderboard_char_id(str(profile.get("hero_class", "fox_spirit")))
	var streak: int = int(profile.daily_trial_record.get("streak", 0))
	var score: int = stage_num * 1000 + streak * 100
	SupabaseClient.submit_score("daily_trial", score, p_name, char_id, {"stage": stage_num, "streak": streak}, self)

func _submit_samsara_record(samsara_count: int) -> void:
	if samsara_count <= 0: return
	var p_name: String = str(profile.get("name", ""))
	if p_name.is_empty(): p_name = str(profile.get("account", {}).get("username", ""))
	var char_id: String = _leaderboard_char_id(str(profile.get("hero_class", "fox_spirit")))
	var score: int = samsara_count * 10 + int(profile.get("difficulty", 0))
	SupabaseClient.submit_score("samsara", score, p_name, char_id, {"cycles": samsara_count, "unlocked": int(profile.get("unlocked", 0))}, self)

func show_meridian_modal() -> void: _camp_screen.show_meridian_modal()

func upgrade_meridian_node(node_id: String) -> bool:
	var cur_allocated: Dictionary = profile.get("meridians", {}).duplicate()
	var cur_rank: int = int(cur_allocated.get(node_id, 0))
	var cost: int = content.meridian_cost(node_id, cur_rank)
	if cost < 0:
		return false
	var cur_dust: int = int(profile.get("spirit_dust", 0))
	if cur_dust < cost:
		_toast(t("ui.insufficient_dust"), Color("ff7070"))
		return false
	profile.spirit_dust = cur_dust - cost
	cur_allocated[node_id] = cur_rank + 1
	profile.meridians = cur_allocated
	SpiritSave.write(profile)
	var node_name := content.meridian_name(node_id, lang)
	_toast(tf("ui.meridian_upgrade_toast", [node_name, cur_rank + 1]), GOLD)
	return true

func reset_meridians() -> int:
	var cur_allocated: Dictionary = profile.get("meridians", {}).duplicate()
	var total_refund: int = content.meridian_total_spent(cur_allocated)
	if total_refund <= 0 and cur_allocated.is_empty():
		return 0
	profile.meridians = {}
	profile.spirit_dust = int(profile.get("spirit_dust", 0)) + total_refund
	SpiritSave.write(profile)
	_toast(tf("ui.meridian_reset_toast", total_refund), JADE)
	return total_refund

func _modal_dialog(node_name: String, on_dismiss: Callable = Callable()) -> Control:
	# z_index only ever affects render order in Godot — never GUI input dispatch order, which
	# follows scene-tree sibling order alone. `overlay` is added to `self.root` once, up front,
	# in _clear() (before any screen content exists), so every screen's own page content ends
	# up LATER in root's children than overlay — meaning it silently wins every tap over
	# whatever the overlay holds, even though overlay's z_index draws it on top. Moving overlay
	# to be root's last child right before opening a modal is what actually gives it input
	# priority; without this, any interactive element in the screen underneath a modal that
	# happens to sit at the same position (the map's stage pins and header buttons, in
	# particular) silently swallows every tap meant for the modal itself.
	if overlay and overlay.get_parent() == self.root:
		self.root.move_child(overlay, self.root.get_child_count() - 1)
	var root := Control.new()
	root.name = node_name
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.z_index = 600

	var dim := Color("040a0c"); dim.a = 0.72
	var dim_btn := Button.new()
	dim_btn.name = "ModalBackdropDim"
	dim_btn.flat = false
	dim_btn.focus_mode = Control.FOCUS_NONE
	dim_btn.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim_btn.add_theme_stylebox_override("normal", _panel(dim, 0))
	dim_btn.add_theme_stylebox_override("hover", _panel(dim, 0))
	dim_btn.add_theme_stylebox_override("pressed", _panel(dim, 0))
	dim_btn.add_theme_stylebox_override("focus", _panel(dim, 0))
	if on_dismiss.is_valid():
		dim_btn.pressed.connect(on_dismiss)
	root.add_child(dim_btn)
	overlay.add_child(root)

	root.modulate.a = 0.0
	var tw := root.create_tween()
	tw.tween_property(root, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

	return root

func _maybe_show_tutorial(tutorial_id: String) -> void:
	if profile.get("tutorials_seen", {}).get(tutorial_id, false): return
	if overlay == null or overlay.get_child_count() > 0: return
	var title_key := "tutorial.%s.title" % tutorial_id
	var desc_key := "tutorial.%s.desc" % tutorial_id
	var title_text: String = content.ui(title_key, lang)
	var desc_text: String = content.ui(desc_key, lang)
	if title_text == title_key: return
	if not profile.has("tutorials_seen") or not profile.tutorials_seen is Dictionary:
		profile.tutorials_seen = {}
	profile.tutorials_seen[tutorial_id] = true
	SpiritSave.write(profile)

	var modal_name := "FeatureTutorial_%s" % tutorial_id
	var modal := _modal_dialog(modal_name, func():
		var m: Node = overlay.get_node_or_null(modal_name)
		if m != null:
			if m.get_parent(): m.get_parent().remove_child(m)
			m.queue_free()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(330, 200)
	panel.add_theme_stylebox_override("panel", _panel(Color("0c1a20"), 14, GOLD))
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	pad.add_child(vbox)

	var hdr := HBoxContainer.new()
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_theme_constant_override("separation", 8)
	var icon := TextureRect.new()
	icon.texture = load("res://assets/icons/nav_quest.png")
	icon.custom_minimum_size = Vector2(24, 24)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hdr.add_child(icon)
	var t_lbl := _label(title_text, 16, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	hdr.add_child(t_lbl)
	vbox.add_child(hdr)

	var d_lbl := _label(desc_text, 12, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	d_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d_lbl.custom_minimum_size.x = 290
	vbox.add_child(d_lbl)

	var ok_btn := _button(content.ui("tutorial.understood", lang), func():
		if modal != null and modal.is_inside_tree():
			if modal.get_parent(): modal.get_parent().remove_child(modal)
			modal.queue_free()
	, Color("1d4a40"), Vector2(130, 44))
	ok_btn.name = "TutorialUnderstoodBtn"
	ok_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(ok_btn)

func _treasury_row(icon_name: String, title_str: String, balance: int, color: Color, desc_str: String) -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", _panel(Color("102128"), 10, color.darkened(0.4)))
	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 10)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 6)
	panel.add_child(pad)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	pad.add_child(hbox)

	var icon := TextureRect.new()
	icon.texture = load("res://assets/icons/%s" % icon_name)
	icon.custom_minimum_size = Vector2(28, 28)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hbox.add_child(icon)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 1)
	hbox.add_child(v)

	var tr := HBoxContainer.new()
	tr.add_child(_label(title_str, 12, color))
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; tr.add_child(sp)
	tr.add_child(_label("%d" % balance, 13, color))
	v.add_child(tr)
	v.add_child(_label(desc_str, 11, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	return panel

func show_treasury_inspector() -> void:
	var existing: Node = overlay.get_node_or_null("TreasuryInspectorModal")
	if existing:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()
		return

	var modal := _modal_dialog("TreasuryInspectorModal", func():
		var m: Node = overlay.get_node_or_null("TreasuryInspectorModal")
		if m != null:
			if m.get_parent(): m.get_parent().remove_child(m)
			m.queue_free()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(340, 0)
	panel.add_theme_stylebox_override("panel", _panel(Color("0c1a20"), 14, GOLD))
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	pad.add_child(vbox)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 2)
	title_box.add_child(_label(t("ui.treasury_title"), 16, GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	title_box.add_child(_label(t("ui.treasury_sub"), 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER))
	vbox.add_child(title_box)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	vbox.add_child(list)

	list.add_child(_treasury_row("hud_gold.png", t("ui.currency_gold"), int(profile.gold), GOLD, t("ui.treasury_gold_desc")))
	list.add_child(_treasury_row("hud_jade.png", t("ui.currency_jade"), int(profile.get("spirit_jade", 10)), Color("78e9c0"), t("ui.treasury_jade_desc")))
	list.add_child(_treasury_row("hud_dust.png", t("ui.currency_dust"), int(profile.get("spirit_dust", 0)), Color("c79bff"), t("ui.treasury_dust_desc")))
	_ensure_stamina_current()
	list.add_child(_treasury_row("hud_stamina.png", t("ui.stamina_name"), int(profile.get("stamina", {}).get("current", 100)), Color("5ec5ff"), t("ui.stamina_desc")))

	var conv_box := VBoxContainer.new()
	conv_box.add_theme_constant_override("separation", 6)
	vbox.add_child(conv_box)

	var can_dust: bool = int(profile.gold) >= 80
	var btn_gold_dust := _button(t("ui.treasury_convert_gold_dust"), func():
		if int(profile.gold) < 80:
			play_sfx("error", 0.04, -4.0)
			_toast(t("ui.convert_insufficient"))
			return
		profile.gold -= 80
		profile.spirit_dust = int(profile.get("spirit_dust", 0)) + 35
		SpiritSave.write(profile)
		play_sfx("coin", 0.05, -2.0)
		_toast(t("ui.convert_success"), JADE)
		_haptic("tap")
		if modal != null and modal.is_inside_tree():
			if modal.get_parent(): modal.get_parent().remove_child(modal)
			modal.queue_free()
		show_treasury_inspector()
	, Color("1f3b39") if can_dust else Color("222a2e"), Vector2(0, 44), "")
	btn_gold_dust.name = "TreasuryConvertDustBtn"
	btn_gold_dust.disabled = not can_dust
	conv_box.add_child(btn_gold_dust)

	var can_gold: bool = int(profile.get("spirit_jade", 0)) >= 10
	var btn_jade_gold := _button(t("ui.treasury_convert_jade_gold"), func():
		if int(profile.get("spirit_jade", 0)) < 10:
			play_sfx("error", 0.04, -4.0)
			_toast(t("ui.convert_insufficient"))
			return
		profile.spirit_jade = int(profile.get("spirit_jade", 0)) - 10
		profile.gold = int(profile.gold) + 150
		SpiritSave.write(profile)
		play_sfx("coin", 0.05, -2.0)
		_toast(t("ui.convert_success"), GOLD)
		_haptic("tap")
		if modal != null and modal.is_inside_tree():
			if modal.get_parent(): modal.get_parent().remove_child(modal)
			modal.queue_free()
		show_treasury_inspector()
	, Color("352d1c") if can_gold else Color("222a2e"), Vector2(0, 44), "")
	btn_jade_gold.name = "TreasuryConvertGoldBtn"
	btn_jade_gold.disabled = not can_gold
	conv_box.add_child(btn_jade_gold)

	var can_rech_stam: bool = can_recharge_stamina_with_jade(10, 50)
	var btn_rech_stam := _button(t("ui.stamina_recharge_btn"), func():
		if recharge_stamina_with_jade(10, 50):
			play_sfx("buff", 0.0, -2.0)
			_toast(t("ui.stamina_recharge_success"), Color("5ec5ff"))
			_haptic("heavy")
			if modal != null and modal.is_inside_tree():
				if modal.get_parent(): modal.get_parent().remove_child(modal)
				modal.queue_free()
			show_treasury_inspector()
		else:
			play_sfx("error", 0.04, -4.0)
			var live_stam: int = int(profile.get("stamina", {}).get("current", 100))
			if live_stam >= STAMINA_OVERCAP_MAX:
				_toast(t("ui.stamina_recharge_at_cap"), Color("ff7070"))
			elif live_stam > STAMINA_OVERCAP_MAX - 50:
				_toast(tf("ui.stamina_recharge_overcap_blocked", [STAMINA_OVERCAP_MAX - 50, STAMINA_OVERCAP_MAX]), Color("ff7070"))
			else:
				_toast(t("ui.stamina_recharge_no_jade"), Color("ff7070"))
	, Color("1a3d4d") if can_rech_stam else Color("222a2e"), Vector2(0, 44), "")
	btn_rech_stam.name = "TreasuryRechargeStaminaBtn"
	btn_rech_stam.disabled = not can_rech_stam
	if not can_rech_stam:
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = btn_rech_stam.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				var sbf := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
				sbf.border_color = BTN_BORDER_SLATE
				sbf.set_border_width_all(1)
				btn_rech_stam.add_theme_stylebox_override(st_name, sbf)
	conv_box.add_child(btn_rech_stam)

	var nav_row := HBoxContainer.new()
	nav_row.add_theme_constant_override("separation", 8)
	vbox.add_child(nav_row)

	var to_shop := _button(t("ui.treasury_goto_shop"), func():
		if modal != null and modal.is_inside_tree():
			if modal.get_parent(): modal.get_parent().remove_child(modal)
			modal.queue_free()
		shop_tab = "curated"
		show_shop()
	, Color("1d4a40"), Vector2(0, 44))
	to_shop.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.add_child(to_shop)

	var to_exchange := _button(t("ui.treasury_goto_exchange"), func():
		if modal != null and modal.is_inside_tree():
			if modal.get_parent(): modal.get_parent().remove_child(modal)
			modal.queue_free()
		shop_tab = "exchange"
		show_shop()
	, Color("34204d"), Vector2(0, 44))
	to_exchange.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.add_child(to_exchange)

	var close_btn := _button(t("tutorial.understood"), func():
		if modal != null and modal.is_inside_tree():
			if modal.get_parent(): modal.get_parent().remove_child(modal)
			modal.queue_free()
	, Color("16282e"), Vector2(128, 44))
	close_btn.name = "TreasuryCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	vbox.add_child(close_btn)

func enter_samsara() -> void:
	var prev: int = int(profile.get("samsara_count", 0))
	# Mirrors _samsara_section()'s own gate (which controls whether SamsaraEnterBtn is even
	# reachable) so this stays correct even if something ever calls this directly without going
	# through that button — the required tier escalates with every cycle so a player can't just
	# repeat the same tier indefinitely once it stops being the hardest one unlocked.
	if not (int(profile.unlocked) >= 250 and int(profile.difficulty) >= (5 + prev)): return
	var new_count: int = prev + 1
	profile.samsara_count = new_count
	var s_bonuses: Dictionary = content.samsara_bonuses(new_count)
	profile.gold = int(profile.get("gold", 0)) + int(s_bonuses.get("starting_gold", 0))
	profile.spiritual_root_points = int(profile.get("spiritual_root_points", 0)) + 3
	profile.unlocked = 0
	profile.position = 0
	profile.claimed_stage_events = []
	# Not bonus-adjusted: every other battle-end site in the game (win/loss/leave, across every
	# mode) flatly resets this same field to 60 regardless of hero mastery or samsara max_hp
	# bonuses (begin_battle() always passes a hardcoded 60 into combat.create() too — the real
	# bonus is layered on top there via hero_bonuses, never through this display-only field), so
	# a bonus-adjusted value here would just silently drop back to a plain 60 the moment the
	# player finished their very next battle of any kind.
	profile.health = 60
	SpiritSave.write(profile)
	_advance_quest("samsara", 1)
	_refresh_achievements()
	_submit_samsara_record(new_count)
	var realm_title := content.samsara_title(new_count, lang)
	show_camp()
	_toast(tf("ui.samsara_toast_success", realm_title), GOLD)
	_toast(tf("ui.spiritual_root_point_earned_toast", 3), JADE)

func show_samsara_modal() -> void:
	var existing: Node = overlay.get_node_or_null("SamsaraModal")
	if existing:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()
		return

	var modal := _modal_dialog("SamsaraModal", func():
		var m: Node = overlay.get_node_or_null("SamsaraModal")
		if m != null:
			if m.get_parent(): m.get_parent().remove_child(m)
			m.queue_free()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "SamsaraModalPanel"
	panel.custom_minimum_size = Vector2(340, 440)
	panel.add_theme_stylebox_override("panel", _panel(Color("0d171d"), 14, JADE))
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 12)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	pad.add_child(vbox)

	var title_box := VBoxContainer.new()
	title_box.add_theme_constant_override("separation", 3)
	title_box.add_child(_label(t("ui.samsara_modal_title"), 16, GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var cur_count: int = int(profile.get("samsara_count", 0))
	var next_count: int = cur_count + 1
	var cur_realm := content.samsara_title(cur_count, lang)
	var next_realm := content.samsara_title(next_count, lang)
	title_box.add_child(_label("%s -> %s" % [cur_realm, next_realm], 11, JADE, HORIZONTAL_ALIGNMENT_CENTER))
	vbox.add_child(title_box)

	var lore_panel := PanelContainer.new()
	lore_panel.add_theme_stylebox_override("panel", _panel(Color("13222a"), 8, Color("1f3944")))
	var lore_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: lore_pad.add_theme_constant_override("margin_%s" % s, 8)
	lore_panel.add_child(lore_pad)
	lore_pad.add_child(_label(t("ui.samsara_modal_lore"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	vbox.add_child(lore_panel)

	var details_box := VBoxContainer.new()
	details_box.add_theme_constant_override("separation", 6)
	details_box.add_child(_label(t("ui.samsara_modal_kept"), 10, Color("8af0a0"), HORIZONTAL_ALIGNMENT_LEFT, true))
	details_box.add_child(_label(t("ui.samsara_modal_reset"), 10, Color("ffd080"), HORIZONTAL_ALIGNMENT_LEFT, true))
	details_box.add_child(_label(t("ui.samsara_modal_gain"), 10, Color("70dcff"), HORIZONTAL_ALIGNMENT_LEFT, true))
	vbox.add_child(details_box)

	var preview_box := VBoxContainer.new()
	preview_box.add_theme_constant_override("separation", 4)
	preview_box.add_child(_label(t("ui.samsara_active_blessings"), 10, GOLD, HORIZONTAL_ALIGNMENT_LEFT))
	var next_bonuses: Dictionary = content.samsara_bonuses(next_count)
	if next_bonuses.max_hp > 0:
		preview_box.add_child(_label(tf("ui.samsara_blessing_hp", next_bonuses.max_hp), 10, JADE))
	if next_bonuses.starting_shield > 0:
		preview_box.add_child(_label(tf("ui.samsara_blessing_shield", next_bonuses.starting_shield), 10, Color("68c5ff")))
	if next_bonuses.turn1_draw > 0:
		preview_box.add_child(_label(tf("ui.samsara_blessing_draw", next_bonuses.turn1_draw), 10, Color("ffd860")))
	if next_bonuses.starting_gold > 0:
		preview_box.add_child(_label(tf("ui.samsara_blessing_gold", next_bonuses.starting_gold), 10, GOLD))
	vbox.add_child(preview_box)

	var btn_box := HBoxContainer.new()
	btn_box.add_theme_constant_override("separation", 8)
	var cancel_btn := _button(t("ui.cancel"), func():
		var m: Node = overlay.get_node_or_null("SamsaraModal")
		if m != null:
			if m.get_parent(): m.get_parent().remove_child(m)
			m.queue_free()
	, MUTED, Vector2(100, 44))
	cancel_btn.name = "SamsaraCancelBtn"
	cancel_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_box.add_child(cancel_btn)

	var confirm_btn := _button(t("ui.samsara_confirm_btn"), func():
		var m: Node = overlay.get_node_or_null("SamsaraModal")
		if m != null:
			if m.get_parent(): m.get_parent().remove_child(m)
			m.queue_free()
		enter_samsara()
	, Color("963228"), Vector2(180, 44))
	confirm_btn.name = "SamsaraConfirmBtn"
	confirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_box.add_child(confirm_btn)
	vbox.add_child(btn_box)

# Account deletion confirmation (Docs/LAUNCH_READINESS.md Section 1) — deliberately its own
# modal rather than nested inside SettingsModal, mirroring how show_auth_modal() is also opened
# via _close_settings() first rather than stacking on top of it, so there's only ever one modal
# on overlay at a time.
func show_delete_account_modal() -> void:
	var existing: Node = overlay.get_node_or_null("DeleteAccountModal")
	if existing:
		if SpiritAuth.is_delete_account_in_flight():
			return
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()
		return

	var deleting := [false]
	var close_delete_modal := func():
		if overlay == null or not is_instance_valid(overlay):
			return
		var m: Node = overlay.get_node_or_null("DeleteAccountModal")
		if m != null:
			if m.get_parent(): m.get_parent().remove_child(m)
			m.queue_free()

	var modal := _modal_dialog("DeleteAccountModal", func():
		if deleting[0]:
			return
		close_delete_modal.call()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "DeleteAccountModalPanel"
	var vp_w: int = int(get_viewport_rect().size.x)
	panel.custom_minimum_size = Vector2(mini(300, vp_w - 32), 0)
	panel.add_theme_stylebox_override("panel", _panel(Color("1a0f0f"), 14, Color("963228")))
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	pad.add_child(vbox)

	vbox.add_child(_label(t("ui.account_delete_modal_title"), 16, Color("ff6b5c"), HORIZONTAL_ALIGNMENT_CENTER))
	vbox.add_child(_label(t("ui.account_delete_modal_desc"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var btn_box2 := HBoxContainer.new()
	btn_box2.add_theme_constant_override("separation", 8)
	var cancel_btn2 := _button(t("ui.cancel"), func():
		if deleting[0]:
			return
		close_delete_modal.call()
	, MUTED, Vector2(100, 44))
	cancel_btn2.name = "DeleteAccountCancelBtn"
	cancel_btn2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_box2.add_child(cancel_btn2)

	var confirm_btn2 := _button(t("ui.account_delete_confirm_btn"), Callable(), Color("963228"), Vector2(160, 44))
	confirm_btn2.name = "DeleteAccountConfirmBtn"
	confirm_btn2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bind_touch_guard(confirm_btn2, func():
		if deleting[0] or SpiritAuth.is_delete_account_in_flight():
			return
		deleting[0] = true
		confirm_btn2.disabled = true
		cancel_btn2.disabled = true
		confirm_btn2.text = t("ui.account_deleting")
		SpiritAuth.delete_account(self, func(ok):
			deleting[0] = false
			if not is_instance_valid(self):
				return
			close_delete_modal.call()
			if ok:
				show_account_setup()
			else:
				_close_settings()
				show_settings()
		)
	)
	btn_box2.add_child(confirm_btn2)
	vbox.add_child(btn_box2)

func show_settings() -> void:
	var existing: Node = overlay.get_node_or_null("SettingsModal")
	if existing:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()
		return

	var modal := _modal_dialog("SettingsModal", func(): _close_settings())

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	var vp_w: int = int(get_viewport_rect().size.x)
	if vp_w <= 0: vp_w = 390
	var vp_h: int = int(get_viewport_rect().size.y)
	if vp_h <= 0: vp_h = 844
	panel.custom_minimum_size = Vector2(mini(328, vp_w - 24), 0)
	var panel_style := _panel(Color("0e1d22"), 14, GOLD)
	panel_style.content_margin_left = 16
	panel_style.content_margin_right = 16
	panel_style.content_margin_top = 16
	panel_style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("separation", 10)
	panel.add_child(outer)

	# Pinned Header (always reachable regardless of scroll offset)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	outer.add_child(head)
	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_child(_label(t("ui.settings_title"), 16, GOLD))
	var settings_sub_lbl := _label(t("ui.settings_sub"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true)
	settings_sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_box.add_child(settings_sub_lbl)
	head.add_child(title_box)

	var close_btn := _button("✕", func(): _close_settings(), Color("1c333a"), Vector2(44, 44))
	close_btn.name = "SettingsCloseBtn"
	head.add_child(close_btn)

	var scroll := TouchScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.allow_vertical = true
	scroll.allow_horizontal = false
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.show_vertical_scrollbar = true
	var max_h: int = mini(620, vp_h - _safe_top() - _safe_bottom() - 130)
	scroll.custom_minimum_size = Vector2(mini(296, vp_w - 56), max_h)
	outer.add_child(scroll)

	var list_margin := MarginContainer.new()
	list_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_margin.add_theme_constant_override("margin_right", 8)
	scroll.add_child(list_margin)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	list_margin.add_child(list)

	# 1. Audio / Music & SFX Option (immediate player access above the fold)
	var audio_box := VBoxContainer.new()
	audio_box.add_theme_constant_override("separation", 4)
	audio_box.add_child(_label(t("ui.settings_audio"), 12, TEXT))

	# Music row
	var music_row := HBoxContainer.new()
	music_row.add_theme_constant_override("separation", 6)
	var music_btn := _button(t("ui.settings_audio_on") if not muted else t("ui.settings_audio_off"), func(): _toggle_music_settings(), BTN_ACTIVE_JADE if not muted else Color("2c333a"), Vector2(80, 44))
	music_btn.name = "MusicToggleBtn"
	_style_active_toggle_button(music_btn, not muted, Color("2c333a"), 8)
	music_row.add_child(music_btn)
	var cur_m_vol: float = float(profile.get("music_volume", 1.0)) if not muted else 0.0
	for m_opt in [1.0, 0.7, 0.4]:
		var m_active := not muted and is_equal_approx(cur_m_vol, m_opt)
		var v_btn := _button("%d%%" % int(m_opt * 100), func(): _change_music_volume(m_opt), BTN_ACTIVE_JADE if m_active else Color("1c333a"), Vector2(44, 44))
		v_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_active_toggle_button(v_btn, m_active, Color("1c333a"), 4)
		music_row.add_child(v_btn)
	audio_box.add_child(music_row)

	# SFX row
	var sfx_row := HBoxContainer.new()
	sfx_row.add_theme_constant_override("separation", 6)
	var sfx_btn := _button(t("ui.settings_sfx_on") if not sfx_muted else t("ui.settings_sfx_off"), Callable(), BTN_ACTIVE_JADE if not sfx_muted else Color("2c333a"), Vector2(80, 44))
	sfx_btn.name = "SfxToggleBtn"
	_style_active_toggle_button(sfx_btn, not sfx_muted, Color("2c333a"), 8)
	_bind_touch_guard(sfx_btn, func(): _toggle_sfx_settings(), 14.0, "")
	sfx_row.add_child(sfx_btn)
	var cur_s_vol: float = float(profile.get("sfx_volume", 1.0)) if not sfx_muted else 0.0
	for s_opt in [1.0, 0.7, 0.4]:
		var s_active := not sfx_muted and is_equal_approx(cur_s_vol, s_opt)
		var v_btn := _button("%d%%" % int(s_opt * 100), Callable(), BTN_ACTIVE_JADE if s_active else Color("1c333a"), Vector2(44, 44))
		_bind_touch_guard(v_btn, func(): _change_sfx_volume(s_opt), 14.0, "")
		v_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_active_toggle_button(v_btn, s_active, Color("1c333a"), 4)
		sfx_row.add_child(v_btn)
	audio_box.add_child(sfx_row)
	list.add_child(audio_box)

	# 2. Language Option
	var lang_box := VBoxContainer.new()
	lang_box.add_theme_constant_override("separation", 4)
	lang_box.add_child(_label(t("ui.settings_lang"), 12, TEXT))
	var lang_row := HBoxContainer.new()
	lang_row.add_theme_constant_override("separation", 8)
	var is_zh: bool = lang == "zh-Hans"
	var zh_btn := _button("简体中文", func(): _change_language("zh-Hans"), BTN_ACTIVE_JADE if is_zh else Color("1c333a"), Vector2(0, 44))
	zh_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_active_toggle_button(zh_btn, is_zh, Color("1c333a"), 8)
	var en_btn := _button("English", func(): _change_language("en"), BTN_ACTIVE_JADE if not is_zh else Color("1c333a"), Vector2(0, 44))
	en_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_active_toggle_button(en_btn, not is_zh, Color("1c333a"), 8)
	lang_row.add_child(zh_btn)
	lang_row.add_child(en_btn)
	lang_box.add_child(lang_row)
	list.add_child(lang_box)

	# 3. Account & Cloud Save Option (above the fold for App Store Guideline 5.1.1(v))
	var account_box := VBoxContainer.new()
	account_box.add_theme_constant_override("separation", 4)
	account_box.add_child(_label(t("ui.settings_account"), 12, GOLD))
	account_box.add_child(_label(t("ui.settings_account_desc"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))

	var is_linked := SpiritSave.is_cloud_linked(profile)
	var provider: String = SpiritSave.account_provider(profile)

	if not is_linked:
		var status_lbl := _label(t("ui.auth_status_guest"), 10, Color("e09c48"))
		account_box.add_child(status_lbl)

		var open_auth_btn := _button(t("ui.auth_modal_title"), func():
			_close_settings()
			show_auth_modal(func(): show_settings())
		, BTN_ACTIVE_JADE, Vector2(0, 44))
		open_auth_btn.name = "OpenAuthModalBtn"
		open_auth_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_active_toggle_button(open_auth_btn, true, Color("1c333a"), 10)
		account_box.add_child(open_auth_btn)

		account_box.add_child(_oauth_button("apple", func():
			SpiritAuth.sign_in_with_apple(self, func(ok, _p):
				if ok:
					_close_settings()
					show_settings()
			)
		, "SignInWithAppleBtn"))

		account_box.add_child(_oauth_button("google", func():
			SpiritAuth.sign_in_with_google(self, func(ok, _p):
				if ok:
					_close_settings()
					show_settings()
			)
		, "SignInWithGoogleBtn"))
	else:
		var account_info: Dictionary = profile.get("account", {})
		var email_str: String = str(account_info.get("email", ""))
		var uid_str: String = str(account_info.get("user_id", ""))
		var display_id: String = email_str if not email_str.is_empty() else uid_str.substr(0, 16)
		var linked_text: String = ""
		if provider == "apple":
			linked_text = tf("ui.auth_linked_apple", display_id)
		elif provider == "google":
			linked_text = tf("ui.auth_linked_google", display_id)
		else:
			linked_text = tf("ui.auth_linked_supabase", display_id)

		var linked_lbl := _label(linked_text, 10, JADE, HORIZONTAL_ALIGNMENT_LEFT, true)
		account_box.add_child(linked_lbl)

		var sync_btn := _button(t("ui.auth_cloud_sync_now"), func():
			SpiritAuth.sync_cloud_save(self)
		, Color("1a3d34"), Vector2(0, 44))
		sync_btn.name = "CloudSyncBtn"
		sync_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		account_box.add_child(sync_btn)

		var sync_row := HBoxContainer.new()
		sync_row.add_theme_constant_override("separation", 8)

		var switch_btn := _button(t("ui.auth_switch_account"), func():
			_close_settings()
			show_auth_modal(func(): show_settings())
		, Color("17363e"), Vector2(0, 44))
		switch_btn.name = "SwitchAccountBtn"
		switch_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = switch_btn.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				(sb as StyleBoxFlat).content_margin_left = 6
				(sb as StyleBoxFlat).content_margin_right = 6
		sync_row.add_child(switch_btn)

		var signout_btn := _button(t("ui.auth_sign_out"), func():
			SpiritAuth.sign_out(self, func(_ok):
				_close_settings()
				show_settings()
			)
		, Color("3d1f1f"), Vector2(0, 44))
		signout_btn.name = "SignOutBtn"
		signout_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = signout_btn.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				(sb as StyleBoxFlat).content_margin_left = 6
				(sb as StyleBoxFlat).content_margin_right = 6
		sync_row.add_child(signout_btn)

		account_box.add_child(sync_row)

		# Account deletion (Docs/LAUNCH_READINESS.md Section 1) — Apple Guideline 5.1.1(v)
		# requires an in-app deletion path for any app offering account creation, which this one
		# does via Apple/Google/email sign-in. Gated to cloud-linked accounts only, matching the
		# guideline's own scope: a guest never created an account in the first place.
		var delete_account_btn := _button(t("ui.account_delete_btn"), func():
			_close_settings()
			show_delete_account_modal()
		, Color("2a0f0f"), Vector2(0, 44))
		delete_account_btn.name = "DeleteAccountBtn"
		delete_account_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		account_box.add_child(delete_account_btn)
		account_box.add_child(_label(t("ui.account_delete_desc"), 10, Color("d49a9a"), HORIZONTAL_ALIGNMENT_LEFT, true))

	list.add_child(account_box)

	# 4. Legal & Store Compliance Section (above the fold alongside Account)
	var legal_box := VBoxContainer.new()
	legal_box.add_theme_constant_override("separation", 4)
	legal_box.add_child(_label(t("ui.legal_links"), 12, GOLD))

	if PurchaseService.provider_available():
		var restore_btn := _button(t("ui.restore_purchases"), func():
			PurchaseService.restore_purchases_flow(self)
		, Color("1f3d35"), Vector2(0, 44))
		restore_btn.name = "RestorePurchasesBtn"
		restore_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		legal_box.add_child(restore_btn)

	var legal_row := HBoxContainer.new()
	legal_row.add_theme_constant_override("separation", 8)

	var priv_btn := _button(t("ui.privacy_policy_title"), func():
		show_legal_modal(t("ui.privacy_policy_title"), t("ui.privacy_policy_content"))
	, Color("1c2430"), Vector2(0, 44))
	priv_btn.name = "PrivacyPolicyBtn"
	priv_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for st_name in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = priv_btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			(sb as StyleBoxFlat).content_margin_left = 6
			(sb as StyleBoxFlat).content_margin_right = 6
	legal_row.add_child(priv_btn)

	var tos_btn := _button(t("ui.terms_of_service_title"), func():
		show_legal_modal(t("ui.terms_of_service_title"), t("ui.terms_of_service_content"))
	, Color("1c2430"), Vector2(0, 44))
	tos_btn.name = "TermsOfServiceBtn"
	tos_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for st_name in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBox = tos_btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			(sb as StyleBoxFlat).content_margin_left = 6
			(sb as StyleBoxFlat).content_margin_right = 6
	legal_row.add_child(tos_btn)

	legal_box.add_child(legal_row)
	list.add_child(legal_box)

	# 5. Battle Speed Option
	var speed_box := VBoxContainer.new()
	speed_box.add_theme_constant_override("separation", 4)
	speed_box.add_child(_label(t("ui.settings_speed"), 12, TEXT))
	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 8)
	for sp in [1.0, 1.5, 2.0, 3.0, 4.0]:
		var is_active := is_equal_approx(battle_speed, sp)
		var sp_btn := _button("%.1fx" % sp, func(): _change_battle_speed(sp), BTN_ACTIVE_JADE if is_active else Color("1c333a"), Vector2(44, 44))
		sp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_active_toggle_button(sp_btn, is_active, Color("1c333a"), 4)
		speed_row.add_child(sp_btn)
	speed_box.add_child(speed_row)
	list.add_child(speed_box)

	# 6. Haptic Feedback Option
	var haptic_box := VBoxContainer.new()
	haptic_box.add_theme_constant_override("separation", 4)
	haptic_box.add_child(_label(t("ui.settings_haptics"), 12, TEXT))
	haptic_box.add_child(_label(t("ui.settings_haptics_desc"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	var haptic_active: bool = bool(profile.get("haptics_enabled", true))
	var haptic_btn := _button(t("ui.settings_on") if haptic_active else t("ui.settings_off"), func(): _toggle_haptics(), BTN_ACTIVE_JADE if haptic_active else Color("1c333a"), Vector2(0, 44))
	haptic_btn.name = "HapticsToggleBtn"
	_style_active_toggle_button(haptic_btn, haptic_active, Color("1c333a"), 10)
	haptic_box.add_child(haptic_btn)
	list.add_child(haptic_box)

	# 7. Reduce Motion Option
	var motion_box := VBoxContainer.new()
	motion_box.add_theme_constant_override("separation", 4)
	motion_box.add_child(_label(t("ui.settings_reduce_motion"), 12, TEXT))
	motion_box.add_child(_label(t("ui.settings_reduce_motion_desc"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	var motion_active: bool = bool(profile.get("reduce_motion", false))
	var motion_btn := _button(t("ui.settings_on") if motion_active else t("ui.settings_off"), func(): _toggle_reduce_motion(), BTN_ACTIVE_JADE if motion_active else Color("1c333a"), Vector2(0, 44))
	motion_btn.name = "ReduceMotionToggleBtn"
	_style_active_toggle_button(motion_btn, motion_active, Color("1c333a"), 10)
	motion_box.add_child(motion_btn)
	list.add_child(motion_box)

	# 8. Ultra Fast Combat Mode
	var fast_combat_box := VBoxContainer.new()
	fast_combat_box.add_theme_constant_override("separation", 4)
	fast_combat_box.add_child(_label(t("ui.settings_fast_combat"), 12, TEXT))
	fast_combat_box.add_child(_label(t("ui.settings_fast_combat_desc"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	var fast_combat_active: bool = bool(profile.get("fast_combat", false))
	var fast_combat_btn := _button(t("ui.settings_on") if fast_combat_active else t("ui.settings_off"), func():
		profile["fast_combat"] = not bool(profile.get("fast_combat", false))
		_write_profile_if_progressed()
		_close_settings()
		show_settings()
	, BTN_ACTIVE_JADE if fast_combat_active else Color("1c333a"), Vector2(0, 44))
	fast_combat_btn.name = "FastCombatToggleBtn"
	_style_active_toggle_button(fast_combat_btn, fast_combat_active, Color("1c333a"), 10)
	fast_combat_box.add_child(fast_combat_btn)
	list.add_child(fast_combat_box)

	# 9. Text Size Option (accessibility)
	var text_size_box := VBoxContainer.new()
	text_size_box.add_theme_constant_override("separation", 6)
	text_size_box.add_child(_label(t("ui.settings_text_size"), 12, TEXT))
	var text_size_row := HBoxContainer.new()
	text_size_row.add_theme_constant_override("separation", 8)
	var current_text_scale: float = float(profile.get("text_scale", 1.0))
	for ts in TEXT_SCALE_OPTIONS:
		var is_ts_active := is_equal_approx(current_text_scale, ts)
		var ts_btn := _button(_text_scale_label(ts), func(): _change_text_scale(ts), BTN_ACTIVE_JADE if is_ts_active else Color("1c333a"), Vector2(44, 44))
		# Node names can't contain "." (Godot silently rewrites it to "_" anyway) — spelled out
		# explicitly here rather than relying on that silent rewrite.
		ts_btn.name = "TextScaleBtn_%s" % String.num(ts, 2).replace(".", "_")
		ts_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_active_toggle_button(ts_btn, is_ts_active, Color("1c333a"), 4)
		text_size_row.add_child(ts_btn)
	text_size_box.add_child(text_size_row)
	list.add_child(text_size_box)

	# 9b. One-Handed Mode Option
	var one_handed_box := VBoxContainer.new()
	one_handed_box.add_theme_constant_override("separation", 6)
	one_handed_box.add_child(_label(t("ui.settings_one_handed"), 12, TEXT))
	one_handed_box.add_child(_label(t("ui.settings_one_handed_desc"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	var one_handed_row := HBoxContainer.new()
	one_handed_row.add_theme_constant_override("separation", 8)
	var cur_oh: String = str(profile.get("one_handed_mode", "off"))
	for oh_opt in [["off", "ui.one_handed_off"], ["left", "ui.one_handed_left"], ["right", "ui.one_handed_right"]]:
		var oh_val: String = str(oh_opt[0])
		var oh_key: String = str(oh_opt[1])
		var is_oh_active: bool = (cur_oh == oh_val)
		var oh_btn := _button(t(oh_key), func():
			profile["one_handed_mode"] = oh_val
			_write_profile_if_progressed()
			_close_settings()
			show_settings()
		, BTN_ACTIVE_JADE if is_oh_active else Color("1c333a"), Vector2(44, 44))
		oh_btn.name = "OneHandedBtn_%s" % oh_val
		oh_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_style_active_toggle_button(oh_btn, is_oh_active, Color("1c333a"), 4)
		one_handed_row.add_child(oh_btn)
	one_handed_box.add_child(one_handed_row)
	list.add_child(one_handed_box)

	# 10. Frame Rate / FPS & Eco Mode Option
	var fps_box := VBoxContainer.new()
	fps_box.add_theme_constant_override("separation", 6)
	fps_box.add_child(_label(t("ui.settings_fps"), 12, TEXT))
	fps_box.add_child(_label(t("ui.settings_fps_desc"), 10, MUTED, HORIZONTAL_ALIGNMENT_LEFT, true))
	var fps_row := HBoxContainer.new()
	fps_row.add_theme_constant_override("separation", 8)
	var current_fps: int = int(profile.get("target_fps", 60))
	for fps_val in [30, 60, 120]:
		var is_fps_active: bool = (current_fps == fps_val)
		var label_str: String = "%d FPS" % fps_val
		if fps_val == 30:
			label_str += " (%s)" % t("ui.fps_eco")
		elif fps_val == 60:
			label_str += " (%s)" % t("ui.fps_std")
		else:
			label_str += " (%s)" % t("ui.fps_max")
		var fps_btn := _button(label_str, func():
			SpiritSave.set_target_fps(profile, fps_val, content)
			_apply_performance_settings()
			_close_settings()
			show_settings()
		, BTN_ACTIVE_JADE if is_fps_active else Color("1c333a"), Vector2(44, 44))
		fps_btn.name = "FpsBtn_%d" % fps_val
		fps_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fps_btn.add_theme_font_size_override("font_size", 10)
		_style_active_toggle_button(fps_btn, is_fps_active, Color("1c333a"), 4)
		fps_row.add_child(fps_btn)
	fps_box.add_child(fps_row)

	# Eco Mode toggle
	var eco_active: bool = bool(profile.get("eco_mode", false))
	var eco_label: String = t("ui.eco_mode_label") + ": " + (t("ui.settings_on") if eco_active else t("ui.settings_off"))
	var eco_btn := _button(eco_label, func():
		SpiritSave.set_eco_mode(profile, not eco_active, content)
		_apply_performance_settings()
		_close_settings()
		show_settings()
	, BTN_ACTIVE_JADE if eco_active else Color("1c333a"), Vector2(0, 44))
	eco_btn.name = "EcoModeBtn"
	eco_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_active_toggle_button(eco_btn, eco_active, Color("1c333a"), 10)
	fps_box.add_child(eco_btn)
	list.add_child(fps_box)

	# 11. Cinematic Intro Video Replay
	var intro_box := VBoxContainer.new()
	intro_box.add_theme_constant_override("separation", 6)
	intro_box.add_child(_label(t("ui.settings_replay_intro"), 12, TEXT))
	var replay_intro_btn := _button(t("ui.settings_replay_intro"), func():
		var in_combat := _is_in_active_combat()
		var resume_stage: int = _current_battle_stage_idx if in_combat else -1
		_close_settings()
		play_intro_cutscene(func():
			_play_music(in_combat, resume_stage)
			if in_combat:
				_refresh_battle_music_dynamics()
			show_settings()
		)
	, Color("17363e"), Vector2(0, 44))
	replay_intro_btn.name = "ReplayIntroBtn"
	replay_intro_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	intro_box.add_child(replay_intro_btn)
	list.add_child(intro_box)

	# 12. Return to Title
	var ret_title_box := VBoxContainer.new()
	ret_title_box.add_theme_constant_override("separation", 6)
	var return_title_btn := _button(t("ui.title_return"), func():
		_close_settings()
		show_title_screen()
	, Color("17363e"), Vector2(0, 44))
	return_title_btn.name = "ReturnTitleBtn"
	return_title_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ret_title_box.add_child(return_title_btn)
	list.add_child(ret_title_box)

func show_legal_modal(title_text: String, content_text: String) -> void:
	var existing: Node = overlay.get_node_or_null("LegalModal")
	if existing:
		existing.queue_free()

	var modal := _modal_dialog("LegalModal", func():
		var ex: Node = overlay.get_node_or_null("LegalModal")
		if ex: ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	var vp_w: int = 390
	if is_inside_tree() and get_viewport_rect().size.x > 0:
		vp_w = int(get_viewport_rect().size.x)
	panel.custom_minimum_size = Vector2(mini(340, vp_w - 32), 0)
	var panel_style := _panel(Color("0e1d22"), 14, GOLD)
	panel_style.content_margin_left = 16
	panel_style.content_margin_right = 16
	panel_style.content_margin_top = 16
	panel_style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var scroll := TouchScrollContainer.new()
	scroll.name = "LegalScroll"
	scroll.allow_vertical = true
	scroll.allow_horizontal = false
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.show_vertical_scrollbar = true
	var vp_h: int = 800
	if is_inside_tree() and get_viewport_rect().size.y > 0:
		vp_h = int(get_viewport_rect().size.y)
	scroll.custom_minimum_size = Vector2(mini(308, vp_w - 64), mini(480, vp_h - 100))
	panel.add_child(scroll)

	var list_margin := MarginContainer.new()
	list_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_margin.add_theme_constant_override("margin_right", 8)
	scroll.add_child(list_margin)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 12)
	list_margin.add_child(list)

	var head := HBoxContainer.new()
	var legal_title := _label(title_text, 15, GOLD)
	legal_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(legal_title)
	var close_btn := _button("✕", func(): modal.queue_free(), Color("1c333a"), Vector2(44, 44))
	close_btn.name = "LegalModalCloseBtn"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	head.add_child(close_btn)
	list.add_child(head)

	var body := _label(content_text, 11, TEXT, HORIZONTAL_ALIGNMENT_LEFT, true)
	list.add_child(body)

func play_card_flick_sfx() -> void:
	play_sfx("card_play", 0.12, -2.0)

func show_cloud_conflict_modal(local_p: Dictionary, cloud_p: Dictionary, on_resolved: Callable = Callable()) -> void:
	var existing: Node = overlay.get_node_or_null("CloudConflictModal")
	if existing: existing.queue_free()

	var handled := [false]
	var modal := _modal_dialog("CloudConflictModal", func():
		if handled[0]: return
		handled[0] = true
		var ex: Node = overlay.get_node_or_null("CloudConflictModal")
		if ex: ex.queue_free()
		if on_resolved.is_valid():
			if on_resolved.get_argument_count() >= 2:
				on_resolved.call(profile, "cancel")
			else:
				on_resolved.call(profile)
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	var vp_w: int = 390
	if is_inside_tree() and get_viewport_rect().size.x > 0:
		vp_w = int(get_viewport_rect().size.x)
	panel.custom_minimum_size = Vector2(mini(340, vp_w - 32), 0)
	var panel_style := _panel(Color("0e1d22"), 14, GOLD)
	panel_style.content_margin_left = 16
	panel_style.content_margin_right = 16
	panel_style.content_margin_top = 16
	panel_style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	list.add_child(_label(t("ui.cloud_conflict_title"), 16, GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	list.add_child(_label(t("ui.cloud_conflict_desc"), 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))

	var compare_row := HBoxContainer.new()
	compare_row.add_theme_constant_override("separation", 10)
	compare_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# Local card
	var local_card := VBoxContainer.new()
	local_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	local_card.add_child(_label(t("ui.cloud_conflict_local"), 12, JADE, HORIZONTAL_ALIGNMENT_CENTER))
	local_card.add_child(_label(tf("ui.cloud_stat_stage", int(local_p.get("unlocked", 0))), 10, TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	local_card.add_child(_label(tf("ui.cloud_stat_ascension", int(local_p.get("highest_ascension", 0))), 10, Color("fef08a"), HORIZONTAL_ALIGNMENT_CENTER))
	local_card.add_child(_label(tf("ui.cloud_stat_jade", int(local_p.get("spirit_jade", 0))), 10, GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	compare_row.add_child(local_card)

	# Cloud card
	var cloud_card := VBoxContainer.new()
	cloud_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cloud_card.add_child(_label(t("ui.cloud_conflict_cloud"), 12, Color("38bdf8"), HORIZONTAL_ALIGNMENT_CENTER))
	cloud_card.add_child(_label(tf("ui.cloud_stat_stage", int(cloud_p.get("unlocked", 0))), 10, TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	cloud_card.add_child(_label(tf("ui.cloud_stat_ascension", int(cloud_p.get("highest_ascension", 0))), 10, Color("fef08a"), HORIZONTAL_ALIGNMENT_CENTER))
	cloud_card.add_child(_label(tf("ui.cloud_stat_jade", int(cloud_p.get("spirit_jade", 0))), 10, GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	compare_row.add_child(cloud_card)

	list.add_child(compare_row)

	# Buttons
	var merge_btn := _button(t("ui.cloud_conflict_merge"), func():
		if handled[0]: return
		handled[0] = true
		var res := SpiritSave.merge_profiles(local_p, cloud_p)
		profile = res
		_sync_custom_cards_from_profile()
		SpiritSave.write(profile, false)
		modal.queue_free()
		_toast(t("ui.cloud_conflict_merge"), JADE)
		if on_resolved.is_valid():
			if on_resolved.get_argument_count() >= 2:
				on_resolved.call(profile, "merge")
			else:
				on_resolved.call(profile)
	, Color("3730a3"), Vector2(0, 44))
	merge_btn.name = "ConflictMergeBtn"
	list.add_child(merge_btn)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	var keep_local_btn := _button(t("ui.cloud_conflict_local"), func():
		if handled[0]: return
		handled[0] = true
		profile = local_p.duplicate(true)
		_sync_custom_cards_from_profile()
		SpiritSave.write(profile, false)
		modal.queue_free()
		if on_resolved.is_valid():
			if on_resolved.get_argument_count() >= 2:
				on_resolved.call(profile, "local")
			else:
				on_resolved.call(profile)
	, Color("1e3d34"), Vector2(0, 44))
	keep_local_btn.name = "ConflictKeepLocalBtn"
	keep_local_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(keep_local_btn)

	var keep_cloud_btn := _button(t("ui.cloud_conflict_cloud"), func():
		if handled[0]: return
		handled[0] = true
		var prev_lang: String = lang
		var base_p: Dictionary = SpiritSave.defaults(content)
		for k in cloud_p:
			var v: Variant = cloud_p[k]
			base_p[k] = v.duplicate(true) if (v is Dictionary or v is Array) else v
		if not cloud_p.has("language") or str(base_p.get("language", "")).is_empty():
			base_p["language"] = prev_lang
		var max_hp_cap: int = SpiritSave.compute_profile_max_hp(base_p, content, false)
		base_p["health"] = clampi(SpiritSave._safe_int(base_p.get("health", max_hp_cap), max_hp_cap), 1, max_hp_cap)
		profile = base_p
		lang = str(profile.get("language", prev_lang))
		_sync_custom_cards_from_profile()
		SpiritSave.write(profile, true)
		modal.queue_free()
		if on_resolved.is_valid():
			if on_resolved.get_argument_count() >= 2:
				on_resolved.call(profile, "cloud")
			else:
				on_resolved.call(profile)
	, Color("17363e"), Vector2(0, 44))
	keep_cloud_btn.name = "ConflictKeepCloudBtn"
	keep_cloud_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(keep_cloud_btn)

	list.add_child(btn_row)

func play_intro_cutscene(on_done: Callable = Callable()) -> IntroCutscene:
	var old_intro: Node = get_node_or_null("IntroCutscene")
	if old_intro != null:
		old_intro.queue_free()

	_kill_music_tweens()
	_stop_music_fade_out()
	for p in [map_music, battle_music, battle_tension_music]:
		if p != null and is_instance_valid(p):
			p.stop()
			p.volume_db = MUSIC_SILENT_DB

	var cutscene := IntroCutscene.new()
	cutscene.name = "IntroCutscene"
	var mus_vol: float = float(profile.get("music_volume", 1.0)) if profile != null else 1.0
	cutscene.setup(lang, func():
		if on_done.is_valid():
			on_done.call()
	, _safe_top(), font_cjk, muted, mus_vol, func(): play_sfx("button", 0.05, -7.0))
	add_child(cutscene)
	return cutscene

func _close_settings() -> void:
	if overlay == null: return
	_free_node_safe(overlay.get_node_or_null("SettingsModal"))

func show_auth_modal(on_success: Callable = Callable()) -> void:
	if overlay == null: return
	_free_node_safe(overlay.get_node_or_null("AuthModal"))

	var modal := _modal_dialog("AuthModal", func(): _close_auth_modal())

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	var vp_w: int = int(get_viewport_rect().size.x) if is_inside_tree() else 390
	var vp_h: int = int(get_viewport_rect().size.y) if is_inside_tree() else 844
	var max_scroll_h: int = mini(620, maxi(360, vp_h - _safe_top() - _safe_bottom() - 48))
	panel.custom_minimum_size = Vector2(mini(340, vp_w - 24), 0)
	var panel_style := _panel(Color("0c1a1e"), 14, GOLD)
	panel_style.content_margin_left = 18
	panel_style.content_margin_right = 18
	panel_style.content_margin_top = 18
	panel_style.content_margin_bottom = 18
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var auth_scroll := TouchScrollContainer.new()
	auth_scroll.name = "AuthModalScroll"
	auth_scroll.allow_vertical = true
	auth_scroll.allow_horizontal = false
	auth_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	auth_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	auth_scroll.custom_minimum_size = Vector2(0, max_scroll_h)
	panel.add_child(auth_scroll)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10)
	auth_scroll.add_child(vbox)

	# Header
	var head := HBoxContainer.new()
	var title_lbl := _label(t("ui.auth_modal_title"), 16, GOLD)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_lbl)
	var close_btn := _button("✕", func(): _close_auth_modal(), Color("1c333a"), Vector2(44, 44))
	close_btn.name = "AuthCloseBtn"
	head.add_child(close_btn)
	vbox.add_child(head)

	# Mode state: false = login, true = signup
	var is_signup_mode := {"value": false}

	# Tab switch row
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 8)
	var tab_login := _button(t("ui.auth_email_tab"), Callable(), BTN_ACTIVE_JADE, Vector2(0, 44))
	tab_login.name = "AuthTabLogin"
	tab_login.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_active_toggle_button(tab_login, true, Color("17363e"), 8)
	var tab_signup := _button(t("ui.auth_signup_tab"), Callable(), Color("17363e"), Vector2(0, 44))
	tab_signup.name = "AuthTabSignup"
	tab_signup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_active_toggle_button(tab_signup, false, Color("17363e"), 8)
	tab_row.add_child(tab_login)
	tab_row.add_child(tab_signup)
	vbox.add_child(tab_row)

	# Input fields
	var email_input := LineEdit.new()
	email_input.name = "AuthEmailInput"
	email_input.max_length = 64
	email_input.placeholder_text = t("ui.auth_email_placeholder")
	email_input.custom_minimum_size = Vector2(0, 44)
	if font_cjk: email_input.add_theme_font_override("font", font_cjk)
	email_input.add_theme_font_size_override("font_size", 14)
	email_input.add_theme_color_override("font_color", TEXT)
	email_input.add_theme_stylebox_override("normal", _panel(Color("10242b"), 10, Color("2a4d55")))
	email_input.add_theme_stylebox_override("focus", _panel(Color("14303a"), 10, JADE))
	vbox.add_child(email_input)

	var pass_input := LineEdit.new()
	pass_input.name = "AuthPasswordInput"
	pass_input.max_length = 32
	pass_input.placeholder_text = t("ui.auth_password_placeholder")
	pass_input.secret = true
	pass_input.custom_minimum_size = Vector2(0, 44)
	if font_cjk: pass_input.add_theme_font_override("font", font_cjk)
	pass_input.add_theme_font_size_override("font_size", 14)
	pass_input.add_theme_color_override("font_color", TEXT)
	pass_input.add_theme_stylebox_override("normal", _panel(Color("10242b"), 10, Color("2a4d55")))
	pass_input.add_theme_stylebox_override("focus", _panel(Color("14303a"), 10, JADE))
	vbox.add_child(pass_input)

	var name_input := LineEdit.new()
	name_input.name = "AuthNameInput"
	name_input.max_length = 16
	name_input.placeholder_text = t("ui.auth_name_placeholder")
	name_input.custom_minimum_size = Vector2(0, 44)
	if font_cjk: name_input.add_theme_font_override("font", font_cjk)
	name_input.add_theme_font_size_override("font_size", 14)
	name_input.add_theme_color_override("font_color", TEXT)
	name_input.add_theme_stylebox_override("normal", _panel(Color("10242b"), 10, Color("2a4d55")))
	name_input.add_theme_stylebox_override("focus", _panel(Color("14303a"), 10, JADE))
	name_input.visible = false
	name_input.text = str(profile.get("account", {}).get("name", ""))
	vbox.add_child(name_input)

	var hint_lbl := _label("", 10, GOLD, HORIZONTAL_ALIGNMENT_CENTER, true)
	hint_lbl.name = "AuthHintLabel"
	vbox.add_child(hint_lbl)

	# Submit button
	var submit_btn := _button(t("ui.auth_btn_login"), Callable(), BTN_PRIMARY_LACQUER, Vector2(0, 46))
	submit_btn.name = "AuthSubmitBtn"
	for st_name in ["normal", "hover", "pressed"]:
		var sb: StyleBox = submit_btn.get_theme_stylebox(st_name)
		if sb is StyleBoxFlat:
			(sb as StyleBoxFlat).border_color = GOLD
			(sb as StyleBoxFlat).set_border_width_all(2)
	email_input.text_submitted.connect(func(_t: String) -> void: pass_input.grab_focus())
	pass_input.text_submitted.connect(func(_t: String) -> void:
		if is_signup_mode["value"]:
			name_input.grab_focus()
		else:
			submit_btn.pressed.emit()
	)
	name_input.text_submitted.connect(func(_t: String) -> void: submit_btn.pressed.emit())
	vbox.add_child(submit_btn)

	var update_mode = func(signup: bool):
		is_signup_mode["value"] = signup
		name_input.visible = signup
		_style_active_toggle_button(tab_login, not signup, Color("17363e"), 8)
		_style_active_toggle_button(tab_signup, signup, Color("17363e"), 8)
		submit_btn.text = t("ui.auth_btn_signup") if signup else t("ui.auth_btn_login")
		hint_lbl.text = ""

	_bind_touch_guard(tab_login, func(): update_mode.call(false), 14.0, "tab_switch")
	_bind_touch_guard(tab_signup, func(): update_mode.call(true), 14.0, "tab_switch")

	_bind_touch_guard(submit_btn, func():
		var email_val := email_input.text.strip_edges()
		var pass_val := pass_input.text
		if email_val.is_empty() or not email_val.contains("@") or pass_val.length() < 6:
			hint_lbl.text = t("ui.auth_invalid_input")
			return
		hint_lbl.text = t("ui.auth_syncing")
		submit_btn.disabled = true
		if is_signup_mode["value"]:
			var name_val := name_input.text.strip_edges()
			if name_val.is_empty(): name_val = t("ui.default_player_name")
			SpiritAuth.sign_up_with_supabase(self, email_val, pass_val, name_val, func(ok: bool, res_code: String):
				if is_instance_valid(submit_btn): submit_btn.disabled = false
				if ok:
					_close_auth_modal()
					if on_success.is_valid(): on_success.call()
				else:
					if is_instance_valid(hint_lbl): hint_lbl.text = res_code
			)
		else:
			SpiritAuth.sign_in_with_supabase(self, email_val, pass_val, func(ok: bool, res_code: String):
				if is_instance_valid(submit_btn): submit_btn.disabled = false
				if ok:
					_close_auth_modal()
					if on_success.is_valid(): on_success.call()
				else:
					if is_instance_valid(hint_lbl): hint_lbl.text = res_code
			)
	)

	# One-click device sign in button
	var device_auth_btn := _button(t("ui.auth_btn_device"), func():
		hint_lbl.text = t("ui.auth_syncing")
		SpiritAuth.sign_in_with_device(self, func(ok, res_code):
			if ok:
				_close_auth_modal()
				if on_success.is_valid(): on_success.call()
			else:
				hint_lbl.text = res_code
		)
	, BTN_ACTIVE_JADE, Vector2(0, 44))
	device_auth_btn.name = "AuthDeviceBtn"
	_style_active_toggle_button(device_auth_btn, true, Color("17363e"), 10)
	vbox.add_child(device_auth_btn)

	# Quick OAuth divider
	vbox.add_child(_label(t("ui.auth_or_continue"), 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	var oauth_stack := VBoxContainer.new()
	oauth_stack.name = "AuthModalOAuthStack"
	oauth_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	oauth_stack.add_theme_constant_override("separation", 6)

	oauth_stack.add_child(_oauth_button("apple", func():
		SpiritAuth.sign_in_with_apple(self, func(ok, _p):
			if ok:
				_close_auth_modal()
				if on_success.is_valid(): on_success.call()
		)
	, "AuthAppleBtn"))

	oauth_stack.add_child(_oauth_button("google", func():
		SpiritAuth.sign_in_with_google(self, func(ok, _p):
			if ok:
				_close_auth_modal()
				if on_success.is_valid(): on_success.call()
		)
	, "AuthGoogleBtn"))

	vbox.add_child(oauth_stack)

	# Guest play button
	var guest_btn := _button(t("ui.auth_guest_start"), func():
		_close_auth_modal()
		if not SpiritSave.has_account_name(profile):
			_create_account(t("ui.default_player_name"))
		_toast(t("ui.auth_status_guest"), GOLD)
		if on_success.is_valid(): on_success.call()
	, Color("142226"), Vector2(0, 44))
	guest_btn.name = "AuthGuestBtn"
	vbox.add_child(guest_btn)

	# Forgot password helper
	var forgot_btn := _button(t("ui.auth_btn_forgot"), func():
		var email_val := email_input.text.strip_edges()
		if email_val.is_empty() or not email_val.contains("@"):
			hint_lbl.text = t("ui.auth_email_placeholder")
			return
		SpiritAuth.reset_password(self, email_val, func(_ok):
			hint_lbl.text = t("ui.auth_reset_sent")
		)
	, Color("142226"), Vector2(0, 44))
	forgot_btn.name = "AuthForgotBtn"
	vbox.add_child(forgot_btn)

	if SpiritSave.is_cloud_linked(profile):
		var signout_btn := _button(t("ui.auth_sign_out"), func():
			SpiritAuth.sign_out(self, func(_ok):
				_close_auth_modal()
				if on_success.is_valid(): on_success.call()
			)
		, Color("351818"), Vector2(0, 44))
		signout_btn.name = "AuthSignOutBtn"
		vbox.add_child(signout_btn)

	var legal_row := HBoxContainer.new()
	legal_row.add_theme_constant_override("separation", 8)
	var priv_btn := _button(t("ui.privacy_policy_title"), func():
		show_legal_modal(t("ui.privacy_policy_title"), t("ui.privacy_policy_content"))
	, Color("142226"), Vector2(0, 44))
	priv_btn.name = "AuthPrivacyBtn"
	priv_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legal_row.add_child(priv_btn)

	var tos_btn := _button(t("ui.terms_of_service_title"), func():
		show_legal_modal(t("ui.terms_of_service_title"), t("ui.terms_of_service_content"))
	, Color("142226"), Vector2(0, 44))
	tos_btn.name = "AuthTermsBtn"
	tos_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	legal_row.add_child(tos_btn)

	vbox.add_child(legal_row)

func _close_auth_modal() -> void:
	if overlay == null: return
	_free_node_safe(overlay.get_node_or_null("AuthModal"))

func _change_language(new_lang: String) -> void:
	lang = new_lang
	profile.language = lang
	_write_profile_if_progressed()
	_close_settings()
	match current_screen_name:
		"title": show_title_screen()
		"camp": show_camp()
		"challenges": show_challenges()
		"season_pass": show_season_pass()
		"quests": show_quests()
		"shop": show_shop()
		"deck": show_deck()
		"compendium": show_compendium()
		_: await show_map()
	show_settings()

func _change_battle_speed(new_speed: float) -> void:
	battle_speed = new_speed
	profile.battle_speed = battle_speed
	_write_profile_if_progressed()
	if root != null and is_instance_valid(root):
		var speed_btn: Button = root.find_child("SpeedToggle", true, false) as Button
		if speed_btn != null and is_instance_valid(speed_btn):
			_clear_locked_button_content(speed_btn)
			var speed_label: String = "✦4x" if battle_speed >= 4.0 else ((str(int(battle_speed)) if battle_speed == float(int(battle_speed)) else str(battle_speed)) + "x")
			speed_btn.text = speed_label
			var speed_color: Color = JADE
			if battle_speed >= 4.0: speed_color = Color("a855f7")
			elif battle_speed >= 3.0: speed_color = EMBER
			elif battle_speed >= 2.0: speed_color = GOLD
			speed_btn.add_theme_color_override("font_color", speed_color)
	if auto_battle_active and not resolving and combat != null and combat.state.phase == "player":
		_battle_screen._maybe_step_auto_battle()
	_close_settings()
	show_settings()


func _toggle_music_settings() -> void:
	muted = not muted
	profile.music_muted = muted
	if muted:
		profile.music_volume = 0.0
		_kill_music_tweens()
		_stop_music_fade_out()
		for p in [map_music, battle_music, battle_tension_music]:
			if p != null and is_instance_valid(p):
				p.volume_db = MUSIC_SILENT_DB
				p.stop()
	else:
		profile.music_volume = 1.0
		var in_combat := _is_in_active_combat()
		_play_music(in_combat, _current_battle_stage_idx if in_combat else -1)
		if in_combat:
			_refresh_battle_music_dynamics()
	_write_profile_if_progressed()
	_close_settings()
	if is_inside_tree(): show_settings()

func _change_music_volume(vol: float) -> void:
	profile.music_volume = vol
	if vol <= 0.001:
		muted = true
		profile.music_muted = true
		_kill_music_tweens()
		_stop_music_fade_out()
		for p in [map_music, battle_music, battle_tension_music]:
			if p != null and is_instance_valid(p):
				p.volume_db = MUSIC_SILENT_DB
				p.stop()
	else:
		muted = false
		profile.music_muted = false
		_music_fade_gen += 1
		if _music_fade_tween != null and _music_fade_tween.is_valid():
			_music_fade_tween.kill()
		_music_fade_tween = null
		_stop_music_fade_out()
		var base_db: float = _music_base_db()
		var eff_battle_db: float = _effective_battle_music_db()
		var in_combat := _is_in_active_combat()
		if in_combat:
			if map_music != null and is_instance_valid(map_music):
				map_music.volume_db = MUSIC_SILENT_DB
				map_music.stop()
			if battle_music != null and is_instance_valid(battle_music):
				battle_music.volume_db = eff_battle_db
				if not battle_music.playing:
					_play_music(true, _current_battle_stage_idx)
			_refresh_battle_music_dynamics()
		else:
			if battle_music != null and is_instance_valid(battle_music):
				battle_music.volume_db = MUSIC_SILENT_DB
				battle_music.stop()
			if battle_tension_music != null and is_instance_valid(battle_tension_music):
				battle_tension_music.volume_db = MUSIC_SILENT_DB
				battle_tension_music.stop()
			if map_music != null and is_instance_valid(map_music):
				map_music.volume_db = base_db
				if not map_music.playing:
					_play_music(false)
	_write_profile_if_progressed()
	_close_settings()
	if is_inside_tree(): show_settings()

func _toggle_sfx_settings() -> void:
	sfx_muted = not sfx_muted
	profile.sfx_muted = sfx_muted
	profile.sfx_volume = 0.0 if sfx_muted else 1.0
	if not sfx_muted:
		play_sfx("button", 0.0, -4.0)
	_write_profile_if_progressed()
	_close_settings()
	if is_inside_tree(): show_settings()

func _change_sfx_volume(vol: float) -> void:
	profile.sfx_volume = vol
	if vol <= 0.0:
		sfx_muted = true
		profile.sfx_muted = true
	else:
		sfx_muted = false
		profile.sfx_muted = false
	if vol > 0.001:
		play_sfx("button", 0.0, -4.0)
	_write_profile_if_progressed()
	_close_settings()
	if is_inside_tree(): show_settings()

func _toggle_haptics() -> void:
	var current: bool = bool(profile.get("haptics_enabled", true))
	profile.haptics_enabled = not current
	_write_profile_if_progressed()
	if profile.haptics_enabled:
		_haptic("tap")
	_close_settings()
	if is_inside_tree(): show_settings()

func _toggle_reduce_motion() -> void:
	var current: bool = bool(profile.get("reduce_motion", false))
	profile.reduce_motion = not current
	_write_profile_if_progressed()
	_close_settings()
	show_settings()

func _text_scale_label(scale_value: float) -> String:
	if is_equal_approx(scale_value, TEXT_SCALE_OPTIONS[0]): return t("ui.settings_text_size_small")
	if is_equal_approx(scale_value, TEXT_SCALE_OPTIONS[2]): return t("ui.settings_text_size_large")
	if is_equal_approx(scale_value, TEXT_SCALE_OPTIONS[3]): return t("ui.settings_text_size_xlarge")
	return t("ui.settings_text_size_normal")

func _change_text_scale(scale_value: float) -> void:
	profile.text_scale = scale_value
	_write_profile_if_progressed()
	_close_settings()
	show_settings()

func _ensure_phantom_arena_current() -> void:
	var today_idx: int = _current_day()
	if not profile.has("phantom_arena") or not (profile.phantom_arena is Dictionary):
		profile.phantom_arena = {"day": today_idx, "wins_today": 0, "claimed_today": false}
	elif int(profile.phantom_arena.get("day", -1)) != today_idx:
		profile.phantom_arena.day = today_idx
		profile.phantom_arena.wins_today = 0
		profile.phantom_arena.claimed_today = false

func get_idle_harvest_rate() -> int:
	return 10 + int(profile.unlocked) * 2

func get_idle_harvest_unclaimed_seconds() -> int:
	var harvest: Dictionary = profile.get("idle_harvest", {})
	var last_time: int = int(harvest.get("last_claim_time", 0))
	var now: int = int(Time.get_unix_time_from_system())
	if last_time <= 0:
		last_time = now
		harvest.last_claim_time = now
		profile.idle_harvest = harvest
	var diff: int = maxi(0, now - last_time)
	return mini(diff, 12 * 3600)

func get_idle_harvest_unclaimed_gold() -> int:
	var secs := get_idle_harvest_unclaimed_seconds()
	var rate := get_idle_harvest_rate()
	return int((float(secs) / 3600.0) * float(rate))

func claim_idle_harvest() -> int:
	var secs := get_idle_harvest_unclaimed_seconds()
	var gold_gain := get_idle_harvest_unclaimed_gold()
	var harvest: Dictionary = profile.get("idle_harvest", {})
	harvest.last_claim_time = int(Time.get_unix_time_from_system())
	profile.idle_harvest = harvest

	var bonuses: Array[String] = []
	# P2: Deep Offline Expeditions (4h / 8h / 12h Milestones)
	if secs >= 14400: # 4 Hours: 20 Spirit Dust + Rare Rune
		profile.spirit_dust = int(profile.get("spirit_dust", 0)) + 20
		var rune_def: Dictionary = SpiritContent.RUNES[maxi(0, int(profile.get("position", 0))) % SpiritContent.RUNES.size()]
		var r_id: String = str(rune_def.id)
		if not profile.has("rune_inventory") or not profile.rune_inventory is Dictionary:
			profile.rune_inventory = {}
		profile.rune_inventory[r_id] = int(profile.rune_inventory.get(r_id, 0)) + 1
		_mark_discovered("runes", r_id)
		bonuses.append(t("ui.idle_harvest_bonus_4h"))

	if secs >= 28800: # 8 Hours: 10 Spirit Jade + 30 Spirit Dust
		profile.spirit_jade = int(profile.get("spirit_jade", 0)) + 10
		profile.spirit_dust = int(profile.get("spirit_dust", 0)) + 30
		bonuses.append(t("ui.idle_harvest_bonus_8h"))

	if secs >= 43200: # 12 Hours: Guaranteed Capstone Gold Card
		var hero_id: String = str(profile.get("hero_class", "fox_spirit"))
		var cap_id: String = "samadhiFire"
		match hero_id:
			"stone_sentinel": cap_id = "shieldSlam"
			"shadow_stalker": cap_id = "shadowClone"
			"miasma_witch": cap_id = "catalyst"
			_: cap_id = "samadhiFire"
		profile.collection[cap_id] = int(profile.collection.get(cap_id, 0)) + 1
		_mark_discovered("cards", cap_id)
		bonuses.append(tf("ui.idle_harvest_bonus_12h", content.text(content.card(cap_id).get("nameKey", ""), lang)))

	if gold_gain > 0 or not bonuses.is_empty():
		profile.gold += gold_gain
		SpiritSave.write(profile)
		_spawn_currency_flight(Vector2(195, 450), Vector2(60, 40), 8, GOLD)
		var toast_text: String = tf("ui.idle_harvest_toast", gold_gain)
		if not bonuses.is_empty():
			toast_text += "\n" + t("ui.idle_harvest_bonus_prefix") + " | ".join(bonuses)
		_toast(toast_text, GOLD)
	return gold_gain

func fast_idle_harvest() -> int:
	var harvest: Dictionary = profile.get("idle_harvest", {})
	var today_idx: int = _current_day()
	var last_day: int = int(harvest.get("last_fast_claim_day", -1))
	if last_day == today_idx:
		_toast(t("ui.idle_harvest_fast_done"), MUTED)
		return 0
	harvest.last_fast_claim_day = today_idx
	profile.idle_harvest = harvest
	var burst_gold: int = get_idle_harvest_rate() * 2
	profile.gold += burst_gold
	SpiritSave.write(profile)
	_spawn_currency_flight(Vector2(195, 450), Vector2(60, 40), 10, GOLD)
	_toast(tf("ui.idle_harvest_fast_toast", burst_gold), GOLD)
	return burst_gold

func _spawn_currency_flight(origin: Vector2, target: Vector2, count: int = 6, color := GOLD) -> void:
	if overlay == null: return
	_haptic("tap")
	for i in count:
		var coin := Panel.new()
		coin.custom_minimum_size = Vector2(12, 12)
		coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		coin.z_index = 800
		coin.add_theme_stylebox_override("panel", _panel(color, 6, Color.WHITE))
		overlay.add_child(coin)

		var start_pos := origin + Vector2(randf_range(-30, 30), randf_range(-15, 15))
		coin.position = start_pos
		coin.scale = Vector2(0.2, 0.2)
		coin.modulate.a = 0.0

		var ctrl_pt := (start_pos + target) / 2.0 + Vector2(randf_range(-50, 50), -70.0)
		var delay := i * 0.04
		var dur := 0.5

		var tw := coin.create_tween()
		coin.tree_exited.connect(tw.kill)
		tw.tween_interval(delay)
		tw.set_parallel(true)
		tw.tween_property(coin, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tw.tween_property(coin, "modulate:a", 1.0, 0.1)

		var flight_tw := coin.create_tween()
		coin.tree_exited.connect(flight_tw.kill)
		flight_tw.tween_interval(delay)
		flight_tw.tween_method(func(val: float):
			if is_instance_valid(coin):
				var p0: Vector2 = start_pos
				var p1: Vector2 = ctrl_pt
				var p2: Vector2 = target
				var inv: float = 1.0 - val
				coin.position = inv * inv * p0 + 2.0 * inv * val * p1 + val * val * p2
		, 0.0, 1.0, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		flight_tw.tween_property(coin, "scale", Vector2(0.4, 0.4), 0.1)
		flight_tw.tween_callback(coin.queue_free)

func _ensure_stamina_current() -> void:
	if not profile.has("stamina") or not profile.stamina is Dictionary:
		profile.stamina = {"current": 100, "max": 100, "last_regen_time": 0}
	var now: int = int(Time.get_unix_time_from_system())
	var cur: int = int(profile.stamina.get("current", 100))
	var max_val: int = int(profile.stamina.get("max", 100))
	var last_time: int = int(profile.stamina.get("last_regen_time", 0))
	if last_time <= 0:
		profile.stamina.last_regen_time = now
		return
	if cur < max_val:
		var elapsed: int = maxi(0, now - last_time)
		var added: int = elapsed / 300 # 1 point per 300 seconds (5 min)
		if added > 0:
			profile.stamina.current = mini(max_val, cur + added)
			profile.stamina.last_regen_time = now - (elapsed % 300)
			SpiritSave.write(profile)
	else:
		profile.stamina.last_regen_time = now

func can_spend_stamina(cost: int = 5) -> bool:
	_ensure_stamina_current()
	return int(profile.stamina.get("current", 100)) >= cost

func spend_stamina(cost: int = 5) -> bool:
	if not can_spend_stamina(cost): return false
	profile.stamina.current = int(profile.stamina.current) - cost
	SpiritSave.write(profile)
	return true

func can_recharge_stamina_with_jade(cost_jade: int = 10, gain_stamina: int = 50) -> bool:
	_ensure_stamina_current()
	if gain_stamina <= 0 or cost_jade < 0:
		return false
	var cur: int = int(profile.stamina.get("current", 100))
	return int(profile.get("spirit_jade", 0)) >= cost_jade and cur <= STAMINA_OVERCAP_MAX - gain_stamina

func recharge_stamina_with_jade(cost_jade: int = 10, gain_stamina: int = 50) -> bool:
	if not can_recharge_stamina_with_jade(cost_jade, gain_stamina):
		return false
	var cur: int = int(profile.stamina.get("current", 100))
	profile.spirit_jade = int(profile.get("spirit_jade", 0)) - cost_jade
	profile.stamina.current = cur + gain_stamina
	SpiritSave.write(profile)
	return true

func show_stamina_modal() -> void:
	_ensure_stamina_current()
	var existing: Node = overlay.get_node_or_null("StaminaModal")
	if existing:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()
		return

	var modal := _modal_dialog("StaminaModal", func():
		var m: Node = overlay.get_node_or_null("StaminaModal")
		if m != null:
			if m.get_parent(): m.get_parent().remove_child(m)
			m.queue_free()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(320, 260)
	panel.add_theme_stylebox_override("panel", _panel(Color("0b1820"), 14, Color("5ec5ff")))
	center.add_child(panel)

	var pad := MarginContainer.new()
	for s in ["left", "right"]: pad.add_theme_constant_override("margin_%s" % s, 16)
	for s in ["top", "bottom"]: pad.add_theme_constant_override("margin_%s" % s, 14)
	panel.add_child(pad)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	pad.add_child(vbox)

	vbox.add_child(_label(t("ui.stamina_title"), 16, Color("5ec5ff"), HORIZONTAL_ALIGNMENT_CENTER))
	vbox.add_child(_label(t("ui.stamina_desc"), 11, MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))

	var cur: int = int(profile.stamina.get("current", 100))
	var max_val: int = int(profile.stamina.get("max", 100))
	var val_lbl := _label("%d / %d" % [cur, max_val], 26, Color("76e5ff"), HORIZONTAL_ALIGNMENT_CENTER)
	vbox.add_child(val_lbl)

	var status_text := ""
	if cur >= max_val:
		status_text = t("ui.stamina_full")
		vbox.add_child(_label(status_text, 11, JADE, HORIZONTAL_ALIGNMENT_CENTER))
	else:
		var last_time: int = int(profile.stamina.get("last_regen_time", 0))
		var now: int = int(Time.get_unix_time_from_system())
		var rem_sec: int = maxi(0, 300 - ((now - last_time) % 300))
		status_text = tf("ui.stamina_next_regen", "%02d:%02d" % [rem_sec / 60, rem_sec % 60])
		vbox.add_child(_label(status_text, 11, JADE, HORIZONTAL_ALIGNMENT_CENTER))
		var total_rem_sec: int = maxi(0, (max_val - cur - 1) * 300 + rem_sec)
		var hours: int = total_rem_sec / 3600
		var mins: int = (total_rem_sec % 3600) / 60
		var full_time_str: String = tf("ui.duration_hm_fmt", [hours, mins])
		var full_time_text: String = tf("ui.stamina_full_time", full_time_str)
		vbox.add_child(_label(full_time_text, 11, MUTED, HORIZONTAL_ALIGNMENT_CENTER))

	var can_recharge: bool = can_recharge_stamina_with_jade(10, 50)
	var rech_btn := _button(t("ui.stamina_recharge_btn"), func():
		if recharge_stamina_with_jade(10, 50):
			play_sfx("buff", 0.0, -2.0)
			_toast(t("ui.stamina_recharge_success"), Color("5ec5ff"))
			_haptic("heavy")
			if modal != null and modal.is_inside_tree():
				if modal.get_parent(): modal.get_parent().remove_child(modal)
				modal.queue_free()
			show_stamina_modal()
		else:
			play_sfx("error", 0.04, -4.0)
			var live_stam: int = int(profile.get("stamina", {}).get("current", 100))
			if live_stam >= STAMINA_OVERCAP_MAX:
				_toast(t("ui.stamina_recharge_at_cap"), Color("ff7070"))
			elif live_stam > STAMINA_OVERCAP_MAX - 50:
				_toast(tf("ui.stamina_recharge_overcap_blocked", [STAMINA_OVERCAP_MAX - 50, STAMINA_OVERCAP_MAX]), Color("ff7070"))
			else:
				_toast(t("ui.stamina_recharge_no_jade"), Color("ff7070"))
	, Color("1a3d4d") if can_recharge else Color("222a2e"), Vector2(0, 44), "")
	rech_btn.name = "StaminaRechargeBtn"
	rech_btn.disabled = not can_recharge
	if not can_recharge:
		for st_name in ["normal", "hover", "pressed", "disabled"]:
			var sb: StyleBox = rech_btn.get_theme_stylebox(st_name)
			if sb is StyleBoxFlat:
				var sbf := (sb as StyleBoxFlat).duplicate() as StyleBoxFlat
				sbf.border_color = BTN_BORDER_SLATE
				sbf.set_border_width_all(1)
				rech_btn.add_theme_stylebox_override(st_name, sbf)
	vbox.add_child(rech_btn)

func toggle_auto_battle(enable: Variant = null) -> void:
	if enable == null:
		auto_battle_active = not auto_battle_active
	else:
		auto_battle_active = bool(enable)
	if auto_battle_active:
		_toast(t("ui.auto_battle_active"), GOLD)
	else:
		_toast(t("ui.auto_stop_manual"), MUTED)

func stop_auto_battle(reason: String = "") -> void:
	if not auto_battle_active: return
	auto_battle_active = false
	match reason:
		"defeat":
			_toast(t("ui.auto_stop_defeat"), Color("ff4d3d"))
		"stamina":
			_toast(t("ui.auto_stop_stamina"), Color("ffbb33"))
		_:
			_toast(t("ui.auto_stop_manual"), MUTED)
	if int(auto_battle_stats.get("stages_cleared", 0)) > 0:
		_toast(tf("ui.auto_summary_toast", [int(auto_battle_stats.stages_cleared), int(auto_battle_stats.gold_earned)]), JADE)
	auto_battle_stats = {"stages_cleared": 0, "gold_earned": 0}

func show_idle_harvest_modal() -> void:
	var existing: Node = overlay.get_node_or_null("IdleHarvestModal")
	if existing:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

	var modal := _modal_dialog("IdleHarvestModal", func():
		var ex: Node = overlay.get_node_or_null("IdleHarvestModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(330, 0)
	var panel_style := _panel(Color("0c1a1f"), 16, GOLD)
	panel_style.content_margin_left = 18
	panel_style.content_margin_right = 18
	panel_style.content_margin_top = 16
	panel_style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	var head := HBoxContainer.new()
	var title_lbl := _label(t("ui.idle_harvest_title"), 16, GOLD)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_lbl)
	var close_btn := _button("✕", func():
		var ex: Node = overlay.get_node_or_null("IdleHarvestModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	, Color("1c333a"), Vector2(44, 44))
	close_btn.name = "IdleHarvestCloseBtn"
	head.add_child(close_btn)
	list.add_child(head)

	list.add_child(_label(t("ui.idle_harvest_sub"), 10, MUTED, HORIZONTAL_ALIGNMENT_CENTER, true))

	var info_box := PanelContainer.new()
	info_box.add_theme_stylebox_override("panel", _panel(Color("132830"), 10, Color("2f5663")))
	var info_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: info_pad.add_theme_constant_override("margin_%s" % s, 10)
	info_box.add_child(info_pad)
	var info_vbox := VBoxContainer.new()
	info_vbox.add_theme_constant_override("separation", 6)
	info_pad.add_child(info_vbox)

	var rate_lbl := _label(tf("ui.idle_harvest_rate_fmt", get_idle_harvest_rate()), 13, JADE)
	info_vbox.add_child(rate_lbl)

	var acc_gold := get_idle_harvest_unclaimed_gold()
	var acc_lbl := _label(tf("ui.idle_harvest_acc_fmt", acc_gold), 14, Color("ffe17d"))
	acc_lbl.name = "IdleHarvestAccLabel"
	info_vbox.add_child(acc_lbl)

	var cap_lbl := _label(tf("ui.idle_harvest_cap_fmt", int(get_idle_harvest_unclaimed_seconds() / 3600)), 11, MUTED)
	info_vbox.add_child(cap_lbl)
	list.add_child(info_box)

	# Deep Offline Expedition Milestones (4h / 8h / 12h)
	var exp_panel := PanelContainer.new()
	exp_panel.add_theme_stylebox_override("panel", _panel(Color("0f1d24"), 10, Color("1f404d")))
	var exp_pad := MarginContainer.new()
	for s in ["left", "right", "top", "bottom"]: exp_pad.add_theme_constant_override("margin_%s" % s, 8)
	exp_panel.add_child(exp_pad)
	var exp_box := VBoxContainer.new()
	exp_box.add_theme_constant_override("separation", 5)
	exp_pad.add_child(exp_box)

	exp_box.add_child(_label(t("ui.idle_expedition_title"), 11, GOLD))
	var cur_secs := get_idle_harvest_unclaimed_seconds()
	var milestones := [
		{"sec": 14400, "label": t("ui.idle_expedition_4h"), "tag": "4h"},
		{"sec": 28800, "label": t("ui.idle_expedition_8h"), "tag": "8h"},
		{"sec": 43200, "label": t("ui.idle_expedition_12h"), "tag": "12h"}
	]
	for ms in milestones:
		var m_row := HBoxContainer.new()
		m_row.add_theme_constant_override("separation", 6)
		var reached: bool = cur_secs >= int(ms.sec)
		var tag_lbl := _label("[%s]" % ms.tag, 10, Color("ffd700") if reached else MUTED)
		m_row.add_child(tag_lbl)
		var desc_lbl := _label(str(ms.label), 10, Color("ffffff") if reached else Color("8899a6"))
		desc_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m_row.add_child(desc_lbl)
		var st_lbl := _label(t("ui.idle_expedition_unlocked") if reached else t("ui.idle_expedition_in_progress"), 10, JADE if reached else MUTED)
		m_row.add_child(st_lbl)
		exp_box.add_child(m_row)
	list.add_child(exp_panel)

	var claim_btn := _button(t("ui.idle_harvest_claim"), func():
		var ex: Node = overlay.get_node_or_null("IdleHarvestModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
		claim_idle_harvest()
		show_idle_harvest_modal()
	, GOLD, Vector2(0, 44))
	claim_btn.name = "IdleHarvestClaimBtn"
	claim_btn.disabled = acc_gold <= 0
	list.add_child(claim_btn)

	var today_idx: int = _current_day()
	var harvest_dict: Dictionary = profile.get("idle_harvest", {})
	var fast_claimed: bool = int(harvest_dict.get("last_fast_claim_day", -1)) == today_idx
	var fast_btn := _button(t("ui.idle_harvest_fast_done") if fast_claimed else t("ui.idle_harvest_fast"), func():
		var ex: Node = overlay.get_node_or_null("IdleHarvestModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
		fast_idle_harvest()
		show_idle_harvest_modal()
	, EMBER, Vector2(0, 44))
	fast_btn.name = "IdleHarvestFastBtn"
	fast_btn.disabled = fast_claimed
	list.add_child(fast_btn)

func diagnose_battle_defeat() -> Dictionary:
	var total_cost := 0
	var shield_cards := 0
	for card_id in profile.deck:
		var card: Dictionary = content.card(str(card_id))
		total_cost += int(card.get("cost", 1))
		var is_shield := false
		for eff in card.get("effects", []):
			if str(eff.get("operation", "")) == "shield":
				is_shield = true
				break
		if is_shield:
			shield_cards += 1
	var avg_cost: float = float(total_cost) / maxf(1.0, float(profile.deck.size()))
	var boss_encounter: Dictionary = content.encounters[current_stage] if current_stage < content.encounters.size() else {}
	var mechanics: Dictionary = boss_encounter.get("mechanics", {})
	if mechanics.has("thorns"):
		return {"tip": t("ui.defeat_diag_boss_thorns"), "action": "deck"}
	if mechanics.has("shield_per_turn") and int(mechanics.get("shield_per_turn", 0)) >= 5:
		return {"tip": t("ui.defeat_diag_boss_armor"), "action": "deck"}
	if avg_cost > 1.8:
		return {"tip": tf("ui.defeat_diag_high_cost", avg_cost), "action": "deck"}
	if shield_cards < 3:
		return {"tip": tf("ui.defeat_diag_low_shield", shield_cards), "action": "deck"}
	return {"tip": t("ui.defeat_diag_general"), "action": "cultivate"}

func _record_battle_result(won: bool) -> void:
	if not profile.get("career_stats") is Dictionary:
		profile.career_stats = {
			"total_battles": 0, "victories": 0, "defeats": 0,
			"current_win_streak": 0, "longest_win_streak": 0,
			"total_damage_dealt": 0, "total_shield_gained": 0, "total_cards_played": 0,
			"elites_slain": 0, "bosses_slain": 0,
			"favorite_hero": str(profile.get("hero_class", "fox_spirit")),
			"favorite_cards": {}, "hall_of_fame": []
		}
	var cs: Dictionary = profile.career_stats
	cs.total_battles = int(cs.get("total_battles", 0)) + 1
	if won:
		cs.victories = int(cs.get("victories", 0)) + 1
		var streak: int = int(profile.get("win_streak", 0)) + 1
		profile.win_streak = streak
		profile.max_win_streak = maxi(int(profile.get("max_win_streak", 0)), streak)
		cs.current_win_streak = streak
		cs.longest_win_streak = maxi(int(cs.get("longest_win_streak", 0)), streak)
	else:
		cs.defeats = int(cs.get("defeats", 0)) + 1
		profile.win_streak = 0
		cs.current_win_streak = 0

	# Chronicles of Past Journeys (Phase 15)
	if not (profile.get("run_history") is Array):
		profile["run_history"] = []
	var history_entry := {
		"stage": current_stage + 1,
		"hero_class": str(profile.get("hero_class", "fox_spirit")),
		"result": "victory" if won else "defeat",
		"turns": int(combat.state.get("turn", 1)) if combat and combat.state else 1,
		"deck_size": profile.deck.size() if profile.get("deck") is Array else 0,
		"timestamp": int(Time.get_unix_time_from_system())
	}
	profile.run_history.append(history_entry)
	if profile.run_history.size() > 10:
		profile.run_history = profile.run_history.slice(profile.run_history.size() - 10, profile.run_history.size())

	# Minimal analytics (Docs/LAUNCH_READINESS.md Section 3) — a couple of funnel milestones only,
	# deliberately not an exhaustive instrumentation. Fire-and-forget; never blocks gameplay.
	if won and int(cs.get("victories", 0)) == 1:
		LogService.event(LogService.EV_FIRST_BATTLE_WON, {"stage": current_stage}, self)
	if won and current_stage >= 25 and not bool(profile.get("stage_25_reached", false)):
		profile.stage_25_reached = true
		LogService.event(LogService.EV_STAGE_25_REACHED, {"stage": current_stage}, self)

	var hero_key: String = str(profile.get("hero_class", "fox_spirit"))
	cs.favorite_hero = hero_key

	var c_stats: Dictionary = combat.state.get("stats", {}) if (combat != null and combat.state.has("stats")) else {}
	var dmg: int = int(c_stats.get("damage_dealt", 0))
	var shd: int = int(c_stats.get("shield_gained", 0))
	var cards: int = int(c_stats.get("cards_played", 0))
	cs.total_damage_dealt = int(cs.get("total_damage_dealt", 0)) + dmg
	cs.total_shield_gained = int(cs.get("total_shield_gained", 0)) + shd
	cs.total_cards_played = int(cs.get("total_cards_played", 0)) + cards

	var is_campaign: bool = not is_special_battle_mode()
	var node_k: String = get_node_kind(current_stage) if (is_campaign and current_stage >= 0 and current_stage < content.encounters.size()) else ""
	if won:
		if node_k == "elite" or in_weekly_challenge:
			cs.elites_slain = int(cs.get("elites_slain", 0)) + 1
		elif content.is_boss_kind(node_k) or in_boss_rush or (in_abyss and int(profile.get("abyss_floor", 1)) % 5 == 0):
			cs.bosses_slain = int(cs.get("bosses_slain", 0)) + 1

	var fav_cards: Dictionary = cs.get("favorite_cards", {})
	var c_tally: Dictionary = c_stats.get("cards_tally", {})
	for cid in c_tally:
		fav_cards[cid] = int(fav_cards.get(cid, 0)) + int(c_tally[cid])
	cs.favorite_cards = fav_cards

	if won and combat != null and combat.state != null and not _battle_screen._is_zero_stakes_battle() and not in_phantom_arena and not in_ghost_arena:
		if not (profile.get("bestiary_kills") is Dictionary):
			profile["bestiary_kills"] = {}
		var bk_dict: Dictionary = profile.bestiary_kills
		for en in combat.state.get("enemies", []):
			if en is Dictionary and int(en.get("health", 0)) <= 0 and not bool(en.get("is_ghost", false)):
				var mid: String = str(en.get("art_key", en.get("art", "")))
				if content.is_valid_monster_id(mid):
					bk_dict[mid] = int(bk_dict.get(mid, 0)) + 1

	if won and (content.is_boss_kind(node_k) or in_boss_rush or in_abyss or (is_campaign and current_stage % 5 == 4)):
		var hof_mode: String = "abyss" if in_abyss else ("boss_rush" if in_boss_rush else ("trial" if in_daily_trial else ("challenge" if in_weekly_challenge else "campaign")))
		var hof_stage: int = int(profile.get("abyss_floor", 1)) if in_abyss else (int(profile.get("boss_rush_floor", 1)) if in_boss_rush else current_stage)
		var hof_chapter: int = int(content.encounters[current_stage].chapter) if (hof_mode == "campaign" and current_stage >= 0 and current_stage < content.encounters.size()) else 0
		var hof_entry: Dictionary = {
			"stage": hof_stage,
			"chapter": hof_chapter,
			"mode": hof_mode,
			"hero": hero_key,
			"hero_class": hero_key,
			"turns": int(combat.state.get("turn", 1)) if combat != null else 1,
			"hp_left": int(combat.state.player.health) if (combat != null and combat.state.has("player")) else int(profile.health),
			"relics": profile.get("relics", []).duplicate(),
			"deck": profile.get("deck", []).duplicate(),
			"timestamp": int(Time.get_unix_time_from_system()),
		}
		var hof: Array = cs.get("hall_of_fame", []).duplicate()
		hof.push_front(hof_entry)
		if hof.size() > 5:
			hof.resize(5)
		cs.hall_of_fame = hof

	if won:
		_settle_battle_card_mastery()

	profile.career_stats = cs
	SpiritSave.write(profile)


func _settle_battle_card_mastery(persist: bool = false) -> void:
	if _battle_screen._is_zero_stakes_battle():
		return
	if battle_session > 0 and card_mastery_settled_session == battle_session:
		return
	if combat == null or combat.state == null or not combat.state.has("played_cards_tally"):
		return
	if bool(combat.state.get("card_mastery_settled", false)):
		return
	combat.state["card_mastery_settled"] = true
	if battle_session > 0:
		card_mastery_settled_session = battle_session
	var tally: Dictionary = combat.state.played_cards_tally
	var settled_any: bool = false
	for cid in tally:
		var count: int = int(tally[cid])
		if count <= 0:
			continue
		settled_any = true
		var res: Dictionary = SpiritSave.add_card_mastery(profile, str(cid), count)
		if bool(res.get("leveled_up", false)):
			var tier_name := t("ui.mastery_tier_%d" % int(res.tier))
			_toast(tf("ui.mastery_leveled_up", tier_name), GOLD)
	if persist and settled_any:
		SpiritSave.write(profile)


func _on_pin_pressed(index: int) -> void:
	var branch_options: Array[String] = content.node_branch_options(index)
	if branch_options.size() == 2 and index <= int(profile.unlocked):
		_map_screen._show_branch_picker(index, branch_options)
		return
	if _is_replay(index) and get_node_kind(index) in ["battle", "elite", "boss", "greatboss"]:
		_show_replay_mode_prompt(index)
	else:
		_travel_to(index)

# Shown when tapping a pin for a stage already cleared (index < profile.unlocked) — a
# cleared stage can no longer be re-entered at all (see ui.stage_purified_desc), so this is
# purely informational plus three shortcuts to the places that actually grant more gold/
# progress once you're stuck: Cultivate (AFK harvest), Tune Deck, and Phantom Arena.
func _show_replay_mode_prompt(_index: int) -> void:
	var existing: Node = overlay.get_node_or_null("ReplayModal")
	if existing:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

	var modal := _modal_dialog("ReplayModal", func():
		var ex: Node = overlay.get_node_or_null("ReplayModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(330, 0)
	var panel_style := _panel(Color("0f1e23"), 14, Color("34626d"))
	panel_style.content_margin_left = 16
	panel_style.content_margin_right = 16
	panel_style.content_margin_top = 14
	panel_style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 10)
	panel.add_child(list)

	# Header with title and close button
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	var title_lbl := _label(t("ui.stage_purified_title"), 15, JADE)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_lbl)
	var close_btn := _button("✕", func():
		var ex: Node = overlay.get_node_or_null("ReplayModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
	, Color("1c333a"), Vector2(44, 44))
	close_btn.name = "ReplayCloseBtn"
	head.add_child(close_btn)
	list.add_child(head)

	var nav_box := VBoxContainer.new()
	nav_box.add_theme_constant_override("separation", 8)

	var captured_idx: int = _index
	var sweep_btn := _button("%s (%s)" % [t("ui.quick_sweep"), t("ui.sweep_cost")], func():
		_sweep_stage(captured_idx)
	, EMBER, Vector2(0, 44))
	sweep_btn.name = "PurifiedSweepBtn"
	nav_box.add_child(sweep_btn)

	var cult_btn := _button(t("ui.stage_purified_goto_cultivate"), func():
		var ex: Node = overlay.get_node_or_null("ReplayModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
		show_idle_harvest_modal()
	, GOLD, Vector2(0, 44))
	cult_btn.name = "PurifiedCultivateBtn"
	nav_box.add_child(cult_btn)

	var deck_btn := _button(t("ui.stage_purified_goto_deck"), func():
		var ex: Node = overlay.get_node_or_null("ReplayModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
		show_deck()
	, JADE, Vector2(0, 44))
	deck_btn.name = "PurifiedDeckBtn"
	nav_box.add_child(deck_btn)

	var phantom_btn := _button(t("ui.stage_purified_goto_phantom"), func():
		var ex: Node = overlay.get_node_or_null("ReplayModal")
		if ex:
			if ex.get_parent(): ex.get_parent().remove_child(ex)
			ex.queue_free()
		begin_phantom_arena()
	, Color("6b3410"), Vector2(0, 44))
	phantom_btn.name = "PurifiedPhantomBtn"
	nav_box.add_child(phantom_btn)
	list.add_child(nav_box)

func _sweep_stage(stage_idx: int) -> void:
	var ex: Node = overlay.get_node_or_null("ReplayModal")
	if ex:
		if ex.get_parent(): ex.get_parent().remove_child(ex)
		ex.queue_free()

	if not can_spend_stamina(5):
		_toast(t("ui.stamina_insufficient"))
		show_stamina_modal()
		return
	spend_stamina(5)

	var encounter: Dictionary = content.encounters[stage_idx] if stage_idx < content.encounters.size() else {}
	var base_gold: int = int(encounter.get("reward", 30))
	var mult: float = 1.0
	if profile.get("relics", []).has("gamblerCoin"): mult *= 1.3
	var gold_gain: int = int(round(float(base_gold) * mult))
	profile.gold += gold_gain
	var dust_gain: int = 2 + (stage_idx / 10)
	profile.spirit_dust = int(profile.get("spirit_dust", 0)) + dust_gain
	_advance_quest("win_battles", 1)
	_advance_quest("earn_gold", gold_gain)
	_advance_quest("open_chest", 1)
	profile.career_stats.victories = int(profile.career_stats.get("victories", 0)) + 1
	profile.career_stats.total_battles = int(profile.career_stats.get("total_battles", 0)) + 1
	_grant_mastery_xp(12)
	_add_season_xp(35)
	SpiritSave.write(profile)

	_haptic("heavy")
	play_sfx("chest_open")
	play_sfx_delayed("coin", 0.16, 0.04, -1.5)
	_show_sweep_result_modal(stage_idx, gold_gain, dust_gain, 12, 35)

func _show_sweep_result_modal(stage_idx: int, gold: int, dust: int, mastery_xp: int = 12, season_xp: int = 35) -> void:
	if overlay == null: return
	var existing: Node = overlay.get_node_or_null("SweepResultModal")
	if existing:
		if existing.get_parent(): existing.get_parent().remove_child(existing)
		existing.queue_free()

	var modal := _modal_dialog("SweepResultModal", func():
		var m_ex: Node = overlay.get_node_or_null("SweepResultModal")
		if m_ex:
			if m_ex.get_parent(): m_ex.get_parent().remove_child(m_ex)
			m_ex.queue_free()
	)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	modal.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(300, 0)
	var panel_style := _panel(Color("0d1e24"), 14, GOLD)
	panel_style.content_margin_left = 18; panel_style.content_margin_right = 18
	panel_style.content_margin_top = 16; panel_style.content_margin_bottom = 16
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(panel)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 12)
	panel.add_child(list)

	list.add_child(_label(tf("ui.sweep_stage_title", stage_idx + 1), 16, GOLD, HORIZONTAL_ALIGNMENT_CENTER, true))

	var cur_row := HBoxContainer.new()
	cur_row.name = "SweepCurrencyRow"
	cur_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cur_row.add_theme_constant_override("separation", 16)
	var gold_box := HBoxContainer.new()
	gold_box.alignment = BoxContainer.ALIGNMENT_CENTER
	gold_box.add_theme_constant_override("separation", 4)
	gold_box.add_child(_currency_icon("gold", 18))
	gold_box.add_child(_label("+%d" % gold, 14, GOLD))
	cur_row.add_child(gold_box)
	var dust_box := HBoxContainer.new()
	dust_box.alignment = BoxContainer.ALIGNMENT_CENTER
	dust_box.add_theme_constant_override("separation", 4)
	dust_box.add_child(_currency_icon("dust", 18))
	dust_box.add_child(_label("+%d" % dust, 14, Color("c084fc")))
	cur_row.add_child(dust_box)
	list.add_child(cur_row)

	var xp_row := HBoxContainer.new()
	xp_row.name = "SweepXpRow"
	xp_row.alignment = BoxContainer.ALIGNMENT_CENTER
	xp_row.add_theme_constant_override("separation", 14)
	xp_row.add_child(_label(tf("ui.sweep_mastery_xp_fmt", mastery_xp), 12, JADE))
	xp_row.add_child(_label(tf("ui.sweep_season_xp_fmt", season_xp), 12, Color("7dd3fc")))
	list.add_child(xp_row)

	var ok_btn := _button(t("ui.confirm"), func():
		var m_ex: Node = overlay.get_node_or_null("SweepResultModal")
		if m_ex:
			if m_ex.get_parent(): m_ex.get_parent().remove_child(m_ex)
			m_ex.queue_free()
	, EMBER, Vector2(160, 44))
	ok_btn.name = "SweepConfirmBtn"
	ok_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	list.add_child(ok_btn)

	_spawn_currency_flight(Vector2(195, 420), Vector2(120, 35), 8, GOLD)

func _build_victory_recap_card(stats: Dictionary) -> Control:
	var panel := PanelContainer.new()
	panel.name = "VictoryRecapCard"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var recap_style := _panel(Color("122228"), 10, Color("34626d"))
	recap_style.content_margin_left = 12
	recap_style.content_margin_right = 12
	recap_style.content_margin_top = 8
	recap_style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", recap_style)

	var vstack := VBoxContainer.new()
	vstack.add_theme_constant_override("separation", 3)
	panel.add_child(vstack)

	var raw_turns: int = int(stats.get("turns_taken", 0))
	var turns: int = maxi(1, raw_turns)
	var direct_dmg: int = int(stats.get("direct_damage", stats.get("damage_dealt", 0)))
	var dot_dmg: int = int(stats.get("dot_damage", 0))
	var total_dmg: int = maxi(int(stats.get("damage_dealt", 0)), direct_dmg + dot_dmg)
	var cards_played: int = int(stats.get("cards_played", 0))
	var is_synthetic: bool = raw_turns <= 0 or ((direct_dmg + dot_dmg) <= 0 and cards_played <= 0)
	var p_hp: int = int(profile.get("health", 60))
	var rank_str := "中品 · 玄阶 B" if lang != "en" else "B"
	var rank_col := Color("a7f3d0")
	if not is_synthetic and turns <= 4 and p_hp >= 45:
		rank_str = "极境 · 天阶 S" if lang != "en" else "S"
		rank_col = Color("ffd700")
	elif not is_synthetic and turns <= 8 and p_hp >= 25:
		rank_str = "上品 · 地阶 A" if lang != "en" else "A"
		rank_col = Color("67e8f9")

	var title_row := HBoxContainer.new()
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	title_row.add_theme_constant_override("separation", 10)
	title_row.add_child(_label(t("ui.recap_title"), 11, GOLD))
	var rank_wrap_fmt: String = "【%s】" if lang != "en" else "[%s]"
	title_row.add_child(_label(rank_wrap_fmt % tf("ui.recap_rank", rank_str), 10, rank_col))
	vstack.add_child(title_row)

	var row1 := HFlowContainer.new()
	row1.alignment = FlowContainer.ALIGNMENT_CENTER
	row1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_theme_constant_override("h_separation", 10)
	row1.add_theme_constant_override("v_separation", 2)
	var blocked_dmg: int = int(stats.get("shield_blocked", 0))
	row1.add_child(_label(tf("ui.recap_direct_dmg", direct_dmg), 10, Color("ff8a8a")))
	row1.add_child(_label(tf("ui.recap_dot_dmg", dot_dmg), 10, Color("ffa94d")))
	row1.add_child(_label(tf("ui.recap_blocked", blocked_dmg), 10, Color("93c5fd")))
	vstack.add_child(row1)

	var row2 := HFlowContainer.new()
	row2.alignment = FlowContainer.ALIGNMENT_CENTER
	row2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_theme_constant_override("h_separation", 10)
	row2.add_theme_constant_override("v_separation", 2)
	row2.add_child(_label(tf("ui.recap_damage", total_dmg), 10, Color("fca5a5")))
	row2.add_child(_label(tf("ui.recap_cards", int(stats.get("cards_played", 0))), 10, Color("a8dcff")))
	row2.add_child(_label(tf("ui.recap_shield", int(stats.get("shield_gained", 0))), 10, Color("9fd8ff")))
	vstack.add_child(row2)

	var card_impacts: Dictionary = stats.get("card_impact", {})
	if card_impacts.is_empty() and battle_telemetry.has("card_impact"):
		card_impacts = battle_telemetry.card_impact
	var tally: Dictionary = stats.get("cards_tally", {})
	var top_card_id := ""
	var top_val := 0
	var is_impact := false
	if not card_impacts.is_empty():
		for cid in card_impacts:
			if int(card_impacts[cid]) > top_val:
				top_val = int(card_impacts[cid])
				top_card_id = str(cid)
		if not top_card_id.is_empty():
			is_impact = true
	if top_card_id.is_empty():
		for cid in tally:
			if int(tally[cid]) > top_val:
				top_val = int(tally[cid])
				top_card_id = str(cid)
	if not top_card_id.is_empty():
		var c_info := content.card(top_card_id)
		var c_name: String = _card_name(c_info, top_card_id)
		var mvp_str := tf("ui.recap_mvp_impact_fmt", [c_name, top_val]) if is_impact else tf("ui.recap_mvp_count_fmt", [c_name, top_val])
		var mvp_label := _label(mvp_str, 10, Color("ffd700"), HORIZONTAL_ALIGNMENT_CENTER, true)
		mvp_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vstack.add_child(mvp_label)

	return panel

func _unique(values: Array) -> Array:
	var result := []
	for value in values:
		if not result.has(value): result.append(value)
	return result

func _card_color(card: Dictionary) -> Color:
	return {"Attack":Color("d95d37"),"Skill":Color("50b99b"),"Power":Color("a75bd6"),"Tactic":Color("4d9dd6"),"Curse":Color("6b3fa0")}.get(card.get("kind","Skill"),JADE)

# Small icon glyphs hinting at deck-building synergy (growth roadmap D1) — Flame/Gale
# Resonance, hero mastery perks, and enemy-count considerations all key off a card doing one
# of these things, and remembering which of 39 cards qualifies is exactly the "recognize
# synergy while building a deck" gap the growth report called out. Derived fresh from the
# card's own effects/special every call rather than stored as separate data, so it can never
# drift out of sync with what the card actually does — only status/special tags that map to a
# real existing system are included; plain damage/shield/heal aren't "synergy," they're just
# what most cards do.
func _card_synergy_tags(card: Dictionary) -> String:
	var tags: Array = []
	for effect in card.get("effects", []):
		var op: String = str(effect.get("operation", ""))
		if op == "status":
			var glyph: String = {"burn":"▲","poison":"☣","vulnerable":"▼","weak":"●","strength":"★","focus":"◉"}.get(str(effect.get("status", "")), "")
			if not glyph.is_empty() and not tags.has(glyph): tags.append(glyph)
		elif op == "draw" and not tags.has("»"):
			tags.append("»")
	var special: String = str(card.get("special", ""))
	var special_glyph: String = {"cleave":"⚔","critical":"✹","pierce":"†","stun":"ϟ","recycleDiscard":"♻","recoverExhaust":"⚚"}.get(special, "")
	if not special_glyph.is_empty() and not tags.has(special_glyph): tags.append(special_glyph)
	if card.get("boomerang", false) and not tags.has("↺"): tags.append("↺")
	if card.get("reverb", false) and not tags.has("≈"): tags.append("≈")
	if int(card.get("overload", 0)) > 0 and not tags.has("ϟ"): tags.append("ϟ")
	return " ".join(tags)

# Appends the synergy-tag glyphs to an existing "Kind · Element" line, with no trailing
# separator when a card has none — used by every card-face render site that shows that line.
func _kind_element_line(card: Dictionary) -> String:
	var base := "%s · %s" % [t("kind.%s" % card.get("kind", "Skill")), t("element.%s" % card.get("element", "spirit"))]
	var tags := _card_synergy_tags(card)
	return base if tags.is_empty() else "%s  %s" % [base, tags]

func _kind_element_compact_line(card: Dictionary) -> String:
	var kind_str: String = str(card.get("kind", "Skill"))
	var elem_str: String = str(card.get("element", "spirit"))
	if lang == "en":
		if kind_str == "Curse":
			return t("kind.Curse")
		return t("element.%s" % elem_str)
	return "%s·%s" % [t("kind.short.%s" % kind_str), t("element.short.%s" % elem_str)]

func _rune_color(id: String, fallback: Color) -> Color:
	var rune := content.rune(id); return fallback if rune.is_empty() else Color(rune.color)

func _card_description(card: Dictionary) -> String:
	# Curse cards (decay_blight, void_curse) carry no effects array at all — their rules text
	# is a hazard description (damage on draw, damage if left in hand, unplayable, ...) that
	# doesn't map to any generic "operation", so it gets its own desc.<card_id> string instead.
	if card.get("kind", "") == "Curse": return content.ui("desc.%s" % card.id, lang)
	var parts := []
	for effect in card.effects:
		match effect.operation:
			"damage": parts.append(content.ui("desc.damage", lang) % effect.amount)
			"shield": parts.append(content.ui("desc.shield", lang) % effect.amount)
			"heal": parts.append(content.ui("desc.heal", lang) % effect.amount)
			"draw": parts.append(content.ui("desc.draw", lang) % effect.amount)
			"energy": parts.append(content.ui("desc.energy", lang) % effect.amount)
			"status":
				# Any status name works here — the effect just needs a matching desc.<status> key.
				var key := "desc.%s" % str(effect.get("status", ""))
				parts.append(content.ui(key, lang) % int(effect.amount))
	var special := str(card.get("special", ""))
	if not special.is_empty(): parts.append(content.ui("desc.special.%s" % special, lang))
	if card.get("boomerang", false): parts.append(content.ui("desc.boomerang", lang))
	if card.get("reverb", false): parts.append(content.ui("desc.reverb", lang))
	var overload_amt := int(card.get("overload", 0))
	if overload_amt > 0: parts.append(content.ui("desc.overload", lang) % overload_amt)
	var sep := " · " if lang == "en" else "，"
	return sep.join(parts)

func _card_compact_description(card: Dictionary) -> String:
	if card.get("kind", "") == "Curse":
		return content.ui("desc.%s" % card.id, lang)
	var parts: Array[String] = []
	for effect in card.get("effects", []):
		var op: String = str(effect.get("operation", ""))
		match op:
			"damage": parts.append(content.ui("desc.short.damage", lang) % int(effect.amount))
			"shield": parts.append(content.ui("desc.short.shield", lang) % int(effect.amount))
			"heal": parts.append(content.ui("desc.short.heal", lang) % int(effect.amount))
			"draw": parts.append(content.ui("desc.short.draw", lang) % int(effect.amount))
			"energy": parts.append(content.ui("desc.short.energy", lang) % int(effect.amount))
			"status":
				var st: String = str(effect.get("status", ""))
				var skey := "desc.short.%s" % st
				if SpiritContent.UI_TEXT.has(skey):
					parts.append(content.ui(skey, lang) % int(effect.amount))
				else:
					parts.append(content.ui("desc.%s" % st, lang) % int(effect.amount))
	if parts.is_empty():
		return _card_description(card)
	return "\n".join(parts.slice(0, 2))
