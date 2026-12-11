# UI audit — what the screens actually measure

`Godot/tools/ui_audit.gd` renders the same nine screens the visual snapshotter does, then measures
them instead of eyeballing them: hit-target sizes, text cut off by its own container, and text
contrast against the pixels really behind it. It asserts nothing. It prints numbers so the numbers
can be argued with.

```bash
godot --path Godot/ --script res://tools/ui_audit.gd     # needs a real renderer (contrast reads pixels)
```

Full per-screen detail lands in `Godot/tests/snapshots/ui_audit.json`.

**Why this exists alongside `ui_smoke.gd`.** Every trap in AGENTS.md is a bug that produced a wrong
screen with no error in the log, and `ui_smoke.gd` was written to catch those specific shapes. This
catches a different class: screens that render *exactly as coded* and are still wrong for a human
holding a phone. Nothing here would have failed a headless test — a 26-pixel-tall button and a
44-pixel-tall button are equally "present".

Thresholds are borrowed, not invented: 44x44 pt is Apple's HIG minimum for a hit target; 4.5:1 and
3.0:1 are WCAG 2.1 AA for normal and large text.

## Measured state (Milestone #033 — 16 screens × 2 locales = 32 audits)

Milestone #033 closed every remaining P0 and P1 gameplay, staging, audio, and mobile layout blocker ahead of TestFlight Build 52 while maintaining a spotless **0-defect** bilingual audit across all 32 screens (0 touch<44pt, 0 clipped/overflow, 0 low contrast, 0 truncated, 0 `≤ 9pt` nodes, and **−192** `10pt` nodes uplifted to `11pt`, bringing total `10pt` nodes down from 774 to **582** `< 700`): preserved paid overcapped stamina (`150/100`) across app reloads in `SpiritSave.load_profile()` (`STAMINA_OVERCAP_MAX := 150`) with out-of-range clamping (`0..150`), hardened `_claim_single_achievement()` against locked/unknown/duplicate/spoofed-Jade calls, updated `push.stamina.body` to `100/100` in both locales, and hid/disabled empty `CombatEffectsInspectBtn`; grounded enemies and hero on painted stone floors across all 5 untouched `780×1688` `battle_arena_0..4.jpg` illustrations via 1:1 `AtlasTexture` crop (`Rect2(0,344,780,1344)` onto `390×672`) + `BattleArenaBottomFeather` (`y=556..672`) + expanded `enemy_area` (`236px`) + aligned atmospheric floor shades (`y=175/268/474`), upgraded Camp `HeroSpotlightStageHolder` to a clipped rounded `Panel` (`0.66` scene alpha, softened `0.45` vignette) with `HeroQuickActiveBadge` & active-vs-inactive portrait contrast (zero misleading lock badges), and added `32×32` framed `SeasonPassRewardIcon_*` badges, `SeasonPassTrackNode_*` pips, and adaptive single/dual-track zero-overflow layouts; completed `TONAL_SFX` with `turn_start`/`coin`/`chest_open`, upgraded `_play_music()` and `_refresh_battle_music_dynamics()` to equal-power `sin`/`cos` crossfades with mid-crossfade re-entry safety and `-52 dB` click-free tension drum entry, staggered Mystery Pack `card_draw` after `chest_open`, and eliminated double-SFX across Map/Alchemy Pills/Treasury/Stamina/Shop/Craft/Temper/Foil/Upgrade Stone/Achievements/Season Pass/Cutscenes; compacted Map `ChapterPlaque` (`236×46` at `y=120..166`), raised Stage 5 boss waypoints (`>=266` / `>=274` Great Boss) and dynamically anchored `MapBackToCurrentBtn` (`y=174..218`) opposite Stage 5 for 0 overlaps across all 50 chapters, inset 5-card Battle hand fan margins (`span_min=14`, `span_max=240`, `56.5px` step, `cost_badge=(-3,-4)`), added `LeakDamageIcon` to non-lethal `PassTurnLeakBadge`, framed `ShopRestockHeaderBar`, promoted `ShopFeaturedCardsGrid` above the fold, and uplifted 192 high-visibility `10pt` labels to `11pt`.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 9pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| 15 loadout equipment | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 loadout runes | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (32 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 32 audits: **0** nodes at ≤ 9pt, **582** at 10pt, **552** at 11pt, **790** at 12pt+.

## Historical measured state (Milestone #032 — 16 screens × 2 locales = 32 audits)

Milestone #032 completed flagship polish across all four pillars while preserving a spotless **0-defect** bilingual audit across all 32 screens (0 touch<44pt, 0 clipped/overflow, 0 low contrast, 0 truncated, 0 `≤ 9pt` nodes, and −42 `10pt` nodes uplifted to `11pt`): prevented overcap Spirit Jade waste in `can_recharge_stamina_with_jade()` / `recharge_stamina_with_jade()` (`cur <= STAMINA_OVERCAP_MAX - gain_stamina`) with disabled `BTN_BORDER_SLATE` styling and differentiated error toasts across Treasury & Stamina modals, unified all 7 legacy `体力` keys to `灵力` while separating Combat Energy (`能量`) in `qi_pill.desc_zh`, centralized Season Pass level/XP math in `SpiritContent.season_pass_level_for_xp()`/`season_pass_xp_in_level()`, hardened Season Pass tier/bulk claims with level & fail-closed `PurchaseService.has_premium()` guards + 0-claimable no-op + slate disabled `SeasonPassClaimAllBtn`, guarded `_claim_compendium_milestone()` against live discovery percentage, and unified `CombatPillModal` / `CombatQuickPillConfirmModal` with live stock re-validation & accurate `pill_used` event payloads (`healed == 0` under `no_heal`); showcased all 5 hand-painted `battle_arena_0..4.jpg` illustrations at `0.78`/`0.72` alpha (`0.14` tint, `0.12` terrain wash) with `BattleTopHudScrim` & `BattleBottomHandScrim`, reframed Battle Hero/Fox Tail/Pouch/Familiar/SidePanel with zero overlap, added Xianxia `GameIcon("elixir")` on `QuickPouchIcon`, centered `PlayerAwakeningAura.pivot_offset`, and layered Camp `HeroSpotlightSceneBg` + `HeroSpotlightVignette`; removed duplicate `battle_victory` fanfare in `RewardsScreen` & Tribulation ceremony, locked `TONAL_SFX` to exact `pitch_scale == 1.0`, exempted `attack_heavy` from pentatonic octave scaling while removing jitter from `card_play`/`attack_slash` combo ladders, cleaned up `battle_tension_music` on battle-to-battle stream switches, added shutdown-safe `play_sfx_delayed()` and wired complete economy/combat SFX plus single-fire locked buttons (`sfx_error.wav` only); rebuilt `DeckElementScrollWrap` as a zero-shift `HBoxContainer` with fixed gutters, unified `BTN_ACTIVE_JADE` + `BTN_BORDER_SLATE` borders across Battle/Rewards/Camp/Codex, added WCAG AA `ChapterPlaqueBackdrop`, softened guest `HeaderLoginBtn`, switched `ChallengeDock_*` to `"◈ "`, added 2-line Codex milestone reward previews, and uplifted key body copy from `10pt` to `11pt`.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 9pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| 15 loadout equipment | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 loadout runes | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (32 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 32 audits: **0** nodes at ≤ 9pt, **774** at 10pt, **357** at 11pt, **787** at 12pt+.

