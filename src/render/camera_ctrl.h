#ifndef SKI_CAMERA_CTRL_H
#define SKI_CAMERA_CTRL_H

#include "raylib.h"
#include "core/handles.h"
#include "core/input.h"
#include "world/entity.h"
#include "render/terrain.h"
#include "render/particles.h"
#include <stdbool.h>

typedef enum SkiCameraMode {
    SKI_CAM_TOPDOWN = 0, // Primary gameplay mode: angled follow + aim look-ahead
    SKI_CAM_ORBITAL,     // Orbit around a target or entity
    SKI_CAM_FREE,        // Debug / fly camera (WASD/Left-Stick + Mouse/Right-Stick)
    SKI_CAM_FIXED        // Static / scripted camera (menus, cutscenes)
} SkiCameraMode;

typedef struct SkiTopDownParams {
    float distance;           // Distance from focus target (default 18.0)
    float pitch_deg;          // Elevation angle above ground in degrees (default 52.0)
    float yaw_deg;            // Horizontal rotation in degrees (0 = +Z looking toward -Z)
    float follow_damping;     // Exponential smoothing rate (default 8.0)
    float look_ahead_dist;    // Max stick/aim look-ahead offset in world units (default 2.4)
    float look_ahead_damping; // Look-ahead smoothing rate (default 6.0)
    float target_y_offset;    // Vertical offset above followed entity origin (default 0.8)
    float zoom_min;           // Minimum zoom distance (default 8.0)
    float zoom_max;           // Maximum zoom distance (default 36.0)
    float zoom_speed;         // Scroll-wheel zoom delta per notch (default 1.5)
    bool allow_wheel_zoom;    // Enable scroll zoom in top-down mode (default true)
} SkiTopDownParams;

typedef struct SkiCameraCtrl {
    bool headless;
    SkiCameraMode mode;
    Camera3D base_cam;        // Unshaken camera (used for mouse-to-world raycasts)

    // Follow target state
    SkiEntityId follow_entity;
    Vector3 anchor_pos;       // Fallback world target when not following an entity
    Vector3 smooth_focus;     // Damped focus point
    Vector3 look_ahead_curr;  // Damped stick look-ahead offset
    bool snap_next_update;

    // Top-down configuration
    SkiTopDownParams topdown;

    // Orbital configuration
    float orbit_yaw_deg;
    float orbit_pitch_deg;
    float orbit_distance;
    float orbit_auto_speed;   // Deg/sec passive rotation (0 = manual only)

    // Free-cam configuration
    float free_yaw_deg;
    float free_pitch_deg;
    float free_speed;
    float free_sprint_mult;

    // Terrain floor clamping (keeps camera above hills when > 0)
    float min_terrain_clearance;

    // Manual camera shake (blended with particle explosion shake in SkiCameraGetRender)
    float shake;
    float shake_decay;
    float shake_max_offset;
    float time;

    // Frame telemetry (feeds auto speed-lines in SkiParticleSystem)
    Vector3 prev_pos;
    float move_speed;
} SkiCameraCtrl;

// Initialization & presets
SkiTopDownParams SkiCameraDefaultTopDownParams(void);
SkiCameraCtrl SkiCameraInit(bool headless);
void SkiCameraReset(SkiCameraCtrl *cam);

// Mode & target configuration (maps cleanly to future engine.camera.* Lua API)
void SkiCameraSetMode(SkiCameraCtrl *cam, SkiCameraMode mode);
const char *SkiCameraGetModeName(SkiCameraMode mode);
void SkiCameraFollowEntity(SkiCameraCtrl *cam, SkiEntityId entity_id, bool snap_immediately);
void SkiCameraClearFollow(SkiCameraCtrl *cam);
void SkiCameraSetTopDownParams(SkiCameraCtrl *cam, SkiTopDownParams params);
void SkiCameraSetPosition(SkiCameraCtrl *cam, Vector3 pos);
void SkiCameraSetTarget(SkiCameraCtrl *cam, Vector3 target);
void SkiCameraSetFov(SkiCameraCtrl *cam, float fovy_deg);
void SkiCameraSnap(SkiCameraCtrl *cam);
void SkiCameraAddShake(SkiCameraCtrl *cam, float amount);

// Per-frame update
void SkiCameraUpdate(SkiCameraCtrl *cam, float dt,
                     const SkiEntityPool *entities,
                     const SkiInput *input,
                     const SkiTerrain *terrain);

// Camera retrieval & queries
Camera3D SkiCameraGetBase(const SkiCameraCtrl *cam);
Camera3D SkiCameraGetRender(const SkiCameraCtrl *cam, const SkiParticleSystem *particles);
Vector3 SkiCameraGetShadowFocus(const SkiCameraCtrl *cam);
float SkiCameraGetMoveSpeed(const SkiCameraCtrl *cam);

// Planar XZ movement basis aligned with current camera yaw (screen-right, screen-forward)
void SkiCameraGetPlanarBasis(const SkiCameraCtrl *cam, Vector3 *out_right, Vector3 *out_forward);

// Projections (WorldToScreen returns false if point is behind camera or in headless mode)
bool SkiCameraWorldToScreen(const SkiCameraCtrl *cam, const SkiParticleSystem *particles,
                            Vector3 world_pos, Vector2 *out_screen);
Ray SkiCameraScreenToWorldRay(const SkiCameraCtrl *cam, Vector2 screen_pos);

#endif