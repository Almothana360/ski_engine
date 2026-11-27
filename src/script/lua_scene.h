#ifndef SKI_LUA_SCENE_H
#define SKI_LUA_SCENE_H

#include "script/lua_vm.h"
#include "world/scene.h"
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Registers the `engine.scene.*` Lua module and initializes internal scene registry tables.
// Re-call after SkiLuaReset().
bool SkiLuaBindScene(SkiLuaVM *vm);

// Connects SkiLuaVM's scene lifecycle callbacks into SkiSceneManager.
void SkiLuaSceneAttach(SkiLuaVM *vm, SkiSceneManager *scenes);

// Lifecycle callbacks matching SkiSceneHooks exactly
bool SkiLuaSceneOnEnter(const SkiSceneEntry *scene, bool is_overlay, void *user_data);
void SkiLuaSceneOnExit(const SkiSceneEntry *scene, bool is_overlay, void *user_data);
void SkiLuaSceneOnFixedUpdate(const SkiSceneEntry *scene, float fixed_dt, void *user_data);
void SkiLuaSceneOnUpdate(const SkiSceneEntry *scene, float dt, bool is_overlay, void *user_data);
void SkiLuaSceneOnDrawUI(const SkiSceneEntry *scene, bool is_overlay, void *user_data);

#ifdef __cplusplus
}
#endif

#endif