## Historical measured state (Milestone #031 — 16 screens × 2 locales = 32 audits)

Milestone #031 delivered flagship launch polish across all four pillars while preserving a spotless **0-defect** bilingual audit across all 32 screens (0 touch<44pt, 0 clipped/overflow, 0 low contrast, 0 truncated, 0 `≤ 9pt` nodes): separated `phoenixMail` (`phoenix_mail_used`) and `phoenixFeather` (`phoenix_feather_used`) revive flags while preserving `phoenix_used` backwards compatibility; added `STAMINA_OVERCAP_MAX := 150` guard in `recharge_stamina_with_jade()` and disabled both `TreasuryRechargeStaminaBtn` and `StaminaRechargeBtn` at cap with localized `ui.stamina_recharge_at_cap`; routed `HandCard._on_touch_down()` and `_toggle_haptics()` through `_haptic()` (zero raw `Input.vibrate_handheld()` outside `_haptic()`); unified Boss Phase 2 music trigger parity via `_is_boss_enemy()` + `_sync_combat_audio_dynamics()` (including `boss_phase_transition`, `damage_dealt`, and `CombatUndoBtn` rollback); added reusable `_bind_scroll_safe_tap()` on Deck card tiles and Map `ChapterPlaque`; re-synthesized `battle_tension_drums.wav` via `Godot/tools/fix_audio_m31.py` (`-25.00 dBFS` RMS, `99.5%` spectral energy in 150–2400 Hz, `0.000000` loop jump, `6.6–8.7 dB` acoustic tuck below all 5 `battle_stage_0..4.wav` tracks with Low-HP at `base_db - 4.5`) and applied 15 ms zero-crossing half-cosine tail fades across all 24 SFX WAVs (16 repaired to `0.00000` end amplitude) plus complete semantic SFX coverage across Shop, Crafting, Treasury, and Loadout; generated 5 distinct horizon-grounded Xianxia portrait battle arenas (`battle_arena_0..4.jpg`) and localized calligraphic wordmarks (`spiritbound_logo_zh.png` with vermilion seal stamp + `spiritbound_logo_en.png` without legacy subtext) plus circular Title/Account medallions; refined Battle `FamiliarCompanion` (`x=[154..198]` with inset icon + high-contrast dark ink-jade `FamiliarChargePill`) cleanly separated from `PlayerSidePanel` (`x=[204..364]`), enlarged Deck tiles to `176×304` (`CardInfoBox` at `y=152`, smooth `GradientTexture2D` ink-wash scrim), unified Shop painted badges + muted antique-gold/deep-jade borders + `BTN_PRIMARY_LACQUER` CTAs + Camp bust-cropped `AtlasTexture` hero thumbnails with `HeroQuickRimHalo`; shifted `kind.*`/`element.*` to Title Case with unclipped `<= 41.5px` 10pt battle fan labels, added `DeckElementScrollWrap` left/right ink-fade chevron hints, and grouped secondary Title auth actions inside a calm dark ink-glass `TitleAccountTray`.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 9pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| 15 loadout equipment | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 loadout runes | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (32 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 32 audits: **0** nodes at ≤ 9pt, **816** at 10pt, **309** at 11pt, **787** at 12pt+.

## Historical measured state (Milestone #030 — 16 screens × 2 locales = 32 audits)

Milestone #030 resolved every verified P0/P1 runtime, audio, typography, and visual-staging craft blocker across all four pillars with zero regressions across all 32 bilingual audits and **0 `<= 9pt` nodes** across the entire game: added `SpiritGame._is_in_active_combat()` to prevent ended battles (`won`/`lost`) from re-launching battle BGM via Settings toggles/volume or leaking pentatonic combo pitch shifts into `card_upgrade`/`card_draw`/out-of-combat `card_play`, and wired complete `g.combat = null` & `current_screen_name` teardown across `_leave_battle()`, all 4 `in_sandbox` early exits in `_advance_to_reward()`, `_finish_reward()`, `show_battle()`, `show_reward()`, `show_reward_details()`, and `show_account_setup()`; replaced `RealmAura`'s circular `draw_arc()` with true perspective `_draw_ellipse_ring()` so the ground formation stays strictly inside `120×48` above the Draw/Energy HUD; replaced the tempo-clashing 120 BPM `battle_tension_drums.wav` with an 8.0s non-rhythmic atmospheric Xianxia temple sub-drone + storm wind + subtle shimmer bed (`seed=30001`), repaired loop-boundary clicks across all 12 looping WAVs via `Godot/tools/fix_audio_loops_m30.py` (max discontinuity `< 0.0015`, hardware `LOOP_FORWARD` preserved), upgraded `IntroCutscene` to 44.1 kHz stereo `map_biome_0.wav` and removed legacy `spirit-path-mobile.wav`, added single-fire Settings SFX preview chimes (zero double-SFX), and wired tactile SFX onto Intro Skip, `AuthModal`, Battle pile/status/keyword chips, Camp Leaderboard/Meridian/Fusion, Map branch cards, and Rewards chest open; split mixed-case humanist body font (`LXGWWenKai-Medium.ttf`) from `Cinzel-SemiBold.ttf` display headers (`load_body_font()` / `load_display_font()` / `_display_label()` / `InkTransition` dual fonts), eliminated all `<= 9pt` labels across Battle, Tab Bars, Locked Buttons, and Camp stat bars (lifting key body copy in Shop, Treasury, Codex, and Camp to 11pt while keeping Settings above-the-fold green), and compacted `DeckToolsDrawer` into a single-row 9-column horizontal `DeckElementScroll`; upgraded `BATTLE_BACKGROUNDS` to horizon-grounded Xianxia scenes (`lantern-marsh-v1.jpg`, `battle_stage_1..3.png`) at `0.48`/`0.44` alpha, re-layered `EnemyPedestalAura` (`z=0`) beneath crisp `EnemyContactShadow` (`z=1`, `0.82` core, raised `feet_y`), added `FamiliarChargeLabel` (`%`), replaced Camp's boxed pedestal with an organic elliptical `TextureRect` ink-wash dais beneath the contact shadow, unified Title/Account Setup with Mistwood `_add_screen_atmosphere()` + jade crest halo, and harmonized primary/active buttons to `BTN_ACTIVE_JADE` (`#164b46`) and `BTN_PRIMARY_LACQUER` (`#85420d`) with WCAG AA ivory ink.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 9pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| 15 loadout equipment | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 loadout runes | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (32 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 32 audits: **0** nodes at ≤ 9pt, **813** at 10pt, **309** at 11pt, **793** at 12pt+.

## Historical measured state (Milestone #029 — 16 screens × 2 locales = 32 audits)

