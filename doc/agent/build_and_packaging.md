# Build System, Packaging & Asset Authoring Rules

Covers `CMakeLists.txt`, `CMakePresets.json`, `scripts/package_game.ps1`, and 3D `.glb` authoring requirements for GPU skinning.

## 1. CMake Presets & Build Targets (`CMakeLists.txt`, `CMakePresets.json`)

Dependencies (`raylib 5.5`, `JoltPhysics 5.5`, `Lua 5.4`, `cJSON`) are fetched via `FetchContent`. `SKI_SOURCES` includes `src/render/tactical.c` alongside all core, audio, physics, render, UI, world, and script sources.

| Preset | Build Dir | Flags / Notes |
| :--- | :--- | :--- |
| `debug` | `cmake-build-debug/` | Debug symbols, dev hotkeys (`F1`, `F3`, `F4`, `F5`, `F6`, `F7`), Lua auto-reload enabled. |
| `release` | `cmake-build-release/` | Optimized (`-O3`), dev hotkeys still available for profiling. |
| `shipping` | `cmake-build-shipping/` | Optimized + `-DSKI_SHIPPING_BUILD` (strips `F3`/`F4`/`F5`/`F6`/`F7` debug UI, shader reload, and Lua file watcher). |

### Build & Verification Commands

```powershell
# Debug build + full headless verification (Steps 7-30 + reference games)
cmake --build --preset debug
.\cmake-build-debug\ski.exe --headless; echo "Exit code: $LASTEXITCODE"
.\cmake-build-debug\ski.exe --headless games\ski_survivors_v2; echo "Exit code: $LASTEXITCODE"
.\cmake-build-debug\ski.exe --headless games\ski_total_war; echo "Exit code: $LASTEXITCODE"

# Shipping build + portable Windows ZIP
cmake --build --preset shipping
.\scripts\package_game.ps1 -GameDir games/ski_survivors_v2 -Name SkiSurvivorsV2
```

## 2. Portable Distribution (`scripts/package_game.ps1`)

* Bundles `ski.exe`, `shaders/`, and the target game folder into `dist/<Name>.zip` (excluding `saves/` and editor/raw source folders).
* Keep raw downloaded art packs outside `games/` (e.g., in `art_source/` added to `.gitignore`) so `package_game.ps1` never bloats shipping archives with `.fbx` or `.blend` files.

## 3. 3D `.glb` Authoring Rules (GPU Skinning & Outlines)

1. **Binary `.glb` Only, Draco OFF:** Raylib 5.5's `cgltf` loader cannot decode Draco-compressed `.glb` files. Embed PNG textures inside the `.glb` (`Images: Automatic`).
2. **GPU Hardware Skinning Requirements:**
   * `ModelSupportsGpuSkinning()` activates Raylib 5.5's fast `UpdateModelAnimationBones()` path when `1 <= boneCount <= 128` and `meshes[m].boneMatrices != NULL`.
   * Max 4 bone weights per vertex (`vertexBoneIds` / `vertexBoneWeights`).
   * For large RTS armies (100-250+ animated soldiers), merge character parts into a **single mesh** per `.glb` to minimize draw calls (achieves ~100 FPS at ~228 animated soldiers with pose-sorted batching and outline distance culling).
3. **Orientation & Pivots:** `+Y` Up, `+Z` Forward (`-Y` in Blender), bottom pivot at `y = 0` for characters and ground props, center pivot for floating pickups and projectiles.
4. **Alpha-Cutout Foliage:** Set `build_outline = false` on leaf-card trees in Lua so inverted-hull extrusion doesn't wrap transparent quads; `toon.fs` discards `texel.a < 0.5` cleanly.