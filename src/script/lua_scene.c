#include "script/lua_scene.h"
#include "raylib.h"
#include <stdio.h>
#include <string.h>

#define SKI_INLINE_SCENE_MARKER "@inline"

// Collision-free Lua registry keys for active scene tables and deferred enter params
static const char kRegKeySceneTables = 0;
static const char kRegKeySceneParams = 0;

static bool IsInlineSceneScript(const char *script_path) {
    return (!script_path || script_path[0] == '\0' || strcmp(script_path, SKI_INLINE_SCENE_MARKER) == 0);
}

static void EnsureRegistryTable(lua_State *L, const void *key) {
    lua_rawgetp(L, LUA_REGISTRYINDEX, key);
    if (!lua_istable(L, -1)) {
        lua_pop(L, 1);
        lua_newtable(L);
        lua_pushvalue(L, -1);
        lua_rawsetp(L, LUA_REGISTRYINDEX, key);
    }
    lua_pop(L, 1);
}

static void StorePendingParams(lua_State *L, const char *scene_name, int arg_idx) {
    lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeySceneParams);
    if (!lua_istable(L, -1)) {
        lua_pop(L, 1);
        return;
    }

    if (arg_idx > 0 && !lua_isnoneornil(L, arg_idx)) {
        lua_pushvalue(L, arg_idx);
    } else {
        lua_pushnil(L);
    }
    lua_setfield(L, -2, scene_name);
    lua_pop(L, 1);
}

// Calls `scene_table:<hook_name>(...)` safely with balanced stack
static bool CallSceneHook(SkiLuaVM *vm, const char *scene_name, const char *hook_name,
                          bool push_dt, float dt,
                          bool push_params,
                          bool push_is_overlay, bool is_overlay,
                          bool allow_on_error) {
    if (!vm || !vm->L || !scene_name || scene_name[0] == '\0') return false;
    if (!allow_on_error && SkiLuaHasError(vm)) return false;

    lua_State *L = vm->L;

    lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeySceneTables);
    if (!lua_istable(L, -1)) {
        lua_pop(L, 1);
        return false;
    }

    lua_getfield(L, -1, scene_name);
    lua_remove(L, -2); // Pop kRegKeySceneTables, leaving scene_table (or nil)

    if (!lua_istable(L, -1)) {
        lua_pop(L, 1);
        return false;
    }

    lua_getfield(L, -1, hook_name);
    if (!lua_isfunction(L, -1)) {
        lua_pop(L, 2); // Pop non-function + scene_table (optional hook omitted)
        return true;
    }

    // Reorder stack from [scene_table, hook_fn] -> [hook_fn, self]
    lua_pushvalue(L, -2);
    lua_remove(L, -3);

    int nargs = 1;
    if (push_dt) {
        lua_pushnumber(L, (lua_Number)dt);
        nargs++;
    } else if (push_params) {
        lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeySceneParams);
        if (lua_istable(L, -1)) {
            lua_getfield(L, -1, scene_name);
            lua_pushnil(L);
            lua_setfield(L, -3, scene_name); // Clear pending params after handing off
            lua_remove(L, -2);               // Leave params (or nil) on top
        } else {
            lua_pop(L, 1);
            lua_pushnil(L);
        }
        nargs++;
    }

    if (push_is_overlay) {
        lua_pushboolean(L, is_overlay ? 1 : 0);
        nargs++;
    }

    return SkiLuaPCall(vm, nargs, 0);
}

// -----------------------------------------------------------------------------
// SkiSceneHooks Callbacks
// -----------------------------------------------------------------------------
bool SkiLuaSceneOnEnter(const SkiSceneEntry *scene, bool is_overlay, void *user_data) {
    SkiLuaVM *vm = (SkiLuaVM *)user_data;
    if (!vm || !vm->L || !scene || scene->name[0] == '\0') return false;

    lua_State *L = vm->L;

    // File-backed scenes load fresh on every enter and must return a scene table
    if (!IsInlineSceneScript(scene->script_path)) {
        if (!SkiLuaLoadFileAsFunction(vm, scene->script_path)) {
            return false;
        }
        if (!SkiLuaPCall(vm, 0, 1)) {
            return false;
        }

        if (!lua_istable(L, -1)) {
            lua_pop(L, 1);
            vm->has_error = true;
            snprintf(vm->last_error, sizeof(vm->last_error),
                     "Scene script '%s' must return a table", scene->script_path);
            TraceLog(LOG_ERROR, "SKI LUA: %s", vm->last_error);
            return false;
        }

        lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeySceneTables);
        lua_pushvalue(L, -2);
        lua_setfield(L, -2, scene->name);
        lua_pop(L, 2);
    }

    return CallSceneHook(vm, scene->name, "on_enter",
                         false, 0.0f, true, true, is_overlay, false);
}

