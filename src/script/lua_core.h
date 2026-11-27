#ifndef SKI_LUA_CORE_H
#define SKI_LUA_CORE_H

#include "script/lua_vm.h"
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Registers engine.input, engine.audio, engine.storage, and engine.time.
// Re-call after SkiLuaReset().
bool SkiLuaBindCore(SkiLuaVM *vm);

// Advances engine.time once per frame and returns (raw_dt * time_scale).
float SkiLuaTimeTick(SkiLuaVM *vm, float raw_dt, float fixed_dt);

// Reads current time scale (1.0 normal, 0.0 frozen, < 1.0 slow-mo).
float SkiLuaTimeGetScale(const SkiLuaVM *vm);

#ifdef __cplusplus
}
#endif

#endif