Milestone #029 elevated audio mixing, tactile UI feedback, grounded battle staging, atmospheric depth across all secondary screens, and mobile layout craft with zero regressions across all 32 bilingual audits: decoupled Music mute from SFX in `play_sfx()`, removed the dead `_play_biome_soundscape()` helper, wired global tactile `button` click SFX via `_bind_touch_guard()` (with `click_sfx=""` on `_tab_bar()` to prevent double-SFX) plus Map dock and Battle interactive HUD buttons; added dual-player A/B music crossfading (`_music_fade_out_player`, `MUSIC_CROSSFADE_SEC = 0.65`, `_music_fade_gen` stranded-loop guard) and `IntroCutscene` bus/volume/mute parity with Settings replay resume; eliminated Boss Phase 2 pitch detuning (`pitch_scale = 1.0`, `+1.0 dB` lift + `-2.5 dB` tension drums), regenerated `battle_tension_drums.wav` with cyclic seam cross-blending and enabled hardware `AudioStreamWAV.LOOP_FORWARD` (`1`, configured via Godot `ResourceImporterWAV` `edit/loop_mode=2`) across all 12 looping BGM/drum WAVs, added `Godot/default_bus_layout.tres` (`Master` with `AudioEffectLimiter`, `Music`, `SFX`), reduced capstone `card_draw` boost to `-0.5 dB`, and removed 7 dead/duplicate legacy WAVs (~26.8 MB saved); rebuilt `_build_player_stage()`, `_setup_battle_background()`, and `_enemy_view()` with a strictly non-negative `z_index` hierarchy (`PlayerContactShadow` + `PlayerGroundAura` for all 4 heroes, `PlayerSpiritOrb` 38px cleanly above `FamiliarCompanion`, `DangerWarningBadge` clearing `FamiliarCompanion`, horizon-grounded `BattleStageBackground` + `BattleArenaStageFloor` replacing the overhead `BattleMapBackground`, and enemy `EnemyContactShadow`/`EnemyPedestalAura` below `MonsterSprite` and all 8 Enemy HUD overlays at `z=4`); unified all 18 full-page secondary screens with `_add_screen_atmosphere()` (replacing Shop's stacked backdrop), grounded Camp's `HeroSpotlightPanel` with `HeroSpotlightBackdropHalo`/`HeroSpotlightContactShadow`/`HeroSpotlightPedestalRing`, switched Dawn/Noon celestial icons to `star.png` with warm gold styling on Noon, and rendered a 36×44 framed `CodexFavCardArt` card thumbnail; harmonized `_tab_bar()` and `DeckToolsDrawer` to an imperial jade (`#164b46`) + antique gold (`#dab56e`) + ivory (`#fff5dc`, 8.94:1 contrast) Xianxia palette, enlarged Deck card tiles to 176×284 (`CardInfoBox` at `y=136`, +28px clear art showcase), raised `SettingsScroll` to `620px` and prioritized Audio + Language + Account + Legal above the fold at `scroll_vertical == 0`, brightened empty Battle pile chips (`0.80` alpha) and Map locked nav contrast (`#9fb5b9`), and clamped `phoenixMail` revive HP to `max_health`.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| 15 loadout equipment | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 loadout runes | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (32 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 32 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 15 of 16 screens have zero 9pt nodes), **811** at 10pt, **297** at 11pt, **782** at 12pt+.

## Historical measured state (Milestone #028 — 16 screens × 2 locales = 32 audits)

Milestone #028 overhauled the Xianxia music/SFX engine and closed every remaining code-solvable M027 playtest bug and unaudited-surface HIG/WCAG/localization defect: synthesized seamless 120 BPM `battle_tension_drums.wav` plus 7 tactile Xianxia SFX WAVs (`button`, `tab_switch`, `error`, `card_upgrade`, `equip`, `turn_start`, `ultimate`) via `Godot/tools/generate_audio_m28.py`; replaced the detuned Boss/Low-HP overlap in `SpiritGame` with smooth 0.55s Map ↔ Battle ↔ Biome crossfades, `-8.0 dB` BGM headroom, true `-80.0 dB` silence at 0 volume/mute, decoupled Boss Phase 2 (`1.03×` pitch + drums) and Low-HP (`-2.5 dB` duck + drums, never detuned) dynamics, unified `_update_danger_vignette()` Low-HP triggering, and single-SFX Hero & Familiar Ultimates; fixed Fused Card visibility in Deck Builder, Auto-Build inclusion, Curse exclusion, and `content.custom_cards` lifecycle synchronization (`_sync_custom_cards_from_profile()` across `_ready()`, cloud conflicts, and `SpiritAuth` account replacement/deletion); fixed `hex_kan` Water Hexagram case-insensitive matching and EN description; localized Boss Intro Banner mutation badges via `MUTATION_AFFIXES`; centralized all 18 combat player-healing sites through `_heal_player()` with `no_heal` enforcement; enforced Turn-1 `energy_cap` while preserving the 5-card `draw_penalty` opening-hand contract; brought `preview_card_damage_breakdown()` to full parity across `player_shield`, classical `sunder`/`fortify`, Five Elements Cycle, `resonance_bonus`, and special-damage cards (`samadhi_burst`, `shield_slam`, `thousand_blades`, `dual_vaporize`, `dual_magma_molten`); gated Alchemy Pills off in zero-stakes and Lethal Puzzle modes; fixed `relics_all` target (41), `mut_resurrection` `affixes` check, `SpiritSave.defaults()` schema alignment, seeded `affix_echo` RNG, `"Epic"` foil shimmer parity, and Familiar Stage 1 EN copy; localized Battle `_big_card_face()` keyword pills (`kw_label.*`, `≥44pt` HIG hit targets, `10pt` CJK font) and corrected `kw.focus`/`kw.echo`/`kw.poison` tooltips; expanded `ui_audit.gd` to 16 screens × 2 locales (32 audits) by adding `15_loadout_equipment` and `16_loadout_runes` (with WCAG AA `#9eb5bc` unowned contrast and `10pt+` uplift); and uplifted `CombatPillModal` (wrapped `10pt`) and remaining non-fan secondary-modal `9pt` labels to `10pt`.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| 15 loadout equipment | 0 | 0 | 0 | 0 | 0 | 0 |
| 16 loadout runes | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (32 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 32 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 15 of 16 screens have zero 9pt nodes), **811** at 10pt, **298** at 11pt, **783** at 12pt+.

## Historical measured state (Milestone #027 — 14 screens × 2 locales = 28 audits)

