# Build System, Presets & Packaging

Ski Engine uses **CMake 3.20+** with `FetchContent` (shallow Git clones pinned to exact tags) and `BUILD_SHARED_LIBS=OFF`.

## 1. Compiler Standards & Dependencies

* **C Standard:** C99 (`CMAKE_C_STANDARD 99`, `CMAKE_C_STANDARD_REQUIRED ON`).
* **C++ Standard:** C++17 (`CMAKE_CXX_STANDARD 17`, strictly for `src/physics/physics_jolt.cpp` and Jolt).
* **Policy Guard:** `set(CMAKE_POLICY_VERSION_MINIMUM 3.5 CACHE STRING "" FORCE)` ensures older third-party CMakeLists (such as ENet) configure cleanly on CMake 4.x+.

| Dependency | Pinned Tag | Link Target | Critical CMake Overrides |
|---|---|---|---|
| **raylib** | `5.5` | `raylib` | `BUILD_EXAMPLES=OFF`, `BUILD_GAMES=OFF` |
| **Lua** | `v5.4.8` | `lua54` *(custom static lib)* | Compiled directly from `${lua_SOURCE_DIR}/*.c` (excluding `lua.c` / `luac.c`); links `m` on Unix |
| **JoltPhysics** | `v5.5.0` | `Jolt` | `SOURCE_SUBDIR Build`, `CPP_EXCEPTIONS_ENABLED=OFF`, `CPP_RTTI_ENABLED=OFF`, `CROSS_PLATFORM_DETERMINISTIC=ON`, `INTERPROCEDURAL_OPTIMIZATION=OFF`, `OVERRIDE_CXX_FLAGS=OFF`, tests/samples/viewer `OFF` |
| **cJSON** | `v1.7.19` | `cjson` | `CJSON_OVERRIDE_BUILD_SHARED_LIBS=ON`, `CJSON_BUILD_SHARED_LIBS=OFF`, tests/utils `OFF` |
| **ENet** *(opt)* | `v1.3.18` | `enet` | Fetched only when `SKI_ENABLE_NET=ON`; defines `SKI_HAS_ENET=1`; links `ws2_32 winmm` on `WIN32` |

---

## 2. CMake Options & Presets

### Options in `CMakeLists.txt`

| Option | Default | Effect |
|---|---|---|
| `SKI_ENABLE_NET` | `OFF` | Fetches and links ENet v1.3.18 and defines `SKI_HAS_ENET=1` |
| `SKI_SHIPPING` | `OFF` | Defines `SKI_SHIPPING_BUILD=1` (disables `.lua` watcher & `F3`/`F4`/`F5`/`F6`/`F7`) |
| `SKI_HIDE_CONSOLE` | `OFF` | Sets `WIN32_EXECUTABLE TRUE` on Windows (hides console window on launch; sets `/ENTRY:mainCRTStartup` on MSVC) |
| `SKI_STATIC_MINGW` | `ON` | Statically links `libgcc` + `libstdc++` and bundles `libwinpthread-1.dll` on MinGW |

On GCC/MinGW/Clang, `Release` builds automatically strip symbols via `$<$<CONFIG:Release>:-s>`.

### Presets in `CMakePresets.json`

| Preset | Binary Dir | `CMAKE_BUILD_TYPE` | `SKI_SHIPPING` | `SKI_HIDE_CONSOLE` | `SKI_STATIC_MINGW` |
|---|---|---|---|---|---|
| `debug` | `cmake-build-debug` | `Debug` | `OFF` | `OFF` | `ON` |
| `release` | `cmake-build-release` | `Release` | `OFF` | `OFF` | `ON` |
| `shipping` | `cmake-build-shipping` | `Release` | `ON` | `ON` | `ON` |

All three presets use the **Ninja** generator and are auto-detected by CLion.

---

## 3. MinGW-w64 Runtime Linking Rule (Important!)

CLion's bundled MinGW-w64 toolchain has a known static-archive quirk: `libpthread.a` references `__intrinsic_setjmpex` (a UCRT symbol missing from MSVCRT's `libmsvcrt.a`), and global `-static` causes single-pass `ld` resolution errors on `__ms_vsnprintf`.

**Therefore:**
* **DO NOT** pass global `-static` or `-Wl,-Bstatic -lpthread` on MinGW.
* **DO** keep the current hybrid rule in `CMakeLists.txt`:
    * When `SKI_STATIC_MINGW=ON`: link `-static-libgcc -static-libstdc++` statically into `ski.exe` and copy the toolchain's exact matching `libwinpthread-1.dll` (~50 KB) next to `ski.exe` via `POST_BUILD`.
    * When `SKI_STATIC_MINGW=OFF`: copy all three runtime DLLs (`libgcc_s_seh-1.dll`, `libstdc++-6.dll`, `libwinpthread-1.dll`) next to `ski.exe`.
* Failing to copy `libwinpthread-1.dll` next to the staged executable causes Windows to load a mismatched version from system `PATH`, crashing at startup with **`0xC0000139` (`-1073741511`, `STATUS_ENTRYPOINT_NOT_FOUND`)**.

---

## 4. Post-Build Shader Sync

`CMakeLists.txt` attaches a `POST_BUILD` step that copies `${CMAKE_CURRENT_SOURCE_DIR}/shaders` into `$<TARGET_FILE_DIR:ski>/shaders` so `SkiPathsResolveShader()` finds built-in shaders via `GetApplicationDirectory()` regardless of current working directory.

---

## 5. Portable Game Packaging (`scripts/package_game.ps1`)

### Usage

```powershell
# Default: packages games/ski_survivors using cmake-build-shipping/ski.exe
.\scripts\package_game.ps1 -GameDir games/ski_survivors -Name SkiSurvivors

# Optional flags:
#   -ExePath <path>        Override ski.exe lookup (default order: shipping -> release -> debug)
#   -OutRoot <dir>         Output parent directory (default: dist)
#   -SkipHeadlessVerify    Skip automated --headless boot test
#   -NoZip                 Stage folder only without compressing .zip
```

### Pipeline Steps & Staged Layout

1. Stages `dist/<Name>/`:
   ```text
   dist/<Name>/
   ├── <Name>.exe           # Renamed ski.exe (WIN32 GUI subsystem in shipping preset)
   ├── libwinpthread-1.dll  # Auto-copied from sibling *.dll next to ski.exe
   ├── shaders/             # Engine default GLSL shaders
   └── game/                # Game folder (excludes saves/, .git, .vscode, .idea)
       ├── conf.lua
       ├── main.lua
       └── ...
   ```
2. Runs `<Name>.exe --headless` with working directory `dist/<Name>/` (verifies zero-argument auto-boot of `game/` and clean exit code `0`).
3. Deletes `dist/<Name>/game/saves/` generated during headless verification so the release ships clean.
4. Compresses `dist/<Name>\*` into `dist/<Name>.zip`.