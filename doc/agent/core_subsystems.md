# Core Subsystems (`src/core/`)

This document covers the six foundational C99 modules in `src/core/`.

---

## 1. Generational Handles (`handles.h`)

All pooled engine objects use 32-bit packed handles to prevent use-after-free and cross-type confusion:

```text
bits [31..16] = uint16_t generation (1..65535; wraps 65535 -> 1, never 0)
bits [15..0]  = uint16_t slot index (0..65535)
raw == 0u     = invalid handle (SKI_HANDLE_INVALID_RAW)
```

* **Helpers:** `SkiHandlePack(idx, gen)`, `SkiHandleIndex(raw)`, `SkiHandleGen(raw)`, `SkiHandleNextGen(gen)`, `SKI_HANDLE_VALID(h)`, `SKI_HANDLE_EQ(a, b)`.
* **Strongly-Typed Wrappers:** `SkiAssetId`, `SkiEntityId`, `SkiBodyId`, `SkiSoundId`, `SkiLoopId` with corresponding `SKI_INVALID_*` constants.
* **Lua Representation:** Exposed to Lua as plain integers (`lua_Integer` from `id.raw`); invalid handles return `nil` to Lua.

---

## 2. Path Resolution & Sandboxing (`paths.h`, `paths.c`)

`SkiPaths` (`SKI_PATH_MAX = 512`) normalizes all separators to `/` and strips trailing slashes (preserving drive roots like `C:/`).

### Game Discovery Priority (`SkiPathsInit`)
1. **Explicit CLI argument (`game_arg`):**
    * If it points to an existing `.lua` file: sets `game_root` to its parent directory and `entry_script` to its filename.
    * If it points to an existing directory: sets `game_root` to that directory (default `entry_script = "main.lua"`).
2. **Zero-argument shipping fallback** (double-click launch):
    * Checks `<engine_root>/main.lua` or `<engine_root>/conf.lua` -> uses `<engine_root>`.
    * Checks `<engine_root>/game/main.lua` or `<engine_root>/game/conf.lua` -> uses `<engine_root>/game`.
    * Otherwise leaves `has_game = false` (triggers `NoGame` showcase or `--headless` self-tests).

### Security & Resolution Rules
* `SkiPathsResolveGame`, `SkiPathsResolveEngine`, `SkiPathsResolveShader`, `SkiPathsResolveSave`, and `SkiPathsApplyEntryScript` all reject **absolute paths** (`/` or `X:`) and **`..` parent traversal segments**.
* **Shader lookup priority (`SkiPathsResolveShader`):**
    1. `<game_root>/shaders/<name>` (per-game override)
    2. `<engine_root>/shaders/<name>` (synced engine default)
    3. `./shaders/<name>` (CWD fallback for IDE runs)
* **Lua `package.path` (`SkiPathsBuildLuaPackagePath`):** Formats `<game_root>/?.lua;<game_root>/?/init.lua`.
* **Save directory:** Always `<game_root>/saves` (or `<engine_root>/saves` when no game is loaded).

---

## 3. Configuration (`config.h`, `config.c`)

`SkiConfig` holds pre-window display, simulation, UI, and runtime settings.

* **Precedence:** `SkiConfigSetDefaults` < `<game_root>/conf.lua` < explicit CLI flags.
* Boolean trackers (`cli_set_width`, `cli_set_height`, `cli_set_fps`, `cli_set_fullscreen`, `cli_set_headless`) guarantee CLI overrides are never overwritten by `conf.lua`.
* `SkiConfigLoadConfLua()` runs `conf.lua` in a short-lived sandboxed Lua 5.4 state before `InitWindow()` and reads the returned table into `SkiConfig`.
* `SkiConfigBuildWindowFlags()` translates `vsync`, `msaa_4x`, `resizable`, and `fullscreen` into raylib `SetConfigFlags()` bits.
* UI scaling defaults: `ui_reference_height = 720.0f`, `ui_max_aspect` safe-margin support.

---

## 4. Input System (`input.h`, `input.c`)

Unified keyboard + mouse + gamepad layer (`SKI_MAX_ACTIONS = 48`, `SKI_MAX_BINDINGS_PER_ACT = 6`).