Milestone #027 resolved all verified code-solvable P0, P1, and P2 bugs from the Milestone #026 Playtest Report: normalized fused-card `"exhaust"` inheritance and legacy custom-card registration (`register_custom_card`) with safe `bool(card.get("exhaust", false))` lookups in `combat.gd`; fixed Auto-Battle pre-battle event progression (`_auto_handle_stage_event`) to enter `g.begin_battle(index)` without double Stamina drain or stage skipping; unified `career_stats.hall_of_fame` into a single schema in `_record_battle_result()` with `boss_rush_floor` tracking, dual-renderer parity across Camp Career & Codex (plus `favorite_hero` string/dict compatibility and zero `"Chapter 0"` / `"第0章"` labels); wired `bestiary_kills` tracking (`MONSTER_ROSTER`-validated, zero-stakes/arena-excluded) with +5% Bestiary mastery damage and Familiar Stage 1 (+10% Gold) & Stage 2 (+1 Turn-1 draw) perks; unified `SpiritCombat.preview_card_damage_breakdown()` and delegated `preview_card_damage()`, `is_lethal()`, and `BattleScreen._predict_damage()` to it with exact execution-order parity; hardened Card Mastery settlement in `_settle_battle_card_mastery()` (excluding zero-stakes and Undo, preventing double-counting, and covering Demon Pagoda & Realm Tribulation), cleared `current_playing_affix` / `current_card_id` in `_emit_card_played()`, and added scrollable `CardDetailModal` + 44pt HIG `TemperAffixBtn` / `TemperAffixConfirmModal` affix tempering; fixed Camp email/Supabase provider labeling, added scrollable `ReforgeModal` with brightened contrast and 10pt uplift, excluded `"Starter"` cards from Deck Synergy stance & archetype evaluators while retaining full-deck element pills, localized heavy-hit crit popups & countdowns via `UI_TEXT`, fixed Title-Case `"Rare"` shockwave VFX, and uplifted remaining 9pt Quest/Bestiary labels to 10pt.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **661** at 10pt, **297** at 11pt, **692** at 12pt+.

## Historical measured state (Milestone #026 — 14 screens × 2 locales = 28 audits)

Milestone #026 resolved all code-solvable P0, P1, and P2 gameplay, economy, combat-engine, navigation, persistence, and bilingual mobile UX bugs surfaced in the Milestone #025 Playtest Report: deferred Shop `upgrade_stone` currency deduction & quest credit via `before_apply` in `show_deck_upgrade()` and blocked maxed-deck purchases with `ui.shop_upgrade_stone_all_maxed` while preserving discounted button pricing; unified win-streak & career-stats recording inside `SpiritGame._record_battle_result()` with session-idempotent `battle_result_recorded_session` gating, Campaign-only elite/boss/Hall-of-Fame classification, deduplicated `elites_slain`/`bosses_slain`, and zero-stakes isolation (`_is_zero_stakes_battle()`) for Sandbox Practice, Training Dummy, and Lethal Puzzles; fixed `"gale"`/`"wind"` and `"water"`/`"frost"` archetype parity across `combat.gd` and `ShopDeckScreen` (`_evaluate_deck_archetype`, `_calc_preset_archetype` migrated to `UI_TEXT`), invalidated `undo_state` on `use_alchemy_pill()`, `claim_epiphany()`, `cast_ultimate()`, and `activate_familiar_ultimate()`, tracked `stats.shield_gained` across familiar ultimate / shield pills / epiphany shield, and scaled `elixir_focus` Turn-1 draw by `2 * c_eng`; preserved `title`, `challenges`, and `season_pass` across `_change_language()`; unified special-mode `_battle_return_destination()` across `DefeatReturnBtn`, `_leave_battle()`, and Sandbox Practice wins while preserving `current_map_chapter` in Draft Arena; localized Draft Arena deck summaries (`_localized_deck_summary()`), added explicit Astral Roots cost subtitle & 44pt HIG `AstralDustConfirmModal` for 40-Dust fallback, added 44×44 `SpiritualRootsInfoBtn` & `SpiritualRootsInfoModal`, rendered localized Alchemy Cauldron herb ingredient costs, tracked Compendium card discovery on Shop Exchange crafting & Hero Switch, persisted `spiritCompass` +15 Gold fork bonus with `earn_gold` quest progress, and uplifted remaining 9pt labels in Shop Exchange and Camp Card Fusion to 10pt.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **660** at 10pt, **298** at 11pt, **693** at 12pt+.

## Historical measured state (Milestone #025 — 14 screens × 2 locales = 28 audits)

Milestone #025 closed every remaining code-solvable P0, P1, and P2 bug from the Milestone #024 Playtest Report: added shared `BattleScreen.prepare_battle_session()` and `_clear_all_mode_flags()` across `begin_battle()`, all 13 special-mode launchers, and `_leave_battle()` (eliminating stale `in_*` mode flag and `active_modifier` leaks on entry/retreat); added `battle_session` / `screen_generation` / single-claim / in-flight guards to `_advance_to_reward()`, `_animate_finishing_blow()` (including `reduce_motion` slow-mo bypass), `RewardsScreen` (`_auto_handle_chest`, `_open_chest`, `show_reward_details`, `_auto_handle_card_reward`, `_finish_reward`, `_auto_handle_stage_event`), `_show_branch_picker()`, and `_buy_season_pass()` / `_restore_season_pass()`; strictly isolated Auto-Battle & special-mode reward routing across all 9 non-campaign modes (`RewardReturnChallengesBtn` with 0 Stamina spent and `profile.position` preserved); rebalanced `phantom_arena_encounter()` and `world_event_encounter()` to chapter-scaled parity via `_chapter_factor()`; removed sentinel chapter prefixes (`99-`..`999-`) from special-mode `BattleStageLabel` headers with live encounter resolution for Phantom Arena, Ghost Arena, Draft Arena, and Sandbox sub-modes; added `card_inscriptions` & `card_affixes` readout plus a 44pt HIG `FoilConfirmModal` confirmation dialog in `CardDetailModal`; and migrated all remaining inline `zh-Hans`/`en` ternaries to `UI_TEXT`.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **653** at 10pt, **297** at 11pt, **690** at 12pt+.

## Historical measured state (Milestone #023 — 14 screens × 2 locales = 28 audits)

Milestone #023 resolved all 7 verified code-solvable P0/P1 combat engine, Battle HUD, localization, and CI `--balance-quick` issues surfaced in the Milestone #022 Playtest Report (plus an `ironThorns` <-> enemy `thorns` mutual-retaliation ping-pong loop behind the Stage 70 `--balance-quick` wall and a GDScript closure-capture bug on `PassTurnBtn` confirmation text): enforced `_living_count()` spawn caps and immediate `_roll_intent()` on Chapter 30 Shadow Avatar clones and Chapter 50 Cosmic Ember summons alongside empty/malformed intent guards in `_execute_intent()`; fixed multi-enemy Mirror Shield overwrite across living adds in Chapters 9/19/29/39/49/50; wired `state.player.weak` (`0.75×`, floor 1) consistently across `_resolve_effects()`, `preview_card_damage()`, `is_lethal()`, and BattleScreen `_predict_damage()`; added terminal-phase guards on `use_alchemy_pill()` and `activate_familiar_ultimate()`; centralized `effective_card_cost()` across `play()`, `ai_best_play()`, `_has_playable_card()`, `PassTurnBtn` confirm, HandCard & `_big_card_face()` cost badges, and drag energy-drain preview; unified `effective_enemy_intent_breakdown()` / `effective_enemy_intent_damage()` across `total_incoming_damage()`, `IntentBanner`, `LethalTag`, `ThreatWarningRing`, `DangerWarningBadge`, and `PassTurnLeakBadge` (correctly handling stunned enemies, `weak`, `vulnerable`, and Phase 3 double-attack); anchored enemy column widths to living enemy count; upgraded `_show_enemy_intent_popup()` with localized `g._enemy_name()`, non-format `ui.intent_title_*` keys, monochrome Xianxia glyphs (zero `🛡`/`⚡` emojis, zero literal `%d`), and full stunned/modifier/double-hit breakdowns in both `zh-Hans` and `en`; and guarded mutual retaliation loops with `is_retaliation` so `--balance`, `--balance-quick`, and `--balance-gold` all reach Stage 214 (Chapter 43) with 0 losses across Chapters 1–20.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **653** at 10pt, **296** at 11pt, **691** at 12pt+.

