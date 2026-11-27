#ifndef SKI_GAME_RUNNER_H
#define SKI_GAME_RUNNER_H

#include "script/lua_vm.h"
#include "script/lua_scene.h"
#include "script/lua_core.h"
#include "script/lua_world.h"
#include "script/lua_gameplay.h"
#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct SkiGameRunner {
    bool headless;
    bool game_booted;
    bool auto_reload_enabled;

    // Hot-reload file watcher state (polls .lua timestamps under game_root)
    float poll_interval;      // Seconds between directory scans (default 0.5)
    float poll_timer;
    float debounce_delay;     // Wait briefly after a detected save (default 0.15)
    float debounce_timer;
    bool reload_pending;
    uint64_t last_fingerprint;

    int reload_count;
    char status_note[128];
    float status_timer;
} SkiGameRunner;

// Initializes runner state (enables auto-reload automatically in windowed mode)
SkiGameRunner SkiGameRunnerInit(bool headless);

// Binds all engine.* Lua submodules and attaches scene hooks (safe after SkiLuaReset)
bool SkiGameRunnerBindAll(SkiLuaVM *vm, SkiSceneManager *scenes);

// Boots the game's entry script (e.g. main.lua) and processes initial scene load
bool SkiGameRunnerBoot(SkiGameRunner *runner, SkiLuaVM *vm);

// Performs a clean teardown of game state, resets Lua VM, rebinds engine.*, and re-runs main.lua
bool SkiGameRunnerReload(SkiGameRunner *runner, SkiLuaVM *vm, const char *reason);

// Polls F6/F7 hotkeys and .lua file modification timestamps; triggers reload when needed.
// Returns true on the frame a reload occurred.
bool SkiGameRunnerUpdate(SkiGameRunner *runner, SkiLuaVM *vm, float dt);

// Returns true when a valid game folder is active (switches main.c off NoGame)
bool SkiGameRunnerIsGameActive(const SkiGameRunner *runner, const SkiLuaVM *vm);

// Renders a high-contrast 2D traceback overlay when SkiLuaHasError(vm) is true
void SkiGameRunnerDrawErrorOverlay(const SkiGameRunner *runner, const SkiLuaVM *vm);

#ifdef __cplusplus
}
#endif

#endif