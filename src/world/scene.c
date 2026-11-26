#include "world/scene.h"
#include "raylib.h"
#include <stdio.h>
#include <string.h>

static bool QueueOp(SkiSceneManager *mgr, SkiSceneOp op) {
    if (!mgr) return false;
    if (mgr->pending_count >= SKI_MAX_PENDING_OPS) {
        TraceLog(LOG_WARNING, "SKI SCENE: Pending command queue full (%d)", SKI_MAX_PENDING_OPS);
        return false;
    }
    mgr->pending_ops[mgr->pending_count++] = op;
    return true;
}

static void RunScopedCleanup(SkiSceneManager *mgr) {
    if (!mgr || !mgr->auto_cleanup_on_switch) return;

    if (mgr->cleanup.entities) {
        SkiEntitiesClearScene(mgr->cleanup.entities);
    }
    if (mgr->cleanup.clear_physics) {
        mgr->cleanup.clear_physics(mgr->cleanup.physics_user);
    }
    if (mgr->cleanup.particles) {
        SkiParticlesClear(mgr->cleanup.particles);
    }
    if (mgr->cleanup.terrain) {
        SkiTerrainUnload(mgr->cleanup.terrain);
    }
    if (mgr->cleanup.assets) {
        SkiAssetsUnloadScope(mgr->cleanup.assets, SKI_ASSET_SCOPE_SCENE);
    }
}

static void PopOverlayImmediate(SkiSceneManager *mgr) {
    if (!mgr || mgr->overlay_count <= 0) return;

    SkiOverlayInstance top = mgr->overlays[--mgr->overlay_count];
    if (top.scene_index >= 0 && top.scene_index < SKI_MAX_SCENES &&
        mgr->registry[top.scene_index].registered) {
        if (mgr->hooks.on_exit) {
            mgr->hooks.on_exit(&mgr->registry[top.scene_index], true, mgr->hooks.user_data);
        }
    }
}

static void ClearOverlaysImmediate(SkiSceneManager *mgr) {
    if (!mgr) return;
    while (mgr->overlay_count > 0) {
        PopOverlayImmediate(mgr);
    }
}

static void ExecuteLoadScene(SkiSceneManager *mgr, int target_idx) {
    if (!mgr || target_idx < 0 || target_idx >= SKI_MAX_SCENES || !mgr->registry[target_idx].registered) {
        TraceLog(LOG_WARNING, "SKI SCENE: Cannot load unregistered scene index %d", target_idx);
        return;
    }

    // 1. Exit all overlays top-to-bottom
    ClearOverlaysImmediate(mgr);

    // 2. Exit current active scene
    if (mgr->active_index >= 0 && mgr->active_index < SKI_MAX_SCENES &&
        mgr->registry[mgr->active_index].registered) {
        if (mgr->hooks.on_exit) {
            mgr->hooks.on_exit(&mgr->registry[mgr->active_index], false, mgr->hooks.user_data);
        }
    }

    // 3. Flush scene-scoped entities, physics bodies, particles, terrain, and scene assets
    RunScopedCleanup(mgr);

    // 4. Activate new scene and invoke on_enter
    mgr->active_index  = target_idx;
    mgr->manual_paused = false;

    const SkiSceneEntry *next = &mgr->registry[target_idx];
    TraceLog(LOG_INFO, "SKI SCENE: Entered '%s' (%s)", next->name, next->script_path);

    if (mgr->hooks.on_enter) {
        if (!mgr->hooks.on_enter(next, false, mgr->hooks.user_data)) {
            TraceLog(LOG_ERROR, "SKI SCENE: Failed to enter scene '%s'", next->name);
        }
    }
}

static void ExecutePushOverlay(SkiSceneManager *mgr, int target_idx, bool pauses_world) {
    if (!mgr || target_idx < 0 || target_idx >= SKI_MAX_SCENES || !mgr->registry[target_idx].registered) {
        TraceLog(LOG_WARNING, "SKI SCENE: Cannot push unregistered overlay index %d", target_idx);
        return;
    }
    if (mgr->overlay_count >= SKI_MAX_OVERLAYS) {
        TraceLog(LOG_WARNING, "SKI SCENE: Overlay stack full (%d max)", SKI_MAX_OVERLAYS);
        return;
    }

    // Avoid accidentally stacking the exact same overlay twice on top
    if (mgr->overlay_count > 0 && mgr->overlays[mgr->overlay_count - 1].scene_index == target_idx) {
        return;
    }

    mgr->overlays[mgr->overlay_count++] = (SkiOverlayInstance){
        .scene_index  = target_idx,
        .pauses_world = pauses_world
    };

    const SkiSceneEntry *entry = &mgr->registry[target_idx];
    TraceLog(LOG_INFO, "SKI SCENE: Pushed overlay '%s' (pauses_world=%d)", entry->name, pauses_world ? 1 : 0);

    if (mgr->hooks.on_enter) {
        if (!mgr->hooks.on_enter(entry, true, mgr->hooks.user_data)) {
            mgr->overlay_count--;
            TraceLog(LOG_ERROR, "SKI SCENE: Failed to enter overlay '%s'", entry->name);
        }
    }
}

