#ifndef SKI_DEBUG_UI_H
#define SKI_DEBUG_UI_H

#include "raylib.h"
#include "core/input.h"
#include "audio/audio.h"
#include "render/assets.h"
#include "render/env.h"
#include "render/particles.h"
#include "render/camera_ctrl.h"
#include "world/entity.h"
#include "world/scene.h"
#include "physics/physics.h"
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Read-only snapshot of engine subsystems passed into debug draw calls
typedef struct SkiDebugContext {
    const SkiInput *input;
    const SkiCameraCtrl *camera;
    const SkiEnv *env;
    const SkiAssetCache *assets;
    const SkiEntityPool *entities;
    const SkiParticleSystem *particles;
    const SkiAudio *audio;
    const SkiSceneManager *scenes;
    const SkiPhysicsWorld *physics;
    RenderTexture2D shadow_map;
} SkiDebugContext;

typedef struct SkiDebugUI {
    bool headless;
    bool visible;             // Toggled with F3
    bool show_colliders;      // Toggled with F4 (or inside debug overlay)
    bool show_input_panel;    // Controller stick & trigger gauges
    bool show_shadow_preview; // Top-right shadow map depth thumbnail
    bool show_ray_marker;     // 3D crosshair at mouse_world_pos

    // Rolling frame-time smoothing
    float smooth_frame_ms;

    // Reusable heap buffer for Jolt debug wireframes (avoids stack spikes)
    SkiPhysicsDebugBody *body_buf;
    int body_buf_cap;
    int last_drawn_bodies;
} SkiDebugUI;

SkiDebugUI SkiDebugInit(bool headless);
void SkiDebugShutdown(SkiDebugUI *dbg);

// Handles F3/F4 hotkeys and updates smoothed frame-time telemetry
void SkiDebugUpdate(SkiDebugUI *dbg, float dt);

// Call inside BeginMode3D() after main geometry to draw Jolt collider wireframes & mouse ray hit
void SkiDebugDraw3D(SkiDebugUI *dbg, const SkiDebugContext *ctx);

// Call in 2D pass (after scene HUD) to draw telemetry, controller gauges, and shadow preview
void SkiDebugDraw2D(const SkiDebugUI *dbg, const SkiDebugContext *ctx);

#ifdef __cplusplus
}
#endif

#endif