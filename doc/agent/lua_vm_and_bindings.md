# Lua 5.4 VM, Bindings & Game Runner (`src/script/`, `types/`)

---

## 1. Sandboxed Lua 5.4 VM (`lua_vm.h`, `lua_vm.c`)

`SkiLuaVM` wraps a static Lua 5.4.8 `lua_State *L` with zero global engine singletons:

* **Registry Context:** `SkiLuaInit(SkiEngineContext ctx)` stores `&vm` in the Lua registry under a private light-userdata key. All C bindings call `SkiLuaGetVM(L)` or `SkiLuaGetContext(L)`.
* **Global `engine` Table:** Created at init with `engine.version` (`"0.1.0"`), `engine.headless` (`bool`), and `engine.log(...)`.
* **Security Sandbox:**
    * Opens safe standard libraries (`base`, `coroutine`, `table`, `string`, `utf8`, `math`, `package`) and strips `io`, `os`, `debug`, `dofile`, `loadfile`, and `load`.
    * Replaces `package.path` using `SkiPathsBuildLuaPackagePath()` (`<game_root>/?.lua;<game_root>/?/init.lua`) and installs a sandboxed searcher that rejects `..` traversal, absolute paths, and C DLL searchers (`package.cpath = ""`).
    * Caps script file size at `SKI_LUA_MAX_SCRIPT_BYTES = 4 MiB`.
* **Protected Execution & Error Capture:**
    * `SkiLuaPCall(vm, nargs, nresults)` installs `luaL_traceback` as its message handler.
    * On syntax or runtime error, copies the full traceback into `vm->last_error[1024]`, sets `vm->has_error = true`, and logs `LOG_ERROR`—never aborting the process.
* **Clean Reset (`SkiLuaReset`):** Closes the existing `lua_State`, clears `has_error`, and re-initializes a fresh sandboxed state with the same `SkiEngineContext`. Callers must re-run `SkiGameRunnerBindAll()` afterward.

---

## 2. Modular C-to-Lua Binding Layout

All submodules are registered onto `engine.<name>` via `SkiLuaRegisterModule(vm, name, luaL_Reg[])`:

| Source File | Init Function | Bound Lua Submodules | Key Responsibilities |
|---|---|---|---|
| `lua_scene.c` | `SkiLuaBindScene` + `SkiLuaSceneAttach` | `engine.scene` | Implements `SkiSceneHooks` (`on_enter`, `on_exit`, `on_fixed_update`, `on_update`, `on_draw_ui`); loads scene scripts or inline tables; passes optional `params` table to `on_enter(self, params, is_overlay)`. |
| `lua_core.c` | `SkiLuaBindCore` + `SkiLuaTimeTick` | `engine.input`, `engine.audio`, `engine.storage`, `engine.time` | Action bindings, sticks/world ray, 2D/3D SFX + loops + dual-deck streaming music, Lua-table <-> cJSON serialization, scaled/unscaled time clock (`set_scale` clamped `[0..4]`). |
| `lua_world.c` | `SkiLuaBindWorld` | `engine.assets`, `engine.entity`, `engine.terrain`, `engine.camera` | Asset loading & scopes, entity lifecycle/transforms/tints/animations/tags, terrain creation & queries, camera modes/follow/shake/projections. |
| `lua_gameplay.c` | `SkiLuaBindGameplay` | `engine.physics`, `engine.env`, `engine.particles`, `engine.ui` | Jolt body attach/detach/CCD/velocities/impulses/events/raycast/overlap, lighting/presets/outlines/toon ramp, VFX spawners & SFX bank, immediate-mode virtual UI widgets. |

