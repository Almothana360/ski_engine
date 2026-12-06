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
    SKI_CAM_FIXED,       // Static / scripted camera (menus, cutscenes)
    SKI_CAM_RTS          // Total War-style RTS camera: altitude-to-pitch curve, WASD/edge pan, MMB orbit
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

typedef struct SkiRtsCamParams {
    float altitude;           // Target height above terrain focus (default 28.0)
    float min_altitude;       // Low eye-level clash altitude (default 6.0)
    float max_altitude;       // High tactical overview altitude (default 72.0)
    float pitch_low_deg;      // Pitch at min_altitude (default 22.0)
    float pitch_high_deg;     // Pitch at max_altitude (default 68.0)
    float pitch_offset_deg;   // Manual MMB pitch tilt offset (clamped [-18, +18])
    float yaw_deg;            // Target horizontal yaw in degrees (0 = camera at +Z looking -Z)
    float pan_speed_min;      // Pan speed at min_altitude in units/sec (default 14.0)
    float pan_speed_max;      // Pan speed at max_altitude in units/sec (default 68.0)
    float fast_pan_mult;      // Shift-pan multiplier (default 2.0)
    float zoom_speed;         // Proportional wheel zoom factor per notch (default 0.14)
    float rotate_speed_deg;   // Q/E keyboard yaw speed in deg/sec (default 75.0)
    float mmb_yaw_sens;       // MMB drag yaw sensitivity (default 0.28)
    float mmb_pitch_sens;     // MMB drag pitch sensitivity (default 0.20)
    float edge_scroll_margin; // Edge-pan border in pixels (default 14.0; <=0 disables)
    float damping;            // Exponential smoothing rate (default 10.0)
    float target_y_offset;    // Vertical offset above terrain height (default 1.0)
    float min_x;              // Map clamp bounds
    float max_x;
    float min_z;
    float max_z;
    bool clamp_to_bounds;     // Clamp focus XZ to [min_x..max_x, min_z..max_z] (default true)
    bool clamp_to_terrain;    // Also clamp focus XZ inside loaded terrain extents (default true)
    bool allow_wasd;          // Enable WASD / Arrow panning (default true)
    bool allow_qe_rotate;     // Enable Q/E smooth yaw rotation (default true)
    bool allow_edge_scroll;   // Enable mouse edge panning (default true)
    bool allow_mmb_orbit;     // Enable Middle Mouse Button orbit & tilt (default true)
    bool allow_wheel_zoom;    // Enable scroll wheel altitude zoom (default true)
} SkiRtsCamParams;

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

    // RTS configuration & smoothed state
    SkiRtsCamParams rts;
    Vector3 rts_target_focus;
    float rts_smooth_altitude;
    float rts_smooth_yaw_deg;
    float rts_smooth_pitch_deg;
    bool rts_speed_fx_active;
    float rts_snap_fx_timer;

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
SkiRtsCamParams SkiCameraDefaultRtsParams(void);
SkiCameraCtrl SkiCameraInit(bool headless);
void SkiCameraReset(SkiCameraCtrl *cam);

// Mode & target configuration (maps cleanly to future engine.camera.* Lua API)
void SkiCameraSetMode(SkiCameraCtrl *cam, SkiCameraMode mode);
const char *SkiCameraGetModeName(SkiCameraMode mode);
void SkiCameraFollowEntity(SkiCameraCtrl *cam, SkiEntityId entity_id, bool snap_immediately);
void SkiCameraClearFollow(SkiCameraCtrl *cam);
void SkiCameraSetTopDownParams(SkiCameraCtrl *cam, SkiTopDownParams params);
void SkiCameraSetRtsParams(SkiCameraCtrl *cam, SkiRtsCamParams params);
void SkiCameraJumpTo(SkiCameraCtrl *cam, const SkiTerrain *terrain, float x, float z, bool snap);
float SkiCameraGetRtsPitchDeg(const SkiCameraCtrl *cam);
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