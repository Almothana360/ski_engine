#ifndef SKI_SCENE_H
#define SKI_SCENE_H

#include "world/entity.h"
#include "render/assets.h"
#include "render/terrain.h"
#include "render/particles.h"
#include <stdbool.h>

#define SKI_MAX_SCENES           64
#define SKI_MAX_OVERLAYS         8
#define SKI_MAX_PENDING_OPS      16
#define SKI_SCENE_NAME_MAX       64
#define SKI_SCENE_SCRIPT_MAX     256

typedef struct SkiSceneEntry {
    bool registered;
    char name[SKI_SCENE_NAME_MAX];
    char script_path[SKI_SCENE_SCRIPT_MAX];
} SkiSceneEntry;

typedef struct SkiOverlayInstance {
    int scene_index;
    bool pauses_world;
} SkiOverlayInstance;

typedef enum SkiSceneOpType {
    SKI_SCENE_OP_NONE = 0,
    SKI_SCENE_OP_LOAD,
    SKI_SCENE_OP_RELOAD,
    SKI_SCENE_OP_PUSH_OVERLAY,
    SKI_SCENE_OP_POP_OVERLAY,
    SKI_SCENE_OP_CLEAR_OVERLAYS
} SkiSceneOpType;

typedef struct SkiSceneOp {
    SkiSceneOpType type;
    char target_name[SKI_SCENE_NAME_MAX];
    bool pauses_world;
} SkiSceneOp;

// Engine subsystems automatically reset on full scene transitions
typedef struct SkiSceneCleanupTargets {
    SkiEntityPool *entities;
    SkiAssetCache *assets;
    SkiTerrain *terrain;
    SkiParticleSystem *particles;
    void (*clear_physics)(void *user_data); // Wired to Jolt in Step 16
    void *physics_user;
} SkiSceneCleanupTargets;

// Lifecycle hooks implemented by Lua VM in Step 20 (or C tests)
typedef struct SkiSceneHooks {
    void *user_data;
    bool (*on_enter)(const SkiSceneEntry *scene, bool is_overlay, void *user_data);
    void (*on_exit)(const SkiSceneEntry *scene, bool is_overlay, void *user_data);
    void (*on_fixed_update)(const SkiSceneEntry *scene, float fixed_dt, void *user_data);
    void (*on_update)(const SkiSceneEntry *scene, float dt, bool is_overlay, void *user_data);
    void (*on_draw_ui)(const SkiSceneEntry *scene, bool is_overlay, void *user_data);
} SkiSceneHooks;

typedef struct SkiSceneManager {
    SkiSceneEntry registry[SKI_MAX_SCENES];
    int registered_count;

    int active_index; // -1 when no scene is loaded
    SkiOverlayInstance overlays[SKI_MAX_OVERLAYS];
    int overlay_count;

    SkiSceneOp pending_ops[SKI_MAX_PENDING_OPS];
    int pending_count;

    bool manual_paused;
    bool quit_requested;
    bool auto_cleanup_on_switch;

    SkiSceneCleanupTargets cleanup;
    SkiSceneHooks hooks;
} SkiSceneManager;

// Initialization & wiring
SkiSceneManager SkiSceneInit(SkiSceneCleanupTargets cleanup);
void SkiSceneSetHooks(SkiSceneManager *mgr, SkiSceneHooks hooks);
void SkiSceneShutdown(SkiSceneManager *mgr);

// Registration & lookup
bool SkiSceneRegister(SkiSceneManager *mgr, const char *name, const char *script_rel_path);
int SkiSceneFindIndex(const SkiSceneManager *mgr, const char *name);
const SkiSceneEntry *SkiSceneGetActive(const SkiSceneManager *mgr);
const char *SkiSceneGetActiveName(const SkiSceneManager *mgr);
int SkiSceneGetOverlayCount(const SkiSceneManager *mgr);
const SkiSceneEntry *SkiSceneGetTopOverlay(const SkiSceneManager *mgr);

// Deferred commands (safe to invoke from inside on_update / Lua callbacks)
bool SkiSceneRequestLoad(SkiSceneManager *mgr, const char *name);
bool SkiSceneRequestReload(SkiSceneManager *mgr);
bool SkiSceneRequestPushOverlay(SkiSceneManager *mgr, const char *name, bool pauses_world);
bool SkiSceneRequestPopOverlay(SkiSceneManager *mgr);
bool SkiSceneRequestClearOverlays(SkiSceneManager *mgr);

// Pause & quit flags
void SkiSceneSetPaused(SkiSceneManager *mgr, bool paused);
bool SkiSceneIsWorldPaused(const SkiSceneManager *mgr);
void SkiSceneRequestQuit(SkiSceneManager *mgr);
bool SkiSceneShouldQuit(const SkiSceneManager *mgr);

// Frame lifecycle (called by main loop)
void SkiSceneProcessPending(SkiSceneManager *mgr);
void SkiSceneFixedUpdate(SkiSceneManager *mgr, float fixed_dt);
void SkiSceneUpdate(SkiSceneManager *mgr, float dt);
void SkiSceneDrawUI(const SkiSceneManager *mgr);

#endif