### Shared Lua Argument Parsing Conventions
* **Generational Handles:** Read as `lua_Integer` (`0` / `nil` -> `SKI_INVALID_*`); pushed as `lua_Integer` if `SKI_HANDLE_VALID`, otherwise `nil`.
* **Vectors (`SkiVec3`):** Accept `{ x, y, z }` or `{ 1, 2, 3 }` (and uniform scalar for `scale` / `half_extents`).
* **Colors (`SkiColor`):** Accept named strings (`"white"`, `"black"`, `"red"`, `"green"`, `"blue"`, `"yellow"`, `"gold"`, `"orange"`, `"purple"`, `"magenta"`, `"skyblue"`, `"gray"`, `"lime"`, `"blank"`) or `{ r, g, b [, a] }` / `{ [1], [2], [3] [, [4]] }` (`0..255`). Environment RGB setters also accept normalized `0..1` floats.
* **Rectangles (`SkiRectInput`):** Accept `{ x, y, w, h }`, `{ x, y, width, height }`, or `{ [1], [2], [3], [4] }`.
* **Layer Masks (`SkiLayerMask`):** Accept `nil` / `"all"` (`SKI_LAYER_MASK_ALL`), a single layer name/int, or an array of layer names/ints (e.g., `{ "enemy", "prop" }`).
* **JSON Conversion (`lua_core.c`):** Recursively converts Lua tables to `cJSON` (detecting dense 1-based sequential integer keys as JSON arrays and string-keyed tables as JSON objects).

---

## 3. Game Runner, Hot-Reload & Error Overlay (`game_runner.h`, `game_runner.c`)

`SkiGameRunner` orchestrates booting, live hot-reloading, and error recovery:

* **`SkiGameRunnerBindAll(vm, scenes)`:** Binds all 4 binding modules (`Scene`, `Core`, `World`, `Gameplay`) and attaches Lua scene hooks via `SkiLuaSceneAttach(vm, scenes)`.
* **`SkiGameRunnerBoot(runner, vm)`:** Validates `paths->has_game`, binds all modules, snapshots the initial `.lua` file fingerprint, runs `SkiLuaDoFile(vm, paths->entry_script)`, and immediately invokes `SkiSceneProcessPending()` so boot-time `on_enter` errors surface right away.
* **`SkiGameRunnerReload(runner, vm, reason)`:**
    1. If VM is already errored, detaches Lua scene hooks first so shutdown won't execute broken `on_exit` code.
    2. Calls `ResetGameSubsystemsForReload(&vm->ctx)` which resets `scenes`, `entities` (`ClearAll` + `FlushDestroy`), `physics` (`ClearScene`), `terrain`, `particles`, `assets` (`UnloadAll`), `audio` (`StopMusic(0)` + `StopAllLoops` + `UnloadScope(SCENE)`), `camera`, `ui` (clears default font & focus), `env` (resets to `SKI_ENV_DAY`), and `input` (unlocks cursor & restores default actions).
    3. Detaches scene hooks, resets the Lua VM (`SkiLuaReset`), increments `reload_count`, and reboots via `SkiGameRunnerBoot()`.
* **File Watcher (`SkiGameRunnerUpdate`):**
    * Disabled completely in `--headless` mode and in `SKI_SHIPPING_BUILD`.
    * **`F6`** triggers an immediate reload; **`F7`** toggles automatic reload on save (default `ON` in windowed dev builds).
    * Every `poll_interval = 0.50s`, `ComputeLuaTreeFingerprint()` scans `<game_root>` recursively for `.lua` files (ignoring `/saves/`), hashes each path + `GetFileModTime()` with order-independent FNV-1a + `Mix64`, and schedules a reload after `debounce_delay = 0.15s` when the fingerprint changes.
* **Error Overlay (`SkiGameRunnerDrawErrorOverlay`):**
    * Drawn over the frozen 3D frame whenever `SkiLuaHasError(vm)` is true.
    * Word-wraps `SkiLuaGetLastError(vm)` (full stack traceback) inside a high-contrast crimson frame with `[F6]` / save-to-reload instructions. Saving a fixed `.lua` file automatically clears the overlay and resumes execution.

---

## 4. LSP Definitions & Editor Sandbox Sync (`types/ski_api.lua`, `.luarc.json`)

* `types/ski_api.lua` (`---@meta ski_api`) documents every `engine.*` function, `SkiGameConfig` (`conf.lua`), `SkiScene` hooks, and option/result table schema for LuaLS (`sumneko.lua`) and EmmyLua.
* `.luarc.json` targets **Lua 5.4**, disables `io`, `os`, and `debug` to mirror the runtime sandbox, points `workspace.library` to `["types"]`, and ignores build/dependency folders.