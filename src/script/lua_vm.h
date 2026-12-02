#ifndef SKI_LUA_VM_H
#define SKI_LUA_VM_H

#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

#include "core/paths.h"
#include "core/config.h"
#include "core/input.h"
#include "core/storage.h"
#include "core/debug_ui.h"
#include "audio/audio.h"
#include "render/shaders.h"
#include "render/env.h"
#include "render/particles.h"
#include "render/assets.h"
#include "render/terrain.h"
#include "render/tactical.h"
#include "render/camera_ctrl.h"
#include "ui/ui.h"
#include "world/entity.h"
#include "world/scene.h"
#include "physics/physics.h"

#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define SKI_LUA_ERR_MAX          1024
#define SKI_LUA_MAX_SCRIPT_BYTES (4u * 1024u * 1024u)

// Shared engine subsystem pointers stored in the Lua registry (no global singletons)
typedef struct SkiEngineContext {
    bool headless;
    const SkiPaths *paths;
    SkiConfig *config;
    SkiInput *input;
    SkiStorage *storage;
    SkiAudio *audio;
    SkiShaderBundle *shaders;
    SkiEnv *env;
    SkiParticleSystem *particles;
    SkiAssetCache *assets;
    SkiTerrain *terrain;
    SkiTacticalOverlay *tactical;
    SkiCameraCtrl *camera;
    SkiUI *ui;
    SkiEntityPool *entities;
    SkiSceneManager *scenes;
    SkiPhysicsWorld *physics;
    SkiDebugUI *debug_ui;
} SkiEngineContext;

typedef struct SkiLuaVM {
    lua_State *L;
    SkiEngineContext ctx;
    bool initialized;
    bool has_error;
    char last_error[SKI_LUA_ERR_MAX];
    int loaded_module_count;
} SkiLuaVM;

// Lifecycle
SkiLuaVM SkiLuaInit(SkiEngineContext ctx);
void SkiLuaShutdown(SkiLuaVM *vm);
bool SkiLuaReset(SkiLuaVM *vm);

// Registry accessors used inside C binding functions (Steps 20-24)
SkiLuaVM *SkiLuaGetVM(lua_State *L);
SkiEngineContext *SkiLuaGetContext(lua_State *L);

// Attaches a C function table at engine.<subtable_name> (creates subtable if needed)
bool SkiLuaRegisterModule(SkiLuaVM *vm, const char *subtable_name, const luaL_Reg *funcs);

// Sandboxed script loading & safe execution (captures full stack tracebacks)
bool SkiLuaDoString(SkiLuaVM *vm, const char *code, const char *chunk_name);
bool SkiLuaLoadFileAsFunction(SkiLuaVM *vm, const char *rel_path);
bool SkiLuaDoFile(SkiLuaVM *vm, const char *rel_path);
bool SkiLuaPCall(SkiLuaVM *vm, int nargs, int nresults);

// Error state helpers (used by hot-reload & error overlays)
bool SkiLuaHasError(const SkiLuaVM *vm);
const char *SkiLuaGetLastError(const SkiLuaVM *vm);
void SkiLuaClearError(SkiLuaVM *vm);

#ifdef __cplusplus
}
#endif

#endif