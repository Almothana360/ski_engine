#ifndef SKI_LUA_GAMEPLAY_H
#define SKI_LUA_GAMEPLAY_H

#include "script/lua_vm.h"
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Registers engine.physics, engine.env, engine.particles, and engine.ui.
// Re-call after SkiLuaReset().
bool SkiLuaBindGameplay(SkiLuaVM *vm);

#ifdef __cplusplus
}
#endif

#endif