## Historical measured state (Milestone #021 — 14 screens × 2 locales = 28 audits)

Milestone #021 resolved every remaining code-solvable P1/P2 runtime, cloud-sync, PostgREST auth, data-integrity, and UX polish issue surfaced through Milestone #020: replaced phantom 4-hour Idle Harvest rune IDs with canonical `SpiritContent.RUNES` entries plus Compendium discovery tracking (and `_migrate()` healing for legacy `r_fire_1..r_void_1` saves) and Hero Switch signature relic discovery; eliminated auth/cloud-sync split-brain by rolling back the Supabase session on any failed sign-in, aligned sign-in `needs_upload`/conflict upload failure handling so linked users are never trapped in `AuthModal`, hardened `SpiritAuth.delete_account()` with in-flight re-entrancy guards, post-`await` validity checks, `updated_at == 0` post-deletion resets, and a busy non-dismissible state on `DeleteAccountModal` (`ui.account_deleting`); extended HTTP 401 JWT refresh-and-retry to `post_client_event()`, `fetch_leaderboard()`, `submit_score()`, and `fetch_leaderboard_for_users()`, hardened `load_session()`/`fetch_player_save()` IO & type guards, fixed Phantom Guard Imprint hero-class persistence, and bounded/coalesced/wired `pending_sync_queue` with `client_events`-compliant `kind = "event"`; preserved `updated_at == 0` across fresh-install naming and all Settings changes; fixed `SpiritRate._has_earned_prompt()` boss-kill stat paths while keeping `APP_STORE_ID == 0` fail-closed; and anchored Battle HUD's `CombatEffectsHintBadge` immediately adjacent to the populated `PlayerSidePanel` columns (clamped within `<= 154px` inside the `176×122` HIG hit target).

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **653** at 10pt, **296** at 11pt, **691** at 12pt+.

## Historical measured state (Milestone #017 — 14 screens × 2 locales = 28 audits)

Milestone #017 closed every remaining code-solvable P0, P1, and P2 gameplay, deck-invariant, combat-wiring, sprite-resolution, progression, and localization defect across both `zh-Hans` and `en`: enforced the 25-card deck & ownership invariants across Card Fusion (60 Gold + 20 Spirit Dust cost gating, recursive `fused_*` skip + eligible-count check, canonical primary element, vacating `idx2` prior to collection backfill, and active-preset sync), Seven-Day Journey (`_grant_event_card()` direct grant without double-counting or Camp navigation), and Shop Card Exchange recycling (owned un-decked backfill with zero phantom `"strike"` copies); normalized special-mode enemy `art_key` resolution and bilingual labels across Daily Trial, Weekly Challenge, Lethal Puzzles, Endless Abyss, Ghost Arena, and Demon Pagoda; rebuilt all 3 Lethal Tactical Puzzles with engine-supported `starting_shield`/`starting_poison`, post-intent lethal guard, mathematically verified Turn-1 solutions & failing decoys, and visible objective descriptions in Challenges and Battle; fixed `_is_defense_card()` (gating `ten_thousand_swords`), canonical camelCase `AWAKENED_CARDS` (`spiritSurge`, `samadhiFire`, `shieldSlam`), Demon Pagoda Floor 2 (`shield_per_turn`) & Floor 3 (`poison_on_hit` + player poison tick & cleanse), `goldenAbacus` (-25% card upgrade gold costs with live discounted UI), and `hex_dui` (+20% Gold & Spirit Dust battle spoils across all modes); added earning sources for `astral_sparks` (Boss/Great Boss, Abyss & Pagoda every 5th floor) and `spiritual_root_points` (Realm Breakthrough +2, Samsara +3); rendered equipped `hero_skins` tint across Battle (fox rig + non-fox heroes), Camp, and Map (preserving `a = 0.0` in chapter transitions); exposed the 44pt 3-way `OneHandedBtn_*` toggle in Settings, wrapped `MeridianModal` branch tabs cleanly for 390×844 portrait screens, localized Deck Inspector categories & branch tags (`branch.flow_name`/`branch.surge_name`, uplifted 9pt labels to 10pt), migrated remaining inline ternaries to `UI_TEXT`, and replaced all remaining raw color emojis in `RELIC_RESONANCES` and `DESTINY_BOONS` with monochrome Xianxia glyphs.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **653** at 10pt, **297** at 11pt, **692** at 12pt+.

## Historical measured state (Milestone #016 — 14 screens × 2 locales = 28 audits)

Milestone #016 resolved all remaining P0 crashes, progression softlocks, unwired combat progression systems, economy/deck-invariant exploits, out-of-combat HP/consumable mismatches, and remaining emoji/localization rough edges across both `zh-Hans` and `en`: fixed Training Dummy launch crash + defensive `SpiritCombat.create()` encounter reads + clean `player_health == _computed_max_hp()` + zero-stakes elixir preservation; completed `SpiritSave.defaults()` and guarded fresh-profile Lethal Puzzle completion; wired Demon Pagoda victory progression (`pagoda_highest_floor`, Gold/Dust/Quest/Mastery/Season XP rewards), safe `active_modifier` teardown in both `_advance_to_reward()` and `_leave_battle()`, dedicated `_current_stage_label()` labels for all sandbox-flagged modes, and Tribulation boss `"art_key": "m_s004"`; forwarded all 5 previously unwired progression systems (`spiritual_roots`, `card_inscriptions`, `card_affixes`, `active_hexagram`, `awakened_cards`) into `SpiritCombat`; gated `DeckPurgeAltarBtn` at 50 Gold and preserved the 25-card deck & ≥25 collection invariant in `show_deck_purge()` with Starter transmutation / distinct high-score backfill and paid-only Spirit Dust; unified Vitality Gourd (`vitality_gourd_hp`), Cultivation Realm (`+10 Max HP`, `+5 Starting Shield`), and `elixir_vitality` (`+15 Max HP`, `+12 Starting Shield` in next real battle) while preserving the `profile.health == 60` battle-end contract; upgraded `_show_card_inscribe_modal()` with a horizontally scrollable 44pt card picker and 56pt wrapped rune cards; migrated remaining inline ternaries to `UI_TEXT`, stripped all remaining raw color emojis from `UI_TEXT`, `RELICS` (including `mysticScroll`), and Run Recap badges, and populated `cards_tally` in `visual_snapshots.gd` so Codex displays the localized Signature Card.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **645** at 10pt, **296** at 11pt, **683** at 12pt+.