### Default Actions (`SkiInputRegisterDefaultActions`)
| Action | Default Bindings |
|---|---|
| `confirm` | `pad_a`, `key_enter`, `key_space` |
| `cancel` | `pad_b`, `key_escape`, `key_backspace` |
| `pause` | `pad_start`, `key_escape`, `key_p` |
| `fire` | `pad_rt`, `pad_rb`, `mouse_left` |
| `alt_fire` | `pad_lt`, `pad_lb`, `mouse_right` |
| `dash` | `pad_a`, `key_space`, `key_left_shift` |
| `interact` | `pad_x`, `key_e` |
| `special` | `pad_y`, `key_q` |

### Binding Token Grammar (`SkiInputParseBindingName`)
Case-insensitive tokens:
* **Gamepad:** `pad_a`/`pad_cross`, `pad_b`/`pad_circle`, `pad_x`/`pad_square`, `pad_y`/`pad_triangle`, `pad_lb`/`pad_l1`, `pad_rb`/`pad_r1`, `pad_lt`/`pad_l2`, `pad_rt`/`pad_r2`, `pad_start`/`pad_menu`, `pad_select`/`pad_back`, `pad_l3`, `pad_r3`, `pad_dpad_up|down|left|right`.
* **Mouse:** `mouse_left`, `mouse_right`, `mouse_middle`.
* **Keyboard:** `key_<a-z>`, `key_<0-9>`, `key_space`, `key_enter`, `key_escape`, `key_tab`, `key_backspace`, `key_left_shift`, `key_right_shift`, `key_left_ctrl`, `key_up`, `key_down`, `key_left`, `key_right`, `key_f1`–`key_f4`.

### Behavioral Details
* **Stick Axis Convention (Critical):** `move_stick` and `aim_stick` follow GLFW/screen-space Y-down: **Up = `-1.0`**, **Down = `+1.0`**, **Left = `-1.0`**, **Right = `+1.0`**. Priority order for `move_stick` is Left Analog Stick > D-Pad > WASD/Arrows.
* **Radial Deadzone:** Default `0.18f`, smoothly rescaled from `[deadzone, 1.0]` to `[0.0, 1.0]`.
* **Trigger Calibration Guard:** GLFW reports `0.0` for untouched analog triggers (which normally range `-1..+1`). `lt_calibrated` / `rt_calibrated` keep triggers at `0.0` until a non-zero reading or digital trigger press occurs.
* **Active Device Auto-Detection:** Automatically switches `active_device` between `SKI_INPUT_DEVICE_KEYBOARD_MOUSE` and `SKI_INPUT_DEVICE_GAMEPAD` (requires >3px mouse delta or button/stick activity).
* **Menu Navigation Auto-Repeat:** `nav_up/down/left/right_triggered` fire immediately on direction change, then repeat after `0.32s` initial delay every `0.11s`.
* **World Picking Ray (`SkiInputUpdateWorldRay`):** Casts `GetScreenToWorldRay(mouse_pos, renderCam)` against `SkiTerrainRaycast` (max `500` units) and falls back to an analytical horizontal plane at `fallbackPlaneY`.

---

## 5. Sandboxed Storage (`storage.h`, `storage.c`)

* Sandboxed exclusively to `paths->save_root` via `SkiPathsResolveSave()`.
* Default file size cap: `max_file_bytes = 16 MiB`.
* `SkiStorageSaveText` / `SkiStorageSaveJSON` create intermediate directories inside `saves/` and write atomically via `.tmp` + rename.
* `SkiStorageLoadText` returns heap memory freed with `SkiStorageFreeText()`; `SkiStorageLoadJSON` returns a `cJSON *` tree freed with `cJSON_Delete()`.

---

## 6. Debug Telemetry & Wireframes (`debug_ui.h`, `debug_ui.c`)

* **`F3`** toggles telemetry HUD (smoothed frame time, FPS, entity/particle/asset/physics stats, controller stick/trigger gauges, shadow map thumbnail).
* **`F4`** toggles 3D Jolt collider wireframes (`SkiPhysicsGetDebugBodies` into a reusable heap buffer `body_buf` to avoid stack spikes) and the 3D mouse ray hit marker.
* In `--headless` mode, `SkiDebugInit(true)` allocates zero heap buffers and all update/draw calls are strict no-ops.