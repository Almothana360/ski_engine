# Audio & Virtual UI Systems (`src/audio/`, `src/ui/`)

---

## 1. Audio System (`src/audio/audio.h`, `audio.c`)

`SkiAudio` manages cached multi-voice 2D/3D sound effects, looping ambient voices, and a dual-deck streaming music bus. When `headless == true` (or if `InitAudioDevice()` fails), `device_ready` stays `false` and all playback/volume/fade state still updates cleanly without touching audio hardware.

### Volume Bus Architecture
* **`master_volume`:** Applied globally via raylib `SetMasterVolume()`.
* **`sfx_volume`:** Scales all one-shot sounds and active looping voices.
* **`music_volume`:** Independent bus scaling both streaming music decks (`base_volume * fade_weight * music_volume`).

### Cached Sounds & Polyphonic Voices
* Pool size: `SKI_MAX_SOUNDS = 128` generational `SkiSoundId` slots, deduplicated by relative path (`SkiPathsResolveGame` -> `SkiPathsResolveEngine` -> CWD).
* Each loaded sound creates **8 voices** (`SKI_SOUND_VOICES = 8`: 1 primary `Sound source` + 7 `LoadSoundAlias` voices) cycled round-robin by `PickVoice()` so overlapping impacts/shots never cut each other off.
* **Scopes:** `SKI_AUDIO_SCOPE_SCENE` vs `SKI_AUDIO_SCOPE_PERSISTENT`. `SkiAudioUnloadScope(audio, SCENE)` unloads scene-scoped sounds and stops their loops without touching persistent sounds.
* **Safe Teardown Order (`ReleaseSoundSlot`):** Any active `SkiLoopSlot` referencing a sound index **must** be stopped and its alias unloaded *before* unloading the sound's `aliases[]` and `source` buffer.

### 3D Spatialization (`Compute3DSpatial`)
* Listener position and right-axis are synced every frame from the active render camera via `SkiAudioSetListener(&audio, renderCam)`.
* **Distance Attenuation:** Full gain (`1.0`) within `min_dist` (default `4.0`), culled (`0.0`) beyond `max_dist` (default `42.0`), with smooth quadratic rolloff `t * t` in between.
* **Stereo Panning:** Projects unit direction onto `listener_right`. Because raylib's `SetSoundPan()` uses **`0.0` = full right, `0.5` = center, `1.0` = full left**, pan is computed as `Clamp(0.5f - side * 0.42f, 0.08f, 0.92f)`.

### Looping Voices (`SkiLoopId`)
* Pool size: `SKI_MAX_LOOPS = 16`. Each loop allocates its own dedicated `LoadSoundAlias` voice.
* `SkiAudioUpdate()` refreshes 3D attenuation/pan each frame and restarts any active loop voice with `volume > 0.001f` when `!IsSoundPlaying(loop->voice)`.

### Dual-Deck Streaming Music (`SkiMusicDeck music[2]`)
* Supports `.ogg`, `.mp3`, `.wav`, etc. via raylib `LoadMusicStream()` / `UpdateMusicStream()`.
* **Crossfading (`SkiAudioPlayMusic(audio, rel_path, volume, loop, fade_sec)`):**
    * If the active deck is already playing `rel_path`, smoothly retargets `base_volume`, `loop`, and fades back to `1.0` without restarting playback.
    * If switching tracks with `fade_sec > 0.01f`, sets negative `fade_speed` on the current deck, opens the new track on the alternate deck (`1 - active_music_deck`) starting at `fade_weight = 0.0f` with positive `fade_speed = 1.0f / fade_sec`, and switches `active_music_deck`.
    * When a fading-out deck hits `fade_weight <= 0.0f`, `SkiAudioUpdate()` calls `UnloadMusicDeck()` automatically.
* **Pause & Stop:** `SkiAudioPauseMusic` freezes both `PauseMusicStream` and fade envelope progression; `SkiAudioStopMusic(audio, fade_sec)` either fades out both decks or unloads immediately when `fade_sec <= 0.01f`.
* `SkiAudioUnloadAll()` stops both music decks and all loops before unloading cached sounds.

---

## 2. Virtual 720p UI System (`src/ui/ui.h`, `ui.c`)

`SkiUI` is an immediate-mode 2D UI system designed for simultaneous mouse and gamepad/keyboard navigation across any aspect ratio.

### Virtual Coordinate Space
* Anchored to `ref_height` (configured via `conf.lua`'s `ui_reference_height`, default `720.0f`).
* Each frame in `SkiUIBeginFrame(ui, input, dt)`:
    * `scale = screen_h / ref_height` (in headless mode: `1280 x 720`, `scale = 1.0f`).
    * `virtual_h = ref_height`; `virtual_w = screen_w / scale` (expands horizontally on ultrawide displays without stretching widgets).
    * `mouse_vpos` converts raw screen coordinates into virtual pixels.
* **Anchoring (`SkiUIAnchorRect`):** Positions rectangles relative to any of the 9 `SkiUIAnchor` edges/corners (`TOP_LEFT` through `BOTTOM_RIGHT`) using virtual-pixel offsets.

### Unified Focus Navigation (Controller + Keyboard + Mouse)
* Interactive widgets (`SkiUIButton`, `SkiUICard`) register an incrementing focus index (`focusable_count++`) each frame they are drawn.
* At `SkiUIBeginFrame`:
    * Reads `SkiInputNavUp`/`Down`/`Left`/`Right` to cycle `focused_index` modulo `prev_focusable_count`.
    * Reads `SkiInputIsActionPressed(input, "confirm")` (`pad_a` / `key_enter` / `key_space`) for keyboard/gamepad activation and `MOUSE_BUTTON_LEFT` for pointer clicks.
    * Moving the mouse over a widget updates `focused_index` to that widget automatically.
* **Overlay Rule:** Always call `SkiUIResetFocus(ui)` (Lua: `engine.ui.reset_focus()`) in `on_enter` of Title, Pause, Level-Up, or Game Over scenes so focus starts cleanly on item `0`.

### Widgets & Theme (`SkiUITheme`)
* **Primitives:** `SkiUIDrawDimBackdrop`, `SkiUIPanel`, `SkiUINineSlice` (9-slice stretched texture borders), `SkiUIImage`, `SkiUILabel` (left/center/right alignment with optional drop shadow), `SkiUIProgressBar` (filled bar + centered overlay label).
* **Interactive:** `SkiUIButton` (returns `true` on click/confirm), `SkiUICard` (upgrade/choice card with accent header bar, title, subtitle, wrapped body text, optional icon, and pulsing focus border).
* **Fonts:** Passing `SKI_INVALID_ASSET` falls back to `ui->theme.default_font`, and if that is also invalid, raylib's built-in font.
* **Headless Safety:** In `--headless` mode, `SkiUI` skips all raylib draw calls while still computing `virtual_w`, `SkiUIAnchorRect`, and `focusable_count` so UI layout tests pass headlessly.