## Historical measured state (Milestone #015 — 14 screens × 2 locales = 28 audits)

Milestone #015 resolved all remaining code-solvable P0/P1/P2 gameplay integrity, hero identity, and mobile HUD/modal polish gaps across both `zh-Hans` and `en`: canonical `SpiritContent.CAPSTONE_CARD_IDS` (8 camelCase Rare Hero Capstones verified in `core.json`), Story Event fixes (`_grant_event_card()` preserving the 25-card invariant in `blood_pact`/`gain_capstone`, `purge_for_gold` handling, relic discovery bookkeeping, localized bilingual event/rest toasts, `upgrade_two` cancel-refund & 2-card upgrade flow, valid `GameIcon` kinds on all 24 `RANDOM_STORY_EVENTS`, and 44pt HIG buttons); unified `SpiritCombat.compute_player_max_hp()` + side-effect-free `SpiritGame._computed_max_hp()` replacing all 7 hardcoded `mini(60, ...)` heal clamps; end-to-end 4-hero identity (`hero_class` forwarded into `CombatEngine`, distinct bilingual ultimates for all 4 `HERO_CLASSES` routing lethal damage through `_damage_enemy()`, active hero name & safe `(14, 107)` `162×21` `PlayerHealthBar` bounds, canonical Leaderboard/Deck Inspector/Ghost Arena portrait resolution); localized MVP card names on Victory & Battle Recap cards via `_card_name()` and `UI_TEXT`; refined Battle HUD 7-widget action row (`EnergyOrb` `54×54`, `UltimateQiMeter` `48×46` with `QiBoltIcon` + `UltimateQiTag` + `UltimateQiLabel`, `DiscardPileChip` `56×46`, `ExhaustPileChip` `50×46`, `PassTurnBtn` `44×44`, and stacked `CombatUndoBtn` `44×44` fitting cleanly within `<= 366px`); and final modal/mid-run icon, typography, Deck Compass (`ui.elem_pill_spirit`), and emoji-free localization unity (`LiveDeckOraclePanel` ≥10pt + vector icons, `ShieldGainPopup`, `UpgradeDiffBtn_<id>` `eye` icon, `BattleChronicleModal` vector icons, `SamsaraModal`, and combat/inscribe `UI_TEXT` strings).

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **645** at 10pt, **298** at 11pt, **685** at 12pt+.

## Historical measured state (Milestone #014 — 14 screens × 2 locales = 28 audits)

Milestone #014 resolved all remaining code-solvable iOS lifecycle/auth/bridge issues, Battle/Deck mobile UX gaps, and mid-run emoji/localization inconsistencies: unconditional `LogService.end_session_cleanly()` on `NOTIFICATION_APPLICATION_PAUSED` / `NOTIFICATION_WM_CLOSE_REQUEST` paired with `LogService.mark_session_start()` on `NOTIFICATION_APPLICATION_RESUMED`; Google OAuth in-flight guard & freed-node safety (`SpiritAuth._google_signin_in_flight`) plus localized `ASAuthorizationError.canceled` handling across `scripts/ios_native_bridge.swift` and `auth_service.gd`; iOS double-haptic elimination and dead bridge removal (`TapticBridge`, `GameCenterBridge`, `ICloudSyncBridge`, `LiveActivityBridge`, `import GameKit`); Battle HUD tap-to-explain `InfoPopup` on uncharged `UltimateQiMeter`, fixed ZH ultimate name lookup (`name_zh`) and post-`show_battle()` cinematic ordering in `_cast_hero_ultimate()`, widened `DiscardPileChip` (`50×46`) and enlarged `EnergyOrb` (`50×50`); 5 new `GameIcon` silhouettes (`flame`, `snowflake`, `drop`, `eye`, `mist`) and complete bilingual `UI_TEXT` / vector-icon unity across Map (`ForkOptBtn_*`, `BranchPicker`, `AffixBadge_*`), Battle (`BattleWinStreakBadge`, `BattleWeatherBadge`, enemy intent popup, `BossCrownHalo`, `_status_detail_text`, `LethalBadge` / `ExecuteSealStamp`, pile inspector breakdown, floating combat text, `BossPhaseBanner`, `BossIntroBanner`, `TurnBanner`), Leaderboard (`RankBadge_*` crowns, `LeaderboardSampleNotice`), and Deck (`DeckCoachAdviceRow`, centered `DeckInscribeBtn` icon+label, contrast-safe disabled `+`/`−` buttons).

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **641** at 10pt, **297** at 11pt, **684** at 12pt+.

## Historical measured state (Milestone #013 — 14 screens × 2 locales = 28 audits)

Milestone #013 hardened the iOS native Sign in with Apple / OAuth bridge (canonical `scripts/ios_native_bridge.swift` with idempotent marker injection in `release_ios.sh` and `deploy_ios.sh`, deferred `didFinishLaunchingNotification` bootstrap, `AppleAuthBridge` controller retention + in-flight guard, per-selector `class_replaceMethod` URL swizzling, lifecycle-aware `DispatchSourceTimer` `TriggerWatcher`, single `auth_apple_trigger.json` IPC trigger path with zero `spiritbound-internal` references, and iPhoneOS SDK `swiftc -typecheck -warnings-as-errors` coverage) and completed Xianxia icon unity across Map (`LockBadge` + vector `LockIcon` on `QuestButton`, `CampButton`, locked dock tabs, and locked stage pins), Battle (`UltimateQiMeter` vector `QiBoltIcon` + emoji-free `"神通"`/`"Ult"` `UltimateQiLabel`, lethal `PassTurnLeakBadge` vector `LethalSkullIcon`, and 10pt `DangerWarningBadge` vector `DangerWarnIcon`), Deck (`InspectBtn_<id>` vector `search` icon), Camp Achievements (`ClaimAllAchievementsBtn`, `ClaimAchBtn_<id>`, and locked jade previews using `hud_jade.png`), Sanctuary Garden (`HarvestHerbsBtn` vector `leaf` icon), Leaderboard (`GhostDuelBtn_<i>` `draw_set_transform` `crossed_swords` + `DeckInspectBtn_<i>` `search`), Friends (`FriendsHeaderIcon`), Chronicles (`ChroniclesCopyBtn` `copy` icon), and Rewards (`_spawn_victory_coin_fountain` `hud_gold.png` `TextureRect` particles).

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **641** at 10pt, **296** at 11pt, **683** at 12pt+.

## Historical measured state (Milestone #012 — 14 screens × 2 locales = 28 audits)

