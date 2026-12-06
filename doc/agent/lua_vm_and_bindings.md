# Lua 5.4 VM & Engine Bindings

Covers `src/script/lua_vm.h/.c`, `lua_scene.h/.c`, `lua_core.h/.c`, `lua_world.h/.c`, `lua_gameplay.h/.c`, `game_runner.h/.c`, and `types/ski_api.lua`.

## 1. Sandbox & VM Context (`lua_vm.h/.c`)

* **Stripped Globals:** `io`, `os`, `debug`, `dofile`, `loadfile`, and `load` are removed on VM init.
* **Sandboxed `require()`:** Resolves `.lua` modules strictly inside `paths->game_root`, rejecting `..` path traversal and absolute paths.
* **Context Access:** `SkiLuaInit(SkiEngineContext ctx)` stores the engine context in the Lua registry; all C bindings retrieve it via `SkiLuaGetContext(L)`. `SkiEngineContext` includes `SkiTacticalOverlay *tactical` alongside all other subsystem pointers.
* **Error Capture:** Protected calls (`lua_pcall`) capture full stack tracebacks into `vm->last_error`, surfacing in the red in-window error overlay (`SkiGameRunnerDrawErrorOverlay`) or stderr in `--headless` mode.

## 2. Module Registration Map (14 `engine.*` Namespaces)

`SkiGameRunnerBindAll()` registers all 14 `engine.*` modules across four C files:

| Binding File | Registered `engine.*` Modules |
| :--- | :--- |
| `src/script/lua_scene.c` | `engine.scene` (plus `SkiLuaSceneAttach` lifecycle hooks) |
| `src/script/lua_core.c` | `engine.input`, `engine.audio`, `engine.storage`, `engine.time` |
| `src/script/lua_world.c` | `engine.assets`, `engine.entity`, `engine.terrain`, `engine.camera` |
| `src/script/lua_gameplay.c` | `engine.physics`, `engine.env`, `engine.particles`, `engine.ui`, `engine.tactical` |

## 3. Recent RTS & Visual Bindings Reference

### `lua_world.c` (`engine.entity` & `engine.camera`)
* **`engine.entity`:**
  * `spawn({ emissive = ..., wind_sway = ... })` â€” optional spawn-time glow and vertex wind sway.
  * `set_emissive(id, strength)` â€” unshadowed glow boost (`0.0..4.0`).
  * `set_hit_flash(id, amount [, color])` â€” post-lighting arcade flash (`0.0..1.0`, accepts RGB or named color).
  * `set_wind_sway(id, amount)` â€” vertex wind sway amplitude (`0.0..2.0`).
  * `set_outline_max_dist(max_dist)` â€” culls entity outlines beyond `max_dist` world units (`0` = unlimited).
  * `play_anim(id, anim_index [, loop [, fps [, start_frame]]])` â€” 5th optional argument invokes `SkiEntitiesPlayAnimationEx()` for desynchronized regiment animations.
* **`engine.camera`:**
  * `set_mode("rts")` â€” activates `SKI_CAM_RTS`.
  * `set_rts(params)` â€” configures all 27 fields of `SkiRtsCamParams` (altitude, pitch curve, pan/zoom/rotate speeds, bounds clamping, input toggles).
  * `get_rts()` â€” returns `{ altitude, pitch_deg, yaw_deg, pitch_offset_deg, min_altitude, max_altitude, zoom_t }`.
  * `jump_to(x, z [, snap])` â€” moves/snaps RTS focus to `(x, z)` clamped to map/terrain bounds.

### `lua_gameplay.c` (`engine.env`, `engine.ui` & `engine.tactical`)
* **`engine.env`:**
  * `clear_point_lights()` and `add_point_light(x, y, z, color, radius, intensity)` â€” drives up to 12 dynamic cel point lights per frame.
* **`engine.ui`:**
  * `panel(rect [, opts])` â€” accepts optional `tint` for skinned 9-slice panels (`SkiUIPanelSkinned`).
  * `set_skin(opts | nil)`, `clear_skin()`, `has_skin()` â€” configures 9-slice `SkiUISkin` (uses `ReadSliceValue()` accepting uniform integer, `{ l, t, r, b }`, or `{ left, top, right, bottom }`).
  * `unit_card(rect, opts) -> clicked, hovered` â€” renders `SkiUIUnitCard`.
  * `marquee(rect [, opts])` â€” renders `SkiUIMarquee`.
  * `is_hovered(rect) -> bool` â€” virtual-space hover hit-test.
  * `set_cursor(tex_id | nil [, opts])`, `clear_cursor()` â€” custom sprite cursor with hotspot/size/tint.
* **`engine.tactical`:**
  * `clear()`, `count()`, `set_height_offset(y)`, `get_height_offset()`.
  * `ring(x, z, r [, opts])`, `dot(x, z, r [, opts])`, `line(x1, z1, x2, z2 [, opts])`, `arrow(x1, z1, x2, z2 [, opts])`, `arc(x, z, r_in, r_out, yaw_deg, sweep_deg [, opts])`.
  * `polyline(points [, opts])` â€” reads `{ { x, z }, ... }` or `{ { x = ..., z = ... }, ... }` via `ReadXZPoint()`, emitting terrain-hugging segments plus an optional `arrow_end` arrowhead.

## 4. Binding Conventions

* **Handles:** Read via `ReadAssetId` / `ReadEntityId` / `ReadBodyId` / `ReadSoundId` (validate `1..UINT32_MAX`); return `nil` on invalid handles.
* **Colors:** `ReadColorValue` accepts named strings (`"white"`, `"gold"`, `"lime"`, `"blank"`, etc.) or `{ r, g, b [, a] }` in `0..255`. `ReadRgb01Value` auto-normalizes `0..255` values to `0..1`.
* **LSP Sync:** Every new function, parameter, or option table MUST be mirrored in `types/ski_api.lua` (EmmyLua / LuaLS annotations) and exercised in `RunHeadlessSelfTests()` in `src/main.c`.