void SkiLuaSceneOnExit(const SkiSceneEntry *scene, bool is_overlay, void *user_data) {
    SkiLuaVM *vm = (SkiLuaVM *)user_data;
    if (!vm || !vm->L || !scene || scene->name[0] == '\0') return;

    // Always allow cleanup hook even if a runtime error occurred in update
    CallSceneHook(vm, scene->name, "on_exit",
                  false, 0.0f, false, true, is_overlay, true);

    // Release file-backed scene table so Lua GC reclaims scene-local state on switch
    if (!IsInlineSceneScript(scene->script_path)) {
        lua_State *L = vm->L;
        lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeySceneTables);
        if (lua_istable(L, -1)) {
            lua_pushnil(L);
            lua_setfield(L, -2, scene->name);
        }
        lua_pop(L, 1);
    }
}

void SkiLuaSceneOnFixedUpdate(const SkiSceneEntry *scene, float fixed_dt, void *user_data) {
    SkiLuaVM *vm = (SkiLuaVM *)user_data;
    if (!scene) return;
    CallSceneHook(vm, scene->name, "on_fixed_update",
                  true, fixed_dt, false, false, false, false);
}

void SkiLuaSceneOnUpdate(const SkiSceneEntry *scene, float dt, bool is_overlay, void *user_data) {
    SkiLuaVM *vm = (SkiLuaVM *)user_data;
    if (!scene) return;
    CallSceneHook(vm, scene->name, "on_update",
                  true, dt, false, true, is_overlay, false);
}

void SkiLuaSceneOnDrawUI(const SkiSceneEntry *scene, bool is_overlay, void *user_data) {
    SkiLuaVM *vm = (SkiLuaVM *)user_data;
    if (!scene) return;
    CallSceneHook(vm, scene->name, "on_draw_ui",
                  false, 0.0f, false, true, is_overlay, false);
}

// -----------------------------------------------------------------------------
// Lua API: engine.scene.*
// -----------------------------------------------------------------------------

// engine.scene.register(name, script_path_or_table) -> bool
static int LuaSceneRegister(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) return luaL_error(L, "engine.scene unavailable");

    const char *name = luaL_checkstring(L, 1);
    int arg2_type = lua_type(L, 2);

    if (arg2_type == LUA_TSTRING) {
        const char *script_path = lua_tostring(L, 2);
        bool ok = SkiSceneRegister(ctx->scenes, name, script_path);
        lua_pushboolean(L, ok ? 1 : 0);
        return 1;
    }

    if (arg2_type == LUA_TTABLE) {
        lua_rawgetp(L, LUA_REGISTRYINDEX, &kRegKeySceneTables);
        lua_pushvalue(L, 2);
        lua_setfield(L, -2, name);
        lua_pop(L, 1);

        bool ok = SkiSceneRegister(ctx->scenes, name, SKI_INLINE_SCENE_MARKER);
        lua_pushboolean(L, ok ? 1 : 0);
        return 1;
    }

    return luaL_argerror(L, 2, "expected script path string or scene table");
}

// engine.scene.load(name [, params]) -> bool
static int LuaSceneLoad(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) return luaL_error(L, "engine.scene unavailable");

    const char *name = luaL_checkstring(L, 1);
    StorePendingParams(L, name, (lua_gettop(L) >= 2) ? 2 : 0);

    bool ok = SkiSceneRequestLoad(ctx->scenes, name);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// engine.scene.reload() -> bool
static int LuaSceneReload(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) return luaL_error(L, "engine.scene unavailable");

    bool ok = SkiSceneRequestReload(ctx->scenes);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// engine.scene.push_overlay(name [, pause_world [, params]]) -> bool
static int LuaScenePushOverlay(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) return luaL_error(L, "engine.scene unavailable");

    const char *name = luaL_checkstring(L, 1);
    bool pause_world = (lua_gettop(L) >= 2 && !lua_isnil(L, 2)) ? (lua_toboolean(L, 2) != 0) : true;
    StorePendingParams(L, name, (lua_gettop(L) >= 3) ? 3 : 0);

    bool ok = SkiSceneRequestPushOverlay(ctx->scenes, name, pause_world);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// engine.scene.pop_overlay() -> bool