Milestone #012 completed final pre-submission polish: cycle-free `SpiritContent.load_game_font()` and `SpiritContent.ui_text()` helpers, bilingual wrapped `InkTransition` with Cinzel+LXGW fallback and auto-shrinking long EN headings (`<= 342px`), `IntroCutscene` `UI_TEXT`-driven subtitles with Dynamic Island safe-area clearance (`>= max(safe_top + 8, 64)`) and emoji-free skip button, zero-leak `test_runner.gd` exit hygiene (0 CanvasItem/ObjectDB/audio leaks), native macOS `Darwin` support and strict CI Mesa baseline discipline in `run_tests.sh`, full 4-table Apple Guideline 5.1.1(v) server cleanup (`player_saves`, `leaderboards`, `entitlements`, `client_events`) in `supabase/functions/delete-account/index.ts`, painted currency icons and explicit Mastery/Season XP readouts in `SweepResultModal`, unified ZH `ui.deck_type_tactic` (`"战术"`) and normalized `"中 / EN"` language toggle, brightened locked `MapAutoPushBtn` icon with `GameIcon("lock")`, `PillCountBadgeBg` pill backing and `hud_stamina.png`/`LockIcon` `CombatQuickPouchBtn`, `"✦4x"` speed label, and vector `GameIcon("lock")` replacing raw `"🔒"` emojis across Battle, Camp, Codex, Challenges, and Season Pass.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (unchanged — only the 22 compact 5-card Battle fan card labels; 13 of 14 screens have zero 9pt nodes), **647** at 10pt, **297** at 11pt, **716** at 12pt+.

## Historical measured state (Milestone #011 — 14 screens × 2 locales = 28 audits)