SkiSceneManager SkiSceneInit(SkiSceneCleanupTargets cleanup) {
    SkiSceneManager mgr = { 0 };
    mgr.active_index           = -1;
    mgr.auto_cleanup_on_switch = true;
    mgr.cleanup                = cleanup;
    return mgr;
}

void SkiSceneSetHooks(SkiSceneManager *mgr, SkiSceneHooks hooks) {
    if (!mgr) return;
    mgr->hooks = hooks;
}

void SkiSceneShutdown(SkiSceneManager *mgr) {
    if (!mgr) return;

    ClearOverlaysImmediate(mgr);

    if (mgr->active_index >= 0 && mgr->active_index < SKI_MAX_SCENES &&
        mgr->registry[mgr->active_index].registered) {
        if (mgr->hooks.on_exit) {
            mgr->hooks.on_exit(&mgr->registry[mgr->active_index], false, mgr->hooks.user_data);
        }
    }

    mgr->active_index  = -1;
    mgr->pending_count = 0;
    mgr->manual_paused = false;
}

bool SkiSceneRegister(SkiSceneManager *mgr, const char *name, const char *script_rel_path) {
    if (!mgr || !name || name[0] == '\0' || !script_rel_path || script_rel_path[0] == '\0') {
        return false;
    }

    // Update existing registration if re-registered during script hot-reload
    int existing = SkiSceneFindIndex(mgr, name);
    if (existing >= 0) {
        snprintf(mgr->registry[existing].script_path, SKI_SCENE_SCRIPT_MAX, "%s", script_rel_path);
        return true;
    }

    if (mgr->registered_count >= SKI_MAX_SCENES) {
        TraceLog(LOG_ERROR, "SKI SCENE: Scene registry full (%d max)", SKI_MAX_SCENES);
        return false;
    }

    SkiSceneEntry *slot = &mgr->registry[mgr->registered_count++];
    slot->registered = true;
    snprintf(slot->name, SKI_SCENE_NAME_MAX, "%s", name);
    snprintf(slot->script_path, SKI_SCENE_SCRIPT_MAX, "%s", script_rel_path);
    return true;
}

int SkiSceneFindIndex(const SkiSceneManager *mgr, const char *name) {
    if (!mgr || !name || name[0] == '\0') return -1;
    for (int i = 0; i < mgr->registered_count; i++) {
        if (mgr->registry[i].registered && strcmp(mgr->registry[i].name, name) == 0) {
            return i;
        }
    }
    return -1;
}

const SkiSceneEntry *SkiSceneGetActive(const SkiSceneManager *mgr) {
    if (!mgr || mgr->active_index < 0 || mgr->active_index >= mgr->registered_count) return NULL;
    return &mgr->registry[mgr->active_index];
}

const char *SkiSceneGetActiveName(const SkiSceneManager *mgr) {
    const SkiSceneEntry *active = SkiSceneGetActive(mgr);
    return active ? active->name : "";
}

int SkiSceneGetOverlayCount(const SkiSceneManager *mgr) {
    return mgr ? mgr->overlay_count : 0;
}

const SkiSceneEntry *SkiSceneGetTopOverlay(const SkiSceneManager *mgr) {
    if (!mgr || mgr->overlay_count <= 0) return NULL;
    int idx = mgr->overlays[mgr->overlay_count - 1].scene_index;
    if (idx < 0 || idx >= mgr->registered_count) return NULL;
    return &mgr->registry[idx];
}

bool SkiSceneRequestLoad(SkiSceneManager *mgr, const char *name) {
    if (!mgr || !name || name[0] == '\0') return false;
    SkiSceneOp op = { .type = SKI_SCENE_OP_LOAD };
    snprintf(op.target_name, SKI_SCENE_NAME_MAX, "%s", name);
    return QueueOp(mgr, op);
}

bool SkiSceneRequestReload(SkiSceneManager *mgr) {
    if (!mgr || mgr->active_index < 0) return false;
    SkiSceneOp op = { .type = SKI_SCENE_OP_RELOAD };
    return QueueOp(mgr, op);
}

bool SkiSceneRequestPushOverlay(SkiSceneManager *mgr, const char *name, bool pauses_world) {
    if (!mgr || !name || name[0] == '\0') return false;
    SkiSceneOp op = { .type = SKI_SCENE_OP_PUSH_OVERLAY, .pauses_world = pauses_world };
    snprintf(op.target_name, SKI_SCENE_NAME_MAX, "%s", name);
    return QueueOp(mgr, op);
}

bool SkiSceneRequestPopOverlay(SkiSceneManager *mgr) {
    if (!mgr) return false;
    SkiSceneOp op = { .type = SKI_SCENE_OP_POP_OVERLAY };
    return QueueOp(mgr, op);
}