static int LuaScenePopOverlay(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) return luaL_error(L, "engine.scene unavailable");

    bool ok = SkiSceneRequestPopOverlay(ctx->scenes);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// engine.scene.clear_overlays() -> bool
static int LuaSceneClearOverlays(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) return luaL_error(L, "engine.scene unavailable");

    bool ok = SkiSceneRequestClearOverlays(ctx->scenes);
    lua_pushboolean(L, ok ? 1 : 0);
    return 1;
}

// engine.scene.current() -> string | nil
static int LuaSceneCurrent(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) {
        lua_pushnil(L);
        return 1;
    }
    const char *active = SkiSceneGetActiveName(ctx->scenes);
    if (!active || active[0] == '\0') {
        lua_pushnil(L);
    } else {
        lua_pushstring(L, active);
    }
    return 1;
}

// engine.scene.top_overlay() -> string | nil
static int LuaSceneTopOverlay(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    const SkiSceneEntry *top = (ctx && ctx->scenes) ? SkiSceneGetTopOverlay(ctx->scenes) : NULL;
    if (!top || top->name[0] == '\0') {
        lua_pushnil(L);
    } else {
        lua_pushstring(L, top->name);
    }
    return 1;
}

// engine.scene.overlay_count() -> integer
static int LuaSceneOverlayCount(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    int count = (ctx && ctx->scenes) ? SkiSceneGetOverlayCount(ctx->scenes) : 0;
    lua_pushinteger(L, count);
    return 1;
}

// engine.scene.set_paused(paused)
static int LuaSceneSetPaused(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) return luaL_error(L, "engine.scene unavailable");

    bool paused = (lua_toboolean(L, 1) != 0);
    SkiSceneSetPaused(ctx->scenes, paused);
    return 0;
}

// engine.scene.is_paused() -> bool
static int LuaSceneIsPaused(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    bool paused = (ctx && ctx->scenes) ? SkiSceneIsWorldPaused(ctx->scenes) : false;
    lua_pushboolean(L, paused ? 1 : 0);
    return 1;
}

// engine.scene.quit()
static int LuaSceneQuit(lua_State *L) {
    SkiEngineContext *ctx = SkiLuaGetContext(L);
    if (!ctx || !ctx->scenes) return luaL_error(L, "engine.scene unavailable");

    SkiSceneRequestQuit(ctx->scenes);
    return 0;
}

bool SkiLuaBindScene(SkiLuaVM *vm) {
    if (!vm || !vm->L) return false;

    EnsureRegistryTable(vm->L, &kRegKeySceneTables);
    EnsureRegistryTable(vm->L, &kRegKeySceneParams);

    static const luaL_Reg kSceneFuncs[] = {
        { "register",       LuaSceneRegister },
        { "load",           LuaSceneLoad },
        { "reload",         LuaSceneReload },
        { "push_overlay",   LuaScenePushOverlay },
        { "pop_overlay",    LuaScenePopOverlay },
        { "clear_overlays", LuaSceneClearOverlays },
        { "current",        LuaSceneCurrent },
        { "top_overlay",    LuaSceneTopOverlay },
        { "overlay_count",  LuaSceneOverlayCount },
        { "set_paused",     LuaSceneSetPaused },
        { "is_paused",      LuaSceneIsPaused },
        { "quit",           LuaSceneQuit },
        { NULL, NULL }
    };

    return SkiLuaRegisterModule(vm, "scene", kSceneFuncs);
}

void SkiLuaSceneAttach(SkiLuaVM *vm, SkiSceneManager *scenes) {
    if (!scenes) return;

    SkiSceneHooks hooks = {
        .user_data       = vm,
        .on_enter        = vm ? SkiLuaSceneOnEnter       : NULL,
        .on_exit         = vm ? SkiLuaSceneOnExit        : NULL,
        .on_fixed_update = vm ? SkiLuaSceneOnFixedUpdate : NULL,
        .on_update       = vm ? SkiLuaSceneOnUpdate      : NULL,
        .on_draw_ui      = vm ? SkiLuaSceneOnDrawUI      : NULL
    };
    SkiSceneSetHooks(scenes, hooks);
}