Milestone #011 replaced the broken empty `""` deck element filter chip with all 8 `core.json` elements (`spirit`, `fire`, `water`, `gale`, `stone`, `poison`, `thunder`, `void` + `all` in a 3×3 `DeckElementChips` grid at 44pt HIG height), separated `Tactic` and `Curse` counts in `_build_deck_analytics_box()`, differentiated ZH `ui.deck_dominant_element` (`"主修灵属"`) from `ui.run_recap_archetype` (`"主修流派"`), added `void` stance and element pill support to `DeckSynergyCompass`, translated all 50 ZH elite guardian lore element IDs and localized device auth default names, gated OAuth cancel/failure callbacks on `ok == true` and hardened offline `sync_cloud_save()` to fail closed, decluttered Title Screen (`TitleDeviceAuthBtn` consolidated into `AuthModal`), unified Account Setup with painted `TitleScreenLogo` (`240×62`), improved EN covered-card `/` separator and balanced 2-line title wrapping, replaced raw OS emojis on Map (`MapAutoPushBtn`), Camp (`HeroSpotlightRealmIcon`, `CelestialTimeIcon`), Settings (`EcoModeBtn`), and Deck Lens with painted/localized UI, and uplifted every remaining non-card-fan audited 9pt label across Map, Battle HUD, Camp, Treasury, Settings, Samsara, and Auth modals to `10pt+` (13 of 14 screens now have zero 9pt nodes).

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **22** nodes at 9pt (down from 54 in Milestone #010 — all 32 remaining non-card-fan 9pt labels elevated; 13 of 14 screens now have zero 9pt nodes, leaving only the 22 compact 5-card Battle fan card labels), **643** at 10pt (up from 613), **292** at 11pt (up from 288), **727** at 12pt+.

## Historical measured state (Milestone #010 — 14 screens × 2 locales = 28 audits)

Milestone #010 added compact 3-char EN / 1-char ZH covered-card subtitles (`ATK·STN` / `攻·岩`) across all 167+ cards and full element/kind localization keys in `UI_TEXT`, brightened `BattleStageLabel` (`#b6f7dc`) with single-space truncation-safe auto-shrink at 10pt+, enlarged the Title Screen `TitleScreenLogo` to `300×78` with leak-free tween teardown and a dark `TitleSubtitleScrim` pill (`11pt`), fixed Expanded Deck Tools Dominant Element rendering and painted `DeckArchetypeIcon` (replacing raw `"⬡"` glyphs), unified element pill terminology (`Water`, `Gale`, `Thunder`, `Stone`, `Poison`) with `HFlowContainer` wrapping, added Camp `CelestialTimeIcon` and active-highlighted `"▾ "` Challenges section-jump buttons, and uplifted 149 additional 9pt micro-typography nodes to 10pt+ (bringing 10 of 14 screens to zero 9pt labels).

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **54** nodes at 9pt (down from 203 in Milestone #009 — 149 elevated; 10 of 14 screens now have zero 9pt nodes), **613** at 10pt (up from 464), **288** at 11pt (up from 278), **731** at 12pt+.

## Historical measured state (Milestone #009 — 14 screens × 2 locales = 28 audits)

Milestone #009 eliminated runtime and test teardown leaks (0 GUT orphans, 0 CanvasItem/AudioStreamPlaybackWAV/ObjectDB exit leaks), redesigned the Battle 5-card hand fan for uniform 58.5px card spacing and left-aligned compact covered-card text, elevated enemy & player HP bars to 20–21px / 11pt with crisp dark drop shadows, replaced raw OS color emojis across Rewards, Challenges, Camp, Shop, Deck, and Title with painted Xianxia assets, left-aligned the Daily Trial trend chart inside its dark scrim, added +8px clearance to `ChapterPlaque`, removed the redundant `TitleGuestBtn`, tightened EN copy & Guideline 2.1 OAuth fallback text, and uplifted 180 micro-typography body descriptions across the top 5 hotspots (`13_season_pass`, `06_camp_screen`, `04_shop_screen`, `09_challenges_screen`, `02_battle_screen`) and Deck energy curve from 9pt to 10–11pt.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size distribution across all 28 audits: **0** nodes at ≤ 8pt, **203** nodes at 9pt (down from 383 in Milestone #008 — 180 elevated), **464** at 10pt (up from 288), **278** at 11pt, **739** at 12pt+.

## Historical measured state (Milestone #008 — 14 screens × 2 locales = 28 audits)

Milestone #008 raised all 88 previously audited 7pt and 8pt micro-typography nodes (10 at 7pt + 78 at 8pt across Battle, Shop, Deck, Camp, Map/Treasury, and Settings) to **≥ 9pt**, tightened container padding where needed (`AstralRootsSection`, `BeginnerRecBadge`, alchemy stock titles) to preserve zero overflow, strengthened `ChapterPlaque` contrast above the top Boss node (+12px breathing room), replaced raw OS emojis with painted Xianxia icons, and replaced all 7 broken banners + 17 framed legacy card assets.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated | `≤ 8pt` nodes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** | **0** |

Font-size floor across all 28 audits: **0** nodes at 7pt, **0** nodes at 8pt (minimum visible font size is now **9pt**, 383 nodes at 9pt, 288 at 10pt, 277 at 11pt, 455 at 12pt+).

## Historical measured state (Milestone #007 — 14 screens × 2 locales = 28 audits)

`Godot/tools/ui_audit.gd` was expanded from 9 to 14 screens (adding Title Screen, Account Setup, Settings Modal, Season Pass, and Expanded Deck Tools Drawer) and hardened to detect non-clipping parent overflow (`parent_overflow` on enclosing `Button` / `PanelContainer` ancestors) as well as single-line label truncation against enclosing containers.

| Screen | `zh-Hans` touch<44 | `en` touch<44 | cut off / overflow | low contrast | truncated |
| --- | ---: | ---: | ---: | ---: | ---: |
| 01 map | 0 | 0 | 0 | 0 | 0 |
| 02 battle | 0 | 0 | 0 | 0 | 0 |
| 03 rewards | 0 | 0 | 0 | 0 | 0 |
| 04 shop | 0 | 0 | 0 | 0 | 0 |
| 05 deck | 0 | 0 | 0 | 0 | 0 |
| 06 camp | 0 | 0 | 0 | 0 | 0 |
| 07 treasury | 0 | 0 | 0 | 0 | 0 |
| 08 codex | 0 | 0 | 0 | 0 | 0 |
| 09 challenges | 0 | 0 | 0 | 0 | 0 |
| 10 title | 0 | 0 | 0 | 0 | 0 |
| 11 account setup | 0 | 0 | 0 | 0 | 0 |
| 12 settings modal | 0 | 0 | 0 | 0 | 0 |
| 13 season pass | 0 | 0 | 0 | 0 | 0 |
| 14 deck expanded | 0 | 0 | 0 | 0 | 0 |
| **total (28 audits)** | **0** | **0** | **0** | **0** | **0** |

## Historical measured state (2026-09-20, before and after initial pass)

| Screen | hit targets <44pt | text cut off | low contrast |
| --- | ---: | ---: | ---: |
| 01 map | 6 | 0 | 5 → **5** |
| 02 battle | 4 | **1 → 0** | 6 → **4** |
| 03 rewards | 6 | 0 | 1 |
| 04 shop | 18 | 0 | 0 → **1** |
| 05 deck | 28 | 0 | 6 → **1** |
| 06 camp | 11 | 0 | 1 → **0** |
| 07 treasury | 12 | 0 | 0 |
| 08 codex | 7 | 0 | 0 |
| 09 challenges | 24 | 0 | 0 |
| **total** | **116 (107 enabled)** | **1 → 0** | **19 → 10** |

## Fixed, with the number that justified each

1. **`_button` hardcoded near-white text on every fill.** Invisible-on-light the moment a caller
   passes a light accent, which several already did. The *active* filter chips on the deck screen
   (ember fill) measured **1.90:1**, the active element chip (jade) **1.62:1**, and the
   confirm-deck button ("确认牌组 25/25") **1.76:1** — all live, tappable controls with unreadable
   labels. Now `_ink_for(fill)` picks dark-or-light per fill, and `ui_smoke.gd` asserts it clears
   4.5:1 across every palette colour a button actually uses (worst case now 4.74:1).
   The dark candidate is *near-black*, not a mid-dark slate: on the epic-purple `#a663bc`
   (luminance 0.20) both `#16232a` and white fall short, at 3.9:1 and 3.8:1.
2. **The player's HP readout measured 2.19:1.** `_stat_bar` draws white text across the *whole*
   bar, so it has to stay readable against the light fill on the left and the dark track on the
   right simultaneously. A single ink chosen by luminance cannot do that — that is why this one
   needs an outline rather than the contrast-aware ink above. Now **4.11:1 avg** (and it dropped
   out of the worst ten entirely).
3. **Map pin captions sat on terrain, not on a panel.** "未解锁" measured **2.07–2.98:1** against
   the ground behind it. The existing 1px drop shadow only darkens below the glyph; switched to an
   outline, which darkens all of it.
4. **The leftmost card's cost badge was half clipped.** A five-card fan spans the full 366px hand
   area edge to edge, so the leftmost tile got `x = -10` and the clip rounded the badge's left half
   away. The tile is now clamped to keep the badge on screen; for four or fewer cards the fan is
   narrower and nothing changes. Asserted in `ui_smoke.gd`.
5. **The camp account hint was the least readable text on its own screen** (`#5e7278` at 8pt,
   measured 2.04:1) *and* spilled 9px below its panel. Raised to `MUTED` at 9pt.

## Two metric bugs I hit doing this, both worth knowing

Both produced confident wrong readings, which is the failure mode that matters here.

**Averaging the whole label rect into one "background" hides the fix.** The first version scored a
label against the mean of every non-glyph pixel in its rect. But for a small label the rect is
mostly its own fill, so the standard fix for text on a variable background — an outline — barely
moved the number: growing the HP readout's outline from 2px to 10px shifted that average only
**2.18 → 2.73**. An eye compares a glyph against what is *immediately* around it. Now each glyph
pixel is compared against the mean of nearby non-glyph pixels, and both the average local ratio and
the worst single glyph pixel are reported — the latter is what catches "readable except where it
crosses the one bright rock".

**Emoji are not text.** 4 of the 13 remaining "violations" were colour-emoji glyphs (🧪 🔒 ✥), which
are drawn by the system emoji font in their own colours — so matching them against `font_color`
keys on a colour that was never used and scores the result as if it were text. They are now
excluded. **A gate that cries wolf is a gate that gets switched off.** (Watch the range ordering:
CJK is *also* above `0x2E80`, so the emoji ranges must be tested first — getting that backwards is
how "🔒" got reported at 2.35:1.)

## What is still wrong, ranked

**Hit targets are the biggest remaining gap and were deliberately not changed this pass.** 107
enabled targets under 44pt, concentrated in two places: the deck screen's search/filter chip rows
(24 of them: the kind chips are 70x28, the element chips 50x26) and the challenges screen (22).
These are *not* all defects — a row of five mutually-exclusive filter chips physically cannot be
44pt tall each and still fit a 390pt-wide portrait screen with the search field above it. The
honest fixes are structural, not per-button: give the chip rows a taller container, or move
filtering behind a single "筛选" sheet that opens a full-height panel. That is a design decision
about how much of the screen filtering deserves, so it is left to a human rather than guessed at.

**10 contrast findings remain**, all small (worst `avg` 3.18:1, worst single pixel 1.79:1): the map
captions that already got an outline, and the small quantity numerals on accent discs ("1" on a
cost badge, 4.15–4.35:1 avg). Neither is invisible; both are below AA and would improve with less
transparent badge fills.

**Font sizes.** 168 of 781 visible text nodes are under 11pt (5 at 7pt, 32 at 8pt, 69 at 9pt, 62 at
10pt). The 7pt ones are the kind/element line on small hand cards — the card is only 116pt wide and
that line shares it with the cost badge. This is the same structural problem as the hit targets and
deserves the same kind of answer (fewer, larger labels), not a blanket font bump that would break
the layouts that were tuned around the current sizes.

## Why this is not a CI gate

`ui_audit.gd` found these problems, which is what it is for — but it should not gate them. It needs
a real renderer; its contrast numbers move with the GPU driver; and a threshold on average local
contrast would go red on a font-weight change nobody can see. So the *decisions* are gated instead,
in `ui_smoke.gd`'s `== ui readability ==` section, which asserts the five things above in headless
form — including that no currency amount is drawn with a substitute glyph instead of its designed
icon. Re-run `ui_audit.gd` by hand when you want the current numbers.
