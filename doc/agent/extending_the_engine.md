# Extending Ski Engine — Developer & Agent Checklists

Follow these checklists whenever adding new subsystems, Lua bindings, Jolt features, or shaders to keep C99, C++17, Lua 5.4, LSP types, tests, and documentation in sync.

---

## 1. Adding a New C99 Subsystem

1. **Create Header & Source** under the appropriate `src/<layer>/` folder (`core`, `render`, `world`, `audio`, `ui`, `script`, or `net`):
    * Guard headers with `#ifndef SKI_<NAME>_H` and `#ifdef __cplusplus extern "C" { #endif` if C++ (`physics_jolt.cpp`) might include them.
    * Accept `bool headless` in `Ski<Name>Init(...)` and guard every raylib GPU/audio call.
    * If pooling objects, use packed generational handles from `src/core/handles.h`.
2. **Register in `CMakeLists.txt`:** Add the `.c` file to `SKI_SOURCES`.
3. **Wire into `SkiEngineContext`** (`src/script/lua_vm.h`): Add a pointer field (e.g., `SkiNet *net;`).
4. **Wire Lifecycle in `src/main.c`:**
    * Initialize in `RunHeadlessSelfTests()`, `RunHeadlessGame()`, and windowed `main()`.
    * Tick in the proper phase of the frame loop (fixed vs variable vs render).
    * Shut down in strict reverse order at the end of all three entry points.
5. **Wire Hot-Reload Cleanup (`src/script/game_runner.c`):** Reset scene-scoped state inside `ResetGameSubsystemsForReload(SkiEngineContext *ctx)` so `F6` hot-reload never leaks state across runs.

---

## 2. Adding a Lua Function or `engine.<module>` Subtable

1. **Choose the Binding File:**
    * `src/script/lua_scene.c` — scene lifecycle (`engine.scene.*`)
    * `src/script/lua_core.c` — `engine.input.*`, `engine.audio.*`, `engine.storage.*`, `engine.time.*`
    * `src/script/lua_world.c` — `engine.assets.*`, `engine.entity.*`, `engine.terrain.*`, `engine.camera.*`
    * `src/script/lua_gameplay.c` — `engine.physics.*`, `engine.env.*`, `engine.particles.*`, `engine.ui.*`
    * Or create `src/script/lua_<new>.h/.c` and call `SkiLuaBind<New>(vm)` inside `SkiGameRunnerBindAll()` (`src/script/game_runner.c`).
2. **Follow Binding Conventions:**
    * Retrieve context via `SkiEngineContext *ctx = SkiLuaGetContext(L);` and guard null subsystem pointers with `return luaL_error(L, "engine.<mod> unavailable");`.
    * Validate inputs with `luaL_check*` / `luaL_opt*`; return `nil` (not `0`) for invalid generational handles.
    * Keep the Lua stack balanced: return the exact count of pushed values.
    * Register via `SkiLuaRegisterModule(vm, "<subtable>", kFuncs)` (supports appending to existing subtables).
3. **Update LSP Types (`types/ski_api.lua`):** Add matching `---@param`, `---@return`, and `---@class` annotations.
4. **Add Headless Regression Test (`src/main.c`):** Exercise the new Lua function(s) inside `RunHeadlessSelfTests()` using `SkiLuaDoString(&luaVM, ...)` with explicit `assert(...)` checks.
5. **Update HTML Docs:** Document the function signature, parameters, return values, and a Lua snippet in `doc/html/api/<module>.html` and add its entry to `doc/html/assets/search_index.js`.

---

## 3. Adding a Jolt Physics Feature

1. **Extend the Pure C99 ABI (`src/physics/physics.h`):**
    * Add any new `SkiBodyDesc` fields and initialize safe defaults inside `SkiBodyDefaultDesc()`.
    * Declare new functions inside the `extern "C"` block using only C99 types (`Vector3`, `SkiBodyId`, `bool`, etc.).
2. **Implement in C++17 (`src/physics/physics_jolt.cpp`):**
    * Never include `raymath.h` in `.cpp` (avoid C99 compound-literal issues); use the local `ToJoltVec`, `ToRayVec`, `AddVec3`, `SubVec3` helpers.
    * Respect Jolt's thread safety: lock `meta_mutex` when touching `jolt_meta_map` and `event_mutex` when touching `active_pairs` / `events`.
    * Mirror any per-body state on `BodySlot` if it needs to be queried or serialized without locking Jolt internals.
3. **Expose to Lua (`src/script/lua_gameplay.c`):** Parse new descriptor fields in `LuaPhysicsAttach()` and register any new methods in `kPhysicsFuncs[]`.
4. **Test Headlessly:** Step `SkiPhysicsStep()` in `RunHeadlessSelfTests()` and assert the physical outcome (position, contact event, raycast, or overlap).

---

## 4. Adding a Shader Uniform or Render Pass

1. **Edit GLSL (`shaders/*.vs`, `shaders/*.fs`):** Keep `#version 330` compatibility (OpenGL 3.3 Core).
2. **Cache Uniform Locations (`src/render/shaders.h`, `shaders.c`):**
    * Add the `int` location field to `SkiToonUniforms`, `SkiSkyUniforms`, or `SkiOutlineUniforms`.
    * Populate it inside `SkiShadersReload()` via `GetShaderLocation()`.
    * Verify `F5` shader hot-reload continues to rebind all materials cleanly.
3. **Push Uniforms (`src/render/env.h`, `env.c`):**
    * Store the CPU value in `SkiEnv`, add a setter `SkiEnvSet*()`, and upload inside `SkiEnvPushUniforms()` (checking `loc >= 0`).
    * Preserve reserved extra texture slots (`SKI_SHADOW_MAP_SLOT = 10`, `SKI_TOON_RAMP_SLOT = 11`).
4. **Expose to Lua (if game-facing):** Add setter to `engine.env.*` in `src/script/lua_gameplay.c` + `types/ski_api.lua`.

---

## 5. Verification Checklist Before Committing

Run all checks from the repo root:

```powershell
# 1. Debug build + full headless self-test suite (must print ALL PASSED, exit 0)
cmake --build --preset debug
.\cmake-build-debug\ski.exe --headless; if ($LASTEXITCODE -ne 0) { throw "Self-tests failed" }

# 2. Headless CI runs of both reference games (must exit 0)
.\cmake-build-debug\ski.exe --headless games\smoke_test; if ($LASTEXITCODE -ne 0) { throw "smoke_test failed" }
.\cmake-build-debug\ski.exe --headless games\ski_survivors; if ($LASTEXITCODE -ne 0) { throw "ski_survivors failed" }

# 3. Shipping build + portable packaging verification (when touching CMake, paths, or shipping guards)
cmake --build --preset shipping
.\scripts\package_game.ps1 -GameDir games/ski_survivors -Name SkiSurvivors
```

---

## 6. Common Pitfalls & Traps

| Pitfall | Root Cause | Correct Pattern |
|---|---|---|
| Crash on `UnloadModel` or missing shaders after scene reload | Model material still pointed at shared `shaders.toon` / `shaders.outline` | Restore `default_shader` on every material before `UnloadModel()` |
| Player / projectile tunnels through walls or crates | Kinematic `set_position()` teleports with zero momentum, or high-speed dynamic body lacks CCD | Use `motion = "dynamic"` + `set_velocity()` in `on_fixed_update()`, and enable `ccd = true` for fast bullets/dashes |
| Inverted Up/Down movement in Lua | `engine.input.move()` returns screen-space Y (`Up = -1`) | Subtract forward axis: `vx = rx * mx - fx * my`, `vz = rz * mx - fz * my` |
| Oversized or clipped 3D outlines | `outline.vs` multiplies `outlineWidth` by `clamp(dist, 2.0, 40.0)` | Use `0.002`–`0.004` at typical top-down distances (~18–24 units) |
| Floating/misaligned cylinder collider | `GenMeshCylinder` pivot is at the bottom (`y = 0`), while Jolt capsules are center-pivoted | Pass `offset = { 0, height * 0.5, 0 }` in `engine.physics.attach()` |
| Missing `collision_enter` events in Lua | Reading events in `on_fixed_update()` before `SkiPhysicsStep` runs, or after `SkiPhysicsClearEvents` | Read `engine.physics.get_events()` inside `on_update()` |
| Startup crash `-1073741511` (`0xC0000139`) in packaged build | Wrong `libwinpthread-1.dll` loaded from Windows `PATH` | Keep `CMakeLists.txt` copying CLion's `libwinpthread-1.dll` next to `ski.exe` |