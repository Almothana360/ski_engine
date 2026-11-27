#ifndef SKI_LUA_WORLD_H
#define SKI_LUA_WORLD_H

#include "script/lua_vm.h"
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Registers engine.assets, engine.entity, engine.terrain, and engine.camera.
// Re-call after SkiLuaReset().
bool SkiLuaBindWorld(SkiLuaVM *vm);

#ifdef __cplusplus
}
#endif

#endif