# Ski Engine — Agent Guide

Ski Engine (`v0.1.0`) is a lightweight, self-contained 3D toon-rendered game engine with a **C99 core**, a strictly isolated **C++17 Jolt Physics adapter**, and a sandboxed **Lua 5.4** scripting runtime. Games live in self-contained folders (`conf.lua` + `main.lua` + `scenes/`) and can be hot-reloaded live, verified headlessly in CI, and packaged into portable double-clickable builds.

## Tech Stack

| Layer | Library / Standard | Role |
|---|---|---|
| Core Engine | **C99** (`src/**/*.c`) | Windowing, input, storage, audio, rendering, UI, entities, scenes, Lua VM |
| Physics Adapter | **C++17** (`src/physics/physics_jolt.cpp`) | Thin `extern "C"` wrapper over Jolt Physics (`v5.5.0`), exceptions & RTTI off |
| Graphics / Audio / OS | **raylib 5.5** | OpenGL 3.3, shaders, models, animations, input, audio streams/voices |
| Scripting | **Lua 5.4.8** (static `lua54`) | Sandboxed gameplay VM, scene lifecycle, `engine.*` API |
| Serialization | **cJSON 1.7.19** | Sandboxed JSON persistence (`saves/`) |
| Networking *(opt)* | **ENet 1.3.18** (`-DSKI_ENABLE_NET=ON`) | Optional multiplayer support (planned Step 29) |
| Build / Target | **CMake 3.20+**, **Ninja**, **MinGW-w64** | Windows portable builds (`debug`, `release`, `shipping`) |

---

## Non-Negotiable Engineering Rules

1. **C99 Core / Isolated C++17 Boundary:** All engine modules must remain strict C99. Only `src/physics/physics_jolt.cpp` is C++17, and its public header (`src/physics/physics.h`) must stay 100% C99-compatible (`extern "C"`). Never enable C++ exceptions or RTTI in Jolt.
2. **No Global Mutable Singletons:** Every subsystem instance is owned by `main()` (or `RunHeadless*`) and passed via `SkiEngineContext` stored in the Lua registry (`SkiLuaGetContext(L)`).
3. **Generational Handles Only:** Pooled resources (`SkiAssetId`, `SkiEntityId`, `SkiBodyId`, `SkiSoundId`, `SkiLoopId`) use packed 32-bit `[gen:16 | idx:16]` handles from `src/core/handles.h`. Never expose raw C pointers to Lua.
4. **Headless Parity Is Mandatory:** Every subsystem must accept `bool headless` and run cleanly without an OpenGL context or audio device. GPU/audio calls must be guarded behind `if (!headless)` / `if (device_ready)`.
5. **Strict Sandboxing:**
    * Lua strips `io`, `os`, `debug`, `dofile`, `loadfile`, and `load`.
    * `require()` and asset lookups reject `..` traversal and absolute paths (`SkiPathsResolveGame`).
    * `engine.storage.*` is strictly confined to `<game_root>/saves/`.
6. **Deferred Frame Mutations:**
    * Scene loads and overlay pushes/pops are queued and applied at the top of the frame via `SkiSceneProcessPending()`.
    * Entity removals are queued and finalized at frame end via `SkiEntitiesFlushDestroy()`.
    * Jolt physics contact events are cleared **after** `SkiSceneUpdate()` so Lua scripts can read `engine.physics.get_events()`.
7. **Reverse-Order Teardown & Shader Restoration:** Before calling `UnloadModel()`, restore `default_shader` on every material so raylib does not unload shared engine shaders. Detach Lua scene hooks (`SkiLuaSceneAttach(NULL, &scenes)`) before `SkiLuaShutdown()`, and detach entity destroy callbacks before `SkiPhysicsDestroy()`.
8. **MinGW Runtime Rule:** Never pass global `-static` on MinGW-w64 (CLion's `libpthread.a` pulls UCRT `__intrinsic_setjmpex`). Keep `-static-libgcc -static-libstdc++` and bundle the matching `libwinpthread-1.dll` alongside `ski.exe`.
9. **Definition of Done (Sync Rule):** Any change to the Lua API **must** update all four places together:
    * C binding (`src/script/lua_*.c`)
    * LSP definitions (`types/ski_api.lua`)
    * Headless self-test (`RunHeadlessSelfTests()` in `src/main.c`)
    * HTML API docs (`doc/html/api/*.html` and `doc/html/assets/search_index.js`)

---

## Code & Naming Conventions

* **C Symbols:** `Ski<Subsystem><Action>` in PascalCase for public functions and types (`SkiEntitiesSpawn`, `SkiPhysicsAttachBody`); `SKI_` uppercase for macros/enums (`SKI_MAX_ENTITIES`, `SKI_LAYER_ENEMY`); `snake_case` for struct fields and local variables.
* **Lua API:** All bindings live under the global `engine.<module>.<func>` in `snake_case`. Errors capture full stack tracebacks into `SkiLuaVM.last_error` for the in-window error overlay rather than crashing the process.
* **Coordinate & Input Conventions:**
    * Right-handed 3D (`+Y` up).
    * `engine.input.move()` uses screen-space Y (`Up = -1.0`, `Down = +1.0`) to stay consistent with menu navigation and GLFW sticks. Top-down movement projects as `vx = rx * mx - fx * my`, `vz = rz * mx - fz * my`.
    * `shaders/outline.vs` scales `outlineWidth` by `clamp(dist, 2.0, 40.0)`. Typical top-down values are `0.002`–`0.004`.

---

## Specialist Documentation Routing

Read only the specialist doc(s) relevant to your task before editing code:

| Area / Paths | Specialist Document |
|---|---|
| `src/main.c`, frame loop, boot modes, teardown, shipping guards | `doc/agent/architecture.md` |
| `CMakeLists.txt`, `CMakePresets.json`, `scripts/package_game.ps1` | `doc/agent/build_and_packaging.md` |
| `src/core/*` (handles, paths, config, input, storage, debug_ui) | `doc/agent/core_subsystems.md` |
| `src/render/*`, `shaders/*` (toon, outline, shadow, sky, terrain, camera, particles) | `doc/agent/rendering_and_vfx.md` |
| `src/world/*`, `src/physics/*` (entities, scenes, Jolt C++17, layers, CCD) | `doc/agent/world_and_physics.md` |
| `src/audio/*`, `src/ui/*` (3D SFX voices, dual-deck music, 720p virtual UI) | `doc/agent/audio_and_ui.md` |
| `src/script/*`, `types/ski_api.lua`, `.luarc.json` (Lua VM, bindings, hot-reload) | `doc/agent/lua_vm_and_bindings.md` |
| Adding a new subsystem, Lua binding, physics feature, shader, or test | `doc/agent/extending_the_engine.md` |

User-facing Lua documentation and tutorials live in `doc/html/index.html` (offline static HTML).

---

## Build, Verification & Packaging Commands

Run from the repository root in PowerShell (or select presets directly in CLion):

```powershell
# Configure & build presets
cmake --preset debug    && cmake --build --preset debug
cmake --preset release  && cmake --build --preset release
cmake --preset shipping && cmake --build --preset shipping

# 1. Engine headless self-test suite (Steps 7-26) — MUST exit 0
.\cmake-build-debug\ski.exe --headless; echo "Exit code: $LASTEXITCODE"

# 2. Headless CI verification of reference games — MUST exit 0
.\cmake-build-debug\ski.exe --headless games\smoke_test; echo "Exit code: $LASTEXITCODE"
.\cmake-build-debug\ski.exe --headless games\ski_survivors; echo "Exit code: $LASTEXITCODE"

# 3. Live windowed run (supports F6/F7 Lua hot-reload, F5 shader reload, F3/F4 debug)
.\cmake-build-debug\ski.exe games\ski_survivors

# 4. Package a portable distributable bundle + ZIP (verifies --headless automatically)
.\scripts\package_game.ps1 -GameDir games/ski_survivors -Name SkiSurvivors
```