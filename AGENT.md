# Ski Engine â€” AI Agent Engineering Guide

Ski Engine is a custom **C99 / C++17 / GLSL 330** 3D cel-shaded game engine built on **Raylib 5.5**, **Jolt Physics 5.5**, and **Lua 5.4** (with `cJSON`). Games live in self-contained folders under `games/<name>/` and drive all simulation, UI, and audio through a sandboxed `engine.*` Lua API.

## 1. Repository Map

```text
ski_engine/
â”œâ”€â”€ CMakeLists.txt              # Build targets, FetchContent (raylib, Jolt, Lua, cJSON), SKI_SOURCES
â”œâ”€â”€ CMakePresets.json           # debug / release / shipping MinGW-Ninja presets
â”œâ”€â”€ .luarc.json                 # LuaLS config pointing workspace.library at types/
â”œâ”€â”€ types/ski_api.lua           # Authoritative Lua 5.4 LSP annotations for all 14 engine.* modules
â”œâ”€â”€ shaders/                    # GLSL 330 core shaders (game shaders/ overrides engine shaders/)
â”‚   â”œâ”€â”€ toon.vs / toon.fs       # GPU-skinned cel shading, 1D LUT ramp, 12 point lights, hit-flash, emissive, macro-meadow ground
â”‚   â”œâ”€â”€ outline.vs / outline.fs # GPU-skinned inverted-hull ink outlines with windSway & distance fade
â”‚   â”œâ”€â”€ shadow_depth.vs / .fs   # GPU-skinned directional shadow map depth pass
â”‚   â””â”€â”€ sky.vs / sky.fs         # 3-stop procedural sky dome + drifting cel clouds
â”œâ”€â”€ src/
â”‚   â”œâ”€â”€ main.c                  # Entry point, windowed/headless loops, Steps 7-30 self-test suite
â”‚   â”œâ”€â”€ core/                   # paths, config (conf.lua + CLI), handles, input, storage (sandboxed saves/), debug_ui
â”‚   â”œâ”€â”€ audio/                  # 8-voice polyphonic 2D/3D SFX, loops, dual-deck crossfading music
â”‚   â”œâ”€â”€ physics/                # C99 API (physics.h) over C++17 Jolt Physics 5.5 (physics_jolt.cpp)
â”‚   â”œâ”€â”€ render/                 # shaders, env, assets, terrain, tactical, camera_ctrl, particles
â”‚   â”œâ”€â”€ ui/                     # Virtual-720p immediate UI, 9-slice SkiUISkin, unit cards, marquee, sprite cursors
â”‚   â”œâ”€â”€ world/                  # Generational entity pool (entity.h/.c) & scene/overlay manager (scene.h/.c)
â”‚   â”œâ”€â”€ scenes/                 # Built-in fallback no_game showcase
â”‚   â””â”€â”€ script/                 # Sandboxed Lua 5.4 VM, scene hooks, game_runner (F6/F7 hot-reload), bindings
â”œâ”€â”€ scripts/package_game.ps1    # Portable Windows distribution packager
â”œâ”€â”€ doc/agent/                  # Deep subsystem docs for AI/human contributors
â”œâ”€â”€ doc/html/                   # Zero-dependency offline HTML documentation & API reference
â””â”€â”€ games/                      # Standalone Lua games (smoke_test, ski_survivors, ski_survivors_v2, ski_total_war)
```

## 2. Specialist Documentation Index

Read the matching file under `doc/agent/` before modifying any subsystem:

* `doc/agent/architecture.md` â€” Frame loop order, `SkiEngineContext`, init/teardown order, reload matrix, headless CI Steps 7-30.
* `doc/agent/core_subsystems.md` â€” `paths`, `config` (`conf.lua` + CLI), `handles`, `input`, `storage`, `debug_ui`.
* `doc/agent/rendering_and_vfx.md` â€” Shaders, GPU skinning (`MAX_BONE_NUM 128`), `windSway`, `env` presets & 12 cel point lights, `terrain`, `tactical` 3D overlays, `camera_ctrl` (including `SKI_CAM_RTS`), `particles`.
* `doc/agent/world_and_physics.md` â€” `SkiEntityPool`, 144 Hz interpolation, pose-sorted batching, outline culling, Jolt Physics 5.5 bridge & layer matrix.
* `doc/agent/audio_and_ui.md` â€” Polyphonic SFX/music mixer, virtual-720p UI, `SkiUISkin` 9-slice sprites, `SkiUIUnitCard`, `SkiUIMarquee`, `SkiUICursor`.
* `doc/agent/lua_vm_and_bindings.md` â€” Lua 5.4 sandbox, module layout across all 14 `engine.*` namespaces, binding conventions.
* `doc/agent/build_and_packaging.md` â€” CMake presets, `SKI_SHIPPING_BUILD`, `package_game.ps1`, `.glb` authoring rules for GPU skinning.
* `doc/agent/extending_the_engine.md` â€” Step-by-step checklists for adding modules/APIs + active technical debt backlog.

## 3. Non-Negotiable Engineering Invariants

1. **C99 Core, C++17 Isolated to Jolt:** Every `.c` file compiles as strict C99. Only `src/physics/physics_jolt.cpp` is C++17 and must expose a pure `extern "C"` ABI through `src/physics/physics.h`.
2. **Headless Safety First:** Every subsystem accepts `bool headless`. In `--headless` mode, zero OpenGL/Raylib GPU calls (`LoadShader`, `LoadModel`, `UploadMesh`, `HideCursor`, etc.) may execute.
3. **Generational Handles Everywhere:** Never pass raw array indices or pointers across subsystem boundaries or to Lua. Use `SkiHandlePack` / `SkiHandleIndex` / `SkiHandleGen` (`SkiAssetId`, `SkiEntityId`, `SkiBodyId`, `SkiSoundId`, `SkiLoopId`).
4. **Restore Default Shader Before `UnloadModel`:** Models share `SkiShaderBundle` shaders. Always restore `defaultShader` on every material before calling `UnloadModel()`, or Raylib will double-free shared shader programs.
5. **GPU Skinning & Sprite UI Backward Compatibility:**
   * Rigged `.glb` models use OpenGL 3.3 GPU skinning (`1 <= boneCount <= 128`, non-null `meshes[m].boneMatrices`, `useSkinning = 1`) and fall back cleanly to CPU skinning (`UpdateModelAnimation`) otherwise. Static geometry always runs with `useSkinning = 0`.
   * `SkiUI` automatically falls back to vector shapes whenever no `SkiUISkin` is active or a skin texture is invalid, and `SkiUIDrawCursor()` restores the OS cursor if the custom texture is missing/unloaded.
6. **Sandboxed Lua & Storage:** `io`, `os`, `debug`, `dofile`, `loadfile`, and `load` stay stripped from the Lua VM. `require()` and `engine.storage.*` reject `..` path traversal.
7. **API Sync Rule:** Any new or modified `engine.*` Lua binding MUST be updated in the same change across:
   * `src/script/lua_*.c`
   * `types/ski_api.lua`
   * `RunHeadlessSelfTests()` in `src/main.c`
   * `doc/agent/` + `doc/html/api/` + `doc/html/assets/search_index.js`

## 4. Build & Verification Baseline

Always verify before finishing any engine change:

```powershell
# 1. Build debug preset
cmake --build --preset debug

# 2. Run built-in headless engine self-test suite (Steps 7-30, must exit 0)
.\cmake-build-debug\ski.exe --headless; echo "Exit code: $LASTEXITCODE"

# 3. Verify reference games headless (must exit 0)
.\cmake-build-debug\ski.exe --headless games\ski_survivors_v2; echo "Exit code: $LASTEXITCODE"
.\cmake-build-debug\ski.exe --headless games\ski_total_war; echo "Exit code: $LASTEXITCODE"
```