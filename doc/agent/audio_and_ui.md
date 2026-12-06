# Audio Mixer & Sprite-Skinned Immediate UI

Covers `src/audio/audio.h/.c` and `src/ui/ui.h/.c`.

## 1. Audio Manager (`src/audio/audio.h/.c`)

* **Headless Safety:** When `headless == true`, `InitAudioDevice()` is skipped (`device_ready = false`), volume setters still update state for self-tests, and all playback calls are clean no-ops.
* **Polyphonic SFX Cache:** Deduplicates loaded `.wav` / `.ogg` clips by relative path, tracks `SKI_AUDIO_SCOPE_SCENE` vs `SKI_AUDIO_SCOPE_PERSISTENT`, and allocates 8 alias voices per sound so overlapping combat impacts never cut each other off.
* **2D & 3D Spatial Playback:** Supports `volume`, `pitch`, `pitch_jitter`, and 3D distance attenuation (`min_dist`, `max_dist`) plus stereo panning computed against `SkiAudioSetListener(renderCam)`.
* **Looping Voices (`SkiLoopId`):** Generational handles for continuous 2D/3D loops (`play_loop`, `play_loop_3d`, `set_loop_volume`, `set_loop_position`, `stop_loop`, `stop_all_loops`).
* **Dual-Deck Streaming Music:** Streams `.ogg` / `.mp3` / `.wav` with optional crossfade (`play_music`, `stop_music`, `pause_music`, `set_music_volume`). Games without music simply never call `play_music()`, keeping both decks unloaded at zero overhead.

## 2. Virtual-720p Immediate UI (`src/ui/ui.h/.c`)

All layout coordinates are authored in virtual pixels (`ref_height = 720.0f` by default) and scaled uniformly via `ToScreenRect()` while preserving aspect ratio.

* **Frame Lifecycle:**
  1. `SkiUIBeginFrame(&ui, &input, dt)` updates virtual dimensions, `mouse_vpos`, `click_pressed`, `mouse_left_down` (held LMB for 4-state pressed visuals), and keyboard/gamepad focus navigation.
  2. Game scenes and overlays draw widgets inside `on_draw_ui()`.
  3. `SkiUIEndFrame(&ui)` commits `prev_focusable_count`.
  4. `SkiUIDrawCursor(&ui, &assets)` renders the custom sprite cursor on top of all UI.
* **Hit-Testing Helper:** `SkiUIIsRectHovered(&ui, rect)` normalizes negative width/height rectangles and tests `ui->mouse_vpos` against `rect` in virtual coordinates â€” used by RTS HUDs to block world clicks when hovering panels or unit cards.

### 9-Slice Sprite Skinning (`SkiUISkin` & `SkiUISlice`)
`SkiUI` supports an optional global sprite skin configured via `SkiUISetSkin()` and cleared via `SkiUIClearSkin()` (also cleared automatically on `F6` hot-reload in `game_runner.c`). Every widget falls back cleanly to vector shapes whenever `skin.enabled == false` or a specific texture handle is invalid.

| Widget | Skin Fields | Behavior & Fallback |
| :--- | :--- | :--- |
| Panel (`SkiUIPanelSkinned`) | `panel_tex`, `panel_slice`, `panel_tint` | Draws 9-slice `panel_tex` (tinted by optional `sprite_tint` or `panel_tint`); falls back to rounded vector `SkiUIPanel`. |
| 4-State Button (`SkiUIButton`) | `btn_normal_tex`, `btn_hover_tex`, `btn_pressed_tex`, `btn_disabled_tex`, `btn_slice` | Uses `mouse_left_down` for pressed state (shifts label `+1.5` virtual px); falls back to tinted normal/hover textures or vector button. |
| Progress Bar (`SkiUIProgressBar`) | `bar_bg_tex`, `bar_fill_tex`, `bar_slice`, `bar_pad_x`, `bar_pad_y` | Draws 9-slice `bar_bg_tex`, insets fill by `bar_pad_x/y`, clips `bar_fill_tex` UV width by `value_01`; falls back to rounded vector fill. |
| Upgrade Card (`SkiUICard`) | `card_tex`, `card_hover_tex`, `card_slice` | Draws 9-slice card frame with hover lift (`-6.0`); falls back to vector panel. |
| Marquee Box (`SkiUIMarquee`) | `marquee_tex`, `marquee_slice`, `marquee_tint`, `marquee_fill`, `marquee_border` | Normalizes negative drag rects; draws 9-slice `override_tex` or `marquee_tex`, or translucent fill + crisp border. |

### RTS Unit Card Widget (`SkiUIUnitCard`)
Designed for bottom-bar regiment cards (`SkiUIUnitCardDesc`):
* **Elevation & Hit-Test:** Lifts `-10.0` virtual px when `selected == true` and `-5.0` when `hovered == true`; hit-test rect includes the selected lift so hovering never flickers. Returns `bool clicked` and writes `*out_hovered`.
* **Visual Layers:**
  1. 9-slice frame (`card_selected_tex` -> `card_hover_tex` -> `card_tex`, or vector fallback). When `routing == true`, applies a pulsing red/salmon warning tint driven by `focus_pulse_time`.
  2. Portrait area (`portrait_id` or top accent strip fallback).
  3. Optional top-left faction/archetype banner (`banner_id`, `28%` of card width clamped `[16, 28]`).
  4. Optional top-right short badge (`label`, e.g. control group `"1"`).
  5. Centered headcount label (`count_text`, e.g. `"24/24"`).
  6. Compact bottom HP bar (`hp_01`, `hp_color`) and optional Morale bar (`morale_01 >= 0.0`, `morale_color`; negative hides it).

### Custom Sprite Cursor (`SkiUICursor`)
* `SkiUISetCursor(&ui, tex_id, hotspot_x, hotspot_y, width, height, tint)` activates the sprite cursor and calls `HideCursor()` (windowed only). Passing an invalid handle delegates to `SkiUIClearCursor()`.
* `SkiUIClearCursor(&ui)` disables the sprite cursor and calls `ShowCursor()` (also invoked on `F6` reload and engine shutdown in `main.c`).
* **Safety Invariant:** If `SkiUIDrawCursor()` sees an unloaded/invalid texture, it immediately calls `ShowCursor()` so the player is never trapped without a visible pointer.