bool SkiSceneRequestClearOverlays(SkiSceneManager *mgr) {
    if (!mgr) return false;
    SkiSceneOp op = { .type = SKI_SCENE_OP_CLEAR_OVERLAYS };
    return QueueOp(mgr, op);
}

void SkiSceneSetPaused(SkiSceneManager *mgr, bool paused) {
    if (!mgr) return;
    mgr->manual_paused = paused;
}

bool SkiSceneIsWorldPaused(const SkiSceneManager *mgr) {
    if (!mgr) return false;
    if (mgr->manual_paused) return true;
    for (int i = 0; i < mgr->overlay_count; i++) {
        if (mgr->overlays[i].pauses_world) return true;
    }
    return false;
}

void SkiSceneRequestQuit(SkiSceneManager *mgr) {
    if (!mgr) return;
    mgr->quit_requested = true;
}

bool SkiSceneShouldQuit(const SkiSceneManager *mgr) {
    return mgr ? mgr->quit_requested : false;
}

void SkiSceneProcessPending(SkiSceneManager *mgr) {
    if (!mgr || mgr->pending_count <= 0) return;

    // Copy current queue locally so ops triggered inside on_enter/on_exit queue cleanly for next pass
    SkiSceneOp batch[SKI_MAX_PENDING_OPS];
    int count = mgr->pending_count;
    memcpy(batch, mgr->pending_ops, (size_t)count * sizeof(SkiSceneOp));
    mgr->pending_count = 0;

    for (int i = 0; i < count; i++) {
        const SkiSceneOp *op = &batch[i];
        switch (op->type) {
            case SKI_SCENE_OP_LOAD: {
                int idx = SkiSceneFindIndex(mgr, op->target_name);
                if (idx >= 0) {
                    ExecuteLoadScene(mgr, idx);
                } else {
                    TraceLog(LOG_WARNING, "SKI SCENE: Unknown scene '%s'", op->target_name);
                }
            } break;

            case SKI_SCENE_OP_RELOAD:
                if (mgr->active_index >= 0) {
                    ExecuteLoadScene(mgr, mgr->active_index);
                }
                break;

            case SKI_SCENE_OP_PUSH_OVERLAY: {
                int idx = SkiSceneFindIndex(mgr, op->target_name);
                if (idx >= 0) {
                    ExecutePushOverlay(mgr, idx, op->pauses_world);
                } else {
                    TraceLog(LOG_WARNING, "SKI SCENE: Unknown overlay '%s'", op->target_name);
                }
            } break;

            case SKI_SCENE_OP_POP_OVERLAY:
                PopOverlayImmediate(mgr);
                break;

            case SKI_SCENE_OP_CLEAR_OVERLAYS:
                ClearOverlaysImmediate(mgr);
                break;

            default:
                break;
        }
    }
}

void SkiSceneFixedUpdate(SkiSceneManager *mgr, float fixed_dt) {
    if (!mgr || SkiSceneIsWorldPaused(mgr)) return;

    const SkiSceneEntry *active = SkiSceneGetActive(mgr);
    if (active && mgr->hooks.on_fixed_update) {
        mgr->hooks.on_fixed_update(active, fixed_dt, mgr->hooks.user_data);
    }

    if (mgr->cleanup.entities) {
        SkiEntitiesFlushDestroy(mgr->cleanup.entities);
    }
}

void SkiSceneUpdate(SkiSceneManager *mgr, float dt) {
    if (!mgr) return;

    // 1. Update active world scene unless paused manually or by a blocking overlay
    if (!SkiSceneIsWorldPaused(mgr)) {
        const SkiSceneEntry *active = SkiSceneGetActive(mgr);
        if (active && mgr->hooks.on_update) {
            mgr->hooks.on_update(active, dt, false, mgr->hooks.user_data);
        }
    }

    // 2. Topmost overlay always receives input/update (e.g., Pause Menu / Level-Up Cards)
    const SkiSceneEntry *top_overlay = SkiSceneGetTopOverlay(mgr);
    if (top_overlay && mgr->hooks.on_update) {
        mgr->hooks.on_update(top_overlay, dt, true, mgr->hooks.user_data);
    }

    if (mgr->cleanup.entities) {
        SkiEntitiesFlushDestroy(mgr->cleanup.entities);
    }
}

void SkiSceneDrawUI(const SkiSceneManager *mgr) {
    if (!mgr || !mgr->hooks.on_draw_ui) return;

    // Draw base gameplay HUD first, then overlays bottom-to-top
    const SkiSceneEntry *active = SkiSceneGetActive(mgr);
    if (active) {
        mgr->hooks.on_draw_ui(active, false, mgr->hooks.user_data);
    }

    for (int i = 0; i < mgr->overlay_count; i++) {
        int idx = mgr->overlays[i].scene_index;
        if (idx >= 0 && idx < mgr->registered_count && mgr->registry[idx].registered) {
            mgr->hooks.on_draw_ui(&mgr->registry[idx], true, mgr->hooks.user_data);